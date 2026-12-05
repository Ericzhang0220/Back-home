import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../rooms/room_state.dart';

/// A weather category and its measured cloud cover, kept together so Auto
/// cannot combine a new rain reading with the previous clear sky's cloud cover.
class LocalWeather {
  const LocalWeather({
    required this.weather,
    required this.time,
    this.cloudCover,
  });

  final SkyWeather weather;
  final DateTime time;
  final double? cloudCover; // Fraction of the sky, from 0 to 1.

  static LocalWeather? fromValues({
    required dynamic code,
    required dynamic clouds,
    required dynamic timestamp,
  }) {
    if (timestamp is! num || !timestamp.isFinite) return null;
    final cover = clouds is num && clouds.isFinite
        ? (clouds / 100).clamp(0.0, 1.0).toDouble()
        : null;
    // WMO precipitation codes take precedence over cloud cover. Snow/fog use
    // the overcast scene until those effects have their own room presets.
    final weather = switch (code) {
      51 ||
      53 ||
      55 ||
      56 ||
      57 ||
      61 ||
      63 ||
      65 ||
      66 ||
      67 ||
      80 ||
      81 ||
      82 ||
      95 ||
      96 ||
      97 ||
      99 => SkyWeather.rain,
      45 || 48 || 71 || 73 || 75 || 77 || 85 || 86 => SkyWeather.overcast,
      _ when cover != null =>
        cover <= .05
            ? SkyWeather.clear
            : cover <= .7
            ? SkyWeather.cloudy
            : SkyWeather.overcast,
      0 => SkyWeather.clear,
      1 || 2 => SkyWeather.cloudy,
      3 => SkyWeather.overcast,
      _ => null,
    };
    if (weather == null) return null;
    return LocalWeather(
      weather: weather,
      cloudCover: cover,
      time: DateTime.fromMillisecondsSinceEpoch(
        (timestamp * 1000).round(),
        isUtc: true,
      ),
    );
  }
}

/// Fetches local current conditions and an hourly fallback from Open-Meteo.
/// UTC timestamps select the right forecast even across midnight or when the
/// device's timezone differs from the location's timezone.
class WeatherService {
  WeatherService({
    http.Client? client,
    Future<Position?> Function()? location,
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _location = location,
       _clock = clock ?? DateTime.now;

  static final WeatherService instance = WeatherService();
  static const Duration _ttl = Duration(minutes: 15);
  static const Duration _offlineTtl = Duration(hours: 3);

  final http.Client _client;
  final Future<Position?> Function()? _location;
  final DateTime Function() _clock;
  LocalWeather? _current;
  List<LocalWeather> _hourly = [];
  DateTime? _fetchedAt;
  Future<LocalWeather?>? _pending;
  Position? _lastPosition;

  Future<Position?> moonPosition() =>
      _resolvePosition(requestPermission: false);

  Future<LocalWeather?> currentWeather({bool forceRefresh = false}) {
    if (_pending != null) return _pending!;
    final now = _clock();
    final cached = _cachedForTime(now);
    if (!forceRefresh && cached != null && now.difference(_fetchedAt!) < _ttl) {
      return Future.value(cached);
    }
    final task = _load();
    _pending = task;
    return task.whenComplete(() => _pending = null);
  }

  Future<SkyWeather?> currentSkyWeather({bool forceRefresh = false}) async =>
      (await currentWeather(forceRefresh: forceRefresh))?.weather;

  /// Cached forecast for an hour on the device's current local date.
  SkyWeather? weatherForHour(int hour) {
    final now = _clock();
    final time = DateTime(now.year, now.month, now.day, hour.clamp(0, 23));
    return _cachedForTime(time)?.weather;
  }

  LocalWeather? _cachedForTime(DateTime now) {
    final fetched = _fetchedAt;
    if (fetched == null || _clock().difference(fetched) > _offlineTtl) {
      return null;
    }
    final current = _current;
    if (current != null &&
        !now.isBefore(current.time) &&
        now.difference(current.time) < const Duration(minutes: 30)) {
      return current;
    }
    for (final reading in _hourly) {
      if (!now.isBefore(reading.time) &&
          now.difference(reading.time) < const Duration(hours: 1)) {
        return reading;
      }
    }
    return null;
  }

  Future<LocalWeather?> _load() async {
    try {
      final position = await (_location?.call() ?? _resolvePosition());
      if (position == null) return null;
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': position.latitude.toStringAsFixed(4),
        'longitude': position.longitude.toStringAsFixed(4),
        'current': 'weather_code,cloud_cover',
        'hourly': 'weather_code,cloud_cover',
        'forecast_days': '2',
        'timeformat': 'unixtime',
        'timezone': 'auto',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return _cachedForTime(_clock());
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final current = body['current'] as Map?;
      final reading = LocalWeather.fromValues(
        code: current?['weather_code'],
        clouds: current?['cloud_cover'],
        timestamp: current?['time'],
      );
      final hourly = body['hourly'] as Map?;
      final times = hourly?['time'] as List? ?? [];
      final codes = hourly?['weather_code'] as List? ?? [];
      final covers = hourly?['cloud_cover'] as List? ?? [];
      final readings = <LocalWeather>[];
      for (var i = 0; i < times.length; i++) {
        final hour = LocalWeather.fromValues(
          code: i < codes.length ? codes[i] : null,
          clouds: i < covers.length ? covers[i] : null,
          timestamp: times[i],
        );
        if (hour != null) readings.add(hour);
      }
      if (reading == null && readings.isEmpty) return _cachedForTime(_clock());
      _current = reading;
      _hourly = readings;
      _fetchedAt = _clock();
      return _cachedForTime(_clock());
    } catch (_) {
      return _cachedForTime(_clock());
    }
  }

  Future<Position?> _resolvePosition({bool requestPermission = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      final cached = _lastPosition;
      if (cached != null &&
          _clock().difference(cached.timestamp) < const Duration(minutes: 20)) {
        return cached;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null &&
          _clock().difference(last.timestamp) < const Duration(minutes: 20)) {
        return _lastPosition = last;
      }
      return _lastPosition = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
