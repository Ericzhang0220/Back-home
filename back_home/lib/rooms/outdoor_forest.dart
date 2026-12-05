part of 'outdoor_landscape.dart';

/// A river valley in deep forest: a sunny meadow and pond below the house, a
/// winding river with gravel bars, tall pines, and layered conifer ridges.
/// Sunbeams and long shadows follow the sun through the day, clouds drift,
/// the river flows and birds cross the sky.
class _ForestScene extends OutdoorScene {
  _ForestScene(super.wallZ) : super._();

  static const double _meadow = -3.2;
  static const double _riverLevel = -3.95;
  static const double _beamFootWidth = 1.4;
  static const double _beamTopWidth = 0.8;

  final List<(double, double, double, double)> _beamSpots = [];
  late final three.Float32BufferAttribute _beamPositions;
  late final three.ShaderMaterial _beamMaterial;
  // Where the sun disc hangs in the sky; the shafts point back at it.
  (double, double, double)? _sunPosition;
  final List<_Bird> _birds = [];
  three.MeshBasicMaterial? _birdMaterial;
  double _time = 0;
  double _flockClock = 0;
  double _flockDirection = 1;
  double _birdVisibility = 1;
  final math.Random _random = math.Random(0xB1D5);

  @override
  double get _groundVSpan => 72;

  @override
  double get _hazeScale => 0.5;

  @override
  double get _groundUMin => -58;

  @override
  double get _groundUSpan => 116;

  /// Long low-sun shadows; the time of day reads in the shadow direction.
  @override
  double get _shadowReach => 3.4;

  double _riverU(double v) => -3 + 7 * math.sin(v * 0.12 + 0.6) + v * 0.12;

  double _riverHalfWidth(double v) => 1.4 + v * 0.035;

  double _riverDistance(double u, double v) => (u - _riverU(v)).abs();

  double _pond(double u, double v) {
    final du = (u - 9.5) / 2.6;
    final dv = (v - 12.5) / 1.8;
    return 1 - _smoothstep(0.7, 1.0, math.sqrt(du * du + dv * dv));
  }

  @override
  double height(double u, double v) {
    final broad = _fbm(u * 0.045 + 21, v * 0.045 - 8);
    final detail = _fbm(u * 0.18 + 4, v * 0.18 + 2) - 0.5;
    // Bluff at the house, dropping to a broad meadow.
    var h = -0.4 + (_meadow + 0.4) * _smoothstep(2.5, 11, v);
    h += detail * 0.45 * _smoothstep(8, 14, v);
    // Forested ridges rising behind, highest at the sides; a farther ridge
    // line beyond gives the layered look of the reference.
    final sides = _smoothstep(10, 36, u.abs());
    h += _smoothstep(26, 46, v) * (4 + broad * 7 + sides * 5);
    h += _smoothstep(52, 64, v) * (5 + broad * 6);
    h += sides * 3 * _smoothstep(6, 24, v);
    // River channel and pond.
    final half = _riverHalfWidth(v);
    final channel = 1 - _smoothstep(half, half + 1.6, _riverDistance(u, v));
    final valley = 1 - _smoothstep(26, 44, v);
    h +=
        (_riverLevel - 0.7 - h) * channel * math.max(valley, 0.0) +
        (_riverLevel - 0.6 - h) * _pond(u, v);
    return h;
  }

  @override
  _Rgb _groundColor(double u, double v, double h, double ny) {
    final patch = _fbm(u * 0.1 + 33, v * 0.1 + 71);
    final fine = _hash2((u * 1.7).round(), (v * 1.7).round() + 211);
    // Sunlit meadow grass shading into darker forest floor.
    var color = _Rgb.lerp(
      const _Rgb.hex(0x9EBB3A),
      const _Rgb.hex(0xC2C64A),
      fine * 0.6 + _smoothstep(0.45, 0.7, patch) * 0.4,
    );
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0x2F4F2A), const _Rgb.hex(0x3D5E2E), fine),
      _smoothstep(-1.5, 2.5, h),
    );
    // Gravel bars on the river's banks.
    final half = _riverHalfWidth(v);
    final bank = 1 - _smoothstep(half + 0.4, half + 2.4, _riverDistance(u, v));
    color = _Rgb.lerp(
      color,
      _Rgb.lerp(const _Rgb.hex(0xB3AA98), const _Rgb.hex(0x948B7B), fine),
      bank * (1 - _smoothstep(26, 38, v)),
    );
    // The pond mirrors the sky.
    return _Rgb.lerp(color, const _Rgb.hex(0x7FA6C0), _pond(u, v));
  }

  @override
  void _populate() {
    _buildRiver();
    final foliage = _LitMesh(wrap: 0.45);
    final solids = _LitMesh(wrap: 0.15);
    _buildForest(foliage, solids);
    _buildRocks(solids);
    _addMesh(solids);
    _addMesh(foliage);
    _buildBeams();
    _buildBirds();
  }

  /// One sheet of water for the river and the pond. The river runs toward
  /// the house, faster and whiter where it is shallow; the pond lies still.
  void _buildRiver() {
    final water = _MirrorWater(level: _riverLevel, waveStrength: 0.9);
    water.sheet(
      uMin: -18,
      uMax: 18,
      vMin: 0,
      vMax: 44,
      step: 0.5,
      worldX: _worldX,
      worldZ: _worldZ,
      ground: height,
      at: (u, v, depth) {
        final half = _riverHalfWidth(v);
        final channel =
            (1 - _smoothstep(half, half + 1.6, _riverDistance(u, v))) *
            (1 - _smoothstep(26, 44, v));
        final slope = 7 * 0.12 * math.cos(v * 0.12 + 0.6) + 0.12;
        final length = math.sqrt(slope * slope + 1);
        final speed = 1.3 * channel * (1 - _pond(u, v));
        final shallow = 1 - _smoothstep(0.05, 0.55, depth);
        return (
          flowX: -slope / length * speed,
          flowZ: 1 / length * speed,
          foam: channel * (0.32 + 0.5 * shallow),
          tint: _Rgb.lerp(
            const _Rgb.hex(0x2F6577),
            const _Rgb.hex(0x6C9A86),
            shallow,
          ),
        );
      },
    );
    _addWater(water);
  }

  @override
  List<three.Object3D> get _reflectionMovers => [
    for (final bird in _birds) bird.body,
  ];

  void _buildForest(_LitMesh foliage, _LitMesh solids) {
    final random = math.Random(0xF0E5);
    const greens = [
      _Rgb.hex(0x4E8F33),
      _Rgb.hex(0x6DA83A),
      _Rgb.hex(0x8FC23E),
      _Rgb.hex(0x3D7A30),
    ];
    const spacing = 2.0;
    for (var v = 2.0; v < 68; v += spacing) {
      final far = v > 36;
      for (var u = -56.0; u < 56; u += spacing * (far ? 1.15 : 1)) {
        final tu = u + (random.nextDouble() - 0.5) * spacing * 0.9;
        final tv = v + (random.nextDouble() - 0.5) * spacing * 0.9;
        final accept = random.nextDouble();
        final roll = random.nextDouble();
        final scale = 0.85 + random.nextDouble() * 0.5;
        final h = height(tu, tv);
        final half = _riverHalfWidth(tv);
        if (_riverDistance(tu, tv) < half + 1.8 || _pond(tu, tv) > 0.05) {
          continue;
        }
        // The meadow in front stays open, scattered with a few tall pines.
        final meadow = tv < 26 && tu.abs() < 10 + tv * 0.9;
        final forest = _smoothstep(20, 30, tv) + _smoothstep(14, 26, tu.abs());
        if (meadow) {
          if (tv > 9 && accept < 0.05) {
            _addConifer(
              foliage,
              solids,
              random,
              _worldX(tu),
              h,
              _worldZ(tv),
              scale * 0.9,
              slender: 1.9,
              tiers: 4,
            );
          }
          continue;
        }
        // Keep the near foreground open down to the river and meadow.
        if (tv < 16 && tu.abs() < 9 + tv * 0.5) {
          continue;
        }
        if (accept > 0.35 + forest * 0.6) {
          continue;
        }
        // Broadleaf along the river and valley floor, conifers everywhere up.
        if (h < -1.5 && roll < 0.55) {
          _addBroadleaf(
            foliage,
            solids,
            random,
            _worldX(tu),
            h,
            _worldZ(tv),
            scale,
            greens[random.nextInt(greens.length)],
            birchChance: 0.1,
          );
        } else {
          _addConifer(
            foliage,
            solids,
            random,
            _worldX(tu),
            h,
            _worldZ(tv),
            scale * (far ? 1.35 : 1.1),
            dark: const _Rgb.hex(0x1F4A2E),
            light: const _Rgb.hex(0x35633A),
            tiers: far ? 2 : 3,
            sides: far ? 5 : 7,
            slender: 1.3,
            castShadow: !far,
          );
        }
      }
    }
  }

  void _buildRocks(_LitMesh solids) {
    final random = math.Random(0x50CC);
    final unit = _unitIcosahedron(3);
    for (var i = 0; i < 30; i += 1) {
      final v = 4 + random.nextDouble() * 24;
      final side = random.nextBool() ? 1 : -1;
      final u = _riverU(v) + side * (_riverHalfWidth(v) + random.nextDouble());
      final size = 0.3 + random.nextDouble() * 0.6;
      _addRock(
        solids,
        unit,
        random,
        _worldX(u),
        height(u, v) + size * 0.2,
        _worldZ(v),
        size,
        _Rgb.lerp(
          const _Rgb.hex(0x8F8A80),
          const _Rgb.hex(0x6B675F),
          random.nextDouble(),
        ),
        moss: const _Rgb.hex(0x5E7E34),
      );
    }
  }

  // --- Sunbeams ------------------------------------------------------------------

  void _buildBeams() {
    // Shafts of light falling through gaps at the forest edge.
    final random = math.Random(0x5EA4);
    final uvs = <double>[];
    final indices = <int>[];
    for (var i = 0; i < 12; i += 1) {
      final side = i.isEven ? -1 : 1;
      final u = side * (5 + random.nextDouble() * 16);
      final v = 11 + random.nextDouble() * 14;
      _beamSpots.add((
        u,
        v,
        1.4 + random.nextDouble() * 2.2,
        11 + random.nextDouble() * 6,
      ));
      final a = i * 4;
      uvs.addAll(const [
        -_beamFootWidth,
        0,
        _beamFootWidth,
        0,
        _beamTopWidth,
        1,
        -_beamTopWidth,
        1,
      ]);
      indices.addAll([a, a + 1, a + 2, a, a + 2, a + 3]);
    }

    // Sample the same grid the meadow uses so the glow fades before the
    // terrain or water can cut across a bright part of the shaft.
    const minHeight = -5.0;
    const heightRange = 40.0;
    final ground = _groundMesh!._positions;
    final pixels = Uint8List(_groundCols * _groundRows * 4);
    for (var i = 0; i < _groundCols * _groundRows; i += 1) {
      pixels[i * 4] = (((ground[i * 3 + 1] - minHeight) / heightRange) * 255)
          .round()
          .clamp(0, 255);
      pixels[i * 4 + 3] = 255;
    }
    final groundHeights =
        three.DataTexture(
            three.Uint8Array.fromList(pixels),
            _groundCols,
            _groundRows,
            three.RGBAFormat,
            three.UnsignedByteType,
          )
          ..magFilter = three.LinearFilter
          ..minFilter = three.LinearFilter
          ..needsUpdate = true;

    _beamPositions = three.Float32BufferAttribute.fromList(
      List<double>.filled(_beamSpots.length * 4 * 3, 0),
      3,
    );
    final geometry = three.BufferGeometry()
      ..setAttributeFromString('position', _beamPositions)
      ..setAttributeFromString(
        'uv',
        three.Float32BufferAttribute.fromList(uvs, 2),
      )
      ..setIndex(indices);
    _beamMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uIntensity': <String, dynamic>{'value': 0.0},
        'uGround': <String, dynamic>{'value': groundHeights},
        'uGroundOrigin': <String, dynamic>{
          // Put the first grid vertex at the centre of the first texel.
          'value': three.Vector2(
            _worldX(_groundMinU - _groundStep / 2),
            _worldZ(_groundMinV - _groundStep / 2),
          ),
        },
        'uGroundScale': <String, dynamic>{
          'value': three.Vector2(
            1 / (_groundStep * _groundCols),
            -1 / (_groundStep * _groundRows),
          ),
        },
      },
      'transparent': true,
      'depthWrite': false,
      'blending': three.AdditiveBlending,
      'side': three.DoubleSide,
      'vertexShader': '''
varying vec2 vBeam;
varying vec3 vPosition;
void main() {
  vBeam = uv;
  vPosition = position;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
''',
      'fragmentShader':
          '''
uniform float uIntensity;
uniform sampler2D uGround;
uniform vec2 uGroundOrigin;
uniform vec2 uGroundScale;
varying vec2 vBeam;
varying vec3 vPosition;
void main() {
  vec2 groundUv = (vPosition.xz - uGroundOrigin) * uGroundScale;
  float ground = texture2D(uGround, groundUv).r * $heightRange + ($minHeight);
  float clearance = vPosition.y - max(ground, $_riverLevel);
  float contact = smoothstep(0.25, 2.0, clearance);
  // Interpolate distance across the whole trapezoid before normalizing.
  float width = mix($_beamFootWidth, $_beamTopWidth, vBeam.y);
  float sides = 1.0 - smoothstep(0.0, 1.0, abs(vBeam.x) / width);
  float foot = smoothstep(0.0, 0.26, vBeam.y);
  float top = 1.0 - smoothstep(0.20, 1.0, vBeam.y);
  gl_FragColor = vec4(1.0, 0.886, 0.627,
                      uIntensity * contact * sides * foot * top);
}
''',
    });
    _beamMaterial.addEventListener('dispose', (_) => groundHeights.dispose());
    group.add(
      three.Mesh(geometry, _beamMaterial)
        ..frustumCulled = false
        ..renderOrder = 5,
    );
  }

  @override
  void setKeyLightPosition(double x, double y, double z) {
    super.setKeyLightPosition(x, y, z);
    final last = _sunPosition;
    if (last != null &&
        (last.$1 - x).abs() + (last.$2 - y).abs() + (last.$3 - z).abs() <
            0.05) {
      return;
    }
    _sunPosition = (x, y, z);
    _orientBeams();
  }

  void _orientBeams([OutdoorLight? light]) {
    if (_beamSpots.isEmpty) {
      return;
    }
    // Until the sky reports where the disc is, aim along the light.
    final sun =
        _sunPosition ??
        (
          OutdoorScene._eyeX + (light?.sunX ?? 0) * 50,
          OutdoorScene._eyeY + (light?.sunY ?? 1) * 50,
          _eyeZ + (light?.sunZ ?? -1) * 50,
        );
    final positions = _beamPositions.array.toDartList();
    var offset = 0;
    for (final (u, v, width, length) in _beamSpots) {
      final gx = _worldX(u);
      final gz = _worldZ(v);
      final gy = height(u, v);
      // Each shaft runs from the ground straight back toward the sun disc,
      // so together they fan out from it as real sunbeams do.
      final dx = sun.$1 - gx;
      final dy = math.max(sun.$2 - gy, 0.5);
      final dz = sun.$3 - gz;
      final dl = math.sqrt(dx * dx + dy * dy + dz * dz);
      final ax = dx / dl;
      final ay = dy / dl;
      final az = dz / dl;
      // Broad side toward the window.
      final vx = OutdoorScene._eyeX - gx;
      final vz = _eyeZ - gz;
      var wx = ay * vz;
      var wy = az * vx - ax * vz;
      var wz = -ay * vx;
      final wl = math.sqrt(wx * wx + wy * wy + wz * wz);
      wx = wx / wl * width / 2;
      wy = wy / wl * width / 2;
      wz = wz / wl * width / 2;
      final tx = gx + ax * length;
      final ty = gy + ay * length;
      final tz = gz + az * length;
      for (final (x, y, z, side) in [
        (gx, gy, gz, -_beamFootWidth),
        (gx, gy, gz, _beamFootWidth),
        (tx, ty, tz, _beamTopWidth),
        (tx, ty, tz, -_beamTopWidth),
      ]) {
        positions[offset++] = x + wx * side;
        positions[offset++] = y + wy * side;
        positions[offset++] = z + wz * side;
      }
    }
    _beamPositions.needsUpdate = true;
  }

  // --- Birds ---------------------------------------------------------------------

  void _buildBirds() {
    final material = three.MeshBasicMaterial.fromMap({
      'color': 0x1E1E24,
      'side': three.DoubleSide,
    });
    _birdMaterial = material;
    // One wing, extending along +z from the body; mirrored for the other.
    final wing = three.BufferGeometry()
      ..setAttributeFromString(
        'position',
        three.Float32BufferAttribute.fromList(const [
          -0.12, 0, 0, //
          0.16, 0, 0,
          -0.05, 0.02, 0.62,
        ], 3),
      );
    for (var i = 0; i < 7; i += 1) {
      final body = three.Group()..scale.setValues(1.5, 1.5, 1.5);
      final left = three.Mesh(wing, material);
      final right = three.Mesh(wing, material)..scale.z = -1;
      body
        ..add(left)
        ..add(right)
        ..visible = false;
      group.add(body);
      _birds.add(
        _Bird(
          body: body,
          left: left,
          right: right,
          // V formation offsets.
          offsetAlong: -(i ~/ 2) * 1.3,
          offsetSide: (i.isEven ? 1 : -1) * ((i + 1) ~/ 2) * 1.0,
          phase: _random.nextDouble() * math.pi * 2,
          flapRate: 7 + _random.nextDouble() * 2,
        ),
      );
    }
    _flockClock = -2;
  }

  @override
  void _onRelight(OutdoorLight light) {
    _orientBeams(light);
    // Beams are strongest when the sun is low and the sky is clear.
    final beamIntensity =
        light.clearness * light.daylight * (0.18 + light.twilight * 0.4);
    _beamMaterial.uniforms['uIntensity']['value'] = beamIntensity.clamp(
      0.0,
      1.0,
    );
    _beamMaterial.visible = beamIntensity > 0.005;
    _birdVisibility = _smoothstep(0.1, 0.35, light.daylight);
    final material = _birdMaterial;
    if (material != null) {
      final level = 0.35 + light.ambientStrength * 0.3;
      material.color.setValues(
        srgbToLinear(0.12 * level),
        srgbToLinear(0.12 * level),
        srgbToLinear(0.14 * level),
      );
    }
  }

  @override
  void _onAnimate(double dt) {
    _time += dt;
    _flockClock += dt;
    // A pass takes ~26 s; then a pause before the next flock crosses.
    const pass = 26.0;
    if (_flockClock > pass + 8 + _random.nextDouble() * 6) {
      _flockClock = 0;
      _flockDirection = _random.nextBool() ? 1 : -1;
    }
    final active = _flockClock >= 0 && _flockClock <= pass;
    final progress = (_flockClock / pass).clamp(0.0, 1.0);
    final leadU = (-46 + progress * 92) * _flockDirection;
    final leadV = 24 + math.sin(progress * math.pi) * 6;
    final leadY = 14 + math.sin(_time * 0.4) * 1.2 + progress * 2;
    for (final bird in _birds) {
      bird.body.visible = active && _birdVisibility > 0.5;
      if (!bird.body.visible) {
        continue;
      }
      final u = leadU - bird.offsetAlong * _flockDirection;
      final v = leadV + bird.offsetSide;
      final bob = math.sin(_time * 1.3 + bird.phase) * 0.25;
      bird.body.position.setValues(
        _worldX(u),
        leadY + bob + bird.offsetSide.abs() * 0.15,
        _worldZ(v),
      );
      bird.body.rotation.y = _flockDirection > 0 ? 0 : math.pi;
      final flap = math.sin(_time * bird.flapRate + bird.phase) * 0.6;
      bird.left.rotation.x = flap;
      bird.right.rotation.x = -flap;
    }
  }
}

class _Bird {
  _Bird({
    required this.body,
    required this.left,
    required this.right,
    required this.offsetAlong,
    required this.offsetSide,
    required this.phase,
    required this.flapRate,
  });

  final three.Group body;
  final three.Mesh left;
  final three.Mesh right;
  final double offsetAlong;
  final double offsetSide;
  final double phase;
  final double flapRate;
}
