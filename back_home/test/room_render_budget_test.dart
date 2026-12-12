import 'package:back_home/rooms/room_render_budget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final refreshRate in [60, 120]) {
    for (final interacting in [false, true]) {
      test(
        '$refreshRate Hz display limits room frames while interacting=$interacting',
        () {
          final budget = RoomRenderBudget();
          var frames = 0;
          var elapsed = 0.0;
          for (var tick = 0; tick < refreshRate * 5; tick++) {
            final delta = budget.advance(
              1 / refreshRate,
              interacting: interacting,
            );
            if (delta != null) {
              frames++;
              elapsed += delta;
            }
          }
          expect(frames, closeTo((interacting ? 60 : 24) * 5, 1));
          expect(elapsed, closeTo(5, 1 / 24));
        },
      );
    }
  }

  test('movement can render on the next display tick after an idle frame', () {
    final budget = RoomRenderBudget();
    budget.advance(1 / 60, interacting: false);
    expect(budget.advance(1 / 60, interacting: true), isNotNull);
  });

  test('resuming drops suspended time and renders immediately', () {
    final budget = RoomRenderBudget();
    budget.advance(1 / 120, interacting: false);
    budget.reset();
    final resumed = budget.advance(1 / 120, interacting: false);
    expect(resumed, closeTo(1 / 120, 1e-7));
    expect(budget.advance(30, interacting: true), lessThanOrEqualTo(0.11));
  });
}
