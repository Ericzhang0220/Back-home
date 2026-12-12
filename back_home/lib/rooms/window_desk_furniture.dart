import 'package:three_js/three_js.dart' as three;

import 'window_desk_props.dart';

/// Shared geometry for the visible furniture and its placement collision boxes.
class WindowDeskFurniture {
  WindowDeskFurniture({
    required this.root,
    required this.radio,
    required this.candle,
    required this.flame,
  });
  final three.Group root;
  final three.Object3D radio;
  final three.Object3D candle;
  final three.Object3D flame;
}

WindowDeskFurniture buildWindowDeskFurniture({required double roomDepth}) {
  final root = three.Group();
  three.Mesh box(
    double w,
    double h,
    double d,
    int color,
    double x,
    double y,
    double z,
  ) =>
      three.Mesh(
          three.BoxGeometry(w, h, d),
          three.MeshPhongMaterial.fromMap({'color': color}),
        )
        ..position.setValues(x, y, z)
        ..castShadow = true
        ..receiveShadow = true;
  final wallZ = -roomDepth / 2;
  root.add(box(5.1, .34, 1.1, 0x5C4337, 1, .7, wallZ + .58));
  root.add(box(5.2, .78, 1.04, 0xB7A695, 1, .25, wallZ + .6));
  final props = buildWindowDeskProps();
  props.root.position.setValues(0, .87, wallZ + .36);
  root.add(props.root);

  // The cabinet ends at wallZ + 1.13. Leave a visible gap behind the seat.
  final stool = three.Group()..position.setValues(.65, 0, wallZ + 1.65);
  stool.add(
    three.Mesh(
        three.CylinderGeometry(.34, .38, .32, 32),
        three.MeshPhongMaterial.fromMap({'color': 0x6F7E69}),
      )
      ..position.y = .66
      ..castShadow = true
      ..receiveShadow = true,
  );
  for (final x in [-.22, .22]) {
    for (final z in [-.22, .22]) {
      stool.add(box(.06, .46, .06, 0x3A2A24, x, .27, z));
    }
  }
  root.add(stool);
  return WindowDeskFurniture(
    root: root,
    radio: props.radio,
    candle: props.candle,
    flame: props.flame,
  );
}
