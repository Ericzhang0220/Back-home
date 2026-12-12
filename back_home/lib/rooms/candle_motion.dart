import 'dart:math' as math;

/// Small continuous flame motion plus a decaying gust from a moving viewpoint.
class CandleMotion {
  double time = 0, leanX = 0, leanZ = 0, brightness = 1;
  double _gustX = 0, _gustZ = 0, _dose = 0;
  ({double x, double y, double z})? _previous;

  bool advance(
    double seconds, {
    required double cameraX,
    required double cameraY,
    required double cameraZ,
    required double flameX,
    required double flameY,
    required double flameZ,
    required bool lit,
  }) {
    final dt = seconds.clamp(.001, .1).toDouble();
    time += dt;
    final previous = _previous;
    _previous = (x: cameraX, y: cameraY, z: cameraZ);
    final dx = cameraX - flameX, dy = cameraY - flameY, dz = cameraZ - flameZ;
    final distance = math.sqrt(dx * dx + dy * dy + dz * dz);
    final vx = previous == null
        ? 0.0
        : ((cameraX - previous.x) / dt).clamp(-3.0, 3.0);
    final vz = previous == null
        ? 0.0
        : ((cameraZ - previous.z) / dt).clamp(-3.0, 3.0);
    final speed = math.sqrt(vx * vx + vz * vz);
    final influence = math.exp(-distance * distance / .48);
    final blend = 1 - math.exp(-dt * 9);
    _gustX += (vx * influence - _gustX) * blend;
    _gustZ += (vz * influence - _gustZ) * blend;
    leanX =
        (.035 * math.sin(time * 7.3) +
                .02 * math.sin(time * 13.7) +
                _gustX * .55)
            .clamp(-.7, .7)
            .toDouble();
    leanZ = (.025 * math.sin(time * 8.7 + 1.4) + _gustZ * .55)
        .clamp(-.7, .7)
        .toDouble();
    brightness =
        .92 + .055 * math.sin(time * 11.1) + .025 * math.sin(time * 17.3);
    _dose = lit && distance < .38 && speed > .35
        ? _dose + dt * speed * influence
        : math.max(0, _dose - dt * .8);
    if (_dose > .12) {
      _dose = 0;
      return true;
    }
    return false;
  }
}
