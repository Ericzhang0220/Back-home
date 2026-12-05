part of 'outdoor_landscape.dart';

/// Falling and running water drawn per pixel: waterfall curtains, cascades,
/// plunge foam and spray.
///
/// Each vertex carries a flow coordinate (`along` the current, `across` it).
/// The shader scrolls several layers of stretched noise down the flow at
/// different speeds, so the water reads as streaks and threads rather than a
/// smear, and cuts the thin edges into lace where the noise runs low. The
/// noise is the same tiling field the open water uses ([_MirrorWater]), so
/// falls and pool share one look.
///
/// To make water speed up as it falls, a builder can pass `along` that grows
/// more slowly than distance (see [fallAlong]): the texture then covers more
/// metres per second lower down and its streaks stretch out.
class _FlowMesh {
  _FlowMesh({required this.speed});

  /// Flow units per second at which the streaks travel.
  final double speed;

  /// Texture tiles per flow unit along and across the current: stretched
  /// hard along it, so the noise reads as streaks.
  static const double alongScale = 0.055;
  static const double acrossScale = 0.42;

  final indices = <int>[];
  final _positions = <double>[];
  // (along, across, foam bias, edge) per vertex.
  final _flow = <double>[];
  // (r, g, b, opacity) per vertex.
  final _base = <double>[];

  three.ShaderMaterial? _material;
  three.DataTexture? _noise;
  final three.Vector3 _lit = three.Vector3(1, 1, 1);
  final three.Vector3 _foamColor = three.Vector3(1, 1, 1);
  final three.Vector3 _fog = three.Vector3();
  final three.Vector3 _keyLight = three.Vector3(0, 40, -120);
  final three.Vector3 _keyColor = three.Vector3();
  double _time = 0;

  int get count => _positions.length ~/ 3;

  /// Flow coordinate after falling [drop] metres, for water that left a lip
  /// moving at about one flow unit per metre. Speed grows with the square
  /// root of the drop, as it does under gravity.
  static double fallAlong(double drop) =>
      2 * (math.sqrt(math.max(drop, 0) + 1) - 1);

  /// Adds a ribbon from [rows] x [cols] vertices produced by [at], which maps
  /// (s along 0..1, t across 0..1) to a position, flow coordinates, the
  /// water's own colour and how opaque it is. `edge` is 0 at a ragged edge
  /// and 1 where the water runs solid; low values tear into lace.
  void ribbon(
    int rows,
    int cols,
    ({
      double x,
      double y,
      double z,
      double along,
      double across,
      _Rgb base,
      double opacity,
      double foamBias,
      double edge,
    })
    Function(double s, double t)
    at,
  ) {
    final start = count;
    for (var row = 0; row < rows; row += 1) {
      for (var col = 0; col < cols; col += 1) {
        final p = at(row / (rows - 1), col / (cols - 1));
        _positions.addAll([p.x, p.y, p.z]);
        _flow.addAll([p.along, p.across, p.foamBias, p.edge]);
        _base.addAll([p.base.r, p.base.g, p.base.b, p.opacity]);
      }
    }
    for (var row = 0; row < rows - 1; row += 1) {
      for (var col = 0; col < cols - 1; col += 1) {
        final a = start + row * cols + col;
        final b = a + 1;
        final c = a + cols;
        final d = c + 1;
        indices.addAll([a, b, c, b, d, c]);
      }
    }
  }

  three.Mesh createMesh() {
    _noise =
        three.DataTexture(
            three.Uint8Array.fromList(_MirrorWater._waveBytes),
            _MirrorWater._waveSize,
            _MirrorWater._waveSize,
            three.RGBAFormat,
            three.UnsignedByteType,
          )
          ..wrapS = three.RepeatWrapping
          ..wrapT = three.RepeatWrapping
          ..magFilter = three.LinearFilter
          ..minFilter = three.LinearMipmapLinearFilter
          ..generateMipmaps = true
          ..anisotropy = 8
          ..needsUpdate = true;
    final geometry = three.BufferGeometry()
      ..setAttributeFromString(
        'position',
        three.Float32BufferAttribute.fromList(_positions, 3),
      )
      ..setAttributeFromString(
        'aFlow',
        three.Float32BufferAttribute.fromList(_flow, 4),
      )
      ..setAttributeFromString(
        'aBase',
        three.Float32BufferAttribute.fromList(_base, 4),
      )
      ..setIndex(indices);
    final material = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uTime': <String, dynamic>{'value': 0.0},
        'uNoise': <String, dynamic>{'value': _noise},
        'uSpeed': <String, dynamic>{'value': speed},
        'uAlongScale': <String, dynamic>{'value': alongScale},
        'uAcrossScale': <String, dynamic>{'value': acrossScale},
        'uLit': <String, dynamic>{'value': _lit},
        'uFoamColor': <String, dynamic>{'value': _foamColor},
        'uFog': <String, dynamic>{'value': _fog},
        'uFogAmount': <String, dynamic>{'value': 0.0},
        'uSaturation': <String, dynamic>{'value': 1.0},
        'uKeyLight': <String, dynamic>{'value': _keyLight},
        'uKeyColor': <String, dynamic>{'value': _keyColor},
      },
      'vertexShader': '''
attribute vec4 aFlow;
attribute vec4 aBase;
varying vec3 vWorld;
varying vec4 vFlow;
varying vec4 vBase;
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vWorld = world.xyz;
  vFlow = aFlow;
  vBase = aBase;
  gl_Position = projectionMatrix * viewMatrix * world;
}
''',
      'fragmentShader': '''
uniform float uTime;
uniform sampler2D uNoise;
uniform float uSpeed;
uniform float uAlongScale;
uniform float uAcrossScale;
uniform vec3 uLit;
uniform vec3 uFoamColor;
uniform vec3 uFog;
uniform float uFogAmount;
uniform float uSaturation;
uniform vec3 uKeyLight;
uniform vec3 uKeyColor;
varying vec3 vWorld;
varying vec4 vFlow;
varying vec4 vBase;

float field(vec2 p) {
  // Stretch the soft noise to a full 0..1 swing.
  return clamp((texture2D(uNoise, p).b - 0.5) * 1.9 + 0.5, 0.0, 1.0);
}

void main() {
  float along = vFlow.x;
  float across = vFlow.y;
  float t = uTime * uSpeed;
  // Broad sheets drift slowly, streaks at the flow's pace, fine threads
  // outrun both: parallax that reads as depth in the curtain. Each is
  // stretched hard along the flow so it reads as streaks, not blobs.
  float sheets = field(vec2(across * uAcrossScale * 0.22 + 0.13,
                            (along - t * 0.7) * uAlongScale * 0.6));
  float streaks = field(vec2(across * uAcrossScale + 0.41,
                             (along - t) * uAlongScale));
  float threads = field(vec2(across * uAcrossScale * 2.7 + 0.77,
                             (along - t * 1.35) * uAlongScale * 1.8));
  float n = sheets * 0.3 + streaks * 0.45 + threads * 0.25;

  float foam = clamp(smoothstep(0.4, 0.68, n) + vFlow.z, 0.0, 1.0);
  vec3 water = vBase.rgb * uLit;
  vec3 color = mix(water, uFoamColor, foam);
  // Shadowed folds between the sheets, sun-caught threads on top.
  color *= 0.8 + 0.32 * sheets;
  float glint = smoothstep(0.62, 0.8, threads) * smoothstep(0.45, 0.7, streaks);
  vec3 toKey = normalize(uKeyLight - vWorld);
  float sunward = 0.5 + 0.5 * max(toKey.y, 0.0);
  color += (uKeyColor * 0.35 + uFoamColor * 0.15) * glint * sunward;

  float grey = dot(color, vec3(0.3, 0.55, 0.15));
  color = grey + (color - grey) * uSaturation;

  float dist = length(cameraPosition - vWorld);
  float far = max(0.0, dist - 9.0) / 46.0;
  float haze = (1.0 - exp(-far * far * 1.6)) * uFogAmount;
  color = mix(color, uFog, haze);

  // Solid where it runs white, glassy where it's thin; thin edges tear.
  float alpha = vBase.a * mix(0.6, 1.0, foam);
  alpha *= smoothstep(0.08, 0.5, vFlow.w + (n - 0.5) * 0.9);
  gl_FragColor = vec4(color, alpha);
}
''',
      'transparent': true,
      'depthWrite': false,
      'side': three.DoubleSide,
    });
    _material = material;
    return three.Mesh(geometry, material)
      ..frustumCulled = false
      ..renderOrder = 3;
  }

  void relight(OutdoorLight light, double eyeX, double eyeY, double eyeZ) {
    final material = _material;
    if (material == null) {
      return;
    }
    final sky = _Rgb.hex(light.sky);
    final sun = _Rgb.hex(light.sun);
    // Lit flatly, as the open water's foam is: sky ambient plus some sun.
    final lit = _Rgb(
      sky.r * light.ambientStrength + sun.r * light.sunStrength * 0.7,
      sky.g * light.ambientStrength + sun.g * light.sunStrength * 0.7,
      sky.b * light.ambientStrength + sun.b * light.sunStrength * 0.7,
    );
    _lit.setValues(lit.r, lit.g, lit.b);
    _foamColor.setValues(lit.r * 0.95, lit.g * 0.95, lit.b * 0.95);
    final fog = _Rgb.hex(light.fog);
    _fog.setValues(fog.r, fog.g, fog.b);
    final key = sun.scale(light.clearness * (0.3 + 0.7 * light.daylight));
    _keyColor.setValues(key.r, key.g, key.b);
    material.uniforms['uFogAmount']['value'] = light.fogAmount;
    material.uniforms['uSaturation']['value'] = light.saturation;
  }

  void setKeyLightPosition(double x, double y, double z) {
    _keyLight.setValues(x, y, z);
  }

  void animate(double dt) {
    _time += dt;
    _material?.uniforms['uTime']['value'] = _time;
  }

  void dispose() {
    _noise?.dispose();
  }
}
