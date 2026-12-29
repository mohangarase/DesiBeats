import 'dart:async';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/services/background_playback_bridge.dart';
import '../data/services/native_dsp_player_service.dart';
import '../domain/entities/song.dart';

enum PlayerRepeatMode {
  off,
  all,
  one,
}

/// Global local-audio player routing supported local files through the
/// native C++17 DesiBeats DSP audio pipeline (`AAudio` / `OpenSL ES` + `MediaCodec`)
/// when available, while preserving `MusicForegroundService` lock-screen controls
/// and falling back safely to `just_audio` or a test clock when unavailable.
class PlayerProvider extends ChangeNotifier {
  PlayerProvider({
    this._onTrackStarted,
    NativeDspPlayerService? nativePlayerService,
  }) : _nativeService = nativePlayerService {
    _initBackgroundBridge();
    _initAudioBackends();
  }

  final void Function(String songId)? _onTrackStarted;
  final NativeDspPlayerService? _nativeService;
  final Random _random = Random();

  BackgroundPlaybackBridge? _backgroundBridge;
  AudioPlayer? _audioPlayer;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<NativePlayerEvent>? _nativeEventSub;
  Timer? _fallbackTimer;
  bool _useFallbackClock = false;
  bool _nativeBackendReady = false;
  bool _usingNativeDspForCurrentTrack = false;
  String? _dspRoutingStatus;

  List<Song> _queue = const [];
  List<int> _shuffledOrder = const [];
  int _currentIndex = -1;
  bool _shuffleEnabled = false;
  PlayerRepeatMode _repeatMode = PlayerRepeatMode.off;
  bool _autoplayEnabled = true;

  bool _isPlaying = false;
  bool _isBuffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _errorMessage;
  bool _handlingTrackEnd = false;
  String? _activeSourceLabel;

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

  void _initBackgroundBridge() {
    _backgroundBridge = BackgroundPlaybackBridge(
      onPlay: () {
        if (!_isPlaying) togglePlayPause();
      },
      onPause: () {
        if (_isPlaying) togglePlayPause();
      },
      onNext: () => next(),
      onPrevious: () => previous(),
    );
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
        if ((pos - _position).abs() >= const Duration(milliseconds: 250)) {
          _position = pos;
          notifyListeners();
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
          if ((nextPos - _position).abs() >= const Duration(milliseconds: 200)) {
            _position = nextPos;
            changed = true;
          }
        }
        if (durMs != null && durMs > 0) {
          final nextDur = Duration(milliseconds: durMs);
          if (nextDur != _duration) {
            _duration = nextDur;
            changed = true;
          }
        }
        if (playing != null && playing != _isPlaying) {
          _isPlaying = playing;
          _isBuffering = false;
          changed = true;
          _syncBackgroundNotification();
        }
        if (changed) notifyListeners();
      case 'completed':
        if (!_handlingTrackEnd) {
          _handleTrackEnded();
        }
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
    if (songs.isEmpty) return;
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

  Future<void> _loadAndPlayCurrent() async {
    final song = currentSong;
    if (song == null) return;

    _errorMessage = null;
    _position = Duration.zero;
    _duration = song.duration > Duration.zero
        ? song.duration
        : const Duration(minutes: 3);
    _isBuffering = !_useFallbackClock && (_nativeBackendReady || _audioPlayer != null);
    _isPlaying = true;
    notifyListeners();
    _syncBackgroundNotification();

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
        _usingNativeDspForCurrentTrack = true;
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
    if (!hasTrack) return;
    if (_usingNativeDspForCurrentTrack && _nativeService != null) {
      if (_isPlaying) {
        await _nativeService.pause();
        _isPlaying = false;
      } else {
        await _nativeService.play();
        _isPlaying = true;
      }
      notifyListeners();
      _syncBackgroundNotification();
      return;
    }

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      if (_isPlaying) {
        await player.pause();
      } else {
        await player.play();
      }
      return;
    }

    _isPlaying = !_isPlaying;
    if (_isPlaying) {
      _startFallbackTicker();
    } else {
      _fallbackTimer?.cancel();
    }
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> seekTo(Duration target) async {
    if (!hasTrack) return;
    final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 0;
    final clampedMs = target.inMilliseconds.clamp(0, maxMs);
    final clamped = Duration(milliseconds: clampedMs);
    _position = clamped;
    notifyListeners();
    _syncBackgroundNotification();

    if (_usingNativeDspForCurrentTrack && _nativeService != null) {
      await _nativeService.seekTo(clamped);
      return;
    }

    final player = _audioPlayer;
    if (player != null && !_useFallbackClock) {
      await player.seek(clamped);
    }
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;
    final nextIdx = _resolveNextIndex(ignoreRepeatOne: true);
    if (nextIdx == null) {
      await _stopAtEnd();
      return;
    }
    _currentIndex = nextIdx;
    await _loadAndPlayCurrent();
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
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
    await _loadAndPlayCurrent();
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
    _position = duration;
    await _backgroundBridge?.stop();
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
      }
    });
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _nativeEventSub?.cancel();
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _backgroundBridge?.dispose();
    _audioPlayer?.dispose();
    super.dispose();
  }
}
