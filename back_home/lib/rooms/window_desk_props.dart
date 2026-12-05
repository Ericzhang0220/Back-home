import 'dart:math' as math;

import 'package:flutter/material.dart' show Color;
import 'package:three_js/three_js.dart' as three;

/// The still life on the window seat: books against a bookend, a jar candle,
/// a succulent, a framed photo, a pen cup, a retro radio, an open laptop, a
/// notebook and a mug.
///
/// Every prop is built from many small parts but merged into one vertex-coloured
/// mesh (plus one unlit mesh for anything that glows), so the extra detail
/// costs a handful of draw calls rather than hundreds.
///
/// Local frame: y = 0 is the seat's top face, z = 0 is the line the props
/// used to sit on, -z points at the window glass and +z into the room. The
/// window's bottom rail sits at about z = -0.13, so nothing goes behind that.
class WindowDeskProps {
  WindowDeskProps._(this.root, this.radio);

  /// Everything; add it to the scene at the seat top.
  final three.Group root;

  /// The radio alone, so its tap can open the music picker.
  final three.Object3D radio;
}

WindowDeskProps buildWindowDeskProps() {
  final root = three.Group();
  root.add(_books()..position.setValues(-1.04, 0, 0.02));
  root.add(_jarCandle()..position.setValues(-0.4, 0, 0.16));
  root.add(_succulent()..position.setValues(-0.08, 0, 0.0));
  root.add(
    _photoFrame()
      ..position.setValues(0.34, 0, -0.02)
      ..rotation.y = 0.22,
  );
  root.add(_penCup()..position.setValues(0.78, 0, 0.08));
  final radio = _radio()..position.setValues(1.5, 0, 0);
  root.add(radio);
  root.add(
    _notebook()
      ..position.setValues(2.02, 0, 0.42)
      ..rotation.y = 0.2,
  );
  root.add(
    _laptop()
      ..position.setValues(2.62, 0, 0.04)
      ..rotation.y = -0.1,
  );
  root.add(_mug()..position.setValues(3.18, 0, 0.2));
  return WindowDeskProps._(root, radio);
}

// ---------------------------------------------------------------------------
// Props

three.Group _books() {
  final b = _PropBuilder();
  const books = [
    (w: 0.075, h: 0.44, d: 0.3, color: 0xFF8E9F8C, band: 0xFFE4D9C3),
    (w: 0.095, h: 0.48, d: 0.32, color: 0xFFB8735E, band: 0xFFE9CFA0),
    (w: 0.06, h: 0.4, d: 0.27, color: 0xFFDCCFB8, band: 0xFF7D6A5B),
    (w: 0.085, h: 0.46, d: 0.31, color: 0xFF5F7488, band: 0xFFD9C48F),
    (w: 0.07, h: 0.42, d: 0.29, color: 0xFFC9A55A, band: 0xFF5C4337),
    (w: 0.08, h: 0.38, d: 0.28, color: 0xFFC79A9A, band: 0xFFF1E6D6),
  ];
  var x = -0.27;
  for (var i = 0; i < books.length; i += 1) {
    final book = books[i];
    final last = i == books.length - 1;
    // The last book leans on its neighbour; pivot it on its bottom edge.
    // The last book leans back onto its neighbour: its top corner rests on
    // the previous spine, so its foot sits out by height * sin(tilt).
    final tilt = last ? 0.26 : (i.isEven ? 0.0 : -0.012);
    final cx =
        x + book.w / 2 * math.cos(tilt) + (last ? book.h * math.sin(tilt) : 0);
    _addBook(
      b,
      width: book.w,
      height: book.h,
      depth: book.d,
      cover: Color(book.color),
      band: Color(book.band),
      x: cx,
      z: (0.32 - book.d) / 2,
      tiltZ: tilt,
    );
    x += book.w + 0.006;
  }
  // Bookend: a dark steel L, its foot under the first book.
  const steel = Color(0xFF3B3633);
  b.box(0.015, 0.3, 0.2, steel, x: -0.285, y: 0.15, z: 0.02);
  b.box(0.12, 0.008, 0.2, steel, x: -0.23, y: 0.004, z: 0.02);
  return _group([b]);
}

/// Upright book with its spine facing the room: two boards, a page block
/// you can see from above, and spine bands with a title label.
void _addBook(
  _PropBuilder b, {
  required double width,
  required double height,
  required double depth,
  required Color cover,
  required Color band,
  required double x,
  required double z,
  required double tiltZ,
}) {
  final pivot = three.Object3D()
    // Lifted so the low corner of a tilted book stays on the seat.
    ..position.setValues(x, width / 2 * math.sin(tiltZ.abs()), z)
    ..rotation.z = tiltZ;
  pivot.updateMatrix();
  final parent = pivot.matrix;
  const board = 0.008;
  const pages = Color(0xFFF3EBDD);
  // Boards.
  for (final side in const [-1, 1]) {
    b.box(
      board,
      height,
      depth,
      cover,
      x: side * (width / 2 - board / 2),
      y: height / 2,
      parent: parent,
    );
  }
  // Rounded spine.
  b.roundedBox(
    width,
    height,
    0.02,
    0.008,
    cover,
    y: height / 2,
    z: depth / 2 - 0.01,
    parent: parent,
  );
  // Page block, a touch shy of the boards on top and at the fore-edge.
  b.box(
    width - board * 2,
    height - 0.016,
    depth - 0.025,
    pages,
    y: height / 2,
    z: -0.0045,
    parent: parent,
  );
  // Fine page lines on the top edge.
  for (var k = 1; k < 4; k += 1) {
    b.box(
      0.0015,
      0.002,
      depth - 0.03,
      const Color(0xFFD9CDB9),
      x: -width / 2 + board + (width - board * 2) * k / 4,
      y: height - 0.007,
      z: -0.006,
      parent: parent,
    );
  }
  // Spine bands and a title label.
  for (final y in [height * 0.1, height * 0.88]) {
    b.box(
      width + 0.002,
      0.012,
      0.004,
      band,
      y: y,
      z: depth / 2 + 0.001,
      parent: parent,
    );
  }
  b.box(
    width * 0.6,
    height * 0.24,
    0.003,
    band,
    y: height * 0.6,
    z: depth / 2 + 0.001,
    parent: parent,
  );
}

three.Group _jarCandle() {
  final b = _PropBuilder();
  final glow = _PropBuilder(unlit: true);
  final glass = _PropBuilder(glass: true);
  // Cork coaster.
  b.cylinder(0.1, 0.1, 0.012, const Color(0xFFB08F68), y: 0.006, segments: 24);
  // Wax.
  b.cylinder(
    0.064,
    0.064,
    0.085,
    const Color(0xFFF1E4CF),
    y: 0.012 + 0.0425,
    segments: 20,
  );
  // Melt pool and wick.
  b.cylinder(
    0.03,
    0.03,
    0.002,
    const Color(0xFFE8D2AE),
    y: 0.098,
    segments: 16,
  );
  b.cylinder(
    0.003,
    0.003,
    0.025,
    const Color(0xFF2A2320),
    y: 0.11,
    segments: 5,
  );
  // Glass jar with a rolled lip.
  glass.lathe(
    [
      (0.0, 0.012),
      (0.068, 0.012),
      (0.072, 0.02),
      (0.072, 0.13),
      (0.069, 0.136),
    ],
    const Color(0xFFD7E6E8),
    segments: 28,
  );
  b.torus(0.07, 0.004, const Color(0xFFCFE0E2), y: 0.134, rx: math.pi / 2);
  // Label band.
  b.cylinder(
    0.0735,
    0.0735,
    0.04,
    const Color(0xFF7D8C72),
    y: 0.06,
    segments: 28,
    openEnded: true,
  );
  // Flame: a bright core inside a warm outer teardrop.
  glow.sphere(0.012, const Color(0xFFFFB347), y: 0.135, sy: 2.1);
  glow.sphere(0.006, const Color(0xFFFFF3C4), y: 0.13, sy: 1.8);
  return _group([b, glass, glow]);
}

three.Group _succulent() {
  final b = _PropBuilder();
  const clay = Color(0xFFC0714F);
  // Terracotta pot with a thick rim and a saucer.
  b.cylinder(
    0.105,
    0.1,
    0.018,
    const Color(0xFFB4664A),
    y: 0.009,
    segments: 24,
  );
  b.lathe(
    [
      (0.0, 0.018),
      (0.068, 0.018),
      (0.085, 0.13),
      (0.095, 0.13),
      (0.096, 0.165),
      (0.08, 0.166),
    ],
    clay,
    segments: 24,
  );
  b.cylinder(0.08, 0.08, 0.01, const Color(0xFF4A3528), y: 0.155, segments: 20);
  // A rosette: three rings of plump leaves, smaller and steeper inward.
  const leafColors = [Color(0xFF7FA37A), Color(0xFF93B48C), Color(0xFFA9C4A0)];
  const rings = [
    (count: 9, length: 0.07, radius: 0.045, lift: 0.4, size: 0.026),
    (count: 7, length: 0.055, radius: 0.025, lift: 0.75, size: 0.022),
    (count: 5, length: 0.038, radius: 0.01, lift: 1.1, size: 0.018),
  ];
  for (var r = 0; r < rings.length; r += 1) {
    final ring = rings[r];
    for (var i = 0; i < ring.count; i += 1) {
      final a = (i + r * 0.5) / ring.count * math.pi * 2;
      final reach = ring.radius + ring.length * math.cos(ring.lift) * 0.5;
      b.sphere(
        ring.size,
        leafColors[r],
        x: math.cos(a) * reach,
        y: 0.165 + ring.length * math.sin(ring.lift) * 0.5,
        z: math.sin(a) * reach,
        sx: ring.length / ring.size / 2,
        sy: 0.55,
        sz: 0.7,
        ry: -a,
        rz: ring.lift,
      );
    }
    // Rosy tips on the outer ring.
    if (r == 0) {
      for (var i = 0; i < ring.count; i += 1) {
        final a = i / ring.count * math.pi * 2;
        final reach = ring.radius + ring.length * math.cos(ring.lift);
        b.sphere(
          0.007,
          const Color(0xFFC98C83),
          x: math.cos(a) * reach,
          y: 0.165 + ring.length * math.sin(ring.lift),
          z: math.sin(a) * reach,
        );
      }
    }
  }
  return _group([b]);
}

three.Group _photoFrame() {
  final b = _PropBuilder();
  const w = 0.34, h = 0.44, rail = 0.035, t = 0.025;
  const wood = Color(0xFF8A6A52);
  // Leaned back on a strut; pivot at the bottom front edge.
  final pivot = three.Object3D()..rotation.x = -0.14;
  pivot.updateMatrix();
  final m = pivot.matrix;
  // Frame rails with a raised inner lip.
  for (final y in [rail / 2, h - rail / 2]) {
    b.roundedBox(w, rail, t, 0.006, wood, y: y, parent: m);
  }
  for (final x in [-w / 2 + rail / 2, w / 2 - rail / 2]) {
    b.roundedBox(
      rail,
      h - rail * 2 + 0.002,
      t,
      0.006,
      wood,
      x: x,
      y: h / 2,
      parent: m,
    );
  }
  // Mat and backing.
  b.box(
    w - rail * 2,
    h - rail * 2,
    0.008,
    const Color(0xFFF2EADB),
    y: h / 2,
    z: -0.004,
    parent: m,
  );
  b.box(
    w - 0.01,
    h - 0.01,
    0.006,
    const Color(0xFF6E5442),
    y: h / 2,
    z: -t / 2,
    parent: m,
  );
  // The photo: hills over a lake at sunset. Layers step toward the viewer:
  // sky, then the hills as diamonds, then the water hiding their lower half.
  const pw = 0.2, ph = 0.27, py = h / 2 + 0.01;
  const front = 0.002;
  const horizon = py - 0.025;
  const photoTop = py + ph / 2, photoBottom = py - ph / 2;
  void band(double top, double bottom, Color color, double z) => b.box(
    pw,
    top - bottom,
    0.001,
    color,
    y: (top + bottom) / 2,
    z: z,
    parent: m,
  );
  band(photoTop, py + 0.05, const Color(0xFFF2C9A0), front);
  band(py + 0.05, horizon, const Color(0xFFE7A98E), front);
  b.cylinder(
    0.022,
    0.022,
    0.001,
    const Color(0xFFFFE7B8),
    x: 0.045,
    y: py + 0.035,
    z: front + 0.001,
    rx: math.pi / 2,
    segments: 20,
    parent: m,
  );
  for (final hill in const [
    (x: -0.035, size: 0.085, color: Color(0xFF5E7B5C)),
    (x: 0.045, size: 0.065, color: Color(0xFF486649)),
  ]) {
    b.box(
      hill.size,
      hill.size,
      0.001,
      hill.color,
      x: hill.x,
      y: horizon,
      z: front + 0.002,
      rz: math.pi / 4,
      parent: m,
    );
  }
  band(horizon, horizon - 0.03, const Color(0xFF9DB6C6), front + 0.003);
  band(horizon - 0.03, photoBottom, const Color(0xFF6D8FA6), front + 0.003);
  // The mat's inner rim, over the photo's edges.
  const mat = Color(0xFFF2EADB);
  for (final y in [photoBottom - 0.004, photoTop + 0.004]) {
    b.box(pw + 0.04, 0.012, 0.002, mat, y: y, z: front + 0.004, parent: m);
  }
  for (final x in [-pw / 2 - 0.004, pw / 2 + 0.004]) {
    b.box(
      0.012,
      ph + 0.02,
      0.002,
      mat,
      x: x,
      y: py,
      z: front + 0.004,
      parent: m,
    );
  }
  // Strut: from the back of the frame near the top down to the seat behind.
  // The frame's back face at height 0.26 sits about 0.055 behind the pivot.
  b.box(
    0.03,
    0.277,
    0.01,
    const Color(0xFF6E5442),
    y: 0.13,
    z: -0.105,
    rx: 0.35,
  );
  return _group([b]);
}

three.Group _penCup() {
  final b = _PropBuilder();
  // Glazed stoneware cup, darker inside.
  b.lathe(
    [
      (0.0, 0.0),
      (0.07, 0.0),
      (0.075, 0.008),
      (0.075, 0.2),
      (0.068, 0.205),
      (0.064, 0.2),
      (0.064, 0.015),
      (0.0, 0.015),
    ],
    const Color(0xFF9DB0A2),
    segments: 26,
  );
  // A drip-glaze band near the top.
  b.cylinder(
    0.0765,
    0.0765,
    0.035,
    const Color(0xFF7E9488),
    y: 0.175,
    segments: 26,
    openEnded: true,
  );
  // Pencils: yellow hexagonal bodies with ferrules and pink erasers, tips down.
  const pencils = [
    (x: -0.025, z: 0.02, tx: 0.12, tz: -0.18, len: 0.3),
    (x: 0.022, z: -0.018, tx: -0.08, tz: 0.15, len: 0.27),
    (x: 0.03, z: 0.028, tx: 0.16, tz: 0.12, len: 0.24),
  ];
  for (final p in pencils) {
    final pivot = three.Object3D()
      ..position.setValues(p.x, 0.02, p.z)
      ..rotation.set(p.tx, 0, p.tz);
    pivot.updateMatrix();
    final m = pivot.matrix;
    b.cylinder(
      0.009,
      0.009,
      p.len,
      const Color(0xFFE5B740),
      y: p.len / 2,
      segments: 6,
      parent: m,
    );
    b.cylinder(
      0.0095,
      0.0095,
      0.018,
      const Color(0xFFB9B3A8),
      y: p.len + 0.009,
      segments: 10,
      parent: m,
    );
    b.cylinder(
      0.009,
      0.009,
      0.016,
      const Color(0xFFE59A9A),
      y: p.len + 0.026,
      segments: 10,
      parent: m,
    );
  }
  // A black pen with a steel clip.
  final pen = three.Object3D()
    ..position.setValues(-0.02, 0.02, -0.03)
    ..rotation.set(-0.14, 0, 0.06);
  pen.updateMatrix();
  b.cylinder(
    0.008,
    0.008,
    0.29,
    const Color(0xFF2C2A2E),
    y: 0.145,
    segments: 12,
    parent: pen.matrix,
  );
  b.sphere(0.008, const Color(0xFF2C2A2E), y: 0.29, parent: pen.matrix);
  b.box(
    0.004,
    0.07,
    0.006,
    const Color(0xFFC9C6C0),
    y: 0.25,
    z: 0.009,
    parent: pen.matrix,
  );
  // Wooden ruler.
  final ruler = three.Object3D()
    ..position.setValues(0.0, 0.02, 0.0)
    ..rotation.set(0.05, 0.6, -0.1);
  ruler.updateMatrix();
  b.box(
    0.035,
    0.3,
    0.004,
    const Color(0xFFD9B98A),
    y: 0.15,
    parent: ruler.matrix,
  );
  for (var k = 0; k < 8; k += 1) {
    b.box(
      k.isEven ? 0.014 : 0.008,
      0.002,
      0.001,
      const Color(0xFF5C4337),
      x: -0.01 + (k.isEven ? 0 : -0.003),
      y: 0.17 + k * 0.016,
      z: 0.0025,
      parent: ruler.matrix,
    );
  }
  return _group([b]);
}

three.Group _radio() {
  final b = _PropBuilder();
  final glow = _PropBuilder(unlit: true);
  const w = 0.7, h = 0.36, d = 0.24;
  const body = Color(0xFF8FA092);
  const trim = Color(0xFFE9E0CF);
  const dark = Color(0xFF3B3633);
  const brass = Color(0xFFC9A66B);
  const front = d / 2;
  // Body on four little feet.
  b.roundedBox(w, h, d, 0.045, body, y: 0.016 + h / 2, bevel: 4);
  for (final x in [-w / 2 + 0.06, w / 2 - 0.06]) {
    for (final z in [-d / 2 + 0.05, d / 2 - 0.05]) {
      b.cylinder(0.018, 0.022, 0.016, dark, x: x, y: 0.008, z: z, segments: 10);
    }
  }
  // Cream face plate.
  b.roundedBox(
    w - 0.05,
    h - 0.06,
    0.012,
    0.02,
    trim,
    y: 0.016 + h / 2,
    z: front,
    bevel: 2,
  );
  // Speaker: woven cloth panel behind a set of slats.
  const gx = -0.11, gy = 0.016 + h / 2;
  b.roundedBox(
    0.36,
    0.22,
    0.008,
    0.02,
    const Color(0xFFB9A88E),
    x: gx,
    y: gy,
    z: front + 0.006,
  );
  for (var i = 0; i < 9; i += 1) {
    b.box(
      0.006,
      0.2,
      0.006,
      const Color(0xFFA6957C),
      x: gx - 0.16 + i * 0.04,
      y: gy,
      z: front + 0.011,
    );
  }
  for (var i = 0; i < 5; i += 1) {
    b.roundedBox(
      0.34,
      0.012,
      0.012,
      0.005,
      body,
      x: gx,
      y: gy - 0.08 + i * 0.04,
      z: front + 0.016,
    );
  }
  // Tuning window with a scale, a red needle and a soft backlight.
  const tx = 0.2, ty = 0.016 + h / 2 + 0.05;
  b.roundedBox(0.2, 0.085, 0.01, 0.012, brass, x: tx, y: ty, z: front + 0.006);
  glow.box(
    0.17,
    0.058,
    0.002,
    const Color(0xFFF6E2B3),
    x: tx,
    y: ty,
    z: front + 0.0115,
  );
  for (var i = 0; i < 9; i += 1) {
    final tall = i.isEven;
    glow.box(
      0.003,
      tall ? 0.022 : 0.012,
      0.001,
      const Color(0xFF6B5A48),
      x: tx - 0.07 + i * 0.0175,
      y: ty + 0.012 - (tall ? 0.0 : 0.005),
      z: front + 0.0128,
    );
  }
  glow.box(
    0.004,
    0.05,
    0.001,
    const Color(0xFFC0392B),
    x: tx + 0.018,
    y: ty,
    z: front + 0.0132,
  );
  // Two knobs: knurled cylinders with an indicator line.
  for (final kx in [tx - 0.05, tx + 0.05]) {
    final ky = 0.016 + h / 2 - 0.065;
    b.cylinder(
      0.032,
      0.035,
      0.03,
      dark,
      x: kx,
      y: ky,
      z: front + 0.02,
      rx: math.pi / 2,
      segments: 16,
    );
    for (var k = 0; k < 12; k += 1) {
      final a = k / 12 * math.pi * 2;
      b.box(
        0.005,
        0.005,
        0.03,
        const Color(0xFF2A2624),
        x: kx + math.cos(a) * 0.034,
        y: ky + math.sin(a) * 0.034,
        z: front + 0.02,
        rz: a,
      );
    }
    b.cylinder(
      0.024,
      0.024,
      0.006,
      brass,
      x: kx,
      y: ky,
      z: front + 0.037,
      rx: math.pi / 2,
      segments: 16,
    );
    b.box(0.004, 0.018, 0.002, dark, x: kx, y: ky + 0.01, z: front + 0.041);
  }
  // Brass badge.
  b.roundedBox(
    0.07,
    0.018,
    0.004,
    0.004,
    brass,
    x: gx,
    y: 0.016 + h - 0.045,
    z: front + 0.008,
  );
  // Leather carry handle on two brass lugs.
  const hy = 0.016 + h;
  for (final x in [-0.2, 0.2]) {
    b.roundedBox(0.04, 0.03, 0.05, 0.008, brass, x: x, y: hy + 0.008, bevel: 2);
  }
  b.torus(
    0.2,
    0.012,
    const Color(0xFF6B4A36),
    y: hy + 0.012,
    arc: math.pi,
    sy: 0.4,
    tubeSegments: 24,
  );
  // Telescoping antenna, folded back at an angle.
  final antenna = three.Object3D()
    ..position.setValues(w / 2 - 0.07, hy, -d / 2 + 0.05)
    ..rotation.set(-0.5, 0, -0.55);
  antenna.updateMatrix();
  final am = antenna.matrix;
  b.sphere(0.016, const Color(0xFFBFC2C4), parent: am);
  const chrome = Color(0xFFD5D8DA);
  var r = 0.007, y = 0.0;
  for (final len in [0.14, 0.13, 0.12]) {
    b.cylinder(r, r, len, chrome, y: y + len / 2, segments: 8, parent: am);
    y += len - 0.006;
    r *= 0.8;
  }
  b.sphere(0.008, chrome, y: y, parent: am);
  return _group([b, glow]);
}

three.Group _laptop() {
  final root = three.Group();
  final base = _PropBuilder();
  const w = 0.66, d = 0.44, t = 0.024;
  const shell = Color(0xFFBDB6AF);
  base.roundedBox(w, t, d, 0.01, shell, y: t / 2, bevel: 2);
  // Rubber feet.
  for (final x in [-w / 2 + 0.05, w / 2 - 0.05]) {
    for (final z in [-d / 2 + 0.04, d / 2 - 0.04]) {
      base.cylinder(
        0.012,
        0.012,
        0.004,
        const Color(0xFF4A4542),
        x: x,
        y: -0.001,
        z: z,
        segments: 8,
      );
    }
  }
  // Keyboard well and keys, back half of the deck.
  const keyTop = t + 0.001;
  base.box(w - 0.07, 0.002, 0.2, const Color(0xFF8D8680), y: keyTop, z: -0.07);
  const keyColor = Color(0xFF3D3A39);
  const rows = 5, cols = 13;
  const pitch = (w - 0.09) / cols;
  for (var row = 0; row < rows; row += 1) {
    final kz = -0.07 - 0.08 + row * 0.04;
    if (row == rows - 1) {
      // Bottom row: modifiers either side of a long space bar.
      base.roundedBox(
        pitch * 5 - 0.006,
        0.006,
        0.032,
        0.004,
        keyColor,
        y: keyTop + 0.003,
        z: kz,
        bevel: 1,
      );
      for (final side in const [-1, 1]) {
        for (var k = 0; k < 3; k += 1) {
          final kx = side * ((w - 0.09) / 2 - pitch * (k + 0.5));
          base.roundedBox(
            pitch - 0.006,
            0.006,
            0.032,
            0.004,
            keyColor,
            x: kx,
            y: keyTop + 0.003,
            z: kz,
            bevel: 1,
          );
        }
      }
      continue;
    }
    final offset = row.isOdd ? pitch * 0.25 : 0.0;
    for (var c = 0; c < cols; c += 1) {
      final kx = -(w - 0.09) / 2 + pitch * (c + 0.5) + offset;
      if (kx > (w - 0.09) / 2) continue;
      base.roundedBox(
        pitch - 0.006,
        0.006,
        0.032,
        0.004,
        keyColor,
        x: kx,
        y: keyTop + 0.003,
        z: kz,
        bevel: 1,
      );
    }
  }
  // Trackpad and palm rest seam.
  base.roundedBox(
    0.2,
    0.002,
    0.12,
    0.01,
    const Color(0xFFADA59E),
    y: t + 0.0005,
    z: 0.13,
    bevel: 2,
  );
  // Hinge barrel.
  base.cylinder(
    0.01,
    0.01,
    w - 0.16,
    const Color(0xFF8D8680),
    y: t,
    z: -d / 2 + 0.008,
    rz: math.pi / 2,
    segments: 12,
  );
  root.add(base.mesh());

  // Lid, hinged at the back edge and leaned back.
  final lid = three.Group()
    ..position.setValues(0, t, -d / 2 + 0.008)
    ..rotation.x = -0.32;
  final lidShell = _PropBuilder();
  final screen = _PropBuilder(unlit: true);
  const lh = 0.42, lt = 0.014;
  lidShell.roundedBox(w, lh, lt, 0.01, shell, y: lh / 2, bevel: 2);
  lidShell.box(
    w - 0.03,
    lh - 0.04,
    0.002,
    const Color(0xFF1E1C1D),
    y: lh / 2 + 0.004,
    z: lt / 2,
  );
  // A small sticker on the back of the lid.
  lidShell.cylinder(
    0.03,
    0.03,
    0.002,
    const Color(0xFFB8735E),
    y: lh / 2,
    z: -lt / 2 - 0.001,
    rx: math.pi / 2,
    segments: 18,
  );
  // The display: a warm desktop with a notes window and a music widget.
  const sz = lt / 2 + 0.002;
  const sw = w - 0.05, sh = lh - 0.07, sy = lh / 2 + 0.006;
  screen.box(sw, sh, 0.001, const Color(0xFF3E4A5C), y: sy, z: sz);
  screen.box(
    sw,
    sh * 0.45,
    0.001,
    const Color(0xFF6B7F8E),
    y: sy - sh * 0.275,
    z: sz + 0.001,
  );
  // Menu bar.
  screen.box(
    sw,
    0.014,
    0.001,
    const Color(0xFF2B3340),
    y: sy + sh / 2 - 0.007,
    z: sz + 0.002,
  );
  // Notes window.
  const nx = -0.09, ny = sy - 0.005;
  screen.box(
    0.34,
    0.25,
    0.001,
    const Color(0xFFF4EDE1),
    x: nx,
    y: ny,
    z: sz + 0.002,
  );
  screen.box(
    0.34,
    0.022,
    0.001,
    const Color(0xFFD9886F),
    x: nx,
    y: ny + 0.114,
    z: sz + 0.003,
  );
  for (var line = 0; line < 8; line += 1) {
    final length = [0.27, 0.24, 0.28, 0.16, 0.26, 0.22, 0.27, 0.12][line];
    screen.box(
      length,
      0.006,
      0.001,
      const Color(0xFFA79C8E),
      x: nx - 0.15 + length / 2,
      y: ny + 0.08 - line * 0.022,
      z: sz + 0.003,
    );
  }
  // Music widget with album art and a progress bar.
  const mx = 0.18, my = sy + 0.05;
  screen.box(
    0.15,
    0.13,
    0.001,
    const Color(0xFF2B3340),
    x: mx,
    y: my,
    z: sz + 0.002,
  );
  screen.box(
    0.07,
    0.07,
    0.001,
    const Color(0xFF8FA092),
    x: mx,
    y: my + 0.018,
    z: sz + 0.003,
  );
  screen.box(
    0.035,
    0.035,
    0.001,
    const Color(0xFFE9CFA0),
    x: mx + 0.012,
    y: my + 0.008,
    z: sz + 0.004,
  );
  screen.box(
    0.12,
    0.005,
    0.001,
    const Color(0xFF6B7F8E),
    x: mx,
    y: my - 0.04,
    z: sz + 0.003,
  );
  screen.box(
    0.05,
    0.005,
    0.001,
    const Color(0xFFE59A80),
    x: mx - 0.035,
    y: my - 0.04,
    z: sz + 0.004,
  );
  // Dock.
  screen.box(
    0.22,
    0.022,
    0.001,
    const Color(0xFF55606E),
    y: sy - sh / 2 + 0.018,
    z: sz + 0.002,
  );
  final dockColors = [
    0xFFE59A80,
    0xFF8FA092,
    0xFFE9CFA0,
    0xFF9DB6C6,
    0xFFC79A9A,
  ];
  for (var i = 0; i < dockColors.length; i += 1) {
    screen.box(
      0.016,
      0.016,
      0.001,
      Color(dockColors[i]),
      x: -0.08 + i * 0.04,
      y: sy - sh / 2 + 0.018,
      z: sz + 0.003,
    );
  }
  lid.add(lidShell.mesh());
  lid.add(screen.mesh());
  // Webcam dot.
  final cam = _PropBuilder()
    ..cylinder(
      0.004,
      0.004,
      0.002,
      const Color(0xFF0E0D0D),
      y: lh - 0.018,
      z: lt / 2 + 0.0015,
      rx: math.pi / 2,
      segments: 8,
    );
  lid.add(cam.mesh());
  root.add(lid);
  return root;
}

three.Group _notebook() {
  final b = _PropBuilder();
  const w = 0.2, d = 0.28;
  const cover = Color(0xFF5F7488);
  b.roundedBox(w, 0.006, d, 0.004, cover, y: 0.003, bevel: 1);
  b.box(
    w - 0.008,
    0.016,
    d - 0.008,
    const Color(0xFFF3EBDD),
    x: 0.003,
    y: 0.014,
  );
  b.roundedBox(w, 0.006, d, 0.004, cover, y: 0.025, bevel: 1);
  // Elastic band and ribbon marker.
  b.box(
    0.012,
    0.03,
    d + 0.004,
    const Color(0xFF2C2A2E),
    x: w / 2 - 0.03,
    y: 0.015,
  );
  b.box(
    0.008,
    0.002,
    0.06,
    const Color(0xFFB8735E),
    x: -0.03,
    y: 0.001,
    z: d / 2 + 0.025,
  );
  // A pencil lying across it.
  b.cylinder(
    0.007,
    0.007,
    0.19,
    const Color(0xFFE5B740),
    y: 0.035,
    z: 0.03,
    rx: 0.0,
    rz: math.pi / 2,
    ry: 0.5,
    segments: 6,
  );
  return _group([b]);
}

three.Group _mug() {
  final b = _PropBuilder();
  // Cork coaster.
  b.cylinder(
    0.085,
    0.085,
    0.01,
    const Color(0xFFB08F68),
    y: 0.005,
    segments: 24,
  );
  // Speckled cream stoneware mug, hollow.
  const glaze = Color(0xFFEDE3D2);
  b.lathe(
    [
      (0.0, 0.01),
      (0.052, 0.01),
      (0.06, 0.02),
      (0.062, 0.13),
      (0.058, 0.134),
      (0.054, 0.13),
      (0.052, 0.03),
      (0.0, 0.03),
    ],
    glaze,
    segments: 28,
  );
  // Unglazed foot ring and a colour-dipped rim.
  b.cylinder(
    0.054,
    0.052,
    0.01,
    const Color(0xFFC9B79E),
    y: 0.015,
    segments: 28,
    openEnded: true,
  );
  b.cylinder(
    0.0625,
    0.0622,
    0.022,
    const Color(0xFF9DB0A2),
    y: 0.121,
    segments: 28,
    openEnded: true,
  );
  // Tea.
  b.cylinder(
    0.052,
    0.052,
    0.004,
    const Color(0xFF8A5A3A),
    y: 0.1,
    segments: 24,
  );
  // Handle.
  b.torus(
    0.036,
    0.009,
    glaze,
    x: 0.064,
    y: 0.074,
    arc: math.pi,
    rz: -math.pi / 2,
    tubeSegments: 14,
  );
  // Speckles.
  final random = math.Random(7);
  for (var i = 0; i < 18; i += 1) {
    final a = random.nextDouble() * math.pi * 2;
    final y = 0.03 + random.nextDouble() * 0.08;
    b.box(
      0.004,
      0.004,
      0.002,
      const Color(0xFFA89580),
      x: math.cos(a) * 0.0615,
      y: y,
      z: math.sin(a) * 0.0615,
      ry: -a + math.pi / 2,
    );
  }
  // Tea bag tag over the rim.
  b.box(
    0.001,
    0.07,
    0.001,
    const Color(0xFFF4EDE1),
    x: -0.057,
    y: 0.1,
    z: 0.02,
  );
  b.box(
    0.003,
    0.03,
    0.022,
    const Color(0xFFD9886F),
    x: -0.064,
    y: 0.06,
    z: 0.02,
  );
  return _group([b]);
}

three.Group _group(List<_PropBuilder> builders) {
  final group = three.Group();
  for (final b in builders) {
    if (!b.isEmpty) group.add(b.mesh());
  }
  return group;
}

// ---------------------------------------------------------------------------
// Builder

/// Collects parts into one merged, vertex-coloured, non-indexed mesh.
class _PropBuilder {
  _PropBuilder({this.unlit = false, this.glass = false});

  /// Ignores the room's lights: screens, dials and flames.
  final bool unlit;

  /// Faint, see-through and glossy.
  final bool glass;

  final _positions = <double>[];
  final _normals = <double>[];
  final _colors = <double>[];
  final _dummy = three.Object3D();

  bool get isEmpty => _positions.isEmpty;

  void box(
    double w,
    double h,
    double d,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    double rx = 0,
    double ry = 0,
    double rz = 0,
    three.Matrix4? parent,
  }) => _add(
    three.BoxGeometry(w, h, d),
    color,
    x,
    y,
    z,
    rx,
    ry,
    rz,
    1,
    1,
    1,
    parent,
  );

  void roundedBox(
    double w,
    double h,
    double d,
    double radius,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    double rx = 0,
    double ry = 0,
    double rz = 0,
    int bevel = 3,
    three.Matrix4? parent,
  }) => _add(
    _roundedBoxGeometry(w, h, d, radius, bevel),
    color,
    x,
    y,
    z,
    rx,
    ry,
    rz,
    1,
    1,
    1,
    parent,
  );

  void cylinder(
    double top,
    double bottom,
    double h,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    double rx = 0,
    double ry = 0,
    double rz = 0,
    int segments = 18,
    bool openEnded = false,
    three.Matrix4? parent,
  }) => _add(
    three.CylinderGeometry(top, bottom, h, segments, 1, openEnded),
    color,
    x,
    y,
    z,
    rx,
    ry,
    rz,
    1,
    1,
    1,
    parent,
  );

  void sphere(
    double radius,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    double rx = 0,
    double ry = 0,
    double rz = 0,
    double sx = 1,
    double sy = 1,
    double sz = 1,
    three.Matrix4? parent,
  }) => _add(
    three.SphereGeometry(radius, 14, 10),
    color,
    x,
    y,
    z,
    rx,
    ry,
    rz,
    sx,
    sy,
    sz,
    parent,
  );

  /// A turned profile of (radius, height) points, bottom to top.
  void lathe(
    List<(double, double)> profile,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    int segments = 24,
    three.Matrix4? parent,
  }) => _add(
    three.LatheGeometry([
      for (final (r, h) in profile) three.Vector2(r, h),
    ], segments: segments),
    color,
    x,
    y,
    z,
    0,
    0,
    0,
    1,
    1,
    1,
    parent,
  );

  /// A ring (or, with [arc] < 2π, an arch) lying in its local XY plane.
  void torus(
    double radius,
    double tube,
    Color color, {
    double x = 0,
    double y = 0,
    double z = 0,
    double rx = 0,
    double ry = 0,
    double rz = 0,
    double sy = 1,
    double arc = math.pi * 2,
    int tubeSegments = 32,
    three.Matrix4? parent,
  }) => _add(
    three.TorusGeometry(radius, tube, 8, tubeSegments, arc),
    color,
    x,
    y,
    z,
    rx,
    ry,
    rz,
    1,
    sy,
    1,
    parent,
  );

  void _add(
    three.BufferGeometry geometry,
    Color color,
    double x,
    double y,
    double z,
    double rx,
    double ry,
    double rz,
    double sx,
    double sy,
    double sz,
    three.Matrix4? parent,
  ) {
    _dummy.position.setValues(x, y, z);
    _dummy.rotation.set(rx, ry, rz);
    _dummy.scale.setValues(sx, sy, sz);
    _dummy.updateMatrix();
    final matrix = parent == null
        ? _dummy.matrix
        : three.Matrix4().multiply2(parent, _dummy.matrix);
    geometry.applyMatrix4(matrix);
    final position = geometry.attributes['position'] as three.BufferAttribute;
    final normal = geometry.attributes['normal'] as three.BufferAttribute?;
    final index = geometry.index;
    final count = index?.count ?? position.count;
    // Room materials take raw sRGB hex as their colour, so vertex colours do
    // the same to match the rest of the room.
    final r = (color.r).toDouble(),
        g = (color.g).toDouble(),
        bl = (color.b).toDouble();
    for (var i = 0; i < count; i += 1) {
      final v = index == null ? i : index.getX(i)!.toInt();
      _positions
        ..add(position.getX(v)!.toDouble())
        ..add(position.getY(v)!.toDouble())
        ..add(position.getZ(v)!.toDouble());
      if (normal != null) {
        _normals
          ..add(normal.getX(v)!.toDouble())
          ..add(normal.getY(v)!.toDouble())
          ..add(normal.getZ(v)!.toDouble());
      } else {
        _normals.addAll(const [0, 1, 0]);
      }
      _colors.addAll([r, g, bl]);
    }
    geometry.dispose();
  }

  three.Mesh mesh() {
    final geometry = three.BufferGeometry()
      ..setAttributeFromString(
        'position',
        three.Float32BufferAttribute.fromList(_positions, 3),
      )
      ..setAttributeFromString(
        'normal',
        three.Float32BufferAttribute.fromList(_normals, 3),
      )
      ..setAttributeFromString(
        'color',
        three.Float32BufferAttribute.fromList(_colors, 3),
      );
    final three.Material material;
    if (unlit) {
      material = three.MeshBasicMaterial.fromMap({'vertexColors': true});
    } else if (glass) {
      material = three.MeshPhongMaterial.fromMap({
        'vertexColors': true,
        'transparent': true,
        'opacity': 0.32,
        'shininess': 90,
        'depthWrite': false,
        'side': three.DoubleSide,
      });
    } else {
      material = three.MeshPhongMaterial.fromMap({
        'vertexColors': true,
        'shininess': 18,
        'side': three.DoubleSide,
      });
    }
    return three.Mesh(geometry, material)
      ..castShadow = !unlit && !glass
      ..receiveShadow = !unlit;
  }
}

/// A box with rounded edges and corners: a segmented box whose vertices are
/// pulled onto an inner box swept by a sphere of [radius]. Normals point
/// along that sweep, so the edges shade smoothly.
three.BufferGeometry _roundedBoxGeometry(
  double w,
  double h,
  double d,
  double radius,
  int bevel,
) {
  final half = [w / 2, h / 2, d / 2];
  final r = math.min(radius, half.reduce(math.min) - 1e-4);
  final n = bevel * 2 + 1;
  final geometry = three.BoxGeometry(w, h, d, n, n, n);
  final position = geometry.attributes['position'] as three.BufferAttribute;
  final normal = geometry.attributes['normal'] as three.BufferAttribute;
  final inner = [for (final value in half) value - r];
  for (var i = 0; i < position.count; i += 1) {
    final p = [
      position.getX(i)!.toDouble(),
      position.getY(i)!.toDouble(),
      position.getZ(i)!.toDouble(),
    ];
    // Re-space the grid so the bevel rows sit on the rounded rim.
    for (var axis = 0; axis < 3; axis += 1) {
      final step = ((p[axis] + half[axis]) / (2 * half[axis]) * n).round();
      final fromEdge = math.min(step, n - step);
      final sign = step <= bevel ? -1.0 : 1.0;
      if (fromEdge <= bevel) {
        final a = (bevel - fromEdge) / bevel * math.pi / 2;
        p[axis] = sign * (inner[axis] + r * math.sin(a));
      }
    }
    final q = [
      for (var axis = 0; axis < 3; axis += 1)
        p[axis].clamp(-inner[axis], inner[axis]).toDouble(),
    ];
    final o = [for (var axis = 0; axis < 3; axis += 1) p[axis] - q[axis]];
    final length = math.sqrt(o[0] * o[0] + o[1] * o[1] + o[2] * o[2]);
    if (length < 1e-9) continue;
    final nx = o[0] / length, ny = o[1] / length, nz = o[2] / length;
    position.setXYZ(i, q[0] + nx * r, q[1] + ny * r, q[2] + nz * r);
    normal.setXYZ(i, nx, ny, nz);
  }
  return geometry;
}
