import 'dart:math' as math;

import 'package:three_js/three_js.dart' as three;

import 'room_placement.dart';

/// Cached solid bounds, shared by dragging, shortcuts and camera animation.
/// Sweeping the whole move prevents fast gestures from skipping thin models.
class RoomCameraCollisionWorld {
  RoomCameraCollisionWorld({
    required Iterable<RoomPlacementBox> boxes,
    double roomWidth = 10,
    double roomDepth = 16,
    this.radius = .22,
    three.BoundingBox? window,
  }) : _maxX = roomWidth / 2 - .21 - radius,
       _minZ = window == null
           ? -roomDepth / 2 + .21 + radius
           : -roomDepth / 2 - .15,
       _maxZ = roomDepth / 2 - .21 - radius,
       _obstacles = [
         if (window != null)
           for (final guard in _windowGuards(window, roomWidth))
             _CameraObstacle(guard, roomWidth / 2, roomDepth / 2, radius),
         for (final box in boxes)
           _CameraObstacle(box, roomWidth / 2, roomDepth / 2, radius),
       ];

  // Covers the near clipping plane even at the widest supported field of view.
  final double radius;
  final double _maxX, _minZ, _maxZ;

  // Extend the jambs and centre post behind the wall so a sideways drag
  // outside the glass cannot slip around them into the next pane.
  static Iterable<RoomPlacementBox> _windowGuards(
    three.BoundingBox window,
    double width,
  ) sync* {
    final left = window.min.x + width / 2;
    final right = window.max.x + width / 2;
    final mid = (left + right) / 2;
    final bottom = window.min.y, top = window.max.y;
    RoomPlacementBox guard(double a, double b, double low, double high) =>
        RoomPlacementBox(
          x: (a + b) / 2,
          z: -0.04,
          bottom: low,
          top: high,
          halfWidth: (b - a) / 2,
          halfDepth: .27,
          heading: 0,
        );
    yield guard(0, left + .16, 0, 4.8);
    yield guard(right - .16, width, 0, 4.8);
    yield guard(left, right, 0, bottom + .16);
    yield guard(left, right, top - .16, 4.8);
    yield guard(mid - .06, mid + .06, bottom, top);
  }

  final List<_CameraObstacle> _obstacles;
  static const _skin = .0001;

  three.Vector3 _insideRoom(three.Vector3 point) => three.Vector3(
    // Vector3 stores Float32 values; leave a small gap so rounding cannot
    // place the eye just beyond a solid boundary on the next frame.
    point.x.clamp(-_maxX + _skin, _maxX - _skin).toDouble(),
    point.y.clamp(.04 + radius + _skin, 4.8 - radius - _skin).toDouble(),
    point.z.clamp(_minZ + _skin, _maxZ - _skin).toDouble(),
  );

  bool isBlocked(three.Vector3 point) =>
      point.x.abs() > _maxX + 1e-9 ||
      point.z < _minZ - 1e-9 ||
      point.z > _maxZ + 1e-9 ||
      point.y < .04 + radius - 1e-9 ||
      point.y > 4.8 - radius + 1e-9 ||
      _obstacles.any((box) => box.contains(point));

  /// Repairs old saved views outside the window, or a view covered by newly
  /// placed furniture. Ordinary navigation never teleports through a solid.
  three.Vector3 recoverPosition(three.Vector3 point) {
    final position = _insideRoom(point);
    if (!isBlocked(position)) return position;
    three.Vector3? best;
    var bestDistance = double.infinity;
    void consider(three.Vector3 candidate) {
      final inside = _insideRoom(candidate);
      final distance = inside.distanceToSquared(position);
      if (distance < bestDistance && !isBlocked(inside)) {
        best = inside;
        bestDistance = distance;
      }
    }

    for (final box in _obstacles) {
      if (!box.contains(position)) continue;
      for (final candidate in box.exitPoints(position, _skin)) {
        consider(candidate);
      }
    }
    if (best != null) return best!;

    // Intersecting furniture may cover all of a single box's exit faces.
    // Search only during recovery; this is never part of the frame loop.
    for (final y in [position.y, 1.9, 4.8 - radius, .04 + radius]) {
      for (var x = -_maxX; x <= _maxX; x += .5) {
        for (var z = _minZ; z <= _maxZ; z += .5) {
          consider(three.Vector3(x, y, z));
        }
      }
    }
    return best ?? position;
  }

  three.Vector3 move(
    three.Vector3 from,
    three.Vector3 to, {
    bool slide = true,
  }) {
    var position = recoverPosition(from);
    var remaining = _insideRoom(to)..sub(position);
    for (var pass = 0; pass < 4 && remaining.length2 > 1e-14; pass++) {
      _CameraHit? first;
      for (final box in _obstacles) {
        final hit = box.sweep(position, remaining);
        if (hit != null && (first == null || hit.time < first.time)) {
          first = hit;
        }
      }
      if (first == null) return _insideRoom(position..add(remaining));
      final distance = remaining.length;
      final fraction = math.max(0.0, first.time - _skin / distance);
      position.add(remaining.clone()..scale(fraction));
      if (!slide) return position;
      remaining.scale(1 - fraction);
      final intoSurface = remaining.dot(first.normal);
      if (intoSurface < 0) {
        remaining.sub(first.normal.clone()..scale(intoSurface));
      }
    }
    return position;
  }
}

typedef _CameraHit = ({double time, three.Vector3 normal});

class _CameraObstacle {
  _CameraObstacle(
    RoomPlacementBox box,
    double offsetX,
    double offsetZ,
    double r,
  ) : x = box.x - offsetX,
      z = box.z - offsetZ,
      y = (box.bottom + box.top) / 2,
      halfX = box.halfWidth + r,
      halfY = (box.top - box.bottom) / 2 + r,
      halfZ = box.halfDepth + r,
      cos = math.cos(box.heading),
      sin = math.sin(box.heading);

  final double x, y, z, halfX, halfY, halfZ, cos, sin;

  three.Vector3 _local(three.Vector3 point) => three.Vector3(
    (point.x - x) * cos - (point.z - z) * sin,
    point.y - y,
    (point.x - x) * sin + (point.z - z) * cos,
  );

  three.Vector3 _world(three.Vector3 point) => three.Vector3(
    x + point.x * cos + point.z * sin,
    y + point.y,
    z - point.x * sin + point.z * cos,
  );

  bool contains(three.Vector3 point) {
    if ((point.y - y).abs() >= halfY) return false;
    final dx = point.x - x, dz = point.z - z;
    return (dx * cos - dz * sin).abs() < halfX &&
        (dx * sin + dz * cos).abs() < halfZ;
  }

  Iterable<three.Vector3> exitPoints(three.Vector3 point, double skin) sync* {
    final p = _local(point);
    for (final sign in [-1.0, 1.0]) {
      yield _world(three.Vector3(sign * (halfX + skin), p.y, p.z));
      yield _world(three.Vector3(p.x, sign * (halfY + skin), p.z));
      yield _world(three.Vector3(p.x, p.y, sign * (halfZ + skin)));
    }
  }

  _CameraHit? sweep(three.Vector3 from, three.Vector3 delta) {
    // Most room meshes are far from this move. Reject their world bounds
    // before allocating vectors or doing the rotated slab intersection.
    final extentX = halfX * cos.abs() + halfZ * sin.abs();
    final extentZ = halfX * sin.abs() + halfZ * cos.abs();
    if (math.max(from.x, from.x + delta.x) < x - extentX ||
        math.min(from.x, from.x + delta.x) > x + extentX ||
        math.max(from.y, from.y + delta.y) < y - halfY ||
        math.min(from.y, from.y + delta.y) > y + halfY ||
        math.max(from.z, from.z + delta.z) < z - extentZ ||
        math.min(from.z, from.z + delta.z) > z + extentZ) {
      return null;
    }
    final p = _local(from);
    final d = three.Vector3(
      delta.x * cos - delta.z * sin,
      delta.y,
      delta.x * sin + delta.z * cos,
    );
    var enter = double.negativeInfinity;
    var exit = double.infinity;
    var axis = 0;
    var sign = 0.0;
    final origins = [p.x, p.y, p.z];
    final directions = [d.x, d.y, d.z];
    final extents = [halfX, halfY, halfZ];
    for (var i = 0; i < 3; i++) {
      final origin = origins[i], direction = directions[i], extent = extents[i];
      if (direction.abs() < 1e-12) {
        if (origin <= -extent || origin >= extent) return null;
        continue;
      }
      final a = (-extent - origin) / direction;
      final b = (extent - origin) / direction;
      final near = math.min(a, b), far = math.max(a, b);
      if (near > enter) {
        enter = near;
        axis = i;
        sign = direction > 0 ? -1 : 1;
      }
      exit = math.min(exit, far);
      if (enter > exit) return null;
    }
    if (enter < 0 || enter > 1 || exit <= 0) return null;
    return (
      time: enter,
      normal: switch (axis) {
        0 => three.Vector3(sign * cos, 0, -sign * sin),
        1 => three.Vector3(0, sign, 0),
        _ => three.Vector3(sign * sin, 0, sign * cos),
      },
    );
  }
}
