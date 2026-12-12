import 'package:back_home/rooms/room_light_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'control sits outside the light and switches sides near the screen edge',
    () {
      const viewport = Size(393, 852);
      for (final light in [
        const Rect.fromLTWH(60, 160, 80, 100),
        const Rect.fromLTWH(300, 160, 80, 100),
      ]) {
        final position = roomLightControlPosition(
          light,
          viewport,
          EdgeInsets.zero,
        );
        final control =
            position &
            const Size(RoomLightControl.width, RoomLightControl.height);
        expect(control.overlaps(light), isFalse);
        expect(control.left, greaterThanOrEqualTo(8));
        expect(control.right, lessThanOrEqualTo(385));
      }
    },
  );

  testWidgets(
    'light action has a clear label and keeps a 44 point touch target',
    (tester) async {
      var taps = 0;
      for (final on in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: RoomLightControl(
                  isOn: on,
                  action: on ? 'Turn off' : 'Turn on',
                  semanticLabel: on
                      ? 'Turn off the ceiling light'
                      : 'Turn on the ceiling light',
                  onPressed: () => taps++,
                  onDismiss: () {},
                ),
              ),
            ),
          ),
        );
        final control = find.byType(RoomLightControl);
        expect(tester.getSize(control).height, 44);
        await tester.tap(find.text(on ? 'Turn off' : 'Turn on'));
        await tester.pump();
      }
      expect(taps, 2);
    },
  );

  testWidgets(
    'touching outside dismisses the control and still reaches the room',
    (tester) async {
      var dismissals = 0, roomTouches = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => roomTouches++,
                    child: const SizedBox.expand(),
                  ),
                ),
                Positioned(
                  left: 100,
                  top: 100,
                  child: RoomLightControl(
                    isOn: true,
                    action: 'Turn off',
                    semanticLabel: 'Turn off the ceiling light',
                    onPressed: () {},
                    onDismiss: () => dismissals++,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 200));
      expect(dismissals, 1);
      expect(roomTouches, 1);
    },
  );
}
