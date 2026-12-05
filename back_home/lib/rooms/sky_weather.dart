import 'room_state.dart';

/// Manual presets are deliberately distinct. Auto supplies the forecast's sky
/// fraction to vary the amount of cloud within the appropriate preset.
int skyCloudCount(SkyWeather weather, {double? cloudCover}) {
  final cover = cloudCover?.clamp(0.0, 1.0);
  return switch (weather) {
    SkyWeather.clear => 0,
    SkyWeather.cloudy => cover == null ? 3 : (cover * 10).round().clamp(1, 7),
    SkyWeather.overcast =>
      cover == null ? 12 : (cover * 14).round().clamp(8, 14),
    SkyWeather.rain => cover == null ? 14 : (cover * 14).round().clamp(3, 14),
  };
}

/// Heavy cloud decks hide the sun, moon and stars. Broken clouds dim them.
double skyCelestialOpacity(SkyWeather weather, {double? cloudCover}) =>
    switch (weather) {
      SkyWeather.clear => 1,
      SkyWeather.cloudy => 1 - (cloudCover ?? .3).clamp(0.0, 1.0) * .65,
      SkyWeather.overcast => 0,
      SkyWeather.rain =>
        (1 - (cloudCover ?? 1).clamp(0.0, 1.0) / .8).clamp(0.0, 1.0) * .3,
    };
