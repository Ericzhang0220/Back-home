import 'package:back_home/audio/background_music_controller.dart';
import 'package:back_home/rooms/furniture_preview.dart';
import 'package:back_home/rooms/isometric_room_view.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/screens/room_edit_screen.dart';
import 'package:back_home/screens/room_screen.dart';
import 'package:back_home/screens/shop_screen.dart';
import 'package:back_home/services/weather_service.dart';
import 'package:back_home/settings/app_settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    IsometricRoomView.rendererEnabled = false;
    FurniturePreviewStage.rendererEnabled = false;
  });
  tearDown(() {
    IsometricRoomView.rendererEnabled = true;
    FurniturePreviewStage.rendererEnabled = true;
  });

  for (final automatic in [false, true]) {
    testWidgets(
      '${automatic ? 'live' : 'manual'} weather survives room → shop → editor and return',
      (tester) async {
        final room = RoomEditorController();
        final settings = AppSettingsController();
        final music = BackgroundMusicController(settingsController: settings);
        addTearDown(room.dispose);
        addTearDown(settings.dispose);
        addTearDown(music.dispose);
        settings.setSkyWeather(SkyWeather.overcast);
        settings.setSkyTimeOfDay(.73);
        settings.setOutdoorEnvironment(OutdoorEnvironment.city);
        settings.setCameraRotateSensitivity(1.7);
        settings.updateAutomaticWeather(
          LocalWeather(
            weather: SkyWeather.rain,
            cloudCover: .93,
            time: DateTime(2026, 12, 11),
          ),
        );
        if (automatic) settings.setWeatherAuto();
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: RoomScreen(
                  controller: room,
                  settingsController: settings,
                  musicController: music,
                  // No remote weather requests are needed to test the shared snapshot.
                  isActive: false,
                  isChromeVisible: true,
                  isChromeInteractive: true,
                  onRevealChrome: () {},
                  onSubviewChanged: (_) {},
                  onOpenShop: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ShopScreen(
                        controller: room,
                        settingsController: settings,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        IsometricRoomView scene() =>
            tester.widget<IsometricRoomView>(find.byType(IsometricRoomView));
        void expectEnvironment(IsometricRoomView actual) {
          expect(
            actual.skyWeather,
            automatic ? SkyWeather.rain : SkyWeather.overcast,
          );
          expect(actual.skyCloudCover, automatic ? .93 : null);
          expect(actual.skyTimeOfDay, automatic ? null : .73);
          expect(actual.outdoorEnvironment, OutdoorEnvironment.city);
          expect(actual.cameraRotateSensitivity, 1.7);
        }

        expectEnvironment(scene());
        tester.widget<RoomScreen>(find.byType(RoomScreen)).onOpenShop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Edit room'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(RoomEditScreen), findsOneWidget);
        expectEnvironment(scene());
        expect(scene().canMoveFurniture, isTrue);

        // Environment changes remain live while furniture edits stay in a draft.
        if (automatic) {
          settings.updateAutomaticWeather(
            LocalWeather(
              weather: SkyWeather.cloudy,
              cloudCover: .42,
              time: DateTime(2026, 12, 11, 1),
            ),
          );
        } else {
          settings.setSkyWeather(SkyWeather.clear);
          settings.setSkyTimeOfDay(.22);
        }
        await tester.pump();
        expect(
          scene().skyWeather,
          automatic ? SkyWeather.cloudy : SkyWeather.clear,
        );
        expect(scene().skyCloudCover, automatic ? .42 : null);
        expect(scene().skyTimeOfDay, automatic ? null : .22);
        Navigator.of(tester.element(find.byType(RoomEditScreen))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        Navigator.of(tester.element(find.byType(ShopScreen))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // The renderer hand-back is published after route disposal's frame.
        await tester.pump();
        expect(
          scene().skyWeather,
          automatic ? SkyWeather.cloudy : SkyWeather.clear,
        );
        expect(scene().skyCloudCover, automatic ? .42 : null);
        expect(scene().skyTimeOfDay, automatic ? null : .22);
        expect(scene().outdoorEnvironment, OutdoorEnvironment.city);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
