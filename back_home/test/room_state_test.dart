import 'dart:math' as math;

import 'package:back_home/rooms/isometric_room_view.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/rooms/room_placement.dart';
import 'package:back_home/rooms/window_desk_furniture.dart';
import 'package:three_js/three_js.dart' as three;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('window stool clears the cabinet and has four grounded legs', () {
    final furniture = buildWindowDeskFurniture(roomDepth: 16);
    addTearDown(furniture.root.dispose);
    final stool = furniture.root.children.last;
    final seat = roomPlacementBoxesForObject(stool).first;
    for (final cabinet in furniture.root.children.take(2)) {
      expect(
        seat.overlaps(roomPlacementBoxesForObject(cabinet).single),
        isFalse,
      );
    }
    final legs = stool.children.skip(1).toList();
    expect(legs, hasLength(4));
    furniture.root.updateMatrixWorld(true);
    for (final leg in legs) {
      final bounds = three.BoundingBox().setFromObject(leg);
      expect(bounds.min.y, closeTo(.04, .00001));
      expect(bounds.max.y, closeTo(seat.bottom, .00001));
    }
  });

  test(
    'placement rejects fixed furniture and copies imported colliders into editing',
    () {
      final room = RoomEditorController();
      addTearDown(room.dispose);
      expect(
        room.canOccupy(
          definitionId: 'cloud-ottoman',
          origin: const GridPoint(5, .2),
          rotationQuarterTurns: 0,
        ),
        isFalse,
      );
      expect(
        room.canOccupy(
          definitionId: 'cloud-ottoman',
          origin: const GridPoint(5.15, 1.15),
          rotationQuarterTurns: 0,
        ),
        isFalse,
      );
      final added = room.addOwnedItemForEditing(
        'cloud-ottoman',
        preferredOrigin: const GridPoint(7, 10),
      );
      expect(added.isSuccess, isTrue);
      final item = room.placedItemById(added.instanceId!)!;
      room.setFixedFurnitureColliders('sectional', [room.placementBox(item)]);
      final draft = RoomEditorController.editing(room);
      addTearDown(draft.dispose);
      expect(draft.isPlacedItemValid(item.instanceId), isFalse);
      expect(
        draft.movePlacedItem(item.instanceId, const GridPoint(7, 12)).isSuccess,
        isTrue,
      );
      expect(
        draft.movePlacedItem(item.instanceId, item.origin).isSuccess,
        isFalse,
      );
    },
  );

  test('landscape room FOV avoids an ultra-wide distorted view', () {
    final verticalFov = roomVerticalFovForAspect(64, 16 / 9);
    final horizontalFov =
        2 *
        math.atan(math.tan(verticalFov * math.pi / 360) * 16 / 9) *
        180 /
        math.pi;

    expect(verticalFov, lessThan(64));
    expect(horizontalFov, closeTo(82, 0.001));
    expect(roomVerticalFovForAspect(64, 9 / 16), 64);
  });

  test('live sky time retains sub-minute clock precision', () {
    expect(
      skyTimeOfDayForDateTime(DateTime(2026, 1, 1, 6)),
      closeTo(0.25, 1e-9),
    );
    expect(
      skyTimeOfDayForDateTime(DateTime(2026, 1, 1, 18)),
      closeTo(0.75, 1e-9),
    );
    expect(
      skyTimeOfDayForDateTime(DateTime(2026, 1, 1, 12, 0, 30)),
      greaterThan(0.5),
    );
  });

  test('sun and moon follow opposite sunrise-to-sunset arcs', () {
    final sunrise = skyCelestialArc(0.25);
    final noon = skyCelestialArc(0.5);
    final sunset = skyCelestialArc(0.75);
    final midnightMoon = skyCelestialArc(0, moon: true);

    expect(sunrise.horizontal, closeTo(1, 1e-9));
    expect(sunrise.altitude, closeTo(0, 1e-9));
    expect(noon.horizontal, closeTo(0, 1e-9));
    expect(noon.altitude, closeTo(1, 1e-9));
    expect(sunset.horizontal, closeTo(-1, 1e-9));
    expect(sunset.altitude, closeTo(0, 1e-9));
    expect(midnightMoon.altitude, closeTo(1, 1e-9));
  });

  test('star placement is random-looking but stable across sky refreshes', () {
    final first = seededSkyStars(96);
    final rebuilt = seededSkyStars(96);
    final alternate = seededSkyStars(96, seed: 42);

    expect(rebuilt, equals(first));
    expect(alternate, isNot(equals(first)));
    expect(first.map((star) => (star.x, star.y)).toSet(), hasLength(96));
    expect(
      first.every(
        (star) =>
            star.x >= 0 &&
            star.x <= 1 &&
            star.y >= 0 &&
            star.y <= 1 &&
            star.opacity > 0 &&
            star.opacity <= 1,
      ),
      isTrue,
    );
  });

  test(
    'free look allows side and indoor headings across repeated full turns',
    () {
      for (final heading in [0.4, math.pi / 2, math.pi, 3 * math.pi / 2]) {
        for (final turns in [-3, -1, 0, 1, 3]) {
          expect(
            normalizeRoomCameraYaw(heading + turns * 2 * math.pi),
            closeTo(heading, 1e-9),
          );
        }
      }
      expect(normalizeRoomCameraYaw(-0.3), closeTo(2 * math.pi - 0.3, 1e-9));
    },
  );

  test('buyAndAddItem spends likes, adds inventory, and places the item', () {
    final controller = RoomEditorController();

    final result = controller.buyAndAddItem('fern-tree');

    expect(result.isSuccess, isTrue);
    expect(controller.likesBalance, 204);
    expect(controller.ownedCount('fern-tree'), 1);
    expect(controller.placedCount('fern-tree'), 1);
    expect(controller.selectedItemId, isNotNull);
  });

  test('movePlacedItem accepts freeform positions', () {
    final controller = RoomEditorController();

    final result = controller.movePlacedItem(
      'item-1',
      const GridPoint(3.25, 3.75),
    );

    expect(result.isSuccess, isTrue);
    expect(
      controller.placedItemById('item-1')?.origin,
      const GridPoint(3.25, 3.75),
    );
  });

  test('rotatePlacedItem supports small degree increments', () {
    final controller = RoomEditorController();

    final result = controller.rotatePlacedItem('item-1', deltaDegrees: 5);
    final item = controller.placedItemById('item-1');

    expect(result.isSuccess, isTrue);
    expect(item?.rotationDegrees, 5);
  });

  test('edit sessions only update the room when applied', () {
    final controller = RoomEditorController();
    final draft = RoomEditorController.editing(controller);

    expect(
      draft.movePlacedItem('item-1', const GridPoint(.5, 9)).isSuccess,
      isTrue,
    );

    expect(controller.placedItemById('item-1')?.origin, const GridPoint(3, 3));

    controller.applyEditSession(draft);

    expect(controller.placedItemById('item-1')?.origin, const GridPoint(.5, 9));
  });

  test('editing placement can start at a freeform preferred position', () {
    final controller = RoomEditorController();
    controller.purchaseItem('fern-tree');
    final draft = RoomEditorController.editing(controller);

    final result = draft.addOwnedItemForEditing(
      'fern-tree',
      preferredOrigin: const GridPoint(8, 10),
    );

    expect(result.isSuccess, isTrue);
    expect(result.instanceId, isNotNull);
    expect(
      draft.placedItemById(result.instanceId!)?.origin,
      const GridPoint(8, 10),
    );
    expect(draft.hasValidLayout, isTrue);
  });
}
