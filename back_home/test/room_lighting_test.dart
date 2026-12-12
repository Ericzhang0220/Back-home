import 'package:back_home/rooms/candle_motion.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/rooms/window_desk_props.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:three_js/three_js.dart' as three;

void main() {
  test(
    'candle flickers at rest and reacts more strongly to nearby movement',
    () {
      final still = CandleMotion(), near = CandleMotion(), far = CandleMotion();
      double strongestNear = 0, strongestFar = 0;
      final brightness = <double>{};
      for (var i = 0; i < 100; i++) {
        final x = -.4 + i * .008;
        for (final (motion, z) in [(near, .4), (far, 4.0)]) {
          motion.advance(
            .016,
            cameraX: x,
            cameraY: 0,
            cameraZ: z,
            flameX: 0,
            flameY: 0,
            flameZ: 0,
            lit: true,
          );
        }
        still.advance(
          .016,
          cameraX: 2,
          cameraY: 0,
          cameraZ: 0,
          flameX: 0,
          flameY: 0,
          flameZ: 0,
          lit: true,
        );
        brightness.add(still.brightness);
        strongestNear = strongestNear > near.leanX.abs()
            ? strongestNear
            : near.leanX.abs();
        strongestFar = strongestFar > far.leanX.abs()
            ? strongestFar
            : far.leanX.abs();
      }
      expect(brightness.length, greaterThan(50));
      expect(strongestNear, greaterThan(strongestFar * 2));
    },
  );

  test(
    'very close moving viewpoint can extinguish but a still viewpoint cannot',
    () {
      final moving = CandleMotion(), still = CandleMotion();
      var blownOut = false;
      for (var i = 0; i < 50; i++) {
        blownOut |= moving.advance(
          .01,
          cameraX: -.25 + i * .01,
          cameraY: 0,
          cameraZ: .1,
          flameX: 0,
          flameY: 0,
          flameZ: 0,
          lit: true,
        );
        expect(
          still.advance(
            .01,
            cameraX: .1,
            cameraY: 0,
            cameraZ: 0,
            flameX: 0,
            flameY: 0,
            flameZ: 0,
            lit: true,
          ),
          isFalse,
        );
      }
      expect(blownOut, isTrue);
    },
  );

  test(
    'master switch controls electric lamps independently of candle and saves per account',
    () {
      final room = RoomEditorController();
      final restored = RoomEditorController();
      addTearDown(room.dispose);
      addTearDown(restored.dispose);
      final lamp = room.addOwnedItemForEditing('dusk-lamp');
      expect(lamp.isSuccess, isTrue);
      room.toggleAllElectricLights();
      expect(room.isLightOn('ceiling'), isFalse);
      expect(room.isLightOn(lamp.instanceId!), isFalse);
      expect(room.isLightOn('candle'), isTrue);
      room.toggleLight(lamp.instanceId!);
      room.setLightOn('candle', false);
      restored.restoreInventory(room.inventoryRecord);
      expect(restored.isLightOn('ceiling'), isFalse);
      expect(restored.isLightOn(lamp.instanceId!), isTrue);
      expect(restored.isLightOn('candle'), isFalse);
      restored.restoreInventory(null);
      expect(restored.isLightOn('ceiling'), isTrue);
      expect(restored.isLightOn('candle'), isTrue);
    },
  );

  test(
    'flame pivots independently above the wick; digital radio fits the desk',
    () {
      final props = buildWindowDeskProps();
      addTearDown(props.root.dispose);
      expect(props.flame.parent, props.candle);
      final candleBefore = three.BoundingBox()
          .setFromObject(props.candle.children.first)
          .min
          .clone();
      props.flame.rotation.x = .3;
      final candleAfter = three.BoundingBox()
          .setFromObject(props.candle.children.first)
          .min;
      expect(candleAfter.x, candleBefore.x);
      expect(candleAfter.y, candleBefore.y);
      final radio = three.BoundingBox().setFromObject(props.radio);
      expect(radio.max.y - radio.min.y, lessThan(.4));
      expect(radio.max.z - radio.min.z, lessThan(.3));
    },
  );
}
