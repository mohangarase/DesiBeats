import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../dsp/models/audio_device_profile.dart';

class NativePlayerEvent {
  const NativePlayerEvent({required this.event, required this.data});
  final String event;
  final Map<String, dynamic> data;
}

class NativeDspPlayerService {
  NativeDspPlayerService() {
    if (isSupportedPlatform) {
      _channel.setMethodCallHandler(_handleNativeCallback);
    }
  }

  static const MethodChannel _channel = MethodChannel('com.velour.music/dsp_player');

  final StreamController<NativePlayerEvent> _eventController =
      StreamController<NativePlayerEvent>.broadcast();

  Stream<NativePlayerEvent> get events => _eventController.stream;

  bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<dynamic> _handleNativeCallback(MethodCall call) async {
    if (call.method == 'onNativeEvent' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      final event = map['event'] as String? ?? '';
      final rawData = map['data'];
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : const <String, dynamic>{};
      if (!_eventController.isClosed) {
        _eventController.add(NativePlayerEvent(event: event, data: data));
      }
    }
  }

  Future<int?> getDspEngineHandle() async {
    if (!isSupportedPlatform) return null;
    try {
      final handle = await _channel.invokeMethod<int>('getDspEngineHandle');
      return (handle != null && handle != 0) ? handle : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> openAndPlay(String uri, {bool autoPlay = true}) async {
    if (!isSupportedPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openAndPlay', {
        'uri': uri,
        'autoPlay': autoPlay,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> play() async {
    if (!isSupportedPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('play');
      return ok ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> pause() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('pause');
    } catch (_) {}
  }

  Future<void> seekTo(Duration position) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('seekTo', {
        'positionMs': position.inMilliseconds,
      });
    } catch (_) {}
  }

  Future<void> setPlaybackSpeed(double speed) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setPlaybackSpeed', {
        'speed': speed.clamp(0.5, 2.0),
      });
    } catch (_) {}
  }

  Future<void> setGaplessEnabled(bool enabled) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setGaplessEnabled', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  Future<void> setSleepFadeGain(double gain) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setSleepFadeGain', {
        'gain': gain.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  Future<bool> preloadNext(String uri) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('preloadNext', {'uri': uri}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> crossfadeTo(String uri, {required int crossfadeMs}) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('crossfadeTo', {
            'uri': uri,
            'crossfadeMs': crossfadeMs,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<AudioRouteCapabilitiesSnapshot> getAudioRouteInfo() async {
    if (!isSupportedPlatform) {
      return const AudioRouteCapabilitiesSnapshot();
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getAudioRouteInfo');
      if (map != null) {
        return AudioRouteCapabilitiesSnapshot(
          routeType: AudioDeviceRouteType.fromId(map['routeType'] as String?),
          deviceName: (map['deviceName'] as String?) ?? 'Mobile Speaker',
          supportedSampleRates: ((map['supportedSampleRates'] as List?) ?? const [48000])
              .map((e) => (e as num).toInt())
              .toList(growable: false),
        );
      }
    } catch (_) {}
    return const AudioRouteCapabilitiesSnapshot();
  }

  Future<AudioEngineDiagnostics?> getEngineDiagnostics() async {
    if (!isSupportedPlatform) return null;
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getEngineDiagnostics');
      if (map != null) return AudioEngineDiagnostics.fromMap(map);
    } catch (_) {}
    return null;
  }

  void dispose() {
    if (isSupportedPlatform) {
      _channel.setMethodCallHandler(null);
    }
    _eventController.close();
  }
}

class AudioRouteCapabilitiesSnapshot {
  const AudioRouteCapabilitiesSnapshot({
    this.routeType = AudioDeviceRouteType.mobileSpeaker,
    this.deviceName = 'Mobile Speaker',
    this.supportedSampleRates = const [48000],
  });

  final AudioDeviceRouteType routeType;
  final String deviceName;
  final List<int> supportedSampleRates;
}
