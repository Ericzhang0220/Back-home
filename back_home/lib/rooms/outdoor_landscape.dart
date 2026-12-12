import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:three_js/three_js.dart' as three;

import 'room_state.dart' show OutdoorEnvironment;

part 'outdoor_building_atlas.dart';
part 'outdoor_city.dart';
part 'outdoor_city_bridge.dart';
part 'outdoor_city_facades.dart';
part 'outdoor_falls.dart';
part 'outdoor_forest.dart';
part 'outdoor_island.dart';
part 'outdoor_kit.dart';
part 'outdoor_leaf_atlas.dart';
part 'outdoor_reflection.dart';
part 'outdoor_trees.dart';
part 'outdoor_water.dart';
part 'outdoor_waterfall.dart';

/// Lighting for the baked outdoor scene. Every outdoor surface is unlit
/// ([three.MeshBasicMaterial]) with this lighting written into its vertex
/// colours, so the landscape costs a handful of draw calls, never touches the
/// room's own lights or shadow map, and can be relit for a new time of day or
/// weather without rebuilding any geometry.
class OutdoorLight {
  const OutdoorLight({
    required this.sunX,
    required this.sunY,
    required this.sunZ,
    required this.sun,
    required this.sunStrength,
    required this.sky,
    required this.ground,
    required this.ambientStrength,
    required this.fog,
    required this.fogAmount,
    required this.shadowStrength,
    required this.saturation,
    required this.windowGlow,
    this.daylight = 1,
    this.twilight = 0,
    this.clearness = 1,
    this.zenith = 0x3F86CF,
  });

  /// Unit-ish direction pointing toward the key light (sun or moon).
  final double sunX;
  final double sunY;
  final double sunZ;
  final int sun;
  final double sunStrength;

  /// Hemisphere ambient: light from above and bounce light from below.
  final int sky;
  final int ground;
  final double ambientStrength;

  /// Aerial-perspective haze; matches the sky dome's horizon colour so the
  /// sea and far hills dissolve into the sky without a visible seam.
  final int fog;
  final double fogAmount;

  /// How dark the soft tree shadows on the ground are (0 = none).
  final double shadowStrength;

  /// 1 keeps the painted palette, lower values grey it out (rain/overcast).
  final double saturation;

  /// 0..1 strength of lit windows, street lights and neon (night).
  final double windowGlow;

  /// 0 at night, 1 in full day.
  final double daylight;

  /// 1 around sunrise and sunset.
  final double twilight;

  /// 1 under a clear sky, falling toward 0 in overcast and rain.
  final double clearness;

  /// Sky colour overhead, for reflective water.
  final int zenith;

  OutdoorLight withFogAmount(double amount) => OutdoorLight(
    sunX: sunX,
    sunY: sunY,
    sunZ: sunZ,
    sun: sun,
    sunStrength: sunStrength,
    sky: sky,
    ground: ground,
    ambientStrength: ambientStrength,
    fog: fog,
    fogAmount: amount,
    shadowStrength: shadowStrength,
    saturation: saturation,
    windowGlow: windowGlow,
    daylight: daylight,
    twilight: twilight,
    clearness: clearness,
    zenith: zenith,
  );
}

/// The scenery beyond the room's window. Each environment builds its geometry
/// once; [relight] rewrites the baked lighting for a new time of day or
/// weather, and [animate] drives anything that moves (water, cars, birds).
abstract class OutdoorScene {
  OutdoorScene._(this._wallZ);

  static OutdoorScene build(
    OutdoorEnvironment environment, {
    required double wallZ,
  }) {
    final OutdoorScene scene = switch (environment) {
      OutdoorEnvironment.island => IslandScene(wallZ: wallZ),
      OutdoorEnvironment.waterfall => _WaterfallScene(wallZ),
      OutdoorEnvironment.city => CityScene(wallZ),
      OutdoorEnvironment.forest => _ForestScene(wallZ),
    };
    return scene;
  }

  final double _wallZ;
  final three.Group group = three.Group();
  final List<_LitMesh> _meshes = [];
  final List<_FlowMesh> _flows = [];
  final List<_MirrorWater> _waters = [];
  final List<_TreeShadow> _shadows = [];
  _LitMesh? _groundMesh;
  // Leaf clusters of every tree, in one draw call.
  late final _LitMesh _leaves = _LitMesh(
    wrap: 0.4,
    indexed: true,
    cutout: _LeafAtlas.instance.createTexture(),
  );
  Float32List? _groundShadow;
  int _groundCols = 0;
  int _groundRows = 0;
  double _groundMinU = 0;
  double _groundMinV = 0;
  bool _built = false;

  // Window-centred coordinates: u runs across the view (0 = window centre),
  // v runs away from the back wall (0 = the wall, positive = outdoors).
  double _worldX(double u) => u + 1.0;
  double _worldZ(double v) => _wallZ - v;

  // Haze is measured from the window, where every outdoor view starts.
  static const double _eyeX = 1.0;
  static const double _eyeY = 2.3;
  double get _eyeZ => _wallZ + 0.6;

  /// Ground height at window-centred coordinates.
  double height(double u, double v);

  _Rgb _groundColor(double u, double v, double h, double ny);

  /// Adds everything other than the ground mesh.
  void _populate();

  /// Frees the scene's geometry and materials.
  void dispose() {
    for (final water in _waters) {
      water.dispose();
    }
    for (final flow in _flows) {
      flow.dispose();
    }
    group.dispose();
  }

  // Ground grid spacing and extent, in window-centred coordinates.
  double get _groundStep => 0.55;
  double get _groundUMin => -54;
  double get _groundUSpan => 108;
  double get _groundVMin => -4;
  double get _groundVSpan => 60;

  /// How far (in canopy heights) shadows may stretch under a low sun.
  double get _shadowReach => 1.6;

  void _ensureBuilt() {
    if (_built) {
      return;
    }
    _built = true;
    _buildGround();
    _populate();
    _addMeadowPlants();
    _addMesh(_leaves);
  }

  /// Scales the aerial haze; dense, close scenery reads better with less.
  double get _hazeScale => 1;

  void relight(OutdoorLight sceneLight) {
    _ensureBuilt();
    final light = _hazeScale == 1
        ? sceneLight
        : sceneLight.withFogAmount(sceneLight.fogAmount * _hazeScale);
    _updateGroundShadows(light);
    for (final mesh in _meshes) {
      mesh.relight(
        light,
        _eyeX,
        _eyeY,
        _eyeZ,
        shadow: identical(mesh, _groundMesh) ? _groundShadow : null,
      );
    }
    for (final flow in _flows) {
      flow.relight(light, _eyeX, _eyeY, _eyeZ);
    }
    for (final water in _waters) {
      water.relight(light);
    }
    _onRelight(light);
  }

  void _onRelight(OutdoorLight light) {}

  final Map<int, double> _cloudFloors = {};

  /// Highest point of the scenery anywhere across the view at depth [v]
  /// (window-centred, ±5 for the cloud's own depth), so a cloud drifting
  /// across at that depth never cuts into a cliff or tower.
  double cloudFloor(double v) {
    _ensureBuilt();
    return _cloudFloors.putIfAbsent(v.round(), () {
      var highest = -10.0;
      for (var dv = -5.0; dv <= 5; dv += 1) {
        for (var u = -80.0; u <= 80; u += 1.5) {
          highest = math.max(highest, height(u, v + dv));
        }
        highest = math.max(highest, _obstacleTop(v + dv));
      }
      // Tree canopy stands above the terrain itself.
      return highest + 6.5;
    });
  }

  /// Tallest built structure at depth [v]; scenery without buildings has none.
  double _obstacleTop(double v) => -10;

  /// Advances moving scenery by [dt] seconds.
  void animate(double dt) {
    for (final flow in _flows) {
      flow.animate(dt);
    }
    for (final water in _waters) {
      water.animate(dt);
    }
    _onAnimate(dt);
  }

  void _onAnimate(double dt) {}

  /// Refreshes any mirrored view of the scenery, between rendered frames.
  /// [outdoors] are the scene's other nodes that a reflection should show.
  void updateReflection(
    double dt,
    three.WebGLRenderer renderer,
    three.Scene scene,
    three.Camera camera,
    List<three.Object3D> outdoors,
  ) {
    if (camera is! three.PerspectiveCamera) {
      return;
    }
    for (final water in _waters) {
      water.updateReflection(dt, renderer, scene, camera, [
        group,
        ...outdoors,
      ], _reflectionMovers);
    }
  }

  /// Things that move too quickly to leave in a mirror image that only
  /// refreshes now and then.
  List<three.Object3D> get _reflectionMovers => const [];

  /// Where the sun or moon currently hangs, for highlights that track it.
  void setKeyLightPosition(double x, double y, double z) {
    for (final water in _waters) {
      water.setKeyLightPosition(x, y, z);
    }
    for (final flow in _flows) {
      flow.setKeyLightPosition(x, y, z);
    }
  }

  /// Small ground-cover plants share one mesh across the sunlit lawn.
  void _addMeadowPlants() {
    final mesh = _LitMesh(wrap: 0.5);
    final random = math.Random(0xF10A);
    const green = _Rgb.hex(0x4C7935);
    const petals = [
      _Rgb.hex(0xF3DE87),
      _Rgb.hex(0xEDE8D8),
      _Rgb.hex(0xBAA5CD),
      _Rgb.hex(0xDDA1AC),
    ];
    for (var i = 0; i < 650; i++) {
      final u = (random.nextDouble() - 0.5) * 32;
      final v = 1.4 + random.nextDouble() * 7;
      final y = height(u, v);
      final slope =
          math.max(
            (height(u + 0.2, v) - y).abs(),
            (height(u, v + 0.2) - y).abs(),
          ) /
          0.2;
      if (y < -2.8 || slope > 0.65) continue;
      if (this is CityScene &&
          (this as CityScene)._road.distanceTo(u, v) < 2.4) {
        continue;
      }
      final x = _worldX(u);
      final z = _worldZ(v);
      final h = 0.1 + random.nextDouble() * 0.18;
      for (var blade = 0; blade < 3; blade++) {
        final angle = random.nextDouble() * math.pi * 2;
        final dx = math.cos(angle) * 0.025;
        final dz = math.sin(angle) * 0.025;
        _addQuad(
          mesh,
          (x - dx, y + 0.01, z - dz),
          (x + dx, y + 0.01, z + dz),
          (x + dx * 2, y + h, z + dz * 2),
          (x + dx * 1.7, y + h * 1.1, z + dz * 1.7),
          green,
          doubleSided: true,
        );
      }
      if (i % 3 != 0) continue;
      final flowerY = y + h;
      final tone = petals[random.nextInt(petals.length)];
      for (var petal = 0; petal < 5; petal++) {
        final angle = petal / 5 * math.pi * 2;
        final dx = math.cos(angle) * 0.075;
        final dz = math.sin(angle) * 0.075;
        _addQuad(
          mesh,
          (x, flowerY, z),
          (x + dx - dz * 0.4, flowerY + 0.02, z + dz + dx * 0.4),
          (x + dx * 1.3, flowerY + 0.035, z + dz * 1.3),
          (x + dx + dz * 0.4, flowerY + 0.02, z + dz - dx * 0.4),
          tone,
          doubleSided: true,
        );
      }
    }
    _addMesh(mesh);
  }

  void _addMesh(_LitMesh mesh) {
    if (mesh.count == 0) {
      return;
    }
    _meshes.add(mesh);
    group.add(mesh.createMesh());
  }

  void _addWater(_MirrorWater water) {
    if (water.count == 0) {
      return;
    }
    _waters.add(water);
    group.add(water.createMesh());
  }

  void _addFlow(_FlowMesh flow) {
    if (flow.count == 0) {
      return;
    }
    _flows.add(flow);
    group.add(flow.createMesh());
  }

  // --- Ground ------------------------------------------------------------------

  void _buildGround() {
    _groundMinU = _groundUMin;
    _groundMinV = _groundVMin;
    _groundCols = (_groundUSpan / _groundStep).round() + 1;
    _groundRows = (_groundVSpan / _groundStep).round() + 1;
    final mesh = _LitMesh(wrap: 0.1, indexed: true, ground: true);
    final heights = Float64List(_groundCols * _groundRows);
    for (var row = 0; row < _groundRows; row += 1) {
      for (var col = 0; col < _groundCols; col += 1) {
        heights[row * _groundCols + col] = height(
          _groundMinU + col * _groundStep,
          _groundMinV + row * _groundStep,
        );
      }
    }
    double heightAt(int col, int row) =>
        heights[row.clamp(0, _groundRows - 1) * _groundCols +
            col.clamp(0, _groundCols - 1)];

    for (var row = 0; row < _groundRows; row += 1) {
      for (var col = 0; col < _groundCols; col += 1) {
        final u = _groundMinU + col * _groundStep;
        final v = _groundMinV + row * _groundStep;
        final h = heightAt(col, row);
        // Central differences. +v is world -z, hence the flipped z term.
        final dhdu =
            (heightAt(col + 1, row) - heightAt(col - 1, row)) /
            (2 * _groundStep);
        final dhdv =
            (heightAt(col, row + 1) - heightAt(col, row - 1)) /
            (2 * _groundStep);
        var nx = -dhdu;
        var ny = 1.0;
        var nz = dhdv;
        final len = math.sqrt(nx * nx + ny * ny + nz * nz);
        nx /= len;
        ny /= len;
        nz /= len;
        final color = _groundColor(u, v, h, ny);
        // Painterly grain so close ground doesn't read as a smooth gradient.
        final grain = _hash2(col, row + 31);
        mesh.vertex(
          _worldX(u),
          h,
          _worldZ(v),
          nx,
          ny,
          nz,
          color.scale(0.9 + grain * 0.18),
          ao: 1,
        );
      }
    }
    for (var row = 0; row < _groundRows - 1; row += 1) {
      for (var col = 0; col < _groundCols - 1; col += 1) {
        final a = row * _groundCols + col;
        final b = a + 1;
        final c = a + _groundCols;
        final d = c + 1;
        // Wound for an upward-facing surface (v grows toward world -z).
        mesh.indices!.addAll([a, b, c, b, d, c]);
      }
    }
    _groundShadow = Float32List(_groundCols * _groundRows)
      ..fillRange(0, _groundCols * _groundRows, 1);
    _groundMesh = mesh;
    _addMesh(mesh);
  }

  void _updateGroundShadows(OutdoorLight light) {
    final shadow = _groundShadow;
    if (shadow == null) {
      return;
    }
    shadow.fillRange(0, shadow.length, 1);
    if (light.shadowStrength <= 0) {
      return;
    }
    // Shadows stretch away from a low sun, within the scene's reach.
    final reach = _shadowReach;
    final elevation = math.max(light.sunY, 0.6 / reach);
    final offsetX = (-light.sunX / elevation).clamp(-reach, reach);
    final offsetZ = (-light.sunZ / elevation).clamp(-reach, reach);
    for (final tree in _shadows) {
      // Keep a small contact shadow under the trunk even at low sun.
      _stampShadow(
        shadow,
        tree.x,
        tree.z,
        (tree.radius * 0.42).clamp(0.55, 1.05),
        light.shadowStrength,
      );
      final stretch = math.sqrt(offsetX * offsetX + offsetZ * offsetZ);
      // Long shadows are cast as a row of soft discs along the sun line.
      final steps = math.max(1, (stretch * 1.2).ceil());
      for (var step = 1; step <= steps; step += 1) {
        final t = step / steps;
        final cx = tree.x + offsetX * tree.height * 0.55 * t;
        final cz = tree.z + offsetZ * tree.height * 0.55 * t;
        final r = tree.radius * (0.75 + 0.25 * t);
        _stampShadow(shadow, cx, cz, r, light.shadowStrength);
      }
    }
  }

  void _stampShadow(
    Float32List shadow,
    double cx,
    double cz,
    double r,
    double strength,
  ) {
    final cu = cx - 1.0;
    final cv = _wallZ - cz;
    final minCol = ((cu - r - _groundMinU) / _groundStep).floor();
    final maxCol = ((cu + r - _groundMinU) / _groundStep).ceil();
    final minRow = ((cv - r - _groundMinV) / _groundStep).floor();
    final maxRow = ((cv + r - _groundMinV) / _groundStep).ceil();
    for (
      var row = math.max(0, minRow);
      row <= math.min(_groundRows - 1, maxRow);
      row += 1
    ) {
      for (
        var col = math.max(0, minCol);
        col <= math.min(_groundCols - 1, maxCol);
        col += 1
      ) {
        final du = _groundMinU + col * _groundStep - cu;
        final dv = _groundMinV + row * _groundStep - cv;
        final d = math.sqrt(du * du + dv * dv) / r;
        if (d >= 1) {
          continue;
        }
        final amount = strength * _smoothstep(1, 0.35, d);
        final index = row * _groundCols + col;
        shadow[index] = math.min(shadow[index], 1 - amount);
      }
    }
  }

  // --- Rocks and primitives ------------------------------------------------------

  void _addRock(
    _LitMesh mesh,
    List<double> unit,
    math.Random random,
    double x,
    double y,
    double z,
    double size,
    _Rgb color, {
    _Rgb? moss,
  }) {
    final sx = size * (1.05 + random.nextDouble() * 0.45);
    final sy = size * (0.5 + random.nextDouble() * 0.35);
    final sz = size * (0.75 + random.nextDouble() * 0.3);
    final yaw = random.nextDouble() * math.pi;
    final c = math.cos(yaw);
    final s = math.sin(yaw);
    final stoneColor = color.scale(0.94 + random.nextDouble() * 0.08);
    // A small, continuous bulge gives each ellipsoid a weathered outline.
    // Shared vertices retain the same position and shading across triangles.
    final bulge = (random.nextDouble() - 0.5) * 0.12;
    for (var i = 0; i < unit.length; i += 3) {
      final ux = unit[i];
      final uy = unit[i + 1];
      final uz = unit[i + 2];
      final radius = 1 + bulge * uy;
      final lx = ux * sx * radius;
      final lz = uz * sz * radius;
      // Surface normal for the smooth radial bulge, then inverse-scale it
      // into the ellipsoid before applying the stone's orientation.
      final radialNormal = radius + bulge * uy;
      final nx = radialNormal * ux / sx;
      final ny = (radialNormal * uy - bulge) / sy;
      final nz = radialNormal * uz / sz;
      final length = math.sqrt(nx * nx + ny * ny + nz * nz);
      final normalY = ny / length;
      final surfaceColor = moss != null && normalY > 0.45
          ? _Rgb.lerp(stoneColor, moss, (normalY - 0.45) * 1.6)
          : stoneColor;
      mesh.vertex(
        x + lx * c - lz * s,
        y + uy * sy * radius,
        z + lx * s + lz * c,
        (nx * c - nz * s) / length,
        normalY,
        (nx * s + nz * c) / length,
        surfaceColor,
        ao: 0.7 + 0.3 * (uy * 0.5 + 0.5),
      );
    }
  }

  void _addPrism(
    _LitMesh mesh,
    double x,
    double baseY,
    double z, {
    required double bottomRadius,
    required double topRadius,
    required double height,
    required int sides,
    required _Rgb color,
    _Rgb? emissive,
  }) {
    for (var s = 0; s < sides; s += 1) {
      final a0 = s / sides * math.pi * 2;
      final a1 = (s + 1) / sides * math.pi * 2;
      final b0 = (
        x + math.cos(a0) * bottomRadius,
        baseY,
        z + math.sin(a0) * bottomRadius,
      );
      final b1 = (
        x + math.cos(a1) * bottomRadius,
        baseY,
        z + math.sin(a1) * bottomRadius,
      );
      final t0 = (
        x + math.cos(a0) * topRadius,
        baseY + height,
        z + math.sin(a0) * topRadius,
      );
      final t1 = (
        x + math.cos(a1) * topRadius,
        baseY + height,
        z + math.sin(a1) * topRadius,
      );
      _addQuad(
        mesh,
        b1,
        b0,
        t0,
        t1,
        color.scale(0.94 + (s % 3) * 0.04),
        emissive: emissive,
      );
    }
    // Flat cap.
    final center = (x, baseY + height, z);
    for (var s = 0; s < sides; s += 1) {
      final a0 = s / sides * math.pi * 2;
      final a1 = (s + 1) / sides * math.pi * 2;
      _addTriangle(
        mesh,
        center,
        (
          x + math.cos(a1) * topRadius,
          baseY + height,
          z + math.sin(a1) * topRadius,
        ),
        (
          x + math.cos(a0) * topRadius,
          baseY + height,
          z + math.sin(a0) * topRadius,
        ),
        color,
        emissive: emissive,
      );
    }
  }

  void _addBox(
    _LitMesh mesh,
    double x,
    double y,
    double z, {
    required double width,
    required double height,
    required double depth,
    double yaw = 0,
    required _Rgb color,
    _Rgb? emissive,
    bool back = true,
  }) {
    final c = math.cos(yaw);
    final s = math.sin(yaw);
    final hw = width / 2;
    final hh = height / 2;
    final hd = depth / 2;
    (double, double, double) p(double lx, double ly, double lz) =>
        (x + lx * c + lz * s, y + ly, z - lx * s + lz * c);
    final corners = [
      p(-hw, -hh, -hd),
      p(hw, -hh, -hd),
      p(hw, hh, -hd),
      p(-hw, hh, -hd),
      p(-hw, -hh, hd),
      p(hw, -hh, hd),
      p(hw, hh, hd),
      p(-hw, hh, hd),
    ];
    void face(int a, int b, int cc, int d) => _addQuad(
      mesh,
      corners[a],
      corners[b],
      corners[cc],
      corners[d],
      color,
      emissive: emissive,
    );
    face(4, 5, 6, 7); // +z
    if (back) {
      face(1, 0, 3, 2); // -z
    }
    face(5, 1, 2, 6); // +x
    face(0, 4, 7, 3); // -x
    face(7, 6, 2, 3); // top
  }

  /// A thin square beam between two points: cables, struts, bridge legs.
  void _addBeam(
    _LitMesh mesh,
    (double, double, double) from,
    (double, double, double) to,
    double thickness,
    _Rgb color, {
    _Rgb? emissive,
  }) {
    var dx = to.$1 - from.$1;
    var dy = to.$2 - from.$2;
    var dz = to.$3 - from.$3;
    final length = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (length == 0) {
      return;
    }
    dx /= length;
    dy /= length;
    dz /= length;
    // Any axis not parallel to the beam gives two perpendiculars.
    final (ax, ay, az) = dy.abs() < 0.9 ? (0.0, 1.0, 0.0) : (1.0, 0.0, 0.0);
    var px = dy * az - dz * ay;
    var py = dz * ax - dx * az;
    var pz = dx * ay - dy * ax;
    final pl = math.sqrt(px * px + py * py + pz * pz);
    px = px / pl * thickness / 2;
    py = py / pl * thickness / 2;
    pz = pz / pl * thickness / 2;
    final qx = (dy * pz - dz * py);
    final qy = (dz * px - dx * pz);
    final qz = (dx * py - dy * px);
    (double, double, double) corner(
      (double, double, double) o,
      double sp,
      double sq,
    ) => (
      o.$1 + px * sp + qx * sq,
      o.$2 + py * sp + qy * sq,
      o.$3 + pz * sp + qz * sq,
    );
    const signs = [(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)];
    for (var i = 0; i < 4; i += 1) {
      final a = signs[i];
      final b = signs[(i + 1) % 4];
      _addQuad(
        mesh,
        corner(from, a.$1, a.$2),
        corner(from, b.$1, b.$2),
        corner(to, b.$1, b.$2),
        corner(to, a.$1, a.$2),
        color,
        emissive: emissive,
        doubleSided: true,
      );
    }
  }

  void _addQuad(
    _LitMesh mesh,
    (double, double, double) a,
    (double, double, double) b,
    (double, double, double) c,
    (double, double, double) d,
    _Rgb color, {
    _Rgb? emissive,
    bool doubleSided = false,
  }) {
    _addTriangle(mesh, a, b, c, color, emissive: emissive);
    _addTriangle(mesh, a, c, d, color, emissive: emissive);
    if (doubleSided) {
      _addTriangle(mesh, a, c, b, color, emissive: emissive);
      _addTriangle(mesh, a, d, c, color, emissive: emissive);
    }
  }

  void _addTriangle(
    _LitMesh mesh,
    (double, double, double) a,
    (double, double, double) b,
    (double, double, double) c,
    _Rgb color, {
    _Rgb? emissive,
  }) {
    final n = _faceNormal([
      a.$1,
      a.$2,
      a.$3,
      b.$1,
      b.$2,
      b.$3,
      c.$1,
      c.$2,
      c.$3,
    ]);
    for (final p in [a, b, c]) {
      mesh.vertex(
        p.$1,
        p.$2,
        p.$3,
        n.$1,
        n.$2,
        n.$3,
        color,
        ao: 1,
        emissive: emissive,
      );
    }
  }
}

/// A puffy cumulus with a flat, shaded base and a sunlit crown.
three.Mesh buildOutdoorCloud({
  required int variant,
  required double scale,
  required int color,
  required int shadowColor,
  required double opacity,
}) {
  final random = math.Random(0xC10D5 + variant * 977);
  final unit = _unitIcosahedron(1);
  final positions = <double>[];
  final colors = <double>[];
  final top = _Rgb.hex(color);
  final base = _Rgb.hex(shadowColor);
  final highlight = _Rgb.lerp(top, const _Rgb.hex(0xFFFFFF), 0.5);
  final floor = -0.35 * scale;
  final lobes = 7 + random.nextInt(4);
  final width = (3.2 + random.nextDouble() * 1.6) * scale;
  for (var i = 0; i < lobes; i += 1) {
    final t = lobes == 1 ? 0.5 : i / (lobes - 1);
    final center = (1 - (2 * t - 1).abs());
    final r = scale * (0.55 + center * 0.75 + random.nextDouble() * 0.25);
    final cx = (t - 0.5) * width + (random.nextDouble() - 0.5) * 0.3 * scale;
    final cy = floor + r * (0.45 + random.nextDouble() * 0.35);
    final cz = (random.nextDouble() - 0.5) * 1.0 * scale;
    for (var k = 0; k < unit.length; k += 3) {
      final ux = unit[k];
      final uy = unit[k + 1];
      final uz = unit[k + 2];
      final y = math.max(cy + uy * r, floor);
      positions.addAll([cx + ux * r * 1.15, y, cz + uz * r]);
      final heightT = ((y - floor) / (scale * 2.2)).clamp(0.0, 1.0);
      // Lit from above and slightly toward the viewer.
      final facing = (uy * 0.7 + uz * 0.3 + 0.2).clamp(0.0, 1.0);
      final shade = (heightT * 0.65 + facing * 0.45).clamp(0.0, 1.0);
      final c = shade > 0.75
          ? _Rgb.lerp(top, highlight, (shade - 0.75) / 0.25)
          : _Rgb.lerp(base, top, shade / 0.75);
      colors.addAll([srgbToLinear(c.r), srgbToLinear(c.g), srgbToLinear(c.b)]);
    }
  }
  final geometry = three.BufferGeometry()
    ..setAttributeFromString(
      'position',
      three.Float32BufferAttribute.fromList(positions, 3),
    )
    ..setAttributeFromString(
      'color',
      three.Float32BufferAttribute.fromList(colors, 3),
    );
  return three.Mesh(
    geometry,
    three.MeshBasicMaterial.fromMap({
      'color': 0xFFFFFF,
      'vertexColors': true,
      if (opacity < 1.0) 'transparent': true,
      if (opacity < 1.0) 'opacity': opacity,
      if (opacity < 1.0) 'depthWrite': false,
    }),
  );
}

/// Vertex colours are treated as linear and encoded to sRGB on output, so
/// palette (sRGB) values are decoded first to keep their intended saturation.
double srgbToLinear(double value) {
  final v = value.clamp(0.0, 1.0);
  return v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}
