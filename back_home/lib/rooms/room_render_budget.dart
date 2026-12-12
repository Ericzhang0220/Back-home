/// Paces GPU work while keeping animation time independent of display refresh.
class RoomRenderBudget {
  double _phase = 1 / 24;
  double _elapsed = 0;

  double? advance(double delta, {required bool interacting}) {
    final step = delta.clamp(0.0, 0.1).toDouble();
    _phase += step;
    _elapsed += step;
    final interval = 1 / (interacting ? 60 : 24);
    if (_phase + 1e-7 < interval) return null;
    _phase = (_phase - interval).clamp(0.0, interval).toDouble();
    final elapsed = _elapsed;
    _elapsed = 0;
    return elapsed;
  }

  void reset() {
    _phase = 1 / 24;
    _elapsed = 0;
  }
}
