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
  const night = OutdoorLight(
    sunX: 0.3,
    sunY: 0.5,
    sunZ: 0.6,
    sun: 0x9FB4E2,
    sunStrength: 0.3,
    sky: 0x34467A,
    ground: 0x202232,
    ambientStrength: 0.28,
    fog: 0x141D33,
    fogAmount: 0.72,
    shadowStrength: 0.2,
    saturation: 0.7,
    windowGlow: 0.9,
    daylight: 0,
  );

  test('city continues past the old side and depth limits', () {
    final city = OutdoorScene.build(OutdoorEnvironment.city, wallZ: -8)
      ..relight(noon);
    addTearDown(city.dispose);
    var left = false;
    var right = false;
    var distant = false;
    city.group.traverse((object) {
      final position = object.geometry?.getAttributeFromString('position');
      if (position == null) return;
      for (var i = 0; i < position.count; i++) {
        final x = position.getX(i)!.toDouble();
        final y = position.getY(i)!.toDouble();
        final z = position.getZ(i)!.toDouble();
        if (y > 2 && z < -45) {
          left = left || x < -150;
          right = right || x > 150;
          distant = distant || z < -150;
        }
      }
    });
    expect(left && right && distant, isTrue);
  });

  test('a rebuilt landscape gets its own native texture buffers', () {
    List<three.Texture> texturesFor(OutdoorScene landscape) {
      final textures = <three.Texture>{};
      landscape.group.traverse((object) {
        final material = object.material;
        final map = material?.map;
        if (map != null) textures.add(map);
        if (material is three.ShaderMaterial) {
          for (final uniform in material.uniforms.values) {
            if (uniform is Map && uniform['value'] is three.DataTexture) {
              textures.add(uniform['value'] as three.DataTexture);
            }
          }
        }
      });
      return textures.toList();
    }

    for (final environment in [
      OutdoorEnvironment.island,
      OutdoorEnvironment.city,
      OutdoorEnvironment.forest,
    ]) {
      final first = OutdoorScene.build(environment, wallZ: -8)..relight(noon);
      final firstTextures = texturesFor(first);
      expect(firstTextures, isNotEmpty);
      for (final texture in firstTextures) {
        texture.dispose();
      }
      first.dispose();

      final second = OutdoorScene.build(environment, wallZ: -8)..relight(noon);
      final secondTextures = texturesFor(second);
      expect(secondTextures, hasLength(firstTextures.length));
      for (final texture in secondTextures) {
        expect((texture.image.data as three.Uint8Array).disposed, isFalse);
      }
      second.dispose();
    }
  });

  for (final environment in OutdoorEnvironment.values) {
    test('${environment.name} relights and animates with valid colours', () {
      final scene = OutdoorScene.build(environment, wallZ: -8);
      addTearDown(scene.group.dispose);
      for (final light in [noon, night]) {
        scene
          ..relight(light)
          ..animate(0.5);
        final meshes = scene.group.children.whereType<three.Mesh>().where(
          (mesh) => mesh.geometry!.getAttributeFromString('color') != null,
        );
        expect(meshes, isNotEmpty);
        for (final mesh in meshes) {
          final values = mesh.geometry!
              .getAttributeFromString('color')
              .array
              .toDartList();
          for (final value in values) {
            expect(value.isFinite && value >= 0 && value <= 1, isTrue);
          }
        }
      }
    });
  }

  group('city traffic', () {
    late CityScene city;

    setUp(() {
      city =
          OutdoorScene.build(OutdoorEnvironment.city, wallZ: -8) as CityScene;
      city.relight(noon);
    });

    tearDown(() => city.dispose());

    test('the road stands clear of the ground along its whole length', () {
      expect(city.debugLowestRoadClearance, greaterThan(0.3));
    });

    test('cars in both directions stay on the deck as they drive and wrap', () {
      // Long enough for every car to lap the road, in both directions.
      for (var step = 0; step < 400; step += 1) {
        city.animate(0.5);
        for (final car in city.debugCarPositions) {
          final deck = city.debugRoadHeightNear(car.x, car.z);
          expect(car.y, closeTo(deck, 0.08));
        }
      }
    });
  });

  test('meadow outside the window sits above the sea', () {
    final landscape = IslandScene(wallZ: -8);
    addTearDown(landscape.group.dispose);
    for (final u in [-3.0, 0.0, 3.0]) {
      expect(landscape.height(u, 1), greaterThan(IslandScene.seaLevel + 2));
    }
  });
}
