part of 'outdoor_landscape.dart';

/// A jungle gorge: the house looks across a turquoise pool at a broad
/// waterfall pouring off a mossy cliff, with side ribbons, mist and dense
/// canopy framing the walls. On the right the wall gives way to a rock sill:
/// the pool drifts toward it and spills over into a lower valley. Nothing
/// stands in the line of sight.
class _WaterfallScene extends OutdoorScene {
  _WaterfallScene(super.wallZ) : super._();

  static const double _water = -5.6;
  static const double _floor = -6.9;
  static const double _lipV = 34.0;
  static const double _plateau = 10.0;
  static const double _fallLeft = -6.5;
  static const double _fallRight = 5.5;

  // The outlet: a gap in the right-hand wall centred at depth [_outV], with a
  // rock sill at [_lipU] just under the surface and a drop beyond it.
  static const double _lipU = 12.0;
  static const double _outV = 19.0;
  static const double _outHalf = 4.5;
  static const double _sill = _water - 0.14;
  static const double _dropFloor = _water - 8.5;

  final List<three.Mesh> _mist = [];
  final List<double> _mistPhase = [];
  final List<({double u, double v, double y, double size})> _mistOrigin = [];
  double _mistLevel = 1;
  double _time = 0;

  // Finer than the other scenes, so the rock faces can carry their breaks.
  @override
  double get _groundStep => 0.4;

  double _gorgeHalfWidth(double v, double n) => 8.5 + v * 0.16 + (n - 0.5) * 3;

  /// Sharp-crested noise: ribs where the field crosses its middle.
  double _ridged(double x, double y) => 1 - (_fbm(x, y) * 2 - 1).abs();

  /// 0 on the gorge floor, 1 on the cliff tops.
  double _cliff(double u, double v) {
    final n = _fbm(u * 0.08 + 3, v * 0.08 - 7);
    // The wall line wanders: buttresses and bays every few metres, and
    // narrow ribs and gullies running down the face.
    final bays = (_fbm(u * 0.21 + 17, v * 0.21 + 4) - 0.5) * 5.0;
    final ribs =
        (_valueNoise(v * 0.55 + 31, u * 0.04) - 0.5) * 2.2 +
        (_valueNoise(v * 1.3 + 9, u * 0.05 + 4) - 0.5) * 0.9;
    // The fine ribs would stand as thin spires where the wall frays into
    // the outlet's shoulders, so they fade out there.
    final half = _gorgeHalfWidth(v, n) + bays + ribs * (1 - _sillBand(u, v));
    final walls =
        _smoothstep(half, half + 5.0, u.abs()) *
        _smoothstep(4, 10, v) *
        (1 - _notch(u, v));
    // A near-vertical back wall behind the falls; either side it curls
    // forward round the pool and breaks into ragged spurs.
    final nearFalls =
        1 - _smoothstep(6, 9, (u - (_fallLeft + _fallRight) / 2).abs());
    final side = 1 - nearFalls;
    final curl = _smoothstep(7, 18, (u - (_fallLeft + _fallRight) / 2).abs());
    final spurs =
        (n - 0.5) * 3 +
        (_fbm(u * 0.25 + 5, v * 0.1 + 9) - 0.5) * 3.5 +
        (_valueNoise(u * 0.55 + 3, 7) - 0.5) * 2.4 +
        (_valueNoise(u * 1.3 + 11, 2) - 0.5) * 1.0;
    final backStart = _lipV - 0.2 - curl * 3.5 + side * spurs;
    final back =
        _smoothstep(backStart, backStart + 1.2 + side * 4, v) *
        (1 - _notch(u, v));
    return math.max(walls, back);
  }

  /// Bedding planes: the climb up a wall comes in steep risers and narrow
  /// sloping ledges, whose heights wander so they don't read as contours.
  double _terrace(double c, double u, double v) {
    if (c <= 0 || c >= 1) return c;
    const bands = 5.0;
    final phase = (_fbm(u * 0.06 + 70, v * 0.06 - 30) - 0.5) * 1.2;
    final x = c * bands + phase;
    final i = x.floorToDouble();
    final stepped = (i + _smoothstep(0.4, 0.95, x - i) - phase) / bands;
    final keep = _smoothstep(0, 0.12, c) * (1 - _smoothstep(0.88, 1, c));
    return c + (stepped - c) * 0.9 * keep;
  }

  // Past the drop the valley swings to run away from the house, along the
  // line of sight through the gap, so the land can be seen falling away.
  static const double _bendFrom = _lipU + 2;
  static const double _bendTo = _lipU + 10;
  static const double _heading = 1.3; // v gained per u once turned

  /// How far the valley has turned at [u]: 0 across the sill, [_heading] out
  /// in the lower valley.
  double _valleySlope(double u) =>
      _heading * _smoothstep(_bendFrom, _bendTo, u);

  /// Centre line of the outflow valley (the integral of [_valleySlope]).
  double _outletV(double u) {
    const span = _bendTo - _bendFrom;
    if (u <= _bendFrom) return _outV;
    if (u >= _bendTo) return _outV + _heading * (span / 2 + u - _bendTo);
    final t = (u - _bendFrom) / span;
    return _outV + _heading * span * (t * t * t - t * t * t * t / 2);
  }

  /// Distance across the valley from its centre line.
  double _fromOutlet(double u, double v) {
    final slope = _valleySlope(u);
    return (v - _outletV(u)).abs() / math.sqrt(1 + slope * slope);
  }

  /// 1 in the gap in the right-hand wall, easing into rocky shoulders.
  double _notch(double u, double v) =>
      (1 - _smoothstep(_outHalf, _outHalf + 5, _fromOutlet(u, v))) *
      _smoothstep(-2, 2, u);

  /// Covers the notch and its shoulders: where the sill and drop apply.
  double _sillBand(double u, double v) =>
      (1 - _smoothstep(_outHalf + 5, _outHalf + 7, _fromOutlet(u, v))) *
      _smoothstep(-2, 2, u);

  /// Ground along the outflow: pool floor rising to the sill, a steep rocky
  /// drop, then a stream bed running gently down the lower valley.
  double _outletFloor(double u, double v) {
    final drop = _smoothstep(_lipU + 0.6, _lipU + 5.5, u);
    final run = math.max(0.0, u - (_lipU + 5.5)) * 0.12;
    final bed =
        0.6 *
        (1 - _smoothstep(1.4, 3.2, _fromOutlet(u, v))) *
        _smoothstep(_lipU + 5, _lipU + 7, u);
    final rough = (_fbm(u * 0.5 + 7, v * 0.5 + 3) - 0.5) * 0.5 * drop;
    // Far hills where the valley meets the horizon, low enough to leave sky.
    final ridge = _smoothstep(44, 55, v) * (9 + _fbm(u * 0.1, 4) * 6);
    // Only the middle of the sill is under water, as wide as the cascade;
    // either side it stands proud, so the pool's edge hides against rock.
    final sill =
        _sill + 0.9 * _smoothstep(3.1, 4.6, _fromOutlet(u, v)) * (1 - drop);
    return sill - (sill - _dropFloor) * drop - run - bed + rough + ridge;
  }

  /// The lower valley past the sill, where the gorge's pool colours stop.
  double _valley(double u, double v) =>
      _sillBand(u, v) * _smoothstep(_lipU + 0.4, _lipU + 1.5, u);

  double _plateauHeight(double u, double v) {
    final n = _fbm(u * 0.07 + 9, v * 0.07 + 2);
    final flatAroundFalls = _smoothstep(7, 11, (u + 0.5).abs());
    return _plateau +
        n * 3.5 * flatAroundFalls +
        _smoothstep(34, 56, v) * (3 + n * 6);
  }

  @override
  double height(double u, double v) {
    final detail = _fbm(u * 0.2 + 11, v * 0.2 + 5) - 0.5;
    // Grassy rim at the house, then a steep rocky bank into the gorge.
    // The bank by the house wanders in points and coves, not a straight edge.
    final cove = (_fbm(u * 0.09 + 21, 3.7) - 0.4) * 5;
    var floor =
        -0.4 - (_floor + 0.4).abs() * _smoothstep(2.5 + cove, 8.5 + cove, v);
    floor += detail * 0.9 * _smoothstep(5, 9, v);
    // Boulder bars break the pool surface, as in the reference: knobbly
    // rock rather than smooth mounds.
    final bars = _smoothstep(0.62, 0.76, _fbm(u * 0.16 + 40, v * 0.16 - 12));
    floor +=
        bars *
        (1.4 + (_ridged(u * 0.5 + 3, v * 0.5 - 8) - 0.5) * 0.9) *
        _smoothstep(8, 11, v);
    // Toward the outlet the floor shelves up to the sill and then drops away.
    final band = _sillBand(u, v);
    if (band > 0) {
      final toSill = _smoothstep(_lipU - 4, _lipU - 0.6, u);
      floor += (_outletFloor(u, v) - floor) * toSill * band;
    }
    final cliff = _cliff(u, v);
    final top = _plateauHeight(u, v);
    // Broken rock on the faces: knobs and cracks that fade out on the flat.
    // Kept off the wall right behind the curtain, which the water must clear.
    final behindFalls =
        (1 - _smoothstep(6, 9, (u - (_fallLeft + _fallRight) / 2).abs())) *
        _smoothstep(_lipV - 4, _lipV - 1, v);
    // Calmer on the outlet's shoulders, where the wall frays into the sill.
    final face =
        cliff *
        (1 - cliff) *
        4 *
        (1 - behindFalls * 0.8) *
        (1 - _sillBand(u, v) * 0.85);
    final crags =
        (_ridged(u * 0.45 + 13, v * 0.45 - 5) - 0.55) * 1.6 +
        (_fbm(u * 1.1 + 2, v * 1.1 + 8) - 0.5) * 0.8;
    return floor + (top - floor) * _terrace(cliff, u, v) + crags * face;
  }

  @override
  _Rgb _groundColor(double u, double v, double h, double ny) {
    final patch = _fbm(u * 0.12 + 61, v * 0.12 + 13);
    final fine = _hash2((u * 1.8).round(), (v * 1.8).round() + 401);
    // Wet dark rock streaked with moss on the walls.
    var color = _Rgb.lerp(
      const _Rgb.hex(0x4D4A44),
      const _Rgb.hex(0x6B655B),
      fine,
    );
    // Bedding: bands of paler and darker stone across the steep faces, and
    // dark wet streaks running down them.
    final steep = 1 - _smoothstep(0.45, 0.8, ny);
    final strata = _valueNoise(h * 1.3 + 40, (u + v) * 0.03);
    final streak = _smoothstep(
      0.6,
      0.85,
      _valueNoise(u * 0.9 + v * 0.9, h * 0.08),
    );
    color = color.scale(1 + steep * ((strata - 0.5) * 0.35 - streak * 0.25));
    final moss =
        _smoothstep(0.42, 0.62, patch) *
        (0.25 + 0.75 * _smoothstep(0.35, 0.8, ny));
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x3F6E28), const _Rgb.hex(0x6E9A35), fine),
      moss,
    );
    // Jungle floor on top of the cliffs and on the rim by the house.
    final top = math.max(_smoothstep(8, 9.5, h), _smoothstep(-1.4, -0.6, h));
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x3E6B26), const _Rgb.hex(0x5E8C2E), fine),
      top * _smoothstep(0.55, 0.8, ny),
    );
    // The lower valley is forest floor and wet rock, not pool bed.
    final valley = _valley(u, v);
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x3E6B26), const _Rgb.hex(0x557F2C), fine),
      valley * _smoothstep(0.6, 0.85, ny),
    );
    // Pale sunlit stones and gravel at the waterline.
    final shore =
        (1 - _smoothstep(_water + 0.2, _water + 1.4, h)) * (1 - valley);
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0xA3927A), const _Rgb.hex(0x8A7B67), fine),
      shore * 0.8,
    );
    final under = _smoothstep(_water, _water - 0.9, h) * (1 - valley);
    return _Rgb.lerp(color, const _Rgb.hex(0x2F8C88), under);
  }

  @override
  void _populate() {
    _buildPool();
    _buildFalls();
    final foliage = _LitMesh(wrap: 0.45);
    final solids = _LitMesh(wrap: 0.15);
    _buildRocks(solids);
    _buildJungle(foliage, solids);
    _addMesh(solids);
    _addMesh(foliage);
    _buildMist();
  }

  // --- Water ---------------------------------------------------------------

  void _buildPool() {
    // One sheet across the gorge floor; the terrain hides it wherever the
    // ground rises above the waterline. It churns white at the foot of the
    // falls, then drifts across to the outlet sill on the right. The mirror
    // image refreshes often, so the falls keep pouring in their reflection.
    final pool = _MirrorWater(
      level: _water,
      waveStrength: 1.1,
      refreshSeconds: 0.08,
    );
    const footU = (_fallLeft + _fallRight) / 2;
    const footV = _lipV - 1.5;
    pool.sheet(
      uMin: -18,
      uMax: 18,
      vMin: 2,
      vMax: _lipV + 1,
      step: 0.5,
      worldX: _worldX,
      worldZ: _worldZ,
      // Past the sill the ground falls below the waterline; the sheet stops
      // at the lip and the cascade takes over.
      ground: (u, v) =>
          u > _lipU + 0.7 && _sillBand(u, v) > 0 ? _water + 1 : height(u, v),
      at: (u, v, depth) {
        final churn =
            _smoothstep(_lipV - 8, _lipV - 1.5, v) *
            (1 - _smoothstep(1, 5, math.max(0, (u - footU).abs() - 6)));
        // Pushed out from the foot of the falls...
        final du = u - footU;
        final dv = footV - v;
        final away = math.sqrt(du * du + dv * dv) + 0.001;
        // Eased off right at the foot, where the directions all meet.
        final push = 1.4 * churn * _smoothstep(0.5, 4, away);
        // ...then drawn across to the outlet, quickening near the sill.
        final ou = _lipU + 0.5 - u;
        final ov = _outV - v;
        final toOutlet = math.sqrt(ou * ou + ov * ov) + 0.001;
        final pull =
            (0.22 + 0.9 * (1 - _smoothstep(1.5, 9, toOutlet))) *
            (1 - churn * 0.7);
        final shallow = 1 - _smoothstep(0.05, 0.6, depth);
        final lip = 1 - _smoothstep(0.5, 3.5, toOutlet);
        return (
          flowX: du / away * push + ou / toOutlet * pull,
          flowZ: dv / away * push - ov / toOutlet * pull,
          foam: churn * 0.95 + shallow * 0.35 + lip * 0.35,
          tint: _Rgb.lerp(
            _Rgb.lerp(
              const _Rgb.hex(0x2E9C98),
              const _Rgb.hex(0x1F6F78),
              _smoothstep(10, 24, v),
            ),
            const _Rgb.hex(0x6DBCA8),
            shallow,
          ),
        );
      },
    );
    _addWater(pool);
  }

  void _buildFalls() {
    final falls = _FlowMesh(speed: 1.6);
    const top = _plateau + 0.12;
    const drop = top - _water;
    const curtainStart = 0.22; // share of the ribbon that runs over the lip
    const width = _fallRight - _fallLeft;
    const footU = (_fallLeft + _fallRight) / 2;
    const footV = _lipV - 1.6;

    // Where the curtain is at height share k of its fall, for a lip that
    // juts and recedes a little along its length.
    double throwAt(double u, double k) {
      final jut = (_fbm(u * 0.35 + 5, 2.0) - 0.5) * 0.9;
      return _lipV - (1.3 + jut) * _smoothstep(0, 0.45, k) - 0.25 * k;
    }

    // Main curtain: slides across the plateau, bows over the lip and falls,
    // widening slightly toward the pool. A front veil, thinner and faster to
    // tear, hangs just ahead of it so the water has depth.
    for (final layer in const [
      (offset: 0.0, seed: 0.0, opacity: 0.94, spread: 1.2, rows: 64, cols: 72),
      (offset: 0.4, seed: 37.0, opacity: 0.5, spread: 1.6, rows: 44, cols: 56),
    ]) {
      final veil = layer.offset > 0;
      falls.ribbon(layer.rows, layer.cols, (s, t) {
        final double v;
        final double y;
        final double along;
        final double k;
        final spread = s < curtainStart
            ? 0.0
            : (s - curtainStart) * layer.spread;
        final u = _fallLeft - spread + t * (width + spread * 2);
        if (s < curtainStart) {
          final a = s / curtainStart;
          k = 0;
          v = _lipV + 7 * (1 - a);
          y = top;
          along = -(1 - a) * 7;
        } else {
          k = (s - curtainStart) / (1 - curtainStart);
          // The last stretch bellies out as the water meets the pool, and
          // runs on below the surface so no edge shows where they meet.
          final splay = math.pow(_smoothstep(0.82, 1, k), 2) * 0.9;
          v = throwAt(u, k) - layer.offset * _smoothstep(0, 0.3, k) - splay;
          y = top - (drop + 0.35) * math.pow(k, 1.15);
          along = _FlowMesh.fallAlong(drop * math.pow(k, 1.15));
        }
        final edge = math.min(t, 1 - t);
        return (
          x: _worldX(u),
          y: y,
          z: _worldZ(v),
          along: along,
          across: u + layer.seed,
          // Darker, glassier water in the thin outer strands.
          base: _Rgb.lerp(
            const _Rgb.hex(0x9CC0C4),
            const _Rgb.hex(0x5E8890),
            1 - _smoothstep(0, 0.12, edge),
          ),
          opacity: veil
              ? layer.opacity * _smoothstep(0, 0.25, k)
              : layer.opacity,
          foamBias: s < curtainStart
              ? 0.0
              : 0.08 + 0.7 * _smoothstep(0.7, 0.95, k) + (veil ? 0.1 : 0),
          edge: _smoothstep(0, veil ? 0.3 : 0.1, edge) * (veil ? 0.7 : 1),
        );
      });
    }

    double baseV(double u) => throwAt(u, 1) - 0.9;

    // Churn spreading over the pool beyond the boil: streaks laid round the
    // foot in arc length, broken up so they don't read as rings.
    falls.ribbon(14, 40, (s, t) {
      final r = 0.3 + s * 0.7;
      final a = t * math.pi;
      final u = footU + math.cos(a) * (width / 2 + 3) * r;
      final v = footV - math.sin(a) * 5.5 * r;
      return (
        x: _worldX(u),
        y: _water + 0.04,
        z: _worldZ(v),
        along: r * 7 + _fbm(u * 0.4, v * 0.4) * 3,
        across: a * (width / 2 + 3) * 1.3 + r * 5,
        base: const _Rgb.hex(0xBFDCDA),
        opacity: 0.85 * (1 - _smoothstep(0.55, 1, r)),
        foamBias: 0.45 * (1 - _smoothstep(0.35, 0.9, r)),
        edge: 1 - _smoothstep(0.4, 1, r),
      );
    });

    // Where the curtain strikes the pool it is buried in a boil: a low,
    // ragged mound of white water heaped against its foot, highest where the
    // water lands and slumping out across the pool. It starts behind the
    // curtain's base, so the two never meet at a line.
    falls.ribbon(18, 64, (s, t) {
      final u = _fallLeft - 1.6 + t * (width + 3.2);
      // Heaped highest where the water lands, in lumps along the foot.
      final heap =
          1.1 +
          _fbm(u * 0.45 + 3, 8.0) * 1.2 +
          (_valueNoise(u * 1.1 + 5, s * 3 + 2) - 0.5) * 0.6 * (1 - s);
      final reach = 3.2 + _fbm(u * 0.3 + 9, 2.0) * 2.4;
      final out = math.pow(s, 1.25) * reach;
      final v = baseV(u) + 0.6 - out;
      final rise = math.pow(1 - _smoothstep(0, 1, s), 1.7);
      final edge = math.min(t, 1 - t);
      return (
        x: _worldX(u),
        y: _water + 0.03 + heap * rise,
        z: _worldZ(v),
        along: out * 1.6,
        across: u * 1.9 + 51,
        base: const _Rgb.hex(0xE2EEEE),
        opacity: 1.0 - _smoothstep(0.55, 1, s),
        foamBias: 0.6 - 0.3 * s,
        // Torn along its crest as well as its sides and outer rim, so it
        // reads as tumbling foam rather than a solid heap.
        edge:
            _smoothstep(0, 0.12, edge) *
            _smoothstep(0.0, 0.3, s) *
            (1 - _smoothstep(0.5, 1, s)),
      );
    });

    // Spray: a thin, torn veil thrown up and out from the foot, densest low
    // down, so the lowest metres of the curtain are seen through it.
    falls.ribbon(16, 48, (s, t) {
      final u = _fallLeft - 1.2 + t * (width + 2.4);
      final lean = 0.6 + s * 2.6;
      final edge = math.min(t, 1 - t) * 5;
      return (
        x: _worldX(u),
        y: _water + 0.3 + s * 4.5,
        z: _worldZ(baseV(u) - lean),
        along: s * 5,
        across: u * 1.4 + 11,
        base: const _Rgb.hex(0xE4EFEF),
        opacity: 0.75 * math.pow(1 - s, 1.2),
        foamBias: 0.9,
        edge: math.min(edge, 1.0) * (1 - s * 0.8),
      );
    });

    // Narrow side ribbons down the cliff, like the second reference.
    for (final ribbon in const [
      (u: -10.5, width: 1.3, from: 0.15),
      (u: 8.2, width: 0.9, from: 0.3),
    ]) {
      // Each row hangs just off the rock face at its height.
      final faceAt = [
        for (var row = 0; row < 36; row += 1)
          _faceV(
            ribbon.u,
            top - drop * (ribbon.from + row / 35 * (1 - ribbon.from)),
          ),
      ];
      falls.ribbon(36, 8, (s, t) {
        final k = ribbon.from + s * (1 - ribbon.from);
        final u = ribbon.u + (t - 0.5) * ribbon.width * (1 + k * 0.6);
        return (
          x: _worldX(u),
          y: top - drop * k,
          z: _worldZ(faceAt[(s * 35).round()]),
          along: _FlowMesh.fallAlong(drop * (k - ribbon.from)),
          across: u * 2.2,
          base: const _Rgb.hex(0x8EB6BA),
          opacity: 0.85,
          foamBias: 0.2 + 0.4 * _smoothstep(0.85, 1, k),
          edge: _smoothstep(0, 0.3, math.min(t, 1 - t)),
        );
      });
    }

    // Outlet: the pool slides to the sill, pours over the drop as a rocky
    // cascade and runs off down the lower valley.
    const u0 = _lipU - 3.0;
    const u1 = _lipU + 22.0;
    falls.ribbon(90, 14, (s, t) {
      final u = u0 + (u1 - u0) * s;
      final narrow = _smoothstep(_lipU + 1, _lipU + 7, u);
      final span = 7.2 - 4.6 * narrow;
      final slope = _valleySlope(u);
      final v = _outletV(u) + (t - 0.5) * span * math.sqrt(1 + slope * slope);
      final ground = height(u, v);
      final y = u < _lipU + 0.6
          ? math.max(_water + 0.04, ground + 0.12)
          : ground + 0.16;
      final fallen = math.max(0.0, _sill - y);
      final onDrop =
          _smoothstep(_lipU + 0.3, _lipU + 1.5, u) *
          (1 - _smoothstep(_lipU + 5.5, _lipU + 9, u));
      return (
        x: _worldX(u),
        y: y,
        z: _worldZ(v),
        along: (u - u0) * 0.9 + _FlowMesh.fallAlong(fallen) * 1.4,
        across: v * 1.4 + 23,
        base: const _Rgb.hex(0x6FAAA6),
        opacity: 0.9 * _smoothstep(u0, _lipU - 0.8, u),
        foamBias: 0.05 + 0.6 * onDrop + 0.15 * narrow,
        edge: _smoothstep(0, 0.22, math.min(t, 1 - t)),
      );
    });
    _addFlow(falls);
  }

  /// Depth at which the back wall at [u] stands at height [y], less a
  /// little so water running down it clears the rock.
  double _faceV(double u, double y) {
    var v = _lipV + 4;
    while (v > _lipV - 12 && height(u, v) > y) {
      v -= 0.05;
    }
    // Clear the knobs just either side of the line too.
    var clear = v;
    for (final du in const [-0.4, 0.4]) {
      var w = v;
      while (w > _lipV - 12 && height(u + du, w) > y) {
        w -= 0.05;
      }
      clear = math.min(clear, w);
    }
    return clear - 0.3;
  }

  // --- Mist ------------------------------------------------------------------

  static const _mistCount = 22;

  /// A soft round puff: white, its alpha falling off smoothly from the middle
  /// with a little breakup so overlapping puffs don't read as discs.
  three.DataTexture _puffTexture() {
    const size = 64;
    final bytes = Uint8List(size * size * 4);
    for (var y = 0; y < size; y += 1) {
      for (var x = 0; x < size; x += 1) {
        final dx = (x + 0.5) / size * 2 - 1;
        final dy = (y + 0.5) / size * 2 - 1;
        final r = math.sqrt(dx * dx + dy * dy);
        final breakup = _fbm(x * 0.12 + 3, y * 0.12 + 9);
        final a =
            math.pow(1 - _smoothstep(0.0, 1.0, r), 1.6) *
            (0.65 + 0.7 * breakup);
        final i = (y * size + x) * 4;
        bytes[i] = 255;
        bytes[i + 1] = 255;
        bytes[i + 2] = 255;
        bytes[i + 3] = (a.clamp(0.0, 1.0) * 255).round();
      }
    }
    return three.DataTexture(
        three.Uint8Array.fromList(bytes),
        size,
        size,
        three.RGBAFormat,
        three.UnsignedByteType,
      )
      ..magFilter = three.LinearFilter
      ..minFilter = three.LinearFilter
      ..needsUpdate = true;
  }

  void _buildMist() {
    final texture = _puffTexture();
    final random = math.Random(0x3157);
    for (var i = 0; i < _mistCount; i += 1) {
      // A flat card turned toward the house: the view is always from the
      // window, so it needs no per-frame billboarding.
      final material = three.MeshBasicMaterial.fromMap({
        'map': texture,
        'color': 0xFFFFFF,
        'transparent': true,
        'opacity': 0.0,
        'depthWrite': false,
        'side': three.DoubleSide,
      });
      final sprite = three.Mesh(three.PlaneGeometry(1, 1), material)
        ..renderOrder = 4;
      _mist.add(sprite);
      _mistPhase.add(random.nextDouble());
      // Most rise from the plunge pool; a few from the foot of the outlet drop.
      _mistOrigin.add(
        i < _mistCount - 3
            ? (
                u: _fallLeft + random.nextDouble() * (_fallRight - _fallLeft),
                v: _lipV - 1.8 - random.nextDouble() * 2.5,
                y: _water + 0.3,
                size: 3.0 + random.nextDouble() * 3.0,
              )
            : (
                u: _lipU + 5.5 + random.nextDouble() * 2,
                v: _outletV(_lipU + 6.5) + (random.nextDouble() - 0.5) * 3,
                y: _dropFloor + 0.5,
                size: 2.6 + random.nextDouble() * 1.6,
              ),
      );
      group.add(sprite);
    }
    _placeMist();
  }

  /// Each puff rises and swells over its own cycle, fading in and out, then
  /// starts again from the water.
  void _placeMist() {
    for (var i = 0; i < _mist.length; i += 1) {
      final origin = _mistOrigin[i];
      final life = (_time / 7 + _mistPhase[i]) % 1.0;
      final sprite = _mist[i];
      sprite.position.setValues(
        _worldX(origin.u + math.sin(life * 3 + i) * 0.6),
        origin.y + life * 3.2,
        _worldZ(origin.v - life * 1.2),
      );
      final size = origin.size * (0.7 + life * 0.8);
      sprite.scale.setValues(size, size * 0.75, 1);
      (sprite.material as three.MeshBasicMaterial).opacity =
          0.32 * math.sin(math.pi * life) * _mistLevel;
    }
  }

  @override
  void _onRelight(OutdoorLight light) {
    // Mist takes the ambient tint, so it greys in rain and darkens at night.
    final sky = _Rgb.hex(light.sky);
    final level = (light.ambientStrength + light.sunStrength * 0.6).clamp(
      0.0,
      1.2,
    );
    final tint = _Rgb.lerp(const _Rgb.hex(0xFFFFFF), sky, 0.35).scale(level);
    final color = three.Color(
      srgbToLinear(tint.r),
      srgbToLinear(tint.g),
      srgbToLinear(tint.b),
    );
    // Thin mist all but vanishes in the dark.
    _mistLevel = 0.35 + 0.65 * light.daylight;
    for (final sprite in _mist) {
      (sprite.material as three.MeshBasicMaterial).color.setFrom(color);
    }
  }

  @override
  void _onAnimate(double dt) {
    _time += dt;
    _placeMist();
  }

  // --- Rocks and jungle ------------------------------------------------------

  void _buildRocks(_LitMesh solids) {
    final random = math.Random(0x80C5);
    final unit = _unitIcosahedron(2);
    // Gathered under the left-hand wall, where they've fallen from it, and
    // thinning out toward the middle of the pool, which stays open.
    for (var i = 0; i < 90; i += 1) {
      final v = 7 + random.nextDouble() * (_lipV - 9);
      var foot = -2.0;
      while (foot > -24 && _cliff(foot, v) < 0.15) {
        foot -= 0.25;
      }
      final out = math.pow(random.nextDouble(), 1.7) * 7.5;
      final u = foot + 0.4 + out;
      if (u > -3.5 || _cliff(u, v) > 0.4 || height(u, v) < _water - 1.6) {
        continue;
      }
      // Larger, blockier stones hard under the wall, smaller ones further out.
      final bank = 1 - _smoothstep(0.5, 6, out);
      final size =
          0.22 + math.pow(random.nextDouble(), 1.8) * (0.35 + bank * 0.8);
      final colour = _Rgb.lerp(
        const _Rgb.hex(0x7A7064),
        const _Rgb.hex(0x56504A),
        random.nextDouble(),
      );
      final pieces = 1 + random.nextInt(3);
      for (var p = 0; p < pieces; p += 1) {
        final angle = random.nextDouble() * math.pi * 2;
        final reach = p == 0 ? 0.0 : size * (0.9 + random.nextDouble() * 0.6);
        final pu = u + math.cos(angle) * reach;
        final pv = v + math.sin(angle) * reach;
        final piece = p == 0 ? size : size * (0.25 + random.nextDouble() * 0.3);
        // In the pool, stones stand in the shallows and break the surface.
        final ground = math.max(height(pu, pv), _water - piece * 0.22);
        _addBoulder(
          solids,
          unit,
          random,
          _worldX(pu),
          ground,
          _worldZ(pv),
          piece,
          colour.scale(0.92 + random.nextDouble() * 0.14),
          // Worn smooth in the current; blockier where they fell from above.
          worn: p == 0 ? 1 - bank * 0.7 : 0.8,
          // Fallen blocks keep crisp faces.
          faceted: p == 0 && bank > 0.6,
        );
      }
    }
  }

  /// A boulder: a lumpy, flattened stone with a few cleaved faces, set down
  /// into the ground at [baseY] rather than resting on it.
  void _addBoulder(
    _LitMesh mesh,
    List<double> unit,
    math.Random random,
    double x,
    double baseY,
    double z,
    double size,
    _Rgb colour, {
    required double worn,
    bool faceted = false,
  }) {
    final sx = size * (0.95 + random.nextDouble() * 0.5);
    final sy = size * (0.42 + random.nextDouble() * 0.3);
    final sz = size * (0.7 + random.nextDouble() * 0.35);
    final yaw = random.nextDouble() * math.pi * 2;
    final c = math.cos(yaw);
    final sn = math.sin(yaw);
    final seed = random.nextDouble() * 60;
    // Cleavage planes: flat faces where the stone split. Worn stones keep
    // fewer and shallower ones, with the edges softened.
    final cuts = <(double, double, double, double)>[];
    final cutCount = 2 + random.nextInt(worn > 0.6 ? 2 : 5);
    for (var k = 0; k < cutCount; k += 1) {
      final theta = random.nextDouble() * math.pi * 2;
      final ny = random.nextDouble() * 1.4 - 0.4;
      final r = math.sqrt(
        math.max(0.0, 1 - ny.clamp(-1.0, 1.0) * ny.clamp(-1.0, 1.0)),
      );
      cuts.add((
        math.cos(theta) * r,
        ny.clamp(-1.0, 1.0),
        math.sin(theta) * r,
        0.55 + random.nextDouble() * 0.25 + worn * 0.12,
      ));
    }
    final round = 0.55 + worn * 0.35;

    (double, double, double) shape(double dx, double dy, double dz) {
      final lump =
          1 +
          ((_fbm(dx * 1.4 + seed, dy * 1.4 + dz * 1.1 - seed) - 0.5) * 0.55 +
              (_fbm(dx * 3.7 - seed, dz * 3.7 + dy * 2.3) - 0.5) * 0.18);
      var px = dx * lump;
      var py = dy * lump;
      var pz = dz * lump;
      for (final (nx, ny, nz, o) in cuts) {
        final d = px * nx + py * ny + pz * nz;
        if (d > o) {
          // Pushed back onto the plane, mostly: worn stones keep a rounded
          // edge where the face meets the rest.
          final over = (d - o) * round;
          px -= over * nx;
          py -= over * ny;
          pz -= over * nz;
        }
      }
      // A flat underside, settled into the bed.
      if (py < -0.3) {
        py = -0.3 + (py + 0.3) * 0.25;
      }
      return (px * sx, py * sy, pz * sz);
    }

    // Its flat base sits below the ground, so it reads as bedded, not dropped.
    final y = baseY + sy * 0.05;
    (double, double, double) at(double ex, double ey, double ez) {
      final l = math.sqrt(ex * ex + ey * ey + ez * ez);
      return shape(ex / l, ey / l, ez / l);
    }

    /// Surface normal at unit direction (dx, dy, dz), from neighbouring
    /// points on the surface.
    (double, double, double) smoothNormal(double dx, double dy, double dz) {
      final (px, py, pz) = shape(dx, dy, dz);
      var tx = -dz;
      var tz = dx;
      if (tx * tx + tz * tz < 1e-4) {
        tx = 1;
        tz = 0;
      }
      final tl = math.sqrt(tx * tx + tz * tz);
      tx /= tl;
      tz /= tl;
      final bx = dy * tz;
      final by = dz * tx - dx * tz;
      final bz = -dy * tx;
      const e = 0.05;
      final (ax, ay, az) = at(dx + tx * e, dy, dz + tz * e);
      final (cx, cy, cz) = at(dx + bx * e, dy + by * e, dz + bz * e);
      return _orientedNormal(
        ax - px,
        ay - py,
        az - pz,
        cx - px,
        cy - py,
        cz - pz,
        px,
        py,
        pz,
      );
    }

    for (var i = 0; i < unit.length; i += 9) {
      final corners = [
        for (var k = 0; k < 3; k += 1)
          (unit[i + k * 3], unit[i + k * 3 + 1], unit[i + k * 3 + 2]),
      ];
      final points = [for (final (dx, dy, dz) in corners) shape(dx, dy, dz)];
      (double, double, double)? flat;
      if (faceted) {
        final (p0x, p0y, p0z) = points[0];
        final (p1x, p1y, p1z) = points[1];
        final (p2x, p2y, p2z) = points[2];
        flat = _orientedNormal(
          p1x - p0x,
          p1y - p0y,
          p1z - p0z,
          p2x - p0x,
          p2y - p0y,
          p2z - p0z,
          p0x + p1x + p2x,
          p0y + p1y + p2y,
          p0z + p1z + p2z,
        );
      }
      for (var k = 0; k < 3; k += 1) {
        final (dx, dy, dz) = corners[k];
        final (px, py, pz) = points[k];
        final (nx, ny, nz) = flat ?? smoothNormal(dx, dy, dz);
        // Moss on the tops, darker wet stone low down.
        var tone = colour;
        if (ny > 0.5) {
          tone = _Rgb.lerp(
            tone,
            const _Rgb.hex(0x4E7A2C),
            (ny - 0.5) * 1.3 * (1 - worn * 0.5),
          );
        }
        tone = tone.scale(0.78 + 0.22 * _smoothstep(-0.35, 0.2, dy));
        mesh.vertex(
          x + px * c - pz * sn,
          y + py,
          z + px * sn + pz * c,
          nx * c - nz * sn,
          ny,
          nx * sn + nz * c,
          tone,
          ao: 0.65 + 0.35 * (dy * 0.5 + 0.5),
        );
      }
    }
  }

  /// Unit normal of the plane spanned by (a, b), turned to face along
  /// (ox, oy, oz).
  static (double, double, double) _orientedNormal(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
    double ox,
    double oy,
    double oz,
  ) {
    var nx = ay * bz - az * by;
    var ny = az * bx - ax * bz;
    var nz = ax * by - ay * bx;
    if (nx * ox + ny * oy + nz * oz < 0) {
      nx = -nx;
      ny = -ny;
      nz = -nz;
    }
    final l = math.sqrt(nx * nx + ny * ny + nz * nz) + 1e-9;
    return (nx / l, ny / l, nz / l);
  }

  static const _jungle = [
    _Rgb.hex(0x2F6B2A),
    _Rgb.hex(0x3F8030),
    _Rgb.hex(0x5C9A2E),
    _Rgb.hex(0x7DB236),
    _Rgb.hex(0x9CC23A),
    _Rgb.hex(0x2E5F3A),
  ];

  bool _inSightline(double u, double v) {
    // The view from the window to the falls stays open.
    final half = (_fallRight - _fallLeft) / 2 + 3.5 + v * 0.08;
    return (u + 0.5).abs() < half && v < _lipV + 4;
  }

  /// Where a trunk of [reach] radius can stand at (u, v): low enough that
  /// the roots on the downhill side meet the ground, or null where the
  /// ground is too steep to hold it.
  double? _footing(double u, double v, double reach, {double maxSlope = 0.6}) {
    final east = height(u + reach, v);
    final west = height(u - reach, v);
    final north = height(u, v + reach);
    final south = height(u, v - reach);
    final du = (east - west) / (2 * reach);
    final dv = (north - south) / (2 * reach);
    final slope = math.sqrt(du * du + dv * dv);
    if (slope > maxSlope) {
      return null;
    }
    final lowest = math.min(math.min(east, west), math.min(north, south));
    return math.min(height(u, v), lowest + 0.08);
  }

  void _buildJungle(_LitMesh foliage, _LitMesh solids) {
    final random = math.Random(0x1A6E);
    const spacing = 2.1;
    for (var v = 1.0; v < 54; v += spacing) {
      for (var u = -46.0; u < 46; u += spacing) {
        final tu = u + (random.nextDouble() - 0.5) * spacing * 0.9;
        final tv = v + (random.nextDouble() - 0.5) * spacing * 0.9;
        final accept = random.nextDouble();
        final pick = random.nextDouble();
        final scale = 0.8 + random.nextDouble() * 0.55;
        if (_inSightline(tu, tv) || tv < 1.5) {
          continue;
        }
        final cliff = _cliff(tu, tv);
        final h = _footing(tu, tv, 0.4 * scale);
        if (h == null) {
          continue;
        }
        // Rim by the house: only a few trees at the far sides.
        if (tv < 5 && tu.abs() < 9) {
          continue;
        }
        // Lower valley past the outlet: forest down both banks, the stream
        // itself left open.
        if (_valley(tu, tv) > 0.5 && tu > _lipU + 2.5 && cliff < 0.6) {
          final fromStream = _fromOutlet(tu, tv);
          if (fromStream > 2.6 && accept < 0.85) {
            _addBroadleaf(
              foliage,
              solids,
              random,
              _worldX(tu),
              h,
              _worldZ(tv),
              scale * 1.15,
              _jungle[random.nextInt(_jungle.length)],
              birchChance: 0.04,
              tallChance: 0.5,
            );
          } else if (fromStream > 1.8 && accept < 0.5) {
            _addShrub(
              foliage,
              random,
              _worldX(tu),
              h + 0.2,
              _worldZ(tv),
              scale,
              _jungle[random.nextInt(_jungle.length)],
            );
          }
          continue;
        }
        // Gorge floor: occasional bushes by the banks, nothing tall.
        if (cliff < 0.6 && tv > 5) {
          if (cliff < 0.12 &&
              h > _water + 0.6 &&
              accept < 0.25 &&
              tu.abs() > 8) {
            _addShrub(
              foliage,
              random,
              _worldX(tu),
              h + 0.25,
              _worldZ(tv),
              1.0 * scale,
              _jungle[random.nextInt(_jungle.length)],
            );
          }
          continue;
        }
        // Deep behind the cliff top only the first rows can be seen.
        if (accept > (tv > 40 ? 0.3 : 0.8)) {
          continue;
        }
        final color =
            _jungle[(_fbm(tu * 0.09 + 5, tv * 0.09) * 1.8 * _jungle.length)
                    .floor() %
                _jungle.length];
        _addBroadleaf(
          foliage,
          solids,
          random,
          _worldX(tu),
          h,
          _worldZ(tv),
          scale * (tv > 30 ? 1.25 : 1.0),
          pick < 0.12 ? const _Rgb.hex(0xB9D43A) : color,
          birchChance: 0.05,
          tallChance: 0.45,
        );
      }
    }
    // Ferns and moss clumps clinging to the gorge walls.
    for (var i = 0; i < 260; i += 1) {
      final u = (random.nextDouble() - 0.5) * 50;
      final v = 6 + random.nextDouble() * 24;
      final cliff = _cliff(u, v);
      // Side walls only: the back wall faces the house, so clumps there
      // would hang in front of the rock.
      if (cliff < 0.3 || cliff > 0.75 || v > _lipV - 4 || _inSightline(u, v)) {
        continue;
      }
      // On the ledges and in the cracks, where there's footing.
      final size = 0.6 + random.nextDouble() * 0.7;
      final h = _footing(u, v, 0.35 * size, maxSlope: 1.8);
      if (h == null) {
        continue;
      }
      _addShrub(
        foliage,
        random,
        _worldX(u),
        h - size * 0.2,
        _worldZ(v),
        size * 1.2,
        _jungle[random.nextInt(_jungle.length)],
      );
    }
  }
}
