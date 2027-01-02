import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/services/background_playback_bridge.dart';
import '../data/services/local_storage_service.dart';
import '../data/services/native_dsp_player_service.dart';
import '../domain/entities/audio_sync_models.dart';
import '../domain/entities/song.dart';

enum PlayerRepeatMode {
  off,
  all,
  one,
}

abstract class SyncPlaybackObserver {
  bool get isReceiverPlaybackLocked;

  void onHostPlaybackEvent({
    required SyncPlaybackCommandType type,
    required Song? song,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required double playbackSpeed,
  });

  /// Returns an overriding next [Song] from Collaborative Party Queue when
  /// the Host's current song finishes, or null to fall back to local queue.
  Song? consumeNextPartyQueueSong();
}

/// Global local-audio player routing supported local files through the
/// native C++17 DesiBeats DSP audio pipeline (`AAudio` / `OpenSL ES` + `MediaCodec`)
/// when available, while preserving `MusicForegroundService` lock-screen controls
/// and falling back safely to `just_audio` or a test clock when unavailable.
class PlayerProvider extends ChangeNotifier {
  PlayerProvider({
    this._onTrackStarted,
    NativeDspPlayerService? nativePlayerService,
    LocalStorageService? storage,
  })  : _nativeService = nativePlayerService,
        _storageService = storage {
    _initBackgroundBridge();
    _backendInitFuture = _initAudioBackends();
  }

  static const String _kLastPlaybackKey = 'desibeats_last_playback_state_v1';

  final void Function(String songId)? _onTrackStarted;
  final NativeDspPlayerService? _nativeService;
  final LocalStorageService? _storageService;
  final Random _random = Random();

  BackgroundPlaybackBridge? _backgroundBridge;
  AudioPlayer? _audioPlayer;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<NativePlayerEvent>? _nativeEventSub;
  Timer? _fallbackTimer;
  Future<void>? _backendInitFuture;
  bool _useFallbackClock = false;
  bool _nativeBackendReady = false;
  bool _usingNativeDspForCurrentTrack = false;
  bool _currentTrackSourcePrepared = false;
  String? _dspRoutingStatus;

  List<Song> _queue = const [];
  List<int> _shuffledOrder = const [];
  int _currentIndex = -1;
  bool _shuffleEnabled = false;
  PlayerRepeatMode _repeatMode = PlayerRepeatMode.off;
  bool _autoplayEnabled = true;
  bool _gaplessEnabled = true;
  int _crossfadeDurationSeconds = 0;
  bool _autoResumeEnabled = true;
  bool _autoResumeAttempted = false;

  // Smart Sleep Timer state
  Timer? _sleepTimer;
  bool _sleepTimerActive = false;
  Duration? _sleepTimerRemaining;
  bool _sleepWaitForTrackEnd = false;
  bool _sleepFadeOutEnabled = true;
  double _sleepFadeGain = 1.0;

  // Pre-transition tracking for Gapless & Crossfade
  bool _gaplessPreloadedForCurrent = false;
  bool _crossfadeTriggeredForCurrent = false;
  int? _pendingGaplessNextIdx;
  int _lastPersistedPositionMs = -10000;
  DateTime? _seekGuardUntil;
  Duration? _pendingSeekTarget;

  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _playbackSpeed = 1.0;
  String? _errorMessage;
  bool _handlingTrackEnd = false;
  String? _activeSourceLabel;
  SyncPlaybackObserver? _syncObserver;

  List<Song> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  Song? get currentSong =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;
  bool get hasTrack => currentSong != null;
  bool get shuffleEnabled => _shuffleEnabled;
  PlayerRepeatMode get repeatMode => _repeatMode;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  Duration get position => _position;
  double get playbackSpeed => _playbackSpeed;
  bool get isSyncPlaybackLocked => _syncObserver?.isReceiverPlaybackLocked ?? false;

  void attachSyncObserver(SyncPlaybackObserver? observer) {
    _syncObserver = observer;
  }

  void _emitHostSyncEvent(SyncPlaybackCommandType type) {
    if (isSyncPlaybackLocked) return;
    _syncObserver?.onHostPlaybackEvent(
      type: type,
      song: currentSong,
      positionMs: _position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      isPlaying: _isPlaying,
      playbackSpeed: _playbackSpeed,
    );
  }

  /// Stops local player streams when joining as a Multi-Device Sync Receiver
  /// so no duplicate audio plays alongside incoming Host UDP audio.
  Future<void> stopLocalPlaybackForSyncReceiver() async {
    _fallbackTimer?.cancel();
    _isPlaying = false;
    _isBuffering = false;
    _usingNativeDspForCurrentTrack = false;
    _currentTrackSourcePrepared = false;
    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      try {
        await player.stop();
      } catch (_) {}
    }
    if (!isSyncPlaybackLocked) {
      await _backgroundBridge?.stop();
    }
    notifyListeners();
  }
  Duration get duration {
    final trackDuration = currentSong?.duration ?? Duration.zero;
    return _duration > Duration.zero ? _duration : trackDuration;
  }

  String? get errorMessage => _errorMessage;
  String get activeSourceLabel => _activeSourceLabel ?? 'Local Music Library';
  bool get isCustomDspActive => _usingNativeDspForCurrentTrack;
  String get dspRoutingStatus =>
      _dspRoutingStatus ??
      (_usingNativeDspForCurrentTrack
          ? 'DesiBeats C++17 DSP Engine (32-bit Float)'
          : 'Standard Player Fallback');

  double get progress {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    return (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  List<Song> get upcomingSongs {
    if (!hasTrack) return const [];
    if (_shuffleEnabled && _shuffledOrder.isNotEmpty) {
      final posInShuffle = _shuffledOrder.indexOf(_currentIndex);
      if (posInShuffle == -1) return const [];
      return _shuffledOrder
          .skip(posInShuffle + 1)
          .map((idx) => _queue[idx])
          .toList(growable: false);
    }
    if (_currentIndex + 1 >= _queue.length) return const [];
    return _queue.sublist(_currentIndex + 1);
  }

  void setAutoplayEnabled(bool enabled) {
    _autoplayEnabled = enabled;
  }

  bool get gaplessEnabled => _gaplessEnabled;
  int get crossfadeDurationSeconds => _crossfadeDurationSeconds;
  bool get autoResumeEnabled => _autoResumeEnabled;

  // Smart Sleep Timer getters
  bool get hasActiveSleepTimer => _sleepTimerActive;
  Duration? get sleepTimerRemaining => _sleepTimerRemaining;
  bool get sleepTimerEndOfSong => _sleepWaitForTrackEnd;
  double get sleepTimerFadeGain => _sleepFadeGain;

  void setGaplessEnabled(bool enabled) {
    if (_gaplessEnabled == enabled) return;
    _gaplessEnabled = enabled;
    unawaited(_nativeService?.setGaplessEnabled(enabled));
    if (!enabled) {
      _gaplessPreloadedForCurrent = false;
      _pendingGaplessNextIdx = null;
      unawaited(_nativeService?.preloadNext(''));
    }
    notifyListeners();
  }

  void setCrossfadeDurationSeconds(int seconds) {
    final clamped = seconds.clamp(0, 12);
    if (_crossfadeDurationSeconds == clamped) return;
    _crossfadeDurationSeconds = clamped;
    notifyListeners();
  }

  void setAutoResumeEnabled(bool enabled) {
    _autoResumeEnabled = enabled;
  }

  /// Starts a Smart Sleep Timer with either a timed countdown (and optional
  /// smooth fade-out or "wait until current track ends"), or pure End-of-Song mode.
  void startSleepTimer({
    Duration? duration,
    bool finishCurrentSong = false,
    bool fadeOut = true,
  }) {
    _sleepTimer?.cancel();
    _sleepTimerActive = true;
    _sleepWaitForTrackEnd = finishCurrentSong;
    _sleepFadeOutEnabled = fadeOut;
    _sleepTimerRemaining = duration;
    _applySleepFadeGain(1.0);

    if (duration == null) {
      // Pure "Pause at End of Current Song" smart mode
      _sleepWaitForTrackEnd = true;
      notifyListeners();
      return;
    }

    if (duration <= Duration.zero) {
      unawaited(_completeSleepTimerAction());
      return;
    }

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_sleepTimerActive) return;
      final rem = _sleepTimerRemaining;
      if (rem == null) return;
      final nextRem = rem - const Duration(seconds: 1);
      if (nextRem <= Duration.zero) {
        _sleepTimer?.cancel();
        _sleepTimerRemaining = Duration.zero;
        if (_sleepWaitForTrackEnd && _isPlaying && hasTrack) {
          // Wait gracefully for current song to finish before pausing
          _applySleepFadeGain(1.0);
          notifyListeners();
        } else {
          unawaited(_completeSleepTimerAction());
        }
        return;
      }

      _sleepTimerRemaining = nextRem;
      if (_sleepFadeOutEnabled &&
          !_sleepWaitForTrackEnd &&
          nextRem.inSeconds <= 8 &&
          _isPlaying) {
        final targetGain = (nextRem.inSeconds / 8.0).clamp(0.06, 1.0);
        _applySleepFadeGain(targetGain);
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void extendSleepTimer(Duration extra) {
    if (!_sleepTimerActive) {
      startSleepTimer(duration: extra);
      return;
    }
    final cur = _sleepTimerRemaining ?? Duration.zero;
    _sleepTimerRemaining = cur + extra;
    _applySleepFadeGain(1.0);
    if (_sleepTimer == null || !(_sleepTimer!.isActive)) {
      startSleepTimer(
        duration: _sleepTimerRemaining,
        finishCurrentSong: _sleepWaitForTrackEnd,
        fadeOut: _sleepFadeOutEnabled,
      );
      return;
    }
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerActive = false;
    _sleepTimerRemaining = null;
    _sleepWaitForTrackEnd = false;
    _applySleepFadeGain(1.0);
    notifyListeners();
  }

  Future<void> _completeSleepTimerAction() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerActive = false;
    _sleepTimerRemaining = null;
    _sleepWaitForTrackEnd = false;
    if (_isPlaying) {
      await togglePlayPause();
    }
    _applySleepFadeGain(1.0);
    await _savePlaybackSnapshot(force: true);
    notifyListeners();
  }

  void _applySleepFadeGain(double gain) {
    final safe = gain.clamp(0.0, 1.0).toDouble();
    _sleepFadeGain = safe;
    unawaited(_nativeService?.setSleepFadeGain(safe));
    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      try {
        unawaited(player.setVolume(safe));
      } catch (_) {}
    }
  }

  final ValueNotifier<int> openNowPlayingSignal = ValueNotifier<int>(0);

  void _initBackgroundBridge() {
    _backgroundBridge = BackgroundPlaybackBridge(
      onPlay: () {
        if (isSyncPlaybackLocked) return;
        if (!_isPlaying) togglePlayPause();
      },
      onPause: () {
        if (isSyncPlaybackLocked) return;
        if (_isPlaying) togglePlayPause();
      },
      onNext: () {
        if (isSyncPlaybackLocked) return;
        next();
      },
      onPrevious: () {
        if (isSyncPlaybackLocked) return;
        previous();
      },
      onSeekTo: (pos) {
        if (isSyncPlaybackLocked) return;
        seekTo(pos);
      },
      onForward10: () {
        if (isSyncPlaybackLocked) return;
        seekRelative(const Duration(seconds: 10));
      },
      onRewind10: () {
        if (isSyncPlaybackLocked) return;
        seekRelative(const Duration(seconds: -10));
      },
      onOpenNowPlaying: () {
        if (hasTrack) {
          openNowPlayingSignal.value += 1;
        }
      },
    );
  }

  /// Dispatches a notification/MediaSession command (useful for unit testing & bridges).
  @visibleForTesting
  void handleBackgroundCommand(String command) {
    _backgroundBridge?.handleCommand(command);
  }

  Future<void> _initAudioBackends() async {
    final native = _nativeService;
    if (native != null && native.isSupportedPlatform) {
      final handle = await native.getDspEngineHandle();
      if (handle != null) {
        _nativeBackendReady = true;
        _nativeEventSub = native.events.listen(_onNativeEvent);
      }
    }

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      final player = AudioPlayer();
      _audioPlayer = player;

      _playerStateSub = player.playerStateStream.listen((state) {
        if (_usingNativeDspForCurrentTrack) return;
        final nextBuffering =
            state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
        final nextPlaying = state.playing;

        bool changed = false;
        if (_isBuffering != nextBuffering) {
          _isBuffering = nextBuffering;
          changed = true;
        }
        if (_isPlaying != nextPlaying) {
          _isPlaying = nextPlaying;
          changed = true;
        }

        if (changed) {
          notifyListeners();
          _syncBackgroundNotification();
        }

        if (state.processingState == ProcessingState.completed &&
            !_handlingTrackEnd) {
          _handleTrackEnded();
        }
      });

      _positionSub = player.positionStream.listen((pos) {
        if (_usingNativeDspForCurrentTrack) return;
        if (_shouldIgnoreStalePosition(pos)) return;
        if ((pos - _position).abs() >= const Duration(milliseconds: 250)) {
          _position = pos;
          notifyListeners();
          _checkPreTransitionTriggers();
          _maybePersistPlaybackPosition();
        }
      });

      _durationSub = player.durationStream.listen((dur) {
        if (_usingNativeDspForCurrentTrack) return;
        if (dur != null && dur > Duration.zero && dur != _duration) {
          _duration = dur;
          notifyListeners();
          _syncBackgroundNotification();
        }
      });
    } catch (_) {
      if (!_nativeBackendReady) {
        _useFallbackClock = true;
      }
      _audioPlayer = null;
    }
  }

  bool _shouldIgnoreStalePosition(Duration incoming) {
    final until = _seekGuardUntil;
    final target = _pendingSeekTarget;
    if (until == null || target == null) return false;
    if (DateTime.now().isAfter(until)) {
      _seekGuardUntil = null;
      _pendingSeekTarget = null;
      return false;
    }
    return (incoming - target).abs() > const Duration(milliseconds: 1200);
  }

  void _onNativeEvent(NativePlayerEvent evt) {
    if (!_usingNativeDspForCurrentTrack) return;
    switch (evt.event) {
      case 'tick':
      case 'state':
      case 'focus_resumed':
      case 'focus_paused':
      case 'focus_lost':
      case 'becoming_noisy':
        final posMs = (evt.data['positionMs'] as num?)?.toInt();
        final durMs = (evt.data['durationMs'] as num?)?.toInt();
        final playing = evt.data['isPlaying'] as bool?;
        bool changed = false;
        if (posMs != null) {
          final nextPos = Duration(milliseconds: max(0, posMs));
          if (!_shouldIgnoreStalePosition(nextPos) &&
              (nextPos - _position).abs() >= const Duration(milliseconds: 200)) {
            _position = nextPos;
            changed = true;
          }
        }
        bool durUpdated = false;
        if (durMs != null && durMs > 0) {
          final nextDur = Duration(milliseconds: durMs);
          if (nextDur != _duration) {
            _duration = nextDur;
            changed = true;
            durUpdated = true;
          }
        }
        if (playing != null && playing != _isPlaying) {
          _isPlaying = playing;
          _isBuffering = false;
          changed = true;
          _syncBackgroundNotification();
        } else if (durUpdated) {
          _syncBackgroundNotification();
        }
        if (changed) {
          notifyListeners();
          _checkPreTransitionTriggers();
          _maybePersistPlaybackPosition();
        }
      case 'gapless_advanced':
        _handleNativeGaplessAdvanced(
          posMs: (evt.data['positionMs'] as num?)?.toInt() ?? 0,
          durMs: (evt.data['durationMs'] as num?)?.toInt() ?? 0,
        );
      case 'completed':
        if (!_handlingTrackEnd) {
          _handleTrackEnded();
        }
    }
  }

  void _handleNativeGaplessAdvanced({
    required int posMs,
    required int durMs,
  }) {
    final nextIdx = _pendingGaplessNextIdx;
    _pendingGaplessNextIdx = null;
    _gaplessPreloadedForCurrent = false;
    _crossfadeTriggeredForCurrent = false;
    if (nextIdx == null || nextIdx < 0 || nextIdx >= _queue.length) return;
    _currentIndex = nextIdx;
    _position = Duration(milliseconds: max(0, posMs));
    if (durMs > 0) {
      _duration = Duration(milliseconds: durMs);
    } else if (_queue[nextIdx].duration > Duration.zero) {
      _duration = _queue[nextIdx].duration;
    }
    _isPlaying = true;
    final song = currentSong;
    if (song != null) {
      _onTrackStarted?.call(song.id);
    }
    notifyListeners();
    _syncBackgroundNotification();
    _emitHostSyncEvent(SyncPlaybackCommandType.next);
    unawaited(_savePlaybackSnapshot(force: true));
  }

  void _checkPreTransitionTriggers() {
    if (!_isPlaying || !hasTrack || isSyncPlaybackLocked) return;
    if (_handlingTrackEnd || _repeatMode == PlayerRepeatMode.one) return;
    if (!_autoplayEnabled && _repeatMode == PlayerRepeatMode.off) return;

    final totalMs = duration.inMilliseconds;
    if (totalMs <= 2000) return;
    final remainingMs = totalMs - _position.inMilliseconds;

    // 1. Crossfade transition trigger
    if (_crossfadeDurationSeconds > 0 && !_crossfadeTriggeredForCurrent) {
      final thresholdMs = _crossfadeDurationSeconds * 1000;
      if (remainingMs > 150 && remainingMs <= thresholdMs) {
        final nextIdx = _resolveNextIndex(ignoreRepeatOne: false);
        if (nextIdx != null && nextIdx != _currentIndex) {
          _crossfadeTriggeredForCurrent = true;
          unawaited(_triggerCrossfadeToIndex(nextIdx));
        }
      }
      return;
    }

    // 2. Gapless next-track preloading cleanly before EOF
    if (_gaplessEnabled &&
        _crossfadeDurationSeconds == 0 &&
        !_gaplessPreloadedForCurrent &&
        _usingNativeDspForCurrentTrack &&
        remainingMs > 200 &&
        remainingMs <= 8000) {
      final nextIdx = _resolveNextIndex(ignoreRepeatOne: false);
      if (nextIdx != null && nextIdx < _queue.length) {
        final uri = _queue[nextIdx].playbackUri;
        if (uri.isNotEmpty) {
          _gaplessPreloadedForCurrent = true;
          _pendingGaplessNextIdx = nextIdx;
          unawaited(_nativeService?.preloadNext(uri));
        }
      }
    }
  }

  Future<void> _triggerCrossfadeToIndex(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= _queue.length) return;
    _currentIndex = nextIdx;
    _gaplessPreloadedForCurrent = false;
    _pendingGaplessNextIdx = null;
    final nextSong = _queue[nextIdx];
    final uri = nextSong.playbackUri;

    if (_usingNativeDspForCurrentTrack &&
        _nativeService != null &&
        uri.isNotEmpty &&
        !uri.contains('youtube.com')) {
      final ok = await _nativeService.crossfadeTo(
        uri,
        crossfadeMs: _crossfadeDurationSeconds * 1000,
      );
      if (ok) {
        _position = Duration.zero;
        _duration = nextSong.duration > Duration.zero
            ? nextSong.duration
            : const Duration(minutes: 3);
        _onTrackStarted?.call(nextSong.id);
        notifyListeners();
        _syncBackgroundNotification();
        _emitHostSyncEvent(SyncPlaybackCommandType.next);
        await _savePlaybackSnapshot(force: true);
        return;
      }
    }

    await _loadAndPlayCurrent(hostSyncType: SyncPlaybackCommandType.next);
  }

  Future<void> _maybePersistPlaybackPosition() async {
    if ((_position.inMilliseconds - _lastPersistedPositionMs).abs() >= 3000) {
      await _savePlaybackSnapshot();
    }
  }

  Future<void> _savePlaybackSnapshot({bool force = false}) async {
    final storage = _storageService;
    final song = currentSong;
    if (storage == null || song == null) return;
    if (!force &&
        (_position.inMilliseconds - _lastPersistedPositionMs).abs() < 2500) {
      return;
    }
    _lastPersistedPositionMs = _position.inMilliseconds;
    final payload = jsonEncode({
      'songId': song.id,
      'queueIds': _queue.map((s) => s.id).take(250).toList(),
      'sourceLabel': _activeSourceLabel ?? song.folderName,
      'positionMs': _position.inMilliseconds,
      'shuffleEnabled': _shuffleEnabled,
      'repeatMode': _repeatMode.index,
      'playbackSpeed': _playbackSpeed,
      'savedAtEpochMs': DateTime.now().millisecondsSinceEpoch,
    });
    await storage.setString(_kLastPlaybackKey, payload);
  }

  /// Auto Resume: restores the previously active track, queue, and exact
  /// playback position from persistent storage without interrupting active playback.
  Future<bool> restoreLastPlaybackSession(List<Song> librarySongs) async {
    if (_autoResumeAttempted ||
        !_autoResumeEnabled ||
        hasTrack ||
        isSyncPlaybackLocked ||
        librarySongs.isEmpty) {
      return false;
    }
    _autoResumeAttempted = true;
    try {
      await _backendInitFuture;
    } catch (_) {}
    if (hasTrack || isSyncPlaybackLocked) return false;
    final storage = _storageService;
    if (storage == null) return false;
    final raw = storage.getString(_kLastPlaybackKey);
    if (raw == null || raw.isEmpty) return false;

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final savedSongId = map['songId'] as String?;
      if (savedSongId == null || savedSongId.isEmpty) return false;

      final byId = {for (final s in librarySongs) s.id: s};
      final targetSong = byId[savedSongId];
      if (targetSong == null) return false;

      final queueIds = ((map['queueIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      final restoredQueue = <Song>[
        for (final id in queueIds)
          if (byId.containsKey(id)) byId[id]!,
      ];
      if (restoredQueue.isEmpty || !restoredQueue.any((s) => s.id == savedSongId)) {
        restoredQueue.insert(0, targetSong);
      }

      final targetIdx = restoredQueue.indexWhere((s) => s.id == savedSongId);
      final posMs = (map['positionMs'] as num?)?.toInt() ?? 0;
      final restoredPos = Duration(milliseconds: max(0, posMs));

      _queue = restoredQueue;
      _currentIndex = targetIdx >= 0 ? targetIdx : 0;
      _activeSourceLabel =
          (map['sourceLabel'] as String?) ?? targetSong.folderName;
      _shuffleEnabled = map['shuffleEnabled'] as bool? ?? false;
      final repIdx = (map['repeatMode'] as num?)?.toInt() ?? 0;
      _repeatMode = PlayerRepeatMode.values[
          repIdx.clamp(0, PlayerRepeatMode.values.length - 1)];
      _playbackSpeed =
          ((map['playbackSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0);
      _rebuildShuffledOrder(anchorIndex: _currentIndex);

      _duration = targetSong.duration > Duration.zero
          ? targetSong.duration
          : const Duration(minutes: 3);
      final clampedPos = restoredPos > _duration ? Duration.zero : restoredPos;
      _position = clampedPos;
      _isPlaying = false;
      _isBuffering = false;
      _currentTrackSourcePrepared = false;

      final uriString = targetSong.playbackUri;
      if (_nativeBackendReady &&
          _nativeService != null &&
          uriString.isNotEmpty &&
          !uriString.contains('youtube.com')) {
        final opened = await _nativeService.openAndPlay(
          uriString,
          autoPlay: false,
        );
        if (opened) {
          _usingNativeDspForCurrentTrack = true;
          _currentTrackSourcePrepared = true;
          await _nativeService.setPlaybackSpeed(_playbackSpeed);
          if (clampedPos > Duration.zero) {
            await _nativeService.seekTo(clampedPos);
          }
        }
      } else if (_audioPlayer != null &&
          !_useFallbackClock &&
          uriString.isNotEmpty) {
        try {
          await _audioPlayer!.setAudioSource(AudioSource.uri(Uri.parse(uriString)));
          await _audioPlayer!.setSpeed(_playbackSpeed);
          if (clampedPos > Duration.zero) {
            await _audioPlayer!.seek(clampedPos);
          }
          _currentTrackSourcePrepared = true;
        } catch (_) {}
      }

      notifyListeners();
      _syncBackgroundNotification();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _syncBackgroundNotification() {
    final song = currentSong;
    if (song == null) {
      _backgroundBridge?.stop();
      return;
    }
    _backgroundBridge?.updatePlaybackState(
      title: song.title,
      artist: song.artist,
      isPlaying: _isPlaying,
      duration: duration,
      position: _position,
    );
  }

  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool shuffle = false,
    String? sourceLabel,
  }) async {
    if (isSyncPlaybackLocked) return;
    final targetQueue = (queue != null && queue.isNotEmpty)
        ? List<Song>.from(queue)
        : [song];

    var targetIndex = targetQueue.indexWhere((s) => s.id == song.id);
    if (targetIndex == -1) {
      targetQueue.insert(0, song);
      targetIndex = 0;
    }

    _queue = targetQueue;
    _currentIndex = targetIndex;
    _shuffleEnabled = shuffle;
    _activeSourceLabel = sourceLabel ?? song.folderName;
    _rebuildShuffledOrder(anchorIndex: targetIndex);
    await _loadAndPlayCurrent();
  }

  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool shuffle = false,
    String? sourceLabel,
  }) async {
    if (isSyncPlaybackLocked || songs.isEmpty) return;
    _queue = List<Song>.from(songs);
    _shuffleEnabled = shuffle;
    final safeIndex = shuffle
        ? _random.nextInt(_queue.length)
        : startIndex.clamp(0, _queue.length - 1);
    _currentIndex = safeIndex;
    _activeSourceLabel = sourceLabel ?? _queue[safeIndex].folderName;
    _rebuildShuffledOrder(anchorIndex: safeIndex);
    await _loadAndPlayCurrent();
  }

  Future<void> _loadAndPlayCurrent({
    SyncPlaybackCommandType hostSyncType = SyncPlaybackCommandType.trackInfo,
    Duration initialPosition = Duration.zero,
  }) async {
    final song = currentSong;
    if (song == null) return;

    _errorMessage = null;
    _position = initialPosition > Duration.zero ? initialPosition : Duration.zero;
    _currentTrackSourcePrepared = false;
    _gaplessPreloadedForCurrent = false;
    _crossfadeTriggeredForCurrent = false;
    _pendingGaplessNextIdx = null;
    _duration = song.duration > Duration.zero
        ? song.duration
        : const Duration(minutes: 3);
    _isBuffering = !_useFallbackClock && (_nativeBackendReady || _audioPlayer != null);
    _isPlaying = true;
    notifyListeners();
    _syncBackgroundNotification();
    _emitHostSyncEvent(hostSyncType);
    unawaited(_savePlaybackSnapshot(force: true));

    _onTrackStarted?.call(song.id);

    final uriString = song.playbackUri;
    if (uriString.isEmpty) {
      _usingNativeDspForCurrentTrack = false;
      _dspRoutingStatus = 'Missing audio URI';
      _errorMessage = 'Audio file path is missing.';
      _isPlaying = false;
      _isBuffering = false;
      notifyListeners();
      return;
    }

    final isRemoteUnsupported = uriString.contains('youtube.com') ||
        uriString.contains('youtu.be');
    if (_nativeBackendReady && _nativeService != null && !isRemoteUnsupported) {
      await _audioPlayer?.stop();
      final started = await _nativeService.openAndPlay(uriString, autoPlay: true);
      if (started) {
        if (initialPosition > Duration.zero) {
          await _nativeService.seekTo(initialPosition);
        }
        if (_playbackSpeed != 1.0) {
          await _nativeService.setPlaybackSpeed(_playbackSpeed);
        }
        _usingNativeDspForCurrentTrack = true;
        _currentTrackSourcePrepared = true;
        _isBuffering = false;
        _dspRoutingStatus = 'DesiBeats C++17 DSP Engine (Active)';
        notifyListeners();
        _syncBackgroundNotification();
        return;
      }
    }

    _usingNativeDspForCurrentTrack = false;
    _dspRoutingStatus = isRemoteUnsupported
        ? 'External stream (DSP bypass: unsupported source)'
        : 'Fallback playback (DSP inactive for this source)';

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      try {
        await player.setAudioSource(AudioSource.uri(Uri.parse(uriString)));
        if (initialPosition > Duration.zero) {
          await player.seek(initialPosition);
        }
        if (_playbackSpeed != 1.0) {
          await player.setSpeed(_playbackSpeed);
        }
        _currentTrackSourcePrepared = true;
        await player.play();
      } catch (e) {
        debugPrint('[NocturnePlayer] playback error: $e');
        if (e.toString().contains('MissingPluginException')) {
          _useFallbackClock = true;
          _isBuffering = false;
          _startFallbackTicker();
          notifyListeners();
        } else {
          _errorMessage = 'Cannot play this audio file on device.';
          _isPlaying = false;
          _isBuffering = false;
          notifyListeners();
          _syncBackgroundNotification();
        }
      }
    } else {
      _isBuffering = false;
      _startFallbackTicker();
    }
  }

  Future<void> togglePlayPause() async {
    if (isSyncPlaybackLocked || !hasTrack) return;
    final resumePos = _position >= duration ? Duration.zero : _position;
    if (!_isPlaying && !_currentTrackSourcePrepared) {
      await _loadAndPlayCurrent(
        initialPosition: resumePos,
        hostSyncType: SyncPlaybackCommandType.resume,
      );
      return;
    }
    if (_usingNativeDspForCurrentTrack && _nativeService != null) {
      if (_isPlaying) {
        await _nativeService.pause();
        _isPlaying = false;
        _emitHostSyncEvent(SyncPlaybackCommandType.pause);
      } else {
        final resumed = await _nativeService.play();
        if (!resumed) {
          await _loadAndPlayCurrent(
            initialPosition: resumePos,
            hostSyncType: SyncPlaybackCommandType.resume,
          );
          return;
        }
        if (resumePos == Duration.zero && _position >= duration) {
          _position = Duration.zero;
        }
        _isPlaying = true;
        _emitHostSyncEvent(SyncPlaybackCommandType.resume);
      }
      notifyListeners();
      _syncBackgroundNotification();
      unawaited(_savePlaybackSnapshot(force: true));
      return;
    }

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      if (_isPlaying) {
        await player.pause();
        _emitHostSyncEvent(SyncPlaybackCommandType.pause);
      } else {
        await player.play();
        _emitHostSyncEvent(SyncPlaybackCommandType.resume);
      }
      return;
    }

    _isPlaying = !_isPlaying;
    if (_isPlaying) {
      _startFallbackTicker();
      _emitHostSyncEvent(SyncPlaybackCommandType.resume);
    } else {
      _fallbackTimer?.cancel();
      _emitHostSyncEvent(SyncPlaybackCommandType.pause);
    }
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    if (isSyncPlaybackLocked) return;
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    _playbackSpeed = clamped;
    notifyListeners();
    _emitHostSyncEvent(SyncPlaybackCommandType.setSpeed);

    if (_usingNativeDspForCurrentTrack && _nativeService != null) {
      await _nativeService.setPlaybackSpeed(clamped);
      return;
    }

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      try {
        await player.setSpeed(clamped);
      } catch (_) {}
    }
  }

  Future<void> seekTo(Duration target) async {
    if (isSyncPlaybackLocked || !hasTrack) return;
    final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 0;
    final clampedMs = target.inMilliseconds.clamp(0, maxMs);
    final clamped = Duration(milliseconds: clampedMs);
    _position = clamped;
    _pendingSeekTarget = clamped;
    _seekGuardUntil = DateTime.now().add(const Duration(milliseconds: 550));
    notifyListeners();
    _syncBackgroundNotification();
    _emitHostSyncEvent(SyncPlaybackCommandType.seek);
    unawaited(_savePlaybackSnapshot(force: true));

    if (_usingNativeDspForCurrentTrack && _nativeService != null) {
      await _nativeService.seekTo(clamped);
      return;
    }

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      await player.seek(clamped);
    }
  }

  /// Seeks forward or backward relative to current position (e.g. +10s / -10s).
  Future<void> seekRelative(Duration delta) async {
    await seekTo(_position + delta);
  }

  Future<void> next() async {
    if (isSyncPlaybackLocked || _queue.isEmpty) return;
    final nextIdx = _resolveNextIndex(ignoreRepeatOne: true);
    if (nextIdx == null) {
      await _stopAtEnd();
      return;
    }
    if (_crossfadeDurationSeconds > 0 &&
        _isPlaying &&
        _usingNativeDspForCurrentTrack) {
      _crossfadeTriggeredForCurrent = true;
      await _triggerCrossfadeToIndex(nextIdx);
      return;
    }
    _currentIndex = nextIdx;
    await _loadAndPlayCurrent(hostSyncType: SyncPlaybackCommandType.next);
  }

  Future<void> previous() async {
    if (isSyncPlaybackLocked || _queue.isEmpty) return;
    if (_position.inSeconds > 3) {
      await seekTo(Duration.zero);
      return;
    }
    final prevIdx = _resolvePreviousIndex();
    if (prevIdx == null) {
      await seekTo(Duration.zero);
      return;
    }
    _currentIndex = prevIdx;
    await _loadAndPlayCurrent(hostSyncType: SyncPlaybackCommandType.previous);
  }

  void toggleShuffle() {
    _shuffleEnabled = !_shuffleEnabled;
    if (_shuffleEnabled && _currentIndex >= 0) {
      _rebuildShuffledOrder(anchorIndex: _currentIndex);
    } else {
      _shuffledOrder = const [];
    }
    notifyListeners();
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      PlayerRepeatMode.off => PlayerRepeatMode.all,
      PlayerRepeatMode.all => PlayerRepeatMode.one,
      PlayerRepeatMode.one => PlayerRepeatMode.off,
    };
    notifyListeners();
  }

  void addToQueue(Song song) {
    if (!hasTrack) {
      playSong(song);
      return;
    }
    _queue = [..._queue, song];
    if (_shuffleEnabled) {
      _shuffledOrder = [..._shuffledOrder, _queue.length - 1];
    }
    notifyListeners();
  }

  void playNext(Song song) {
    if (!hasTrack) {
      playSong(song);
      return;
    }
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    final updated = List<Song>.from(_queue)..insert(insertAt, song);
    _queue = updated;
    _rebuildShuffledOrder(anchorIndex: _currentIndex);
    notifyListeners();
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    await _loadAndPlayCurrent();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final updated = List<Song>.from(_queue)..removeAt(index);
    if (updated.isEmpty) {
      await reset();
      return;
    }
    if (index < _currentIndex) {
      _currentIndex -= 1;
      _queue = updated;
      _rebuildShuffledOrder(anchorIndex: _currentIndex);
      notifyListeners();
    } else if (index == _currentIndex) {
      _queue = updated;
      _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
      _rebuildShuffledOrder(anchorIndex: _currentIndex);
      await _loadAndPlayCurrent();
    } else {
      _queue = updated;
      _rebuildShuffledOrder(anchorIndex: _currentIndex);
      notifyListeners();
    }
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    final target = newIndex.clamp(0, _queue.length - 1);

    final activeSongId = currentSong?.id;
    final updated = List<Song>.from(_queue);
    final moved = updated.removeAt(oldIndex);
    updated.insert(target, moved);
    _queue = updated;
    if (activeSongId != null) {
      _currentIndex = _queue.indexWhere((s) => s.id == activeSongId);
    }
    _rebuildShuffledOrder(anchorIndex: _currentIndex);
    notifyListeners();
  }

  void clearUpcoming() {
    if (!hasTrack) return;
    _queue = [currentSong!];
    _currentIndex = 0;
    _shuffledOrder = [0];
    notifyListeners();
  }

  void syncSongsFromLibrary(List<Song> latestSongs) {
    if (_queue.isEmpty) return;
    final byId = {for (final s in latestSongs) s.id: s};
    final activeId = currentSong?.id;
    final filtered = _queue
        .where((s) => byId.containsKey(s.id))
        .map((s) => byId[s.id]!)
        .toList();

    if (filtered.isEmpty) {
      reset();
      return;
    }

    _queue = filtered;
    if (activeId != null) {
      final idx = _queue.indexWhere((s) => s.id == activeId);
      _currentIndex = idx >= 0 ? idx : 0;
    }
    _rebuildShuffledOrder(anchorIndex: _currentIndex);
    notifyListeners();
  }

  Future<void> reset() async {
    _fallbackTimer?.cancel();
    _queue = const [];
    _shuffledOrder = const [];
    _currentIndex = -1;
    _isPlaying = false;
    _isBuffering = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _errorMessage = null;
    _activeSourceLabel = null;
    _usingNativeDspForCurrentTrack = false;
    await _backgroundBridge?.stop();
    await _nativeService?.stop();
    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      try {
        await player.stop();
      } catch (_) {}
    }
    notifyListeners();
  }

  void _rebuildShuffledOrder({required int anchorIndex}) {
    if (_queue.isEmpty || anchorIndex < 0) {
      _shuffledOrder = const [];
      return;
    }
    final rest = <int>[
      for (int i = 0; i < _queue.length; i++)
        if (i != anchorIndex) i,
    ]..shuffle(_random);
    _shuffledOrder = [anchorIndex, ...rest];
  }

  int? _resolveNextIndex({required bool ignoreRepeatOne}) {
    if (_queue.isEmpty) return null;
    if (!ignoreRepeatOne && _repeatMode == PlayerRepeatMode.one) {
      return _currentIndex;
    }
    if (_shuffleEnabled && _shuffledOrder.length == _queue.length) {
      final pos = _shuffledOrder.indexOf(_currentIndex);
      if (pos >= 0 && pos + 1 < _shuffledOrder.length) {
        return _shuffledOrder[pos + 1];
      }
      return _repeatMode == PlayerRepeatMode.all ? _shuffledOrder.first : null;
    }
    if (_currentIndex + 1 < _queue.length) {
      return _currentIndex + 1;
    }
    return _repeatMode == PlayerRepeatMode.all ? 0 : null;
  }

  int? _resolvePreviousIndex() {
    if (_queue.isEmpty) return null;
    if (_shuffleEnabled && _shuffledOrder.length == _queue.length) {
      final pos = _shuffledOrder.indexOf(_currentIndex);
      if (pos > 0) return _shuffledOrder[pos - 1];
      return _repeatMode == PlayerRepeatMode.all ? _shuffledOrder.last : null;
    }
    if (_currentIndex > 0) return _currentIndex - 1;
    return _repeatMode == PlayerRepeatMode.all ? _queue.length - 1 : null;
  }

  Future<void> _handleTrackEnded() async {
    _handlingTrackEnd = true;
    try {
      // Smart Sleep Timer "Finish Current Song" pauses cleanly right at song end
      if (_sleepTimerActive &&
          _sleepWaitForTrackEnd &&
          (_sleepTimerRemaining == null ||
              _sleepTimerRemaining! <= Duration.zero)) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _sleepTimerActive = false;
        _sleepTimerRemaining = null;
        _sleepWaitForTrackEnd = false;
        _applySleepFadeGain(1.0);
        await _stopAtEnd();
        await _savePlaybackSnapshot(force: true);
        return;
      }

      if (_repeatMode == PlayerRepeatMode.one) {
        await seekTo(Duration.zero);
        if (_usingNativeDspForCurrentTrack && _nativeService != null) {
          await _nativeService.play();
          _isPlaying = true;
          notifyListeners();
        } else {
          final player = _audioPlayer;
          if (player != null && !_useFallbackClock) {
            await player.play();
          } else {
            _isPlaying = true;
            _startFallbackTicker();
            notifyListeners();
          }
        }
        _syncBackgroundNotification();
        return;
      }

      if (!_autoplayEnabled && _repeatMode == PlayerRepeatMode.off) {
        await _stopAtEnd();
        return;
      }

      final collaborativeNext = !isSyncPlaybackLocked
          ? _syncObserver?.consumeNextPartyQueueSong()
          : null;
      if (collaborativeNext != null) {
        await playSong(
          collaborativeNext,
          queue: _queue,
          sourceLabel: 'Nearby Party Queue',
        );
        return;
      }

      final nextIdx = _resolveNextIndex(ignoreRepeatOne: false);
      if (nextIdx != null) {
        _currentIndex = nextIdx;
        await _loadAndPlayCurrent();
      } else {
        await _stopAtEnd();
      }
    } finally {
      _handlingTrackEnd = false;
    }
  }

  Future<void> _stopAtEnd() async {
    _fallbackTimer?.cancel();
    _isPlaying = false;
    _isBuffering = false;
    _currentTrackSourcePrepared = false;
    _position = duration;
    if (!isSyncPlaybackLocked) {
      await _backgroundBridge?.stop();
    }
    notifyListeners();
  }

  void _startFallbackTicker() {
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isPlaying) return;
      final nextPos = _position + const Duration(seconds: 1);
      if (nextPos >= duration) {
        _handleTrackEnded();
      } else {
        _position = nextPos;
        notifyListeners();
        _checkPreTransitionTriggers();
        _maybePersistPlaybackPosition();
      }
    });
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _fallbackTimer?.cancel();
    unawaited(_savePlaybackSnapshot(force: true));
    _nativeEventSub?.cancel();
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _backgroundBridge?.dispose();
    openNowPlayingSignal.dispose();
    _audioPlayer?.dispose();
    super.dispose();
  }
}
