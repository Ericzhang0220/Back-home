import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:music_kit/music_kit.dart';

import '../settings/app_settings_controller.dart';

/// Where the room's background music comes from.
enum MusicSource {
  /// The bundled playlist (assets/1.mp3 …) — the default for everyone.
  builtIn,

  /// The player's own Apple Music favorites — opt-in via the room's radio.
  appleMusic,
}

class BackgroundMusicController extends ChangeNotifier {
  BackgroundMusicController({
    required AppSettingsController settingsController,
    MusicKit? musicKit,
    AudioPlayer? localPlayer,
  }) : _settingsController = settingsController,
       _musicKit = musicKit ?? MusicKit(),
       _localPlayer = localPlayer ?? AudioPlayer() {
    _settingsController.addListener(_handleSettingsChanged);
  }

  static const MethodChannel _favoritesChannel = MethodChannel(
    'back_home/apple_music',
  );

  /// Bundled tracks, played in order and looped. Add more filenames here as
  /// they're dropped into assets/ (and listed under `assets:` in pubspec).
  static const List<String> _builtInTracks = [
    '1.mp3',
    '2.mp3',
    '3.mp3',
    '4.mp3',
    '5.mp3',
    '6.mp3',
  ];

  final AppSettingsController _settingsController;
  final MusicKit _musicKit;
  final AudioPlayer _localPlayer;

  StreamSubscription<MusicPlayerState>? _playerStateSubscription;
  StreamSubscription<MusicPlayerQueue>? _playerQueueSubscription;
  StreamSubscription<void>? _localCompleteSubscription;
  AppLifecycleListener? _lifecycleListener;
  Timer? _externalAudioTimer;
  Future<void>? _localPlaybackTask;
  bool _externalAudioCheckInProgress = false;
  bool _localAudioConfigured = false;
  bool _yieldingToExternalAudio = false;
  bool _initialized = false;

  MusicSource _source = MusicSource.builtIn;
  int _builtInIndex = 0;
  bool _localStarted = false;
  bool _appleInitialized = false;
  bool _isDisposed = false;
  bool _isPreparingQueue = false;
  bool _hasPreparedQueue = false;
  bool _appleAttemptFailed = false;
  bool _isSwitchingSource = false;
  String _statusMessage = 'Playing the Back Home playlist.';
  String? _currentTrackTitle;
  String? _currentTrackSubtitle;

  MusicSource get source => _source;
  // A failed request does not make a supported iPhone permanently unsupported.
  bool get isAppleMusicAvailable => _supportsAppleMusic;
  bool get isSwitchingSource => _isSwitchingSource;
  String get statusMessage => _statusMessage;
  String? get currentTrackTitle => _currentTrackTitle;
  String? get currentTrackSubtitle => _currentTrackSubtitle;

  /// Starts the built-in playlist. Apple Music is *not* touched here — it only
  /// starts once the player opts in through [switchToAppleMusic].
  Future<void> initialize() async {
    if (_isDisposed || _initialized) {
      return;
    }
    _initialized = true;

    try {
      // We advance the playlist ourselves on completion, so stop (don't loop)
      // at the end of each track.
      await _localPlayer.setReleaseMode(ReleaseMode.stop);
      _localCompleteSubscription = _localPlayer.onPlayerComplete.listen((_) {
        if (_source == MusicSource.builtIn && !_isSwitchingSource) {
          unawaited(_advanceBuiltIn());
        }
      });
      await _startBuiltIn();
      if (!_isDisposed && _supportsAppleMusic) {
        _lifecycleListener = AppLifecycleListener(
          onResume: () {
            unawaited(_monitorExternalAudio());
            _startExternalAudioTimer();
          },
          onInactive: _stopExternalAudioTimer,
          onHide: _stopExternalAudioTimer,
          onPause: _stopExternalAudioTimer,
        );
        if (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          _startExternalAudioTimer();
        }
      }
    } catch (_) {
      _setStatus('Background music could not start on this device.');
    }
  }

  Future<void> shutdown() async {
    dispose();
  }

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    _stopExternalAudioTimer();
    _lifecycleListener?.dispose();
    _settingsController.removeListener(_handleSettingsChanged);
    unawaited(_playerStateSubscription?.cancel());
    unawaited(_playerQueueSubscription?.cancel());
    unawaited(_localCompleteSubscription?.cancel());
    unawaited(_localPlayer.dispose());

    if (_appleInitialized && isAppleMusicAvailable) {
      unawaited(_pauseAppleDuringShutdown());
    }
    super.dispose();
  }

  // === Source switching (driven by the room's radio) =======================

  /// Opt into Apple Music favorites. Returns false (and stays on the built-in
  /// playlist) when Apple Music isn't available or the player declines access.
  Future<bool> switchToAppleMusic() async {
    if (_isDisposed || _isSwitchingSource) return false;
    if (!isAppleMusicAvailable) {
      _setStatus('Apple Music is not available on this device.');
      return false;
    }
    if (_source == MusicSource.appleMusic) return true;

    _isSwitchingSource = true;
    _appleAttemptFailed = false;
    _setStatus('Connecting to Apple Music…');
    try {
      try {
        // Keep the selected source unchanged until permission and playback
        // succeed. Await pausing so the two players cannot overlap.
        await _localPlaybackTask;
        await _localPlayer.pause();
        await _ensureAppleInitialized();
        if (!_appleAttemptFailed && await _ensureFavoritesPlaying()) {
          if (_isDisposed) return false;
          _source = MusicSource.appleMusic;
          notifyListeners();
          return true;
        }
      } catch (error) {
        _recordAppleFailure('Apple Music could not start. Please try again.');
        debugPrint('Apple Music connection failed: $error');
      }
      if (!_isDisposed) {
        final failureMessage = _statusMessage;
        await switchToBuiltIn();
        // Retain the cause instead of replacing it with the local playlist status.
        _setStatus(failureMessage);
      }
      return false;
    } finally {
      _isSwitchingSource = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Return to the bundled playlist (default source).
  Future<void> switchToBuiltIn() async {
    if (_isDisposed) {
      return;
    }
    if (_appleInitialized && _supportsAppleMusic) {
      try {
        await _musicKit.pause();
      } catch (_) {
        // Ignore — we're leaving Apple Music anyway.
      }
    }
    _source = MusicSource.builtIn;
    _localAudioConfigured = false;
    _currentTrackTitle = null;
    _currentTrackSubtitle = null;
    await _startBuiltIn();
    if (!_isDisposed) notifyListeners();
  }

  // === Built-in playlist ===================================================

  // Serialize local playback so a volume change or foreground check cannot
  // resume an older request after a newer external-music check has paused it.
  Future<void> _enqueueLocalPlayback(Future<void> Function() action) {
    final task = (_localPlaybackTask ?? Future<void>.value()).then((_) async {
      if (_isDisposed || _source != MusicSource.builtIn) return;
      await action();
    });
    _localPlaybackTask = task.catchError((Object error) {
      debugPrint('Background music update failed: $error');
    });
    return task;
  }

  Future<void> _startBuiltIn() =>
      _enqueueLocalPlayback(() => _updateBuiltInPlayback(restart: true));

  Future<void> _updateBuiltInPlayback({bool restart = false}) async {
    if (_supportsAppleMusic && !_localAudioConfigured) {
      // Preserve the user's external playback even before the first check.
      await _localPlayer.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: {AVAudioSessionOptions.mixWithOthers},
          ),
        ),
      );
      _localAudioConfigured = true;
    }
    if (await _yieldToExternalAudio()) return;
    if (_isDisposed || _source != MusicSource.builtIn) return;

    final volume = _settingsController.musicVolume;
    await _localPlayer.setVolume(volume);

    if (volume <= 0) {
      // Muted — keep it paused so we're not decoding audio for nothing.
      await _localPlayer.pause();
      _setStatus('Background music is muted in Back Home.');
      return;
    }

    if (!restart && _localPlayer.state == PlayerState.playing) return;
    if (!restart && _localStarted && _localPlayer.state == PlayerState.paused) {
      await _localPlayer.resume();
    } else {
      await _playBuiltInTrack(_builtInIndex);
    }
    _setStatus('Playing the Back Home playlist.');
  }

  Future<bool> _yieldToExternalAudio() async {
    var externalAudioPlaying = false;
    if (_supportsAppleMusic) {
      try {
        externalAudioPlaying =
            await _favoritesChannel.invokeMethod<bool>(
              'isExternalAudioPlaying',
            ) ??
            false;
      } on MissingPluginException {
        externalAudioPlaying = _yieldingToExternalAudio;
      } on PlatformException {
        externalAudioPlaying = _yieldingToExternalAudio;
      }
    }
    if (_isDisposed || _source != MusicSource.builtIn) return true;
    _yieldingToExternalAudio = externalAudioPlaying;
    if (!externalAudioPlaying) return false;
    if (_localPlayer.state == PlayerState.playing) await _localPlayer.pause();
    _setStatus('Background music is paused while another app plays.');
    return true;
  }

  void _startExternalAudioTimer() {
    _stopExternalAudioTimer();
    _externalAudioTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_monitorExternalAudio());
    });
  }

  void _stopExternalAudioTimer() {
    _externalAudioTimer?.cancel();
    _externalAudioTimer = null;
  }

  Future<void> _monitorExternalAudio() async {
    if (_isDisposed ||
        _isSwitchingSource ||
        _externalAudioCheckInProgress ||
        _source != MusicSource.builtIn) {
      return;
    }
    _externalAudioCheckInProgress = true;
    try {
      await _enqueueLocalPlayback(() async {
        if (_isSwitchingSource) return;
        final wasYielding = _yieldingToExternalAudio;
        if (!await _yieldToExternalAudio() && wasYielding) {
          await _updateBuiltInPlayback();
        }
      });
    } catch (error) {
      debugPrint('External audio check failed: $error');
    } finally {
      _externalAudioCheckInProgress = false;
    }
  }

  Future<void> _playBuiltInTrack(int index) async {
    if (_isDisposed || _source != MusicSource.builtIn) return;
    _builtInIndex = index % _builtInTracks.length;
    _localStarted = true;
    await _localPlayer.play(
      AssetSource(_builtInTracks[_builtInIndex]),
      volume: _settingsController.musicVolume,
    );
    if (_isDisposed) return;
    _currentTrackTitle = 'Back Home playlist';
    _currentTrackSubtitle =
        'Track ${_builtInIndex + 1} of ${_builtInTracks.length}';
    notifyListeners();
  }

  Future<void> _advanceBuiltIn() async {
    if (_isDisposed || _isSwitchingSource || _source != MusicSource.builtIn) {
      return;
    }
    await _enqueueLocalPlayback(() async {
      if (_isSwitchingSource || await _yieldToExternalAudio()) return;
      await _playBuiltInTrack(_builtInIndex + 1);
    });
  }

  // === Settings (volume) ===================================================

  void _handleSettingsChanged() {
    unawaited(_syncPlaybackPreference());
  }

  Future<void> _syncPlaybackPreference() async {
    if (_isDisposed || _isSwitchingSource) {
      return;
    }

    if (_source == MusicSource.builtIn) {
      await _enqueueLocalPlayback(_updateBuiltInPlayback);
      return;
    }

    // Apple Music source.
    if (!_appleInitialized || !isAppleMusicAvailable) {
      return;
    }
    try {
      await _applyPlaybackVolume();
      if (_settingsController.musicVolume <= 0) {
        await _musicKit.pause();
        _setStatus('Apple Music is muted in Back Home.');
        return;
      }
      await _ensureFavoritesPlaying();
    } on MissingPluginException {
      _recordAppleFailure(
        'Apple Music integration is missing. Rebuild the iPhone app.',
      );
    } catch (_) {
      _recordAppleFailure('Apple Music could not resume. Please try again.');
    }
  }

  // === Apple Music =========================================================

  Future<void> _ensureAppleInitialized() async {
    if (_appleInitialized || _isDisposed || !isAppleMusicAvailable) {
      return;
    }

    try {
      _playerStateSubscription = _musicKit.onMusicPlayerStateChanged.listen((
        state,
      ) {
        if (_source != MusicSource.appleMusic) {
          return;
        }
        if (state.playbackStatus == MusicPlayerPlaybackStatus.playing) {
          _setStatus('Playing your Apple Music favorites.');
        } else if (state.playbackStatus == MusicPlayerPlaybackStatus.paused) {
          _setStatus('Apple Music is paused.');
        }
      });

      _playerQueueSubscription = _musicKit.onPlayerQueueChanged.listen((queue) {
        if (_source != MusicSource.appleMusic) {
          return;
        }
        final entry = queue.currentEntry;
        _currentTrackTitle = entry?.title;
        _currentTrackSubtitle = entry?.subtitle;
        notifyListeners();
      });

      _appleInitialized = true;
    } on MissingPluginException {
      _recordAppleFailure(
        'Apple Music integration is missing. Rebuild the iPhone app.',
      );
    } catch (_) {
      _recordAppleFailure('Apple Music could not start. Please try again.');
    }
  }

  Future<bool> _ensureFavoritesPlaying() async {
    if (_isPreparingQueue || _isDisposed || !isAppleMusicAvailable) {
      return false;
    }

    _isPreparingQueue = true;
    try {
      final isAuthorized = await _ensureAuthorized();
      if (!isAuthorized || _isDisposed) {
        return false;
      }

      if (!_hasPreparedQueue) {
        final queueInfo = await _favoritesChannel
            .invokeMapMethod<String, Object?>(
              'prepareFavoritesQueue',
              <String, Object?>{'limit': 30},
            );

        if (_isDisposed) return false;
        _hasPreparedQueue = true;
        _currentTrackTitle = queueInfo?['title'] as String?;
        _currentTrackSubtitle = queueInfo?['subtitle'] as String?;
      }

      await _musicKit.setShuffleMode(MusicPlayerShuffleMode.songs);
      await _musicKit.setRepeatMode(MusicPlayerRepeatMode.all);
      await _applyPlaybackVolume();
      if (_isDisposed) return false;
      if (_settingsController.musicVolume <= 0) {
        _setStatus('Apple Music is muted in Back Home.');
        return true;
      }
      await _musicKit.play();
      _setStatus('Playing your Apple Music favorites.');
      return true;
    } on MissingPluginException {
      _recordAppleFailure(
        'Apple Music integration is missing. Rebuild the iPhone app.',
      );
    } on PlatformException catch (error) {
      _recordAppleFailure(
        error.message ?? 'Apple Music could not prepare songs.',
      );
    } catch (_) {
      _recordAppleFailure(
        'Apple Music could not prepare songs. Please try again.',
      );
    } finally {
      _isPreparingQueue = false;
    }
    return false;
  }

  Future<void> _applyPlaybackVolume() async {
    if (!isAppleMusicAvailable || _isDisposed) {
      return;
    }

    try {
      await _favoritesChannel.invokeMethod<void>(
        'setPlaybackVolume',
        <String, Object?>{'volume': _settingsController.musicVolume},
      );
    } on MissingPluginException {
      rethrow;
    } on PlatformException {
      // Keep playback available if iOS cannot expose the system volume slider.
    }
  }

  Future<bool> _ensureAuthorized() async {
    final currentStatus = await _musicKit.authorizationStatus;
    switch (currentStatus) {
      case MusicAuthorizationStatusAuthorized():
        return true;
      case MusicAuthorizationStatusDenied():
        _setStatus('Apple Music permission is off.');
        return false;
      case MusicAuthorizationStatusRestricted():
        _setStatus('Apple Music is restricted on this device.');
        return false;
      case MusicAuthorizationStatusInitial() ||
          MusicAuthorizationStatusNotDetermined():
        final requestedStatus = await _musicKit.requestAuthorizationStatus(
          startScreenMessage:
              'Back Home can play favorites from your Apple Music library.',
        );
        if (requestedStatus is MusicAuthorizationStatusAuthorized) {
          return true;
        }

        _setStatus('Apple Music permission is needed to play favorites.');
        return false;
    }
  }

  Future<void> _pauseAppleDuringShutdown() async {
    try {
      await _musicKit.pause();
    } catch (_) {
      // Ignore shutdown issues during app teardown.
    }
  }

  void _recordAppleFailure(String message) {
    _appleAttemptFailed = true;
    _hasPreparedQueue = false;
    debugPrint('Apple Music: $message');
    _setStatus(message);
  }

  void _setStatus(String message) {
    if (_statusMessage == message || _isDisposed) {
      return;
    }

    _statusMessage = message;
    notifyListeners();
  }

  bool get _supportsAppleMusic {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.iOS;
  }
}
