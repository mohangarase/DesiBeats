import 'dsp_models.dart';

enum AudioDeviceRouteType {
  wiredHeadphones('wired_headphones', 'Wired Headphones'),
  bluetooth('bluetooth', 'Bluetooth Audio'),
  mobileSpeaker('mobile_speaker', 'Mobile Speaker'),
  externalSpeaker('external_speaker', 'External Speaker'),
  custom('custom', 'Custom Output');

  const AudioDeviceRouteType(this.id, this.label);
  final String id;
  final String label;

  static AudioDeviceRouteType fromId(String? id) {
    return AudioDeviceRouteType.values.firstWhere(
      (e) => e.id == id,
      orElse: () => AudioDeviceRouteType.mobileSpeaker,
    );
  }
}

class AudioDeviceProfile {
  const AudioDeviceProfile({
    required this.routeType,
    required this.deviceLabel,
    required this.presetId,
    required this.config,
    this.calibrationProfileId,
  });

  final AudioDeviceRouteType routeType;
  final String deviceLabel;
  final String presetId;
  final DspConfiguration config;
  final String? calibrationProfileId;

  AudioDeviceProfile copyWith({
    String? deviceLabel,
    String? presetId,
    DspConfiguration? config,
    String? calibrationProfileId,
    bool clearCalibration = false,
  }) {
    return AudioDeviceProfile(
      routeType: routeType,
      deviceLabel: deviceLabel ?? this.deviceLabel,
      presetId: presetId ?? this.presetId,
      config: config ?? this.config,
      calibrationProfileId: clearCalibration
          ? null
          : (calibrationProfileId ?? this.calibrationProfileId),
    );
  }

  Map<String, dynamic> toMap() => {
        'routeType': routeType.id,
        'deviceLabel': deviceLabel,
        'presetId': presetId,
        'config': config.toMap(),
        'calibrationProfileId': calibrationProfileId,
      };

  factory AudioDeviceProfile.fromMap(Map<String, dynamic> map) {
    final route = AudioDeviceRouteType.fromId(map['routeType'] as String?);
    return AudioDeviceProfile(
      routeType: route,
      deviceLabel: (map['deviceLabel'] as String?) ?? route.label,
      presetId: (map['presetId'] as String?) ?? 'custom',
      config: map['config'] is Map<String, dynamic>
          ? DspConfiguration.fromMap(map['config'] as Map<String, dynamic>)
          : const DspConfiguration(),
      calibrationProfileId: map['calibrationProfileId'] as String?,
    );
  }
}

class AudioEngineDiagnostics {
  const AudioEngineDiagnostics({
    this.sampleRate = 48000,
    this.framesPerBurst = 192,
    this.xrunCount = 0,
    this.estimatedLatencyMs = 8.0,
    this.routeType = AudioDeviceRouteType.mobileSpeaker,
    this.deviceName = 'Mobile Speaker',
    this.supportedSampleRates = const [48000],
  });

  final int sampleRate;
  final int framesPerBurst;
  final int xrunCount;
  final double estimatedLatencyMs;
  final AudioDeviceRouteType routeType;
  final String deviceName;
  final List<int> supportedSampleRates;

  factory AudioEngineDiagnostics.fromMap(Map<String, dynamic> map) {
    final routeMap = map['route'] is Map
        ? Map<String, dynamic>.from(map['route'] as Map)
        : const <String, dynamic>{};
    final rawRates = routeMap['supportedSampleRates'] as List? ?? const [48000];
    return AudioEngineDiagnostics(
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 48000,
      framesPerBurst: (map['framesPerBurst'] as num?)?.toInt() ?? 192,
      xrunCount: (map['xrunCount'] as num?)?.toInt() ?? 0,
      estimatedLatencyMs:
          (map['estimatedLatencyMs'] as num?)?.toDouble() ?? 8.0,
      routeType: AudioDeviceRouteType.fromId(routeMap['routeType'] as String?),
      deviceName: (routeMap['deviceName'] as String?) ?? 'Mobile Speaker',
      supportedSampleRates:
          rawRates.map((e) => (e as num).toInt()).toList(growable: false),
    );
  }
}
