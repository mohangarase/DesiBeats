import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../dsp/models/dsp_models.dart';

class ExternalAudioSessionInfo {
  const ExternalAudioSessionInfo({
    required this.sessionId,
    required this.packageName,
    required this.appLabel,
    required this.backendName,
    required this.active,
    this.errorNote,
  });

  final int sessionId;
  final String packageName;
  final String appLabel;
  final String backendName;
  final bool active;
  final String? errorNote;

  factory ExternalAudioSessionInfo.fromMap(Map<String, dynamic> map) {
    return ExternalAudioSessionInfo(
      sessionId: (map['sessionId'] as num?)?.toInt() ?? -1,
      packageName: (map['packageName'] as String?) ?? '',
      appLabel: (map['appLabel'] as String?) ?? 'External App',
      backendName: (map['backendName'] as String?) ?? 'AudioEffect',
      active: map['active'] as bool? ?? false,
      errorNote: map['errorNote'] as String?,
    );
  }
}

class GlobalEqualizerState {
  const GlobalEqualizerState({
    required this.supported,
    this.enabled = false,
    this.globalMixFallback = false,
    this.backendName = 'Unavailable',
    this.statusMessage = 'System-wide equalizer is OFF',
    this.sessions = const [],
  });

  final bool supported;
  final bool enabled;
  final bool globalMixFallback;
  final String backendName;
  final String statusMessage;
  final List<ExternalAudioSessionInfo> sessions;

  factory GlobalEqualizerState.fromMap(
    Map<String, dynamic> map, {
    required bool platformSupported,
  }) {
    final rawSessions = (map['sessions'] as List?) ?? const [];
    return GlobalEqualizerState(
      supported: platformSupported && (map['supported'] as bool? ?? true),
      enabled: map['enabled'] as bool? ?? false,
      globalMixFallback: map['globalMixFallback'] as bool? ?? false,
      backendName: (map['backendName'] as String?) ?? 'Android AudioEffect',
      statusMessage: (map['statusMessage'] as String?) ?? '',
      sessions: rawSessions
          .whereType<Map>()
          .map((e) => ExternalAudioSessionInfo.fromMap(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

/// Bridges the existing DesiBeats DSP engine parameters with Android's
/// system-wide [GlobalEqualizerService] for external audio applications.
class GlobalEqualizerService {
  GlobalEqualizerService() {
    if (isPlatformSupported) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }
  }

  static const MethodChannel _channel = MethodChannel('com.velour.music/global_eq');

  final StreamController<GlobalEqualizerState> _stateController =
      StreamController<GlobalEqualizerState>.broadcast();

  Stream<GlobalEqualizerState> get stateStream => _stateController.stream;

  bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String get platformLimitationNote {
    if (isPlatformSupported) {
      return 'Processes external audio apps (Spotify, YouTube, browsers, etc.) via Android AudioSession & DynamicsProcessing while keeping internal playback on DesiBeats C++17 DSP.';
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return 'iOS sandboxing does not permit third-party apps to intercept external app audio (e.g. Apple Music / Spotify). DesiBeats C++17 DSP processes all in-app local playback.';
    }
    return 'System-wide external-app audio interception is supported on Android devices.';
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onGlobalEqStateChanged' && call.arguments is Map) {
      final state = GlobalEqualizerState.fromMap(
        Map<String, dynamic>.from(call.arguments as Map),
        platformSupported: isPlatformSupported,
      );
      if (!_stateController.isClosed) {
        _stateController.add(state);
      }
    }
  }

  Future<GlobalEqualizerState> setEnabled(
    bool enabled, {
    bool globalMixFallback = false,
  }) async {
    if (!isPlatformSupported) {
      return GlobalEqualizerState(
        supported: false,
        statusMessage: platformLimitationNote,
      );
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('setEnabled', {
        'enabled': enabled,
        'globalMixFallback': globalMixFallback,
      });
      if (map != null) {
        return GlobalEqualizerState.fromMap(map, platformSupported: true);
      }
    } catch (_) {}
    return const GlobalEqualizerState(supported: true);
  }

  Future<GlobalEqualizerState> setGlobalMixFallback(bool enabled) async {
    if (!isPlatformSupported) {
      return const GlobalEqualizerState(supported: false);
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'setGlobalMixFallback',
        {'enabled': enabled},
      );
      if (map != null) {
        return GlobalEqualizerState.fromMap(map, platformSupported: true);
      }
    } catch (_) {}
    return const GlobalEqualizerState(supported: true);
  }

  Future<GlobalEqualizerState> getStatus() async {
    if (!isPlatformSupported) {
      return GlobalEqualizerState(
        supported: false,
        statusMessage: platformLimitationNote,
      );
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getStatus');
      if (map != null) {
        return GlobalEqualizerState.fromMap(map, platformSupported: true);
      }
    } catch (_) {}
    return const GlobalEqualizerState(supported: true);
  }

  Future<void> pushParameters({
    required DspConfiguration config,
    required List<double> iso31CompositeGainsDb,
    required bool forceBypass,
  }) async {
    if (!isPlatformSupported) return;
    final bassStrength = ((config.subBassDb + config.ultraBassDb + config.extraBassDb) / 24.0 +
            config.punchBassIntensity * 0.25 +
            (config.harmonicBassEnabled ? config.harmonicIntensity * 0.2 : 0.0))
        .clamp(0.0, 1.0);
    final vocalTrebleDb =
        (config.vocalEnabled ? config.vocalEnhanceAmount * 3.0 : 0.0) +
            (config.trebleEnabled ? config.trebleEnhanceDb * 0.35 : 0.0);

    try {
      await _channel.invokeMethod<void>('updateParameters', {
        'globalBypass': forceBypass || config.globalBypass,
        'inputGainDb': config.gainStagingEnabled ? config.inputGainDb : 0.0,
        'preampDb': config.gainStagingEnabled ? config.preampDb : 0.0,
        'iso31CompositeGainsDb': iso31CompositeGainsDb,
        'bassEnabled': config.bassEnabled || config.harmonicBassEnabled,
        'bassStrength01': bassStrength,
        'vocalTrebleBoostDb': vocalTrebleDb,
        'multibandEnabled': config.multibandEnabled,
        'mbLowMidHz': config.mbLowMidCrossoverHz,
        'mbMidHighHz': config.mbMidHighCrossoverHz,
        'mbLowThresholdDb': config.mbLow.thresholdDb,
        'mbLowRatio': config.mbLow.ratio,
        'mbLowAttackMs': config.mbLow.attackMs,
        'mbLowReleaseMs': config.mbLow.releaseMs,
        'mbLowKneeDb': config.mbLow.kneeDb,
        'mbLowMakeupDb': config.mbLow.makeupGainDb,
        'mbMidThresholdDb': config.mbMid.thresholdDb,
        'mbMidRatio': config.mbMid.ratio,
        'mbMidAttackMs': config.mbMid.attackMs,
        'mbMidReleaseMs': config.mbMid.releaseMs,
        'mbMidKneeDb': config.mbMid.kneeDb,
        'mbMidMakeupDb': config.mbMid.makeupGainDb,
        'mbHighThresholdDb': config.mbHigh.thresholdDb,
        'mbHighRatio': config.mbHigh.ratio,
        'mbHighAttackMs': config.mbHigh.attackMs,
        'mbHighReleaseMs': config.mbHigh.releaseMs,
        'mbHighKneeDb': config.mbHigh.kneeDb,
        'mbHighMakeupDb': config.mbHigh.makeupGainDb,
        'limiterEnabled': config.limiterEnabled,
        'limiterCeilingDb': config.limiterCeilingDb,
        'limiterAttackMs': config.limiterAttackMs,
        'limiterReleaseMs': config.limiterReleaseMs,
        'loudnessEnabled': config.loudnessEnabled,
        'stereoEnabled': config.stereoEnabled,
        'stereoWidth': config.stereoWidth,
      });
    } catch (_) {}
  }

  void dispose() {
    if (isPlatformSupported) {
      _channel.setMethodCallHandler(null);
    }
    _stateController.close();
  }
}
