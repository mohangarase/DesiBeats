import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Flutter [PlayerProvider] with Android's [MusicForegroundService]
/// for lock-screen & notification media controls, seeking, and background autoplay.
class BackgroundPlaybackBridge {
  BackgroundPlaybackBridge({
    this._onPlay,
    this._onPause,
    this._onNext,
    this._onPrevious,
    this._onSeekTo,
    this._onForward10,
    this._onRewind10,
    this._onOpenNowPlaying,
  }) {
    _registerHandler();
  }

  static const MethodChannel _channel = MethodChannel(
    'com.velour.music/background_playback',
  );

  final VoidCallback? _onPlay;
  final VoidCallback? _onPause;
  final VoidCallback? _onNext;
  final VoidCallback? _onPrevious;
  final ValueChanged<Duration>? _onSeekTo;
  final VoidCallback? _onForward10;
  final VoidCallback? _onRewind10;
  final VoidCallback? _onOpenNowPlaying;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _registerHandler() {
    if (!_isAndroid) return;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onMediaCommand') {
          handleCommand(call.arguments);
        }
      });
    } catch (_) {}
  }

  /// Dispatches a media command received from the Android notification / MediaSession.
  void handleCommand(dynamic rawCommand) {
    final cmd = rawCommand?.toString();
    if (cmd == null || cmd.isEmpty) return;
    if (cmd.startsWith('seek:')) {
      final ms = int.tryParse(cmd.substring(5));
      if (ms != null) {
        _onSeekTo?.call(Duration(milliseconds: ms < 0 ? 0 : ms));
      }
      return;
    }
    switch (cmd) {
      case 'play':
        _onPlay?.call();
      case 'pause':
        _onPause?.call();
      case 'next':
        _onNext?.call();
      case 'previous':
        _onPrevious?.call();
      case 'forward_10':
        _onForward10?.call();
      case 'rewind_10':
        _onRewind10?.call();
      case 'open_now_playing':
        _onOpenNowPlaying?.call();
    }
  }

  Future<void> updatePlaybackState({
    required String title,
    required String artist,
    required bool isPlaying,
    required Duration duration,
    required Duration position,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updatePlaybackState', {
        'title': title,
        'artist': artist,
        'isPlaying': isPlaying,
        'durationMs': duration.inMilliseconds,
        'positionMs': position.inMilliseconds,
      });
    } catch (_) {}
  }

  Future<void> stop() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopService');
    } catch (_) {}
  }

  void dispose() {
    if (!_isAndroid) return;
    try {
      _channel.setMethodCallHandler(null);
    } catch (_) {}
  }
}
