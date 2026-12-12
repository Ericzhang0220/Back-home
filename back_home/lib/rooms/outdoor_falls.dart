part of 'outdoor_landscape.dart';

/// Moving water and spray share a draw call. Sheets carry the distance
/// along and across the flow. Spray carries height above impact and lateral
/// distance instead, so the foam can rise independently of the water.
class _FlowMesh {
  _FlowMesh({required this.speed});

  final double speed;
  final _spray = <double>[];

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
    at, {
    bool spray = false,
  }) {
    final start = count;
    for (var row = 0; row < rows; row += 1) {
      for (var col = 0; col < cols; col += 1) {
        final p = at(row / (rows - 1), col / (cols - 1));
        _positions.addAll([p.x, p.y, p.z]);
        _spray.add(spray ? 1 : 0);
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
        'aSpray',
        three.Float32BufferAttribute.fromList(_spray, 1),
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
        'uLit': <String, dynamic>{'value': _lit},
        'uFoamColor': <String, dynamic>{'value': _foamColor},
        'uFog': <String, dynamic>{'value': _fog},
        'uFogAmount': <String, dynamic>{'value': 0.0},
        'uSaturation': <String, dynamic>{'value': 1.0},
        'uKeyLight': <String, dynamic>{'value': _keyLight},
        'uKeyColor': <String, dynamic>{'value': _keyColor},
      },
      'vertexShader': '''
attribute float aSpray;
attribute vec4 aFlow;
attribute vec4 aBase;
varying vec3 vWorld;
varying float vSpray;
varying vec4 vFlow;
varying vec4 vBase;
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vWorld = world.xyz;
  vSpray = aSpray;
  vFlow = aFlow;
  vBase = aBase;
  gl_Position = projectionMatrix * viewMatrix * world;
}
''',
      'fragmentShader': '''
uniform float uTime;
uniform sampler2D uNoise;
uniform float uSpeed;
uniform vec3 uLit;
uniform vec3 uFoamColor;
uniform vec3 uFog;
uniform float uFogAmount;
uniform float uSaturation;
uniform vec3 uKeyLight;
uniform vec3 uKeyColor;
varying vec3 vWorld;
varying float vSpray;
varying vec4 vFlow;
varying vec4 vBase;

// B is the smooth component of the pool wave texture. RG contain
// shorter, independent ripples which break up the edges of the foam.
void main() {
  float t = uTime * uSpeed;
  vec3 color;
  float alpha;
  if (vSpray > 0.5) {
    float h = vFlow.x;
    vec2 p = vec2(vFlow.y, h - t * 0.56);
    vec3 curl = texture2D(uNoise, p * 0.48).rgb - 0.5;
    vec2 q = p * 1.7 + curl.rg * 0.32;
    vec3 bubbles = texture2D(uNoise, q).rgb - 0.5;
    float flecks = texture2D(uNoise, q * 2.37 + vec2(0.0, t * 0.43)).r;
    float density = curl.b * 0.47 + bubbles.b * 0.42 +
                    bubbles.g * 0.52 + flecks * 0.55;
    float cutoff = 0.63 - vFlow.w * 0.7;
    alpha = vBase.a * smoothstep(cutoff - 0.06, cutoff + 0.05, density);
    color = uFoamColor * (0.97 + density * 0.22);
  } else {
    // Bend the current at two scales. The broad folds carry the colour,
    // with only a fraction of the fine detail catching direct light.
    vec2 p = vFlow.yx;
    vec3 folds = texture2D(uNoise, p * vec2(0.19, 0.14)
                            - vec2(0.0, t * 0.10)).rgb - 0.5;
    vec2 q = vec2(p.x + folds.b * 0.24, p.y - t);
    vec3 eddy = texture2D(uNoise, q * vec2(0.61, 0.31)).rgb - 0.5;
    vec3 fine = texture2D(uNoise, q * vec2(1.84, 0.65)
                         + eddy.rg * 0.085 + vec2(0.0, -t * 0.08)).rgb - 0.5;
    float n = 0.5 + folds.b * 0.54 + eddy.b * 0.53 + fine.b * 0.37
                  + fine.r * 0.28;
    float foam = clamp(smoothstep(0.29, 0.85, n) * 0.66 + vFlow.z, 0.0, 1.0);
    color = mix(vBase.rgb * uLit, uFoamColor, foam);
    float sunward = max(normalize(uKeyLight - vWorld).y, 0.0);
    color += uKeyColor * sunward * 0.15 * smoothstep(0.64, 0.87, n);
    alpha = vBase.a * (0.93 + foam * 0.07) *
            smoothstep(0.08, 0.55, vFlow.w + (n - 0.5) * 0.78);
  }
  float grey = dot(color, vec3(0.3, 0.55, 0.15));
  color = grey + (color - grey) * uSaturation;

  float dist = length(cameraPosition - vWorld);
  float far = max(0.0, dist - 9.0) / 46.0;
  float haze = (1.0 - exp(-far * far * 1.6)) * uFogAmount;
  color = mix(color, uFog, haze);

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
    _foamColor.setValues(lit.r * 0.92, lit.g * 0.99, lit.b * 1.09);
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
