import 'dart:math' as math;

import 'package:three_js/three_js.dart' as three;

typedef RoomFocusPose = ({three.Vector3 position, double yaw, double pitch});

/// A shortcut is a destination, not a new camera flight for every tap on its
/// surface. Deliberate camera navigation makes the shortcut available again.
class RoomFocusShortcutTracker {
  Object? _target;

  bool shouldFocus(Object target, {required bool isFocused}) {
    if (isFocused && _target == target) return false;
    _target = target;
    return true;
  }

  void didNavigateManually() => _target = null;
}

/// Approaches the touched point from the current side, keeping a stable height.
/// A second focus never backs away or orbits around the room's origin.
RoomFocusPose roomFocusPoseForPoint({
  required three.Vector3 eye,
  required three.Vector3 point,
  required double standDistance,
  required double maxX,
  required double maxZ,
  double minEyeHeight = 0.7,
}) {
  final direction = point.clone()..sub(eye);
  final distance = math.sqrt(
    direction.x * direction.x + direction.z * direction.z,
  );
  final travel = math.max(0.0, distance - standDistance);
  final position = eye.clone();
  if (distance > 1e-6) {
    position.x += direction.x * travel / distance;
    position.z += direction.z * travel / distance;
  }
  position.setValues(
    position.x.clamp(-maxX, maxX).toDouble(),
    position.y.clamp(minEyeHeight, 4.6).toDouble(),
    position.z.clamp(-maxZ, maxZ).toDouble(),
  );
  final aim = point.clone()..sub(position);
  final horizontal = math.sqrt(aim.x * aim.x + aim.z * aim.z);
  return (
    position: position,
    yaw: math.atan2(aim.x, -aim.z),
    pitch: aim.y / math.max(horizontal, 1e-6),
  );
}

/// Places the eye just inside the actual window, facing through its plane.
RoomFocusPose roomFocusPoseForWindow({
  required three.Vector3 eye,
  required three.Vector3 point,
  required three.BoundingBox bounds,
}) {
  final horizontalInset = math.min(0.2, (bounds.max.x - bounds.min.x) * 0.1);
  final lowerInset = math.min(0.45, (bounds.max.y - bounds.min.y) * 0.2);
  final upperInset = math.min(0.25, (bounds.max.y - bounds.min.y) * 0.1);
  final position = three.Vector3(
    point.x
        .clamp(bounds.min.x + horizontalInset, bounds.max.x - horizontalInset)
        .toDouble(),
    eye.y
        .clamp(bounds.min.y + lowerInset, bounds.max.y - upperInset)
        .toDouble(),
    bounds.max.z + 0.12,
  );
  return (position: position, yaw: 0, pitch: 0);
}

/// Furniture and built-in surfaces share one depth ordering. Furniture behind
/// a window must not win simply because it belongs to a different collection.
three.Intersection? nearestRoomTapIntersection(
  three.Raycaster raycaster, {
  required List<three.Object3D> furniture,
  required List<three.Object3D> surfaces,
}) {
  final hits = raycaster.intersectObjects([...furniture, ...surfaces], true);
  return hits.isEmpty ? null : hits.first;
}
