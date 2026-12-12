import 'dart:math' as math;

import 'package:back_home/rooms/room_camera_collision.dart';
import 'package:back_home/rooms/room_camera_focus.dart';
import 'package:back_home/rooms/room_placement.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:three_js/three_js.dart' as three;

RoomPlacementBox solid({
  double x = 0,
  double z = -3,
  double width = 4,
  double depth = .04,
  double bottom = 0,
  double top = 4.8,
  double heading = 0,
}) => RoomPlacementBox(
  x: x + 5,
  z: z + 8,
  bottom: bottom,
  top: top,
  halfWidth: width / 2,
  halfDepth: depth / 2,
  heading: heading,
);

void main() {
  test('a fast drag cannot skip thin glass even with a clear endpoint', () {
    final world = RoomCameraCollisionWorld(boxes: [solid(z: -6)]);
    final from = three.Vector3(0, 1.9, 0);
    final beyond = three.Vector3(0, 1.9, -7.3);
    expect(world.isBlocked(beyond), isFalse);
    final stopped = world.move(from, beyond);
    expect(stopped.z, greaterThan(-5.76));
    expect(stopped.z, lessThan(-5.75));
    expect(world.isBlocked(stopped), isFalse);
    final retreat = world.move(stopped, from);
    expect(retreat.distanceTo(from), lessThan(1e-8));
  });

  test('dragging against a surface slides along it without crossing it', () {
    final world = RoomCameraCollisionWorld(boxes: [solid(width: 8)]);
    var position = three.Vector3(0, 1.9, 0);
    position = world.move(position, three.Vector3(2, 1.9, -6));
    expect(position.x, closeTo(2, .001));
    expect(position.z, greaterThan(-2.76));
    for (var i = 0; i < 20; i++) {
      position = world.move(
        position,
        position.clone()..add(three.Vector3(.02, 0, -1)),
      );
      expect(world.isBlocked(position), isFalse);
      expect(position.z, greaterThan(-2.76));
    }
    expect(position.x, closeTo(2.4, .001));
  });

  test('rotated furniture blocks the whole swept camera volume', () {
    final world = RoomCameraCollisionWorld(
      boxes: [solid(z: 0, width: .06, depth: 4, heading: math.pi / 4)],
    );
    final from = three.Vector3(-2, 1.9, 2);
    final to = three.Vector3(2, 1.9, -2);
    final stopped = world.move(from, to, slide: false);
    expect(stopped.x, lessThan(0));
    expect(stopped.z, greaterThan(0));
    expect(world.isBlocked(stopped), isFalse);
  });

  test('raising and lowering the camera cannot cross a desktop', () {
    final world = RoomCameraCollisionWorld(
      boxes: [solid(z: 0, depth: 3, bottom: 1, top: 1.04)],
    );
    final down = world.move(three.Vector3(0, 2, 0), three.Vector3(0, .4, 0));
    expect(down.y, greaterThan(1.26));
    final up = world.move(three.Vector3(0, .4, 0), three.Vector3(0, 3, 0));
    expect(up.y, lessThan(.78));
    expect(world.isBlocked(down), isFalse);
    expect(world.isBlocked(up), isFalse);
  });

  test('all room walls, the floor and ceiling keep the eye inside', () {
    final world = RoomCameraCollisionWorld(boxes: []);
    final center = three.Vector3(0, 1.9, 0);
    for (final target in [
      three.Vector3(-100, 1.9, 0),
      three.Vector3(100, 1.9, 0),
      three.Vector3(0, 1.9, -100),
      three.Vector3(0, 1.9, 100),
      three.Vector3(0, -100, 0),
      three.Vector3(0, 100, 0),
    ]) {
      final end = world.move(center, target);
      expect(
        world.isBlocked(end),
        isFalse,
        reason: 'target=$target result=$end',
      );
      expect(end.x.abs(), lessThanOrEqualTo(4.57));
      expect(end.z.abs(), lessThanOrEqualTo(7.57));
      expect(end.y, inInclusiveRange(.26, 4.58));
    }
  });

  test('only the pane openings allow a short lean outside', () {
    final world = RoomCameraCollisionWorld(
      window: three.BoundingBox(
        three.Vector3(-1.45, 1, -7.76),
        three.Vector3(3.45, 3.7, -7.68),
      ),
      boxes: [],
    );
    for (final x in [0.0, 2.0]) {
      final start = three.Vector3(x, 2, -7);
      final outside = world.move(start, three.Vector3(x, 2, -100));
      expect(outside.z, closeTo(-8.15, .001));
      expect(world.isBlocked(outside), isFalse);
      final across = world.move(outside, three.Vector3(2 - x, 2, -9));
      expect(x == 0 ? across.x < .73 : across.x > 1.27, isTrue);
      expect(world.move(outside, three.Vector3(x, 0, -9)).y, greaterThan(1.37));
      expect(world.move(outside, three.Vector3(x, 5, -9)).y, lessThan(3.33));
      expect(world.move(outside, start).distanceTo(start), lessThan(.001));
    }
    for (final x in [-3.0, -1.37, 1.0, 3.37, 4.0]) {
      final end = world.move(three.Vector3(x, 2, 0), three.Vector3(x, 2, -20));
      expect(end.z, greaterThan(-7.57));
    }
  });

  test('window shortcuts and lateral movement respect each window size', () {
    for (final width in [2.0, 4.9, 7.0]) {
      final bounds = three.BoundingBox(
        three.Vector3(1 - width / 2, 1, -7.76),
        three.Vector3(1 + width / 2, 3.7, -7.68),
      );
      final world = RoomCameraCollisionWorld(
        boxes: [
          solid(x: 1, z: -7.72, width: width, depth: .08, bottom: 1, top: 3.7),
        ],
      );
      final eye = three.Vector3(0, 1.9, 0);
      final pose = roomFocusPoseForWindow(
        eye: eye,
        point: three.Vector3(1, 2, -7.72),
        bounds: bounds,
      );
      var position = world.move(eye, pose.position, slide: false);
      expect(position.z, greaterThanOrEqualTo(-7.46));
      for (final target in [
        three.Vector3(100, position.y, -100),
        three.Vector3(-100, position.y, -100),
      ]) {
        position = world.move(position, target);
        expect(world.isBlocked(position), isFalse);
        expect(position.z, greaterThanOrEqualTo(-7.57));
      }
    }
  });

  test(
    'old views outside glass and inside furniture recover to clear space',
    () {
      final world = RoomCameraCollisionWorld(
        boxes: [
          solid(x: 1, z: -7.72, width: 4.9, depth: .08),
          solid(z: 0, width: 2, depth: 2, top: 3),
        ],
      );
      for (final old in [
        three.Vector3(1, 1.9, -9),
        three.Vector3(1, 1.9, -7.72),
        three.Vector3(0, 1.9, 0),
      ]) {
        final repaired = world.recoverPosition(old);
        expect(world.isBlocked(repaired), isFalse);
        expect(repaired.z, greaterThan(-7.46));
        expect(
          world.move(repaired, repaired).distanceTo(repaired),
          lessThan(1e-8),
        );
      }
    },
  );

  test(
    'the room supplies placed furniture and fixed models to camera collision',
    () {
      final room = RoomEditorController();
      addTearDown(room.dispose);
      room.setFixedFurnitureColliders('test-model', [
        solid(x: 3, z: 4, width: .04, top: 3),
      ]);
      final world = RoomCameraCollisionWorld(boxes: room.cameraCollisionBoxes);
      final fixed = world.move(
        three.Vector3(4, 1.9, 4),
        three.Vector3(2, 1.9, 4),
      );
      expect(fixed.x, greaterThan(3.24));
      final bed = room.placementBox(room.placedItems.first);
      final eye = three.Vector3(bed.x - 5, bed.top / 2, 0);
      final stopped = world.move(eye, eye.clone()..z = -7);
      expect(stopped.z, greaterThan(bed.z - 8 + bed.extentZ));
      expect(world.isBlocked(stopped), isFalse);
    },
  );

  test('large animation steps stop before every solid along the path', () {
    final world = RoomCameraCollisionWorld(
      boxes: [solid(), solid(x: 3, z: 2, depth: 2, width: 1, top: 3)],
    );
    final random = math.Random(181);
    var from = three.Vector3(0, 1.9, 0);
    for (var i = 0; i < 150; i++) {
      final target = three.Vector3(
        random.nextDouble() * 14 - 7,
        random.nextDouble() * 6 - .5,
        random.nextDouble() * 22 - 11,
      );
      final next = world.move(from, target, slide: false);
      for (var step = 0; step <= 20; step++) {
        final sample = from.clone()..lerp(next, step / 20);
        expect(
          world.isBlocked(sample),
          isFalse,
          reason: 'Move $i at $step/20 from=$from next=$next sample=$sample',
        );
      }
      from = next;
    }
  });
}
