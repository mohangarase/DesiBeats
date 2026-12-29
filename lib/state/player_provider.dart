import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../domain/entities/song.dart';

enum PlayerRepeatMode {
  off,
  all,
  one,
}

/// Global audio-focused YouTube embedded playback coordinator.
/// Manages queue, shuffle, repeat, seeking, Mini Player & Now Playing state,
/// and falls back to an internal playback clock when WebViewPlatform is unavailable
/// (e.g., widget tests or unsupported desktop targets).
class PlayerProvider extends ChangeNotifier {
  PlayerProvider({
    this._onTrackStarted,
  }) {
    _initControllerIfSupported();
  }

  final void Function(String songId)? _onTrackStarted;
  final Random _random = Random();

  YoutubePlayerController? _controller;
  StreamSubscription<YoutubePlayerValue>? _valueSub;
  StreamSubscription<YoutubeVideoState>? _stateSub;
  Timer? _fallbackTimer;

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

  YoutubePlayerController? get youtubeController => _controller;
  bool get hasEmbeddedPlayer => _controller != null;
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

  void _initControllerIfSupported() {
    if (!kIsWeb && WebViewPlatform.instance == null) {
      return;
    }

    try {
      final controller = YoutubePlayerController(
        params: const YoutubePlayerParams(
          mute: false,
          showControls: false,
          showFullscreenButton: false,
          enableCaption: false,
          showVideoAnnotations: false,
          playsInline: true,
          strictRelatedVideos: true,
          privacyEnhancedMode: false,
          origin: 'https://com.velour.music.velour_music',
        ),
      );
      _controller = controller;

      _valueSub = controller.stream.listen((value) {
        final state = value.playerState;
        debugPrint(
          '[NocturnePlayer] state=$state error=${value.error} videoId=${value.metaData.videoId} duration=${value.metaData.duration.inSeconds}s',
        );
        final nextBuffering = state == PlayerState.buffering;
        final nextPlaying = state == PlayerState.playing;
        final metaDuration = value.metaData.duration;

        if (state == PlayerState.playing) {
          controller.unMute();
          controller.setVolume(100);
        } else if (state == PlayerState.cued) {
          controller.playVideo();
        }

        bool changed = false;
        if (_isBuffering != nextBuffering) {
          _isBuffering = nextBuffering;
          changed = true;
        }
        if (_isPlaying != nextPlaying) {
          _isPlaying = nextPlaying;
          changed = true;
        }
        if (metaDuration > Duration.zero && metaDuration != _duration) {
          _duration = metaDuration;
          changed = true;
        }
        if (value.hasError) {
          _errorMessage = _mapYoutubeError(value.error);
          _isPlaying = false;
          _isBuffering = false;
          changed = true;
        } else if (state == PlayerState.playing && _errorMessage != null) {
          _errorMessage = null;
          changed = true;
        }

        if (changed) notifyListeners();

        if (state == PlayerState.ended && !_handlingTrackEnd) {
          _handleTrackEnded();
        }
      });

      _stateSub = controller.videoStateStream.listen((videoState) {
        if ((videoState.position - _position).abs() >=
            const Duration(milliseconds: 250)) {
          _position = videoState.position;
          notifyListeners();
        }
      });
    } catch (_) {
      _controller = null;
    }
  }

  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool shuffle = false,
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
    _rebuildShuffledOrder(anchorIndex: targetIndex);
    await _loadAndPlayCurrent();
  }

  Future<void> playQueue(List<Song> songs, {int startIndex = 0, bool shuffle = false}) async {
    if (songs.isEmpty) return;
    _queue = List<Song>.from(songs);
    _shuffleEnabled = shuffle;
    final safeIndex = shuffle
        ? _random.nextInt(_queue.length)
        : startIndex.clamp(0, _queue.length - 1);
    _currentIndex = safeIndex;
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
        : const Duration(minutes: 3, seconds: 30);
    _isBuffering = _controller != null;
    _isPlaying = true;
    notifyListeners();

    _onTrackStarted?.call(song.id);

    if (_controller != null) {
      debugPrint('[NocturnePlayer] loading videoId=${song.youtubeVideoId}');
      await _controller!.loadVideoById(videoId: song.youtubeVideoId);
      await _controller!.unMute();
      await _controller!.setVolume(100);
      await _controller!.playVideo();
    } else {
      _startFallbackTicker();
    }
  }

  Future<void> togglePlayPause() async {
    if (!hasTrack) return;
    if (_controller != null) {
      if (_isPlaying) {
        await _controller!.pauseVideo();
      } else {
        await _controller!.playVideo();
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
  }

  Future<void> seekTo(Duration target) async {
    if (!hasTrack) return;
    final maxSec = duration.inSeconds > 0 ? duration.inSeconds : 0;
    final clampedSeconds = target.inSeconds.clamp(0, maxSec);
    _position = Duration(seconds: clampedSeconds);
    notifyListeners();

    if (_controller != null) {
      await _controller!.seekTo(
        seconds: clampedSeconds.toDouble(),
        allowSeekAhead: true,
      );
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
    if (_controller != null) {
      try {
        await _controller!.stopVideo();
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
        if (_controller != null) {
          await _controller!.playVideo();
        } else {
          _isPlaying = true;
          _startFallbackTicker();
          notifyListeners();
        }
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

  String _mapYoutubeError(YoutubeError error) {
    return switch (error) {
      YoutubeError.notEmbeddable ||
      YoutubeError.sameAsNotEmbeddable =>
        'Embedding is disabled for this track by its owner.',
      YoutubeError.videoNotFound => 'Track is unavailable or removed.',
      YoutubeError.invalidParam => 'Invalid track identifier.',
      _ => 'Playback error occurred. Try skipping to the next track.',
    };
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    _valueSub?.cancel();
    _stateSub?.cancel();
    _controller?.close();
    super.dispose();
  }
}
