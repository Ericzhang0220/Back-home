part of 'outdoor_landscape.dart';

/// Forested gorge with stepped falls, a plunge pool and a spillway
/// into a lower valley to the right of the window.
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
      _Rgb.lerp(const _Rgb.hex(0x364F38), const _Rgb.hex(0x627649), fine),
      moss,
    );
    // Jungle floor on top of the cliffs and on the rim by the house.
    final top = math.max(_smoothstep(8, 9.5, h), _smoothstep(-1.4, -0.6, h));
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x355E3A), const _Rgb.hex(0x608346), fine),
      top * _smoothstep(0.55, 0.8, ny),
    );
    // The lower valley is forest floor and wet rock, not pool bed.
    final valley = _valley(u, v);
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x355E3A), const _Rgb.hex(0x557F2C), fine),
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
    _buildRocks(solids, foliage);
    _buildJungle(foliage, solids);
    _rockBounds.clear();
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
    final footU = _drops.last.u;
    final footV = _drops.last.v - 1.2;
    final pool = _MirrorWater(
      level: _water,
      waveStrength: 1.65,
      waveScale: 0.9,
      impact: (
        x: _worldX(footU),
        z: _worldZ(footV),
        halfWidth: _drops.last.width / 2,
      ),
      refreshSeconds: 0.08,
    );
    pool.sheet(
      uMin: -18,
      uMax: 18,
      vMin: 2,
      vMax: _lipV + 1,
      step: 0.32,
      worldX: _worldX,
      worldZ: _worldZ,
      // Past the sill the ground falls below the waterline; the sheet stops
      // at the lip and the cascade takes over.
      ground: (u, v) =>
          u > _lipU + 0.7 && _sillBand(u, v) > 0 ? _water + 1 : height(u, v),
      at: (u, v, depth) {
        final churn =
            _smoothstep(footV - 6, footV, v) *
            (1 - _smoothstep(1, 5, math.max(0, (u - footU).abs() - 3.7)));
        // Pushed out from the foot of the falls...
        final du = (u - footU) * 0.36;
        final dv = math.max(3.0, footV - v);
        final away = math.sqrt(du * du + dv * dv);
        // The strongest outward current is in the churning impact zone.
        final push = 1.25 * churn + 0.52 * _smoothstep(9, footV, v);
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
          foam: churn * 0.36 + shallow * 0.35 + lip * 0.35,
          tint: _Rgb.lerp(
            _Rgb.lerp(
              const _Rgb.hex(0x286F72),
              const _Rgb.hex(0x255464),
              _smoothstep(10, 24, v),
            ),
            const _Rgb.hex(0x58978D),
            shallow,
          ),
        );
      },
    );
    _addWater(pool);
  }

  // Each shelf feeds the next drop. Coordinates are the centre of the
  // crest, its height and the height of the receiving pool.
  static const _drops = [
    (
      u: 1.6,
      v: _lipV,
      top: _plateau + 0.12,
      bottom: 5.3,
      width: 2.2,
      drift: -0.5,
    ),
    (u: 0.4, v: 31.6, top: 5.3, bottom: 2.5, width: 4.6, drift: -0.2),
    (u: -1.75, v: 29.4, top: 2.5, bottom: 0.55, width: 4.8, drift: -0.15),
    (u: 2.1, v: 29.7, top: 2.5, bottom: 0.55, width: 2.4, drift: -0.1),
    (u: -0.32, v: 27.1, top: 0.55, bottom: _water, width: 7.65, drift: 0.0),
  ];

  void _buildFalls() {
    final falls = _FlowMesh(speed: 2.25);
    for (final (i, drop) in _drops.indexed) {
      final depth = drop.top - drop.bottom;
      final reach = 0.49 * math.sqrt(depth);
      final finalDrop = drop.bottom == _water;
      final apron = finalDrop ? 3.1 : 1.15;
      final seed = i * 9.27;
      double lip(double t) =>
          drop.v +
          0.75 * math.pow(t - 0.5, 2) +
          0.26 * (_valueNoise(t * 5 + seed, 3.7) - 0.5);
      // A shallow run-in turning continuously into a ballistic arc. Tuck
      // the end under the receiving surface, behind the breaking foam.
      falls.ribbon(39, 54, (s, t) {
        final k = (s - 0.22) / 0.78;
        final fall = math.max(0.0, k);
        final run = math.min(0.0, k) * 8;
        final x = (t - 0.5) * drop.width;
        final u = drop.u + x * (1 + 0.10 * fall * fall) + drop.drift * fall;
        final ripple = _fbm(x * 1.8 + seed, 0.9) - 0.5;
        final y = drop.top - (depth + 0.16) * fall * fall + ripple * 0.11;
        final v = lip(t) - run - (reach + ripple * 0.55) * fall;
        final roll = 1 - _smoothstep(0.0, 0.24, k.abs());
        final aeration = _smoothstep(0.67, 1, k);
        return (
          x: _worldX(u),
          y: y,
          z: _worldZ(v),
          along: run + _FlowMesh.fallAlong(drop.top - y) + seed,
          across: x + seed,
          base: _Rgb.lerp(
            const _Rgb.hex(0x456984),
            const _Rgb.hex(0x84B6CD),
            roll + ripple * 0.55 + aeration,
          ),
          opacity: 0.99,
          foamBias: 0.27 * roll + 0.29 * aeration + ripple * 0.25,
          edge: _smoothstep(0, 0.24, math.min(t, 1 - t) * drop.width),
        );
      });

      // Water churns out into a low, scalloped apron. Above it, two
      // offset fans of spray break at different heights and depths.
      final span = drop.width * 1.1 + 1.1;
      falls.ribbon(12, 50, (s, t) {
        final u = drop.u + drop.drift + (t - 0.5) * span * (1 + s * 0.18);
        final out = s * apron * (0.9 + _fbm(u, seed) * 0.3);
        return (
          x: _worldX(u),
          y: drop.bottom + 0.04 + (1 - s) * (0.03 + 0.11 * _fbm(u, out * 3)),
          z: _worldZ(lip(t) - reach - 0.18 - out),
          along: s * apron + seed,
          across: u + s * 0.13,
          base: const _Rgb.hex(0x80B2C2),
          opacity: 1 - _smoothstep(0.12, 1, s),
          foamBias: 0.48 - s * 0.4,
          edge: _smoothstep(0, 0.15, math.min(t, 1 - t)) * (1 - s),
        );
      }, spray: true);
      for (final layer in [0, 1]) {
        falls.ribbon(10, 54, (s, t) {
          final u = drop.u + drop.drift + (t - 0.5) * span * (1 + s * 0.12);
          final heap = _fbm(u * 1.48 + seed, layer * 3.0);
          final rise = (finalDrop ? 1.58 : 0.96) * (0.15 + 1.4 * heap);
          return (
            x: _worldX(u),
            y: drop.bottom + s * rise - (finalDrop ? 0.06 : 0),
            z: _worldZ(lip(t) - reach - 0.15 - layer * 0.29 - s * 0.32),
            along: s * rise + seed,
            across: u + layer * 5.71,
            base: const _Rgb.hex(0xFFFFFF),
            opacity:
                (1 - _smoothstep(0.76, 1, s)) *
                _smoothstep(0, 0.13, math.min(t, 1 - t)),
            foamBias: 0,
            edge: 1 - _smoothstep(0, 0.95, s),
          );
        }, spray: true);
      }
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
                v: _drops.last.v - 1.1 - random.nextDouble() * 1.6,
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
          0.22 * math.sin(math.pi * life) * _mistLevel;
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

  @override
  double get _hazeScale => 0.32;

  // Include overhanging courses, which the terrain height alone misses.
  final _rockBounds =
      <
        ({double x, double z, double rx, double rz, double bottom, double top})
      >[];

  bool _treeFits(double x, double y, double z, double scale) {
    for (final rock in _rockBounds) {
      if (rock.top <= y + 0.32 || rock.bottom > y + 5.2 * scale + 0.45) {
        continue;
      }
      final dx = math.max(0.0, (rock.x - x).abs() - rock.rx);
      final dz = math.max(0.0, (rock.z - z).abs() - rock.rz);
      final clearance = (rock.top < y + scale ? 0.48 : 1.9) * scale;
      if (dx * dx + dz * dz < clearance * clearance) return false;
    }
    return true;
  }

  void _buildRocks(_LitMesh solids, _LitMesh foliage) {
    final random = math.Random(0x80C5);
    final rocks = _LitMesh(
      wrap: 0.16,
      ground: true,
      indexed: true,
      mossyRock: true,
    );
    final shape = math.Random(0xACED);
    final treeSites = <({double x, double z, double top, double scale})>[];
    final ledges = <({double x, double z, double top})>[];
    final plants = math.Random(0xEA40);
    final flowers = math.Random(0xB100);
    double rand() => random.nextDouble();

    // Outcrops extend down into the bed, even on the near slopes. Tops
    // are also planting sites, so a shrub never floats off a steep face.
    void block(
      double u,
      double v,
      double top,
      double rx,
      double rz, {
      double shrub = 0,
      double tree = 0,
      bool wet = false,
    }) {
      final x = _worldX(u);
      final z = _worldZ(v);
      final tone = _Rgb.lerp(
        const _Rgb.hex(0x5C6466),
        const _Rgb.hex(0x7C7B78),
        _smoothstep(-4, 10, top) * 0.78 + rand() * 0.22,
      ).scale((wet ? 0.70 : 0.93) + rand() * 0.17);
      _outcrop(rocks, shape, x, z, top, rx, rz, tone);
      if (!wet) ledges.add((x: x, z: z, top: top));
      if (tree > 0) {
        treeSites.add((x: x, z: z, top: top, scale: tree));
      }
      if (shrub > 0) {
        // Scatter blooms over the shrubs on the visible ledges. Keep their
        // random stream separate so the trees and rocks stay in place.
        if (v < 29 && top > _water + 0.5 && top < 6 && tree == 0) {
          final tone = top < _water + 1.6 ? null : _bankTint(u, v);
          final sprays = tone == null ? 6 : 3;
          for (var i = 0; i < sprays; i++) {
            final angle = i * 2.4;
            final spread = math.sqrt(i / sprays);
            _addSpray(
              foliage,
              flowers,
              x + math.cos(angle) * rx * spread * 0.48,
              top - 0.24,
              z + math.sin(angle) * rz * spread * 0.48,
              shrub * (0.95 + flowers.nextDouble() * 0.35) + 0.24,
              (tone == null ? 0.12 : 0.25) + flowers.nextDouble() * 0.10,
              tone,
            );
          }
        }
        _addShrub(
          foliage,
          plants,
          x,
          top - 0.14,
          z,
          shrub,
          _jungle[plants.nextInt(_jungle.length)],
        );
        for (var i = 0; i < 3; i++) {
          final t = plants.nextDouble() * math.pi;
          _addShrub(
            foliage,
            plants,
            x + math.cos(t) * rx * 0.63,
            top - 0.23,
            z + math.sin(t) * rz * 0.62,
            shrub * (0.32 + 0.35 * plants.nextDouble()),
            _jungle[plants.nextInt(_jungle.length)],
          );
        }
      }
    }

    // Dark, recessed stone under the overhang of each spillway.
    for (final drop in _drops) {
      final n = (drop.width / 0.72).ceil();
      for (var i = 0; i <= n; i++) {
        final x = drop.u + (i / n - 0.5) * drop.width;
        block(
          x,
          drop.v + 1.99,
          drop.top - 0.28 - rand() * 0.18,
          0.8 + rand() * 0.23,
          1.12,
          wet: true,
        );
      }
    }

    // Large asymmetric shoulders enclosing the high source and split ledges.
    block(-5.9, 35.3, 16.1, 3.1, 3.0, tree: 1.05, shrub: 1.5);
    block(-2.9, 35.2, 14.4, 2.7, 2.7, shrub: 1.2);
    block(-1.65, 34.1, 11.7, 1.69, 1.93, tree: 0.66, shrub: 0.77);
    block(4.8, 35, 13.4, 2.5, 2.9, shrub: 1.6);
    block(7.6, 34, 15.6, 2.4, 3.3, tree: 1.24);
    block(4.39, 33.3, 9.4, 1.53, 1.7, tree: 0.84, shrub: 0.86);
    block(-1.95, 32.72, 7.85, 1.85, 1.40, shrub: 1.45);
    block(-3.9, 31.7, 10.05, 1.64, 2.03, shrub: 1.05);
    block(-3.76, 31.2, 4.95, 1.55, 1.1, shrub: 0.57);
    block(4.22, 31.6, 6.53, 1.33, 1.45, shrub: 0.94);
    block(0.89, 29.38, 2.58, 0.66, 0.78, wet: true);
    block(4.29, 28.65, 1.87, 1.20, 1.22, wet: true);
    block(-4.7, 28.59, 1.42, 0.88, 1.02, wet: true);

    for (final side in [-1.0, 1.0]) {
      // Buttresses pull progressively forward and descend toward the pool.
      for (var row = 0; row < 4; row++) {
        final v = 32.5 - row * 2.45;
        for (var j = 0; j < 10; j++) {
          final u = side * (5.82 + j * 1.05 + rand() * 0.45);
          final ridge = 1.65 * math.sin(j * 0.68 + side * 1.7 + row);
          final top = 11.4 - row * 3.64 + ridge + rand() * 2.8;
          final radius = 1.28 + rand() * 0.81;
          block(
            u,
            v + rand() * 0.9,
            top,
            radius,
            1.35 + rand() * 0.96,
            shrub: rand() < 0.34 ? 0.55 + rand() * 0.69 : 0,
            tree: j > 0 && rand() < 0.1 ? 0.7 + rand() * 0.55 : 0,
          );
        }
      }
      // Broken banks of rock around the sides. Leave the outlet clear.
      for (var row = 0; row < 3; row++) {
        for (var v = 7.3; v < 29; v += 0.84 + rand() * 0.69) {
          final u = side * (8.2 + 0.13 * v - row * 1.3 + rand() * 0.86);
          if (side > 0 && (v - _outV).abs() < _outHalf + 0.72) continue;
          final spur = 2.7 * math.sin(v * 0.51 + row * 0.92);
          final top = 10.65 - row * 5.6 + spur + (rand() - 0.5) * 3.8;
          block(
            u,
            v,
            top,
            1.32 + rand() * 0.94,
            1.24 + rand() * 0.86,
            shrub: rand() < 0.43 ? 0.7 + rand() * 0.7 : 0,
            tree: rand() < 0.16 ? 0.67 + rand() * 0.55 : 0,
          );
        }
      }
      // Angular talus runs down the bank in patches, never up the walls.
      for (var i = 0; i < 42; i++) {
        final v = 9 + rand() * 16;
        if (side > 0 && (v - _outV).abs() < _outHalf) continue;
        final reach = rand() * 2.4;
        final u = side * (6.3 + 0.09 * v - reach + math.sin(v * 0.65));
        final size = (0.5 + rand() * 0.91) * (1 - 0.28 * reach);
        block(
          u,
          v,
          _water + size * (0.24 + rand() * 1.05),
          size,
          size * 0.88,
          wet: true,
          shrub: size > 0.98 && rand() < 0.4 ? 0.58 : 0,
        );
      }
    }
    block(1.2, 39, 15.86, 4.5, 3.3, shrub: 1.5);
    block(2.9, 35.7, 10.28, 1.07, 1.1, tree: 0.72, shrub: 1.1);
    block(-3.98, 30.9, 5.81, 1.44, 1.2, tree: 0.63, shrub: 0.92);
    block(-5.8, 25.6, 2.25, 1.78, 1.84, shrub: 1.08);
    block(4.57, 24.7, -1.62, 1.16, 1.64, shrub: 0.79);
    block(5.75, 26.8, 4.7, 1.72, 2.13, tree: 0.83, shrub: 0.95);
    block(-4.3, 24.1, -4.1, 1.25, 1.24, wet: true);
    block(-3.45, 23.6, -5.04, 0.71, 0.81, wet: true);
    block(4.68, 23.5, -4.5, 1.45, 1.42, wet: true);
    // The near bank steps down into smaller, planted slabs.
    for (final side in [-1.0, 1.0]) {
      block(side * 10.9, 6.55, 6.75, 2.9, 2.15, tree: 0.95, shrub: 1.28);
      block(side * 9.6, 6.55, 3.62, 2.12, 1.83, shrub: 1.33);
      block(side * 8.4, 6.64, 1.42, 1.84, 1.25, shrub: 0.97);
      block(side * 7.45, 7.95, 2.24, 1.43, 1.8, tree: 0.72, shrub: 1.07);
      block(side * 7.27, 10.76, 4.15, 1.55, 1.54, shrub: 1.23);
      block(side * 6.39, 10.74, 0.17, 1.72, 1.87, shrub: 0.86);
    }
    block(-4.88, 22.75, -2.96, 1.56, 1.15, shrub: 0.94);
    block(-4.22, 21.6, -4.76, 1.28, 1.25);
    block(4.65, 22.3, -3.74, 1.32, 1.34, shrub: 0.54);
    block(4.12, 21.8, -5.18, 1.03, 1.3);
    // Smaller, offset blocks along the exposed edges of each terrace.
    block(-4.85, 26.7, 0.16, 0.96, 0.92, shrub: 0.78);
    block(-4.94, 24.94, -1.35, 1.25, 1.07, shrub: 0.62);
    block(-3.85, 23.5, -3.83, 0.82, 0.7);
    block(-3.19, 21.25, -5.21, 0.75, 0.55);
    block(-3.97, 20.6, -5.32, 0.59, 0.46);
    block(3.81, 23.14, -4.72, 0.93, 0.83);
    block(3.24, 21.88, -5.31, 0.61, 0.56);
    block(4.34, 25.46, -0.34, 0.86, 1.33, shrub: 0.63);
    block(4.27, 28.88, 2.01, 1.01, 1.36, shrub: 0.95);
    block(3.55, 32.9, 9.95, 0.85, 0.81, shrub: 1.03);
    block(2.75, 35.32, 10.41, 0.89, 0.86, shrub: 1.23);
    block(-2.73, 31.32, 6.41, 1.15, 1.2, tree: 0.84, shrub: 0.94);
    block(-3.12, 30.14, 3.14, 0.84, 0.67, shrub: 0.56);
    block(-5.98, 34.52, 14.12, 1.72, 1.92, shrub: 1.1);
    block(-4.12, 28.01, 1.18, 0.92, 0.82, shrub: 0.78);
    block(3.67, 27.96, 1.02, 0.71, 0.77);
    // Neighbouring blocks may be generated after a planting site.
    final planted = <({double x, double z, double top})>[];
    for (final site in treeSites) {
      // Try a nearby exposed cap before dropping a tree on a crowded ledge.
      var best = 4.5;
      ({double x, double z, double top})? selected;
      for (final cap in ledges) {
        final distance =
            (site.x - cap.x).abs() +
            (site.z - cap.z).abs() +
            0.25 * (site.top - cap.top).abs();
        if (distance >= best || cap.top < site.top - 0.5) continue;
        if (planted.any((p) => (p.x - cap.x).abs() + (p.z - cap.z).abs() < 2)) {
          continue;
        }
        if (!_treeFits(cap.x, cap.top, cap.z, site.scale)) continue;
        selected = cap;
        best = distance;
        if (best == 0) break;
      }
      if (selected == null) continue;
      planted.add(selected);
      _addBroadleaf(
        foliage,
        solids,
        plants,
        selected.x,
        selected.top - 0.22,
        selected.z,
        site.scale,
        _jungle[plants.nextInt(_jungle.length)],
        birchChance: 0,
        tallChance: 0,
      );
    }
    _addMesh(rocks);
  }

  /// Overlapping courses of stone, broad at the foot and narrower toward
  /// the ridge. Offset the joints so they don't line up down a cliff.
  void _outcrop(
    _LitMesh mesh,
    math.Random random,
    double x,
    double z,
    double top,
    double rx,
    double rz,
    _Rgb color,
  ) {
    const bed = _floor - 0.7;
    final span = top - bed;
    final count = (span / (math.max(rx, rz) * 1.42)).ceil().clamp(1, 6);
    final step = span / count;
    for (var i = 0; i < count; i++) {
      final crest = i == 0
          ? top
          : top - step * (i + random.nextDouble() * 0.32);
      // Overlap even the lowest neighbouring crest and its tilted rim.
      final base = top - step * (i + 1.49);
      final warmth = _hash3((x * 3).round(), i, (z * 3).round()) - 0.5;
      final spread = 0.91 + i * 0.084;
      _slab(
        mesh,
        random,
        x + (i == 0 ? 0 : (random.nextDouble() - 0.5) * rx * 0.46),
        z + (i == 0 ? 0 : (random.nextDouble() - 0.5) * rz * 0.42),
        base,
        crest,
        rx * spread,
        rz * spread,
        color.shift(warmth * 0.13).scale(1 - i * 0.075),
      );
    }
  }

  /// A slab with irregular broken corners and a worn rim. The same outline
  /// at each height keeps the vertical fracture lines continuous. A shallow
  /// slant across the cap gives moss a broad surface to grow over.
  void _slab(
    _LitMesh mesh,
    math.Random random,
    double x,
    double z,
    double base,
    double top,
    double rx,
    double rz,
    _Rgb color,
  ) {
    final yaw = (random.nextDouble() - 0.5) * 0.72;
    final c = math.cos(yaw), s = math.sin(yaw);
    final span = top - base;
    final bevel = math.min(span * 0.14, math.min(rx, rz) * 0.18);
    final tilt = (random.nextDouble() - 0.5) * bevel * 1.5;
    final lean = (random.nextDouble() - 0.5) * 0.32;
    final outline = <(double, double)>[];
    for (var side = 0; side < 4; side++) {
      final a = side * math.pi / 2;
      final dx = math.cos(a), dz = math.sin(a);
      void corner(double t, double r) =>
          outline.add((dx * r - dz * t, dz * r + dx * t));
      final split = (random.nextDouble() - 0.5) * 0.63;
      corner(-0.47 - random.nextDouble() * 0.38, 0.94);
      // A recessed seam divides some faces into two offset shelves.
      if (random.nextDouble() < 0.68) {
        corner(split - 0.12, 1.0);
        corner(split, 0.82);
        corner(split + 0.08, 0.97);
      }
      corner(
        0.48 + random.nextDouble() * 0.36,
        0.90 + random.nextDouble() * 0.15,
      );
    }
    final rim = outline.map((point) {
      final (u, v) = point;
      final dx = rx * u * c - rz * v * s, dz = rx * u * s + rz * v * c;
      final y = top + u * tilt + (random.nextDouble() - 0.5) * bevel * 0.56;
      final nick = bevel * (0.5 + random.nextDouble() * 0.94);
      final inset = 0.78 + random.nextDouble() * 0.17;
      final foot = 0.91 + random.nextDouble() * 0.24;
      return [
        (x + dx * foot + lean * rx, base, z + dz * foot),
        (
          x + dx * 1.02 + lean * rx * 0.63,
          base + span * (0.42 + 0.25 * (foot - 1)),
          z + dz * (0.52 + foot * 0.5),
        ),
        (x + dx, y - nick, z + dz),
        (x + dx * inset, y, z + dz * inset),
        (x, top, z),
      ];
    }).toList();

    var halfX = 0.0, halfZ = 0.0;
    var maxY = top;
    for (final edge in rim) {
      for (final (px, py, pz) in edge) {
        halfX = math.max(halfX, (px - x).abs());
        halfZ = math.max(halfZ, (pz - z).abs());
        maxY = math.max(maxY, py);
      }
    }
    _rockBounds.add((
      x: x,
      z: z,
      rx: halfX,
      rz: halfZ,
      bottom: base,
      top: maxY,
    ));

    for (var i = 0; i < rim.length; i++) {
      final a = rim[i], b = rim[(i + 1) % rim.length];
      for (var k = 0; k < a.length - 1; k++) {
        final p = a[k], q = a[k + 1], r = b[k];
        final ax = q.$1 - p.$1, ay = q.$2 - p.$2, az = q.$3 - p.$3;
        final bx = r.$1 - p.$1, by = r.$2 - p.$2, bz = r.$3 - p.$3;
        final nx = ay * bz - az * by,
            ny = az * bx - ax * bz,
            nz = ax * by - ay * bx;
        final length = math.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8;
        final start = mesh.count;
        for (final (px, py, pz) in [p, q, r, if (k < 3) b[k + 1]]) {
          final h = (py - base) / span;
          final light = _smoothstep(0.16, 0.86, h);
          final wet = 1 - _smoothstep(_water, _water + 1.6, py);
          final radius =
              math.sqrt((px - x) * (px - x) + (pz - z) * (pz - z)) + 1e-8;
          final blend = k < 3 ? 0.2 : 0.0;
          mesh.vertex(
            px,
            py,
            pz,
            nx / length * (1 - blend) + (px - x) / radius * blend,
            ny / length,
            nz / length * (1 - blend) + (pz - z) / radius * blend,
            color.scale(0.68 + 0.32 * light - wet * 0.12),
            ao: 0.52 + 0.48 * light,
          );
        }
        mesh.indices!.addAll([
          start,
          start + 1,
          start + 2,
          if (k < 3) ...[start + 2, start + 1, start + 3],
        ]);
      }
    }
  }

  static const _jungle = [
    _Rgb.hex(0x1C5135),
    _Rgb.hex(0x27623B),
    _Rgb.hex(0x39733D),
    _Rgb.hex(0x52823D),
    _Rgb.hex(0x739847),
    _Rgb.hex(0x244E40),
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
            if (!_treeFits(_worldX(tu), h, _worldZ(tv), scale * 1.15)) continue;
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
        final treeScale = scale * (tv > 30 ? 1.25 : 1.0);
        if (!_treeFits(_worldX(tu), h, _worldZ(tv), treeScale)) continue;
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
          treeScale,
          pick < 0.12 ? const _Rgb.hex(0x84A54D) : color,
          birchChance: 0.05,
          tallChance: 0.45,
        );
      }
    }
  }

  // One batch for both the wet margins and the higher, sheltered banks.
  late final _blooms = _LitMesh(
    wrap: 0.52,
    indexed: true,
    cutout: _flowerTexture(),
  );

  @override
  void _addMeadowPlants() {
    final random = math.Random(0x51D3);
    final mesh = _LitMesh(wrap: 0.45);
    double rand() => random.nextDouble();
    for (var i = 0; i < 112; i++) {
      final u = (rand() - 0.5) * 16;
      final v = 1.6 + rand() * 3.8;
      if (_fbm(u * 0.65, v * 0.95) < 0.38) continue;
      final high = height(u, v) > -1.1 && rand() < 0.55;
      final tint = _bankTint(u, v);
      final count = high ? 2 : 5;
      for (var j = 0; j < count; j++) {
        final pu = u + rand() - 0.5;
        final pv = v + rand() * 0.7 - 0.35;
        final y = height(pu, pv);
        if (y < -2.6 || y > -0.3 || _cliff(pu, pv) > 0) continue;
        final x = _worldX(pu), z = _worldZ(pv);
        final h = high
            ? 0.55 + rand() * 0.28 + 0.2 * _smoothstep(1, 5, pu.abs())
            : 0.32 + rand() * 0.26;
        if (high || j.isEven) {
          _addShrub(
            mesh,
            random,
            x,
            y - 0.07,
            z,
            h * (high ? 0.92 : 0.62),
            _jungle[random.nextInt(_jungle.length)],
          );
        }
        _addSpray(
          mesh,
          random,
          x,
          y - 0.06,
          z,
          h,
          high ? 0.15 + rand() * 0.1 : 0.07 + rand() * 0.05,
          high ? tint : null,
        );
      }
    }
    _addMesh(mesh);
    _addMesh(_blooms);
    _heads.clear();
  }

  // Neighbouring heads share a hue, with occasional pale breaks.
  _Rgb _bankTint(double u, double v) {
    final n = _fbm(u * 0.43 + 12, v * 0.52);
    if (n < 0.32) return const _Rgb.hex(0xFFF8EB);
    if (n > 0.62) return const _Rgb.hex(0xF3BECF);
    return _Rgb.lerp(
      const _Rgb.hex(0x99BCFF),
      const _Rgb.hex(0xC8AFE9),
      (n - 0.32) / 0.30,
    );
  }

  final _heads = <({double x, double y, double z, double radius})>[];

  void _addSpray(
    _LitMesh mesh,
    math.Random random,
    double x,
    double y,
    double z,
    double h,
    double radius,
    _Rgb? hydrangea,
  ) {
    double rand() => random.nextDouble();
    final phase = rand() * math.pi * 2;
    final cx = x + math.cos(phase) * h * 0.18;
    final cy = y + h;
    final cz = z + math.sin(phase) * h * 0.18;
    if (hydrangea != null) {
      for (final head in _heads) {
        final dx = cx - head.x, dy = cy - head.y, dz = cz - head.z;
        final gap = (radius + head.radius) * 0.98;
        if (dx * dx + dy * dy + dz * dz < gap * gap) return;
      }
      _heads.add((x: cx, y: cy, z: cz, radius: radius));
      // The shaded buds underneath prevent holes between the outer florets.
      final core = _unitIcosahedron(1);
      final shade = hydrangea.scale(0.57);
      for (var k = 0; k < core.length; k += 3) {
        final nx = core[k], ny = core[k + 1], nz = core[k + 2];
        mesh.vertex(
          cx + radius * 0.92 * nx,
          cy + radius * (0.26 + ny * 0.55),
          cz + radius * 0.92 * nz,
          nx,
          ny,
          nz,
          shade,
          ao: 0.82,
        );
      }
    }
    const stem = _Rgb.hex(0x4C793F);
    _addBeam(mesh, (x, y, z), (cx, cy, cz), radius * 0.11, stem);

    // A dome of four-lobed florets, or a loose spray of five-petalled
    // water forget-me-nots. Smaller distant heads use fewer, larger florets.
    final near = _distanceToWindow(cx, cy, cz) < 10;
    final count = hydrangea == null ? 4 : (near ? 23 : 12);
    for (var i = 0; i < count; i++) {
      final a = phase + i * 2.39996 + rand() * 0.18;
      final up = 1 - (i + 0.5) / count;
      final spread = math.sqrt(1 - up * up);
      final dx = math.cos(a) * spread, dz = math.sin(a) * spread;
      final fx = cx + radius * dx, fz = cz + radius * dz;
      final fy = cy + radius * (0.84 * up + rand() * 0.12);
      final size =
          radius *
          (0.85 + rand() * 0.28) *
          (hydrangea == null
              ? 0.58
              : near
              ? 0.41
              : 0.56);
      if (hydrangea == null) {
        _addBeam(mesh, (cx, cy, cz), (fx, fy, fz), 0.006, stem);
      }
      final tint = hydrangea ?? const _Rgb.hex(0xFFFFFF);
      _floret(
        fx,
        fy,
        fz,
        size,
        a + rand(),
        dx,
        up,
        dz,
        tint.scale(0.76 + up * 0.17 + rand() * 0.12),
        hydrangea == null,
      );
    }
  }

  // Each floret sits in its own shallow cup, facing away from the stem.
  void _floret(
    double x,
    double y,
    double z,
    double r,
    double phase,
    double dx,
    double up,
    double dz,
    _Rgb tint,
    bool small,
  ) {
    final tilt = math.acos(up) * (small ? 0.45 : 0.87);
    final c = math.cos(tilt), s = math.sin(tilt);
    final yaw = math.atan2(dx, dz);
    final a = math.sin(yaw), b = math.cos(yaw);
    final base = _blooms.count;
    final u = small ? 0.75 : 0.25;
    void vertex(double p, double q, double lift, double shade) {
      final side = p * math.cos(phase) - q * math.sin(phase);
      final depth = p * math.sin(phase) + q * math.cos(phase);
      final along = depth * c + lift * s;
      _blooms.vertex(
        x + r * (side * b + along * a),
        y + r * (lift * c - depth * s),
        z + r * (along * b - side * a),
        a * s,
        c,
        b * s,
        tint,
        ao: shade,
      );
      _blooms._uvs.addAll([u + p * 0.25, 0.5 + q * 0.5]);
    }

    vertex(0, 0, 0, 0.86);
    for (var i = 0; i < 8; i++) {
      final angle = math.pi * i / 4;
      final reach = i.isEven ? 1.0 : math.sqrt2;
      vertex(
        math.cos(angle) * reach,
        math.sin(angle) * reach,
        0.23 + 0.08 * math.sin(phase + 3 * angle),
        1,
      );
      _blooms.indices!.addAll([base, base + 1 + (i + 1) % 8, base + 1 + i]);
    }
  }

  // Two alpha masks with rounded lobes, petal veins and contrasting eyes.
  // Cache only Dart pixels; each renderer owns its native texture buffer.
  static final Uint8List _flowerPixels = _paintFlowers();

  static three.DataTexture _flowerTexture() =>
      three.DataTexture(
          three.Uint8Array.fromList(_flowerPixels),
          256,
          128,
          three.RGBAFormat,
          three.UnsignedByteType,
        )
        ..magFilter = three.LinearFilter
        ..minFilter = three.LinearMipmapLinearFilter
        ..generateMipmaps = true
        ..needsUpdate = true;

  static Uint8List _paintFlowers() {
    final pixels = Uint8List(256 * 128 * 4);
    for (var i = 0; i < 256 * 128; i++) {
      final small = i % 256 >= 128;
      final x = (i % 128 - 63.5) / 64, y = (i ~/ 256 - 63.5) / 64;
      final r = math.sqrt(x * x + y * y);
      final angle = math.atan2(y, x);
      final sector = 2 * math.pi / (small ? 5 : 4);
      final d = (angle + sector / 2) % sector - sector / 2;
      final t = r * math.cos(d), w = r * math.sin(d);
      final width = (small ? 0.316 : 0.377) * (0.73 + 0.46 * t);
      final edge = (t - 0.49) * (t - 0.49) / 0.187 + w * w / (width * width);
      final vein = math.cos(d * 29 + r * 2);
      final shade =
          0.76 + 0.21 * t + 0.018 * vein + 0.045 * math.sin(3 * angle);
      final color = r < (small ? 0.19 : 0.105)
          ? (small ? const _Rgb.hex(0xFFCC58) : const _Rgb.hex(0xFFFDF6))
          : (small
                    ? _Rgb.lerp(
                        const _Rgb.hex(0xF4FAFF),
                        const _Rgb.hex(0x80C7FF),
                        _smoothstep(0.19, 0.48, r),
                      )
                    : const _Rgb.hex(0xFFFFFF))
                .scale(shade);
      pixels[4 * i] = (color.r * 255).round().clamp(0, 255);
      pixels[4 * i + 1] = (color.g * 255).round().clamp(0, 255);
      pixels[4 * i + 2] = (color.b * 255).round().clamp(0, 255);
      pixels[4 * i + 3] = edge <= 1 || r < 0.19 ? 255 : 0;
    }
    return pixels;
  }
}
