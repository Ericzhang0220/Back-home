import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:back_home/audio/background_music_controller.dart';
import 'package:back_home/rooms/isometric_room_view.dart';
import 'package:back_home/rooms/room_state.dart';
import 'package:back_home/screens/room_screen.dart';
import 'package:back_home/settings/app_settings_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_kit/music_kit.dart';

class _LocalPlayer extends Fake implements AudioPlayer {
  int playCount = 0;
  AudioContext? audioContext;
  @override
  Future<void> setAudioContext(AudioContext ctx) async {
    audioContext = ctx;
  }

  @override
  Future<void> resume() async {
    state = PlayerState.playing;
  }

  @override
  PlayerState state = PlayerState.paused;
  @override
  Stream<void> get onPlayerComplete => const Stream.empty();
  @override
  Future<void> setReleaseMode(ReleaseMode mode) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> pause() async {
    state = PlayerState.paused;
  }

  @override
  Future<void> dispose() async {}
  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    state = PlayerState.playing;
    playCount++;
  }
}

class _ApplePlayer extends Fake implements MusicKit {
  MusicAuthorizationStatus authorization = MusicAuthorizationStatusAuthorized(
    null,
  );
  Completer<MusicAuthorizationStatus>? authorizationGate;
  Object? playError;
  int playCount = 0;
  @override
  Stream<MusicPlayerState> get onMusicPlayerStateChanged =>
      const Stream.empty();
  @override
  Stream<MusicPlayerQueue> get onPlayerQueueChanged => const Stream.empty();
  @override
  Future<MusicAuthorizationStatus> get authorizationStatus async =>
      authorizationGate == null
      ? authorization
      : await authorizationGate!.future;
  @override
  Future<void> setShuffleMode(MusicPlayerShuffleMode mode) async {}
  @override
  Future<void> setRepeatMode(MusicPlayerRepeatMode mode) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> play() async {
    if (playError case final error?) throw error;
    playCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('back_home/apple_music');
  late _ApplePlayer apple;
  late _LocalPlayer local;
  late AppSettingsController settings;
  late BackgroundMusicController music;
  Object? queueError;
  int queueRequests = 0;
  bool externalAudioPlaying = false;
  int systemVolumeRequests = 0;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IsometricRoomView.rendererEnabled = false;
    queueError = null;
    queueRequests = 0;
    externalAudioPlaying = false;
    systemVolumeRequests = 0;
    apple = _ApplePlayer();
    local = _LocalPlayer();
    settings = AppSettingsController();
    music = BackgroundMusicController(
      settingsController: settings,
      musicKit: apple,
      localPlayer: local,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'isExternalAudioPlaying') {
            return externalAudioPlaying;
          }
          if (call.method == 'setPlaybackVolume') systemVolumeRequests++;
          if (call.method == 'prepareFavoritesQueue') {
            queueRequests++;
            if (queueError case final error?) throw error;
            return {'title': 'Library song', 'subtitle': 'Artist'};
          }
          return null;
        });
  });

  test(
    'opening the app preserves external music even after volume changes',
    () async {
      externalAudioPlaying = true;
      await music.initialize();
      expect(local.playCount, 0);
      expect(
        local.audioContext!.iOS.options,
        contains(AVAudioSessionOptions.mixWithOthers),
      );
      expect(local.state, PlayerState.paused);
      expect(music.statusMessage, contains('another app'));
      settings.setMusicVolume(0.7);
      await Future<void>.delayed(Duration.zero);
      expect(local.state, PlayerState.paused);
      expect(local.playCount, 0);
      expect(systemVolumeRequests, 0);
      expect(queueRequests, 0);
    },
  );

  test(
    'external playback pauses local music and releasing it resumes music',
    () async {
      await music.initialize();
      expect(local.state, PlayerState.playing);
      externalAudioPlaying = true;
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(local.state, PlayerState.paused);
      externalAudioPlaying = false;
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(local.state, PlayerState.playing);
      expect(local.playCount, 1);
      expect(systemVolumeRequests, 0);
      music.dispose();
    },
  );

  test('returning to the app checks external music immediately', () async {
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await music.initialize();
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.paused,
    );
    externalAudioPlaying = true;
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    // Background checks are suspended until the app becomes active again.
    expect(local.state, PlayerState.playing);
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await Future<void>.delayed(Duration.zero);
    expect(local.state, PlayerState.paused);
    music.dispose();
  });

  test(
    'Apple Music failure does not start local music over external playback',
    () async {
      externalAudioPlaying = true;
      apple.authorization = MusicAuthorizationStatusDenied();
      expect(await music.switchToAppleMusic(), isFalse);
      expect(local.playCount, 0);
      expect(local.state, PlayerState.paused);
      expect(systemVolumeRequests, 0);
    },
  );
  tearDown(() async {
    music.dispose();
    settings.dispose();
    await Future<void>.delayed(Duration.zero);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    IsometricRoomView.rendererEnabled = true;
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'denied permission keeps local music and allows a later authorized retry',
    () async {
      apple.authorization = MusicAuthorizationStatusDenied();
      expect(await music.switchToAppleMusic(), isFalse);
      expect(music.source, MusicSource.builtIn);
      expect(music.statusMessage, 'Apple Music permission is off.');
      expect(music.isAppleMusicAvailable, isTrue);
      expect(local.state, PlayerState.playing);
      expect(queueRequests, 0);
      apple.authorization = MusicAuthorizationStatusAuthorized(null);
      expect(await music.switchToAppleMusic(), isTrue);
      expect(music.source, MusicSource.appleMusic);
      expect(apple.playCount, 1);
      expect(local.state, PlayerState.paused);
    },
  );

  test(
    'queue failures retain the real reason and do not disable iPhone support',
    () async {
      queueError = PlatformException(
        code: 'queue_failed',
        message: 'No library songs found.',
      );
      expect(await music.switchToAppleMusic(), isFalse);
      expect(music.statusMessage, 'No library songs found.');
      expect(music.source, MusicSource.builtIn);
      expect(music.isAppleMusicAvailable, isTrue);
      queueError = null;
      expect(await music.switchToAppleMusic(), isTrue);
      expect(queueRequests, 2);
    },
  );

  test('missing native bridge is actionable and can be retried', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(await music.switchToAppleMusic(), isFalse);
    expect(music.statusMessage, contains('Rebuild the iPhone app'));
    expect(music.isAppleMusicAvailable, isTrue);
    expect(music.source, MusicSource.builtIn);
  });

  test(
    'a playback failure cannot leave a false Apple Music selection',
    () async {
      apple.playError = PlatformException(
        code: 'play_failed',
        message: 'Playback not permitted.',
      );
      expect(await music.switchToAppleMusic(), isFalse);
      expect(music.source, MusicSource.builtIn);
      expect(music.statusMessage, 'Playback not permitted.');
      apple.playError = null;
      expect(await music.switchToAppleMusic(), isTrue);
      expect(queueRequests, 2);
    },
  );

  test(
    'pending authorization is not selected; repeated taps do not start another attempt',
    () async {
      apple.authorizationGate = Completer<MusicAuthorizationStatus>();
      final connection = music.switchToAppleMusic();
      await Future<void>.delayed(Duration.zero);
      expect(music.isSwitchingSource, isTrue);
      expect(music.source, MusicSource.builtIn);
      expect(await music.switchToAppleMusic(), isFalse);
      expect(apple.playCount, 0);
      apple.authorizationGate!.complete(
        MusicAuthorizationStatusAuthorized(null),
      );
      expect(await connection, isTrue);
      expect(queueRequests, 1);
      expect(music.isSwitchingSource, isFalse);
    },
  );

  test(
    'muted selection prepares the library without claiming audible playback',
    () async {
      settings.setMusicVolume(0);
      expect(await music.switchToAppleMusic(), isTrue);
      expect(music.source, MusicSource.appleMusic);
      expect(music.statusMessage, contains('muted'));
      expect(apple.playCount, 0);
      expect(queueRequests, 1);
    },
  );

  test(
    'Android does not expose the iPhone-only Apple Music integration',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(music.isAppleMusicAvailable, isFalse);
      expect(await music.switchToAppleMusic(), isFalse);
      expect(queueRequests, 0);
    },
  );

  testWidgets('radio sheet keeps a denied request visible and retryable', (
    tester,
  ) async {
    apple.authorization = MusicAuthorizationStatusDenied();
    final room = RoomEditorController();
    addTearDown(room.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomScreen(
            controller: room,
            settingsController: settings,
            musicController: music,
            onOpenShop: () {},
            isActive: true,
            isChromeVisible: false,
            isChromeInteractive: false,
            onRevealChrome: () {},
            onSubviewChanged: (_) {},
          ),
        ),
      ),
    );
    tester
        .widget<IsometricRoomView>(find.byType(IsometricRoomView))
        .onTapRadio!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Apple Music favorites'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Radio'), findsOneWidget);
    expect(find.text('Apple Music permission is off.'), findsOneWidget);
    expect(music.source, MusicSource.builtIn);
    apple.authorization = MusicAuthorizationStatusAuthorized(null);
    await tester.tap(find.text('Apple Music favorites'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Radio'), findsNothing);
    expect(music.source, MusicSource.appleMusic);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}
