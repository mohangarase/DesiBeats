import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Flutter [PlayerProvider] with Android's [MusicForegroundService]
/// for lock-screen media controls, WakeLock, and background autoplay.
class BackgroundPlaybackBridge {
  BackgroundPlaybackBridge({
    this._onPlay,
    this._onPause,
    this._onNext,
    this._onPrevious,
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

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _registerHandler() {
    if (!_isAndroid) return;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onMediaCommand') {
          switch (call.arguments) {
            case 'play':
              _onPlay?.call();
            case 'pause':
              _onPause?.call();
            case 'next':
              _onNext?.call();
            case 'previous':
              _onPrevious?.call();
          }
        }
      });
    } catch (_) {}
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
