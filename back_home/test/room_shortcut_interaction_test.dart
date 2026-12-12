import 'package:back_home/audio/background_music_controller.dart';
import 'package:back_home/rooms/isometric_room_view.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/screens/room_screen.dart';
import 'package:back_home/settings/app_settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rest greeting follows local time including afternoon and midnight', () {
    for (final hour in [0, 5, 20, 23]) {
      expect(
        roomRestGreeting(DateTime(2026, 11, 6, hour)),
        'Have a good night! Sleep well.',
      );
    }
    for (final hour in [12, 15, 17]) {
      expect(
        roomRestGreeting(DateTime(2026, 11, 6, hour)),
        'Enjoy your afternoon nap!',
      );
    }
    for (final hour in [6, 10, 11, 18, 19]) {
      expect(roomRestGreeting(DateTime(2026, 11, 6, hour)), 'Have a good nap!');
    }
  });

  setUp(() => IsometricRoomView.rendererEnabled = false);
  tearDown(() => IsometricRoomView.rendererEnabled = true);

  testWidgets('rest preserves the chosen ceiling and candle lighting', (
    tester,
  ) async {
    final room = RoomEditorController();
    final settings = AppSettingsController();
    final music = BackgroundMusicController(settingsController: settings);
    addTearDown(room.dispose);
    addTearDown(settings.dispose);
    addTearDown(music.dispose);
    room.setLightOn('candle', false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomScreen(
            controller: room,
            settingsController: settings,
            musicController: music,
            onOpenShop: () {},
            isActive: true,
            isChromeVisible: false,
            isChromeInteractive: false,
            onRevealChrome: () {},
            onSubviewChanged: (_) {},
          ),
        ),
      ),
    );
    tester
        .widget<IsometricRoomView>(find.byType(IsometricRoomView))
        .onTapBed!();
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    expect(room.isLightOn('ceiling'), isTrue);
    expect(room.isLightOn('candle'), isFalse);
    expect(
      tester
          .widget<IsometricRoomView>(find.byType(IsometricRoomView))
          .nightMode,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long-press owns the room until Weather is dismissed', (
    tester,
  ) async {
    final controller = RoomEditorController();
    final settings = AppSettingsController();
    final music = BackgroundMusicController(settingsController: settings);
    addTearDown(controller.dispose);
    addTearDown(settings.dispose);
    addTearDown(music.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomScreen(
            controller: controller,
            settingsController: settings,
            musicController: music,
            onOpenShop: () {},
            isActive: true,
            isChromeVisible: false,
            isChromeInteractive: false,
            onRevealChrome: () {},
            onSubviewChanged: (_) {},
          ),
        ),
      ),
    );
    const scenePoint = Offset(400, 80);
    IsometricRoomView view() =>
        tester.widget<IsometricRoomView>(find.byType(IsometricRoomView));
    view().onTapWindow!();
    await tester.pump();

    final hold = await tester.startGesture(scenePoint);
    await tester.pump(const Duration(milliseconds: 600));
    expect(view().gesturesEnabled, isFalse);
    await hold.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Weather').hitTestable(), findsOneWidget);
    expect(view().outsideView, isTrue);

    await tester.longPressAt(scenePoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Weather').hitTestable(), findsOneWidget);

    await tester.tapAt(scenePoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Weather').hitTestable(), findsNothing);
    expect(view().gesturesEnabled, isTrue);
    expect(view().outsideView, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final window in [true, false]) {
    testWidgets(
      'double-tapping after the ${window ? 'window' : 'desk'} shortcut keeps the current view',
      (tester) async {
        final controller = RoomEditorController();
        final settings = AppSettingsController();
        final music = BackgroundMusicController(settingsController: settings);
        addTearDown(controller.dispose);
        addTearDown(settings.dispose);
        addTearDown(music.dispose);
        var reveals = 0;
        final subviews = <bool>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RoomScreen(
                controller: controller,
                settingsController: settings,
                musicController: music,
                onOpenShop: () {},
                isActive: true,
                isChromeVisible: false,
                isChromeInteractive: false,
                onRevealChrome: () => reveals++,
                onSubviewChanged: subviews.add,
              ),
            ),
          ),
        );
        IsometricRoomView view() =>
            tester.widget<IsometricRoomView>(find.byType(IsometricRoomView));
        if (window) {
          view().onTapWindow!();
        } else {
          view().onTapDesk!();
        }
        await tester.pump();
        for (var tap = 0; tap < 3; tap++) {
          view().onDoubleTapRoom!();
          await tester.pump();
          expect(view().outsideView, window);
          expect(view().deskFocused, !window);
        }
        expect(reveals, 3);
        expect(subviews, [true]);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
