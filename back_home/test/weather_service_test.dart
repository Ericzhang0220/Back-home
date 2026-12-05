import 'dart:async';
import 'dart:convert';

import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/rooms/sky_weather.dart';
import 'package:back_home/services/weather_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final start = DateTime.utc(2026, 11, 20, 23, 45);
  Position position(DateTime time) => Position(
    latitude: 34.05,
    longitude: -118.24,
    timestamp: time,
    accuracy: 100,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
  int seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;
  Map<String, dynamic> forecast(
    DateTime time, {
    int code = 2,
    int clouds = 35,
  }) => {
    'utc_offset_seconds': -28800,
    'current': {
      'time': seconds(time),
      'weather_code': code,
      'cloud_cover': clouds,
    },
    'hourly': {
      'time': [
        seconds(time.subtract(const Duration(minutes: 45))),
        seconds(time.add(const Duration(minutes: 15))),
      ],
      'weather_code': [2, 61],
      'cloud_cover': [35, 90],
    },
  };

  test(
    'manual presets go from no clouds to few clouds to thick rain banks',
    () {
      expect(skyCloudCount(SkyWeather.clear), 0);
      expect(skyCloudCount(SkyWeather.cloudy), 3);
      expect(
        skyCloudCount(SkyWeather.overcast),
        greaterThan(skyCloudCount(SkyWeather.cloudy)),
      );
      expect(
        skyCloudCount(SkyWeather.rain),
        greaterThanOrEqualTo(skyCloudCount(SkyWeather.overcast)),
      );
      expect(skyCloudCount(SkyWeather.clear, cloudCover: .2), 0);
      expect(
        skyCloudCount(SkyWeather.cloudy, cloudCover: .2),
        lessThan(skyCloudCount(SkyWeather.cloudy, cloudCover: .6)),
      );
      expect(skyCelestialOpacity(SkyWeather.overcast), 0);
      expect(skyCelestialOpacity(SkyWeather.rain), 0);
    },
  );

  test('cloud fraction and precipitation determine Auto scenes together', () {
    LocalWeather? read(int? code, num? cover) => LocalWeather.fromValues(
      code: code,
      clouds: cover,
      timestamp: seconds(start),
    );
    expect(read(0, 0)?.weather, SkyWeather.clear);
    expect(read(1, 10)?.weather, SkyWeather.cloudy);
    expect(read(2, 45)?.weather, SkyWeather.cloudy);
    expect(read(3, 95)?.weather, SkyWeather.overcast);
    expect(read(61, 40)?.weather, SkyWeather.rain);
    expect(read(95, 100)?.weather, SkyWeather.rain);
    expect(read(71, 100)?.weather, SkyWeather.overcast);
    expect(read(45, 0)?.weather, SkyWeather.overcast);
    expect(read(1, null)?.weather, SkyWeather.cloudy);
    expect(read(999, null), isNull);
    expect(read(null, double.nan), isNull);
    expect(read(2, 45)?.cloudCover, .45);
  });

  test(
    'Auto fetches local current cloud cover, caches it, and refreshes after 15 minutes',
    () async {
      var now = start;
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.url.queryParameters['latitude'], '34.0500');
        expect(request.url.queryParameters['longitude'], '-118.2400');
        expect(
          request.url.queryParameters['current'],
          'weather_code,cloud_cover',
        );
        expect(request.url.queryParameters['timeformat'], 'unixtime');
        return http.Response(
          jsonEncode(forecast(now, code: requests == 1 ? 2 : 61)),
          200,
        );
      });
      addTearDown(client.close);
      final service = WeatherService(
        client: client,
        location: () async => position(now),
        clock: () => now,
      );
      final first = await service.currentWeather();
      expect(first?.weather, SkyWeather.cloudy);
      expect(first?.cloudCover, .35);
      now = now.add(const Duration(minutes: 14));
      expect(await service.currentWeather(), same(first));
      expect(requests, 1);
      now = now.add(const Duration(minutes: 1));
      expect((await service.currentWeather())?.weather, SkyWeather.rain);
      expect(requests, 2);
    },
  );

  test(
    'hourly fallback uses absolute timestamps across midnight and differing timezones',
    () async {
      var now = start;
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return requests == 1
            ? http.Response(jsonEncode(forecast(start)), 200)
            : http.Response('', 503);
      });
      addTearDown(client.close);
      final service = WeatherService(
        client: client,
        location: () async => position(now),
        clock: () => now,
      );
      await service.currentWeather();
      now = start.add(const Duration(minutes: 35));
      final fallback = await service.currentWeather();
      expect(fallback?.time, DateTime.utc(2026, 11, 21));
      expect(fallback?.weather, SkyWeather.rain);
      expect(fallback?.cloudCover, .9);
      now = start.add(const Duration(days: 1));
      expect(await service.currentWeather(), isNull);
    },
  );

  test(
    'missing location performs no request and failed data does not turn into rain',
    () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      });
      addTearDown(client.close);
      final denied = WeatherService(
        client: client,
        location: () async => null,
        clock: () => start,
      );
      expect(await denied.currentWeather(), isNull);
      expect(requests, 0);
      final unavailable = WeatherService(
        client: client,
        location: () async => position(start),
        clock: () => start,
      );
      expect(await unavailable.currentWeather(), isNull);
      expect(requests, 1);
    },
  );

  test('overlapping refreshes await the same weather reading', () async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = MockClient((_) {
      requests++;
      return response.future;
    });
    addTearDown(client.close);
    final service = WeatherService(
      client: client,
      location: () async => position(start),
      clock: () => start,
    );
    final first = service.currentWeather();
    final second = service.currentWeather(forceRefresh: true);
    response.complete(http.Response(jsonEncode(forecast(start)), 200));
    expect(await first, same(await second));
    expect(requests, 1);
  });
}
