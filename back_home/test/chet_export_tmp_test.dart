import 'dart:io';
import 'dart:typed_data';
import 'package:back_home/rooms/outdoor_landscape.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:three_js/three_js.dart' as three;

void main() {
  const noon = OutdoorLight(
    sunX: 0,
    sunY: 0.8,
    sunZ: 0.6,
    sun: 0xFFF3D4,
    sunStrength: 0.78,
    sky: 0xC4DCF4,
    ground: 0xC79C5A,
    ambientStrength: 0.54,
    fog: 0xA7D2EF,
    fogAmount: 0.72,
    shadowStrength: 0.7,
    saturation: 1,
    windowGlow: 0,
  );

test('export',(){
final scene=OutdoorScene.build(OutdoorEnvironment.waterfall,wallZ:-8)..relight(noon);
int n=0;
for(final o in scene.group.children.whereType<three.Mesh>()){
final g=o.geometry!;
if(g.getAttributeFromString('color')==null)continue;
final f='/private/tmp/chet_render/${n++}';
for(final a in ['position','color','uv']){
final attr=g.getAttributeFromString(a);
if(attr!=null)File('$f.$a').writeAsBytesSync(Float32List.fromList(attr.array.toDartList().cast<double>()).buffer.asUint8List());
}
if(g.index!=null)File('$f.idx').writeAsBytesSync(Uint32List.fromList(List.generate(g.index!.count,(i)=>g.index!.getX(i)!.toInt())).buffer.asUint8List());
final map=o.material?.map;
if(map!=null)File('$f.tex').writeAsBytesSync((map.image.data as three.Uint8Array).toDartList().cast<int>());
}
scene.dispose();
});
}
