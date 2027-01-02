import 'dart:convert';

const List<double> kIso31CenterFrequencies = [
  20.0, 25.0, 31.5, 40.0, 50.0, 63.0, 80.0, 100.0,
  125.0, 160.0, 200.0, 250.0, 315.0, 400.0, 500.0, 630.0,
  800.0, 1000.0, 1250.0, 1600.0, 2000.0, 2500.0, 3150.0, 4000.0,
  5000.0, 6300.0, 8000.0, 10000.0, 12500.0, 16000.0, 20000.0,
];

const List<int> kGraphic6BandIndices = [5, 9, 14, 19, 23, 28];
const List<int> kGraphic10BandIndices = [2, 5, 8, 11, 14, 17, 20, 23, 26, 29];
const List<int> kGraphic15BandIndices = [
  1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29,
];

enum DspFilterType {
  peak(0, 'Peak'),
  lowShelf(1, 'Low Shelf'),
  highShelf(2, 'High Shelf'),
  highPass(3, 'High Pass'),
  lowPass(4, 'Low Pass'),
  notch(5, 'Notch'),
  bandPass(6, 'Band Pass');

  const DspFilterType(this.nativeCode, this.label);
  final int nativeCode;
  final String label;

  static DspFilterType fromCode(int code) {
    return DspFilterType.values.firstWhere(
      (e) => e.nativeCode == code,
      orElse: () => DspFilterType.peak,
    );
  }
}

enum DspGraphicMode {
  band6(3, '6-Band'),
  band10(0, '10-Band'),
  band15(1, '15-Band'),
  band31(2, '31-Band');

  const DspGraphicMode(this.nativeCode, this.label);
  final int nativeCode;
  final String label;

  static DspGraphicMode fromCode(int code) {
    return DspGraphicMode.values.firstWhere(
      (e) => e.nativeCode == code,
      orElse: () => DspGraphicMode.band6,
    );
  }
}

enum DspPipelineStage {
  graphicEq(0, 'Graphic Equalizer'),
  parametricEq(1, 'Parametric & Calibration EQ'),
  dynamicEq(2, 'Dynamic Equalizer'),
  bassHarmonic(3, 'Ultra Bass & Harmonic Engine'),
  vocalTrebleExciter(4, 'Vocal, Treble & Harmonic Exciter'),
  multibandComp(5, '3-Band Multiband Compressor'),
  spatialReverb(6, 'Stereo Spatial & Reverb');

  const DspPipelineStage(this.nativeId, this.label);
  final int nativeId;
  final String label;

  static DspPipelineStage fromId(int id) {
    return DspPipelineStage.values.firstWhere(
      (e) => e.nativeId == id,
      orElse: () => DspPipelineStage.graphicEq,
    );
  }
}

class ParametricNodeConfig {
  const ParametricNodeConfig({
    this.enabled = false,
    this.filterType = DspFilterType.peak,
    this.frequencyHz = 1000.0,
    this.gainDb = 0.0,
    this.qFactor = 1.4,
  });

  final bool enabled;
  final DspFilterType filterType;
  final double frequencyHz;
  final double gainDb;
  final double qFactor;

  ParametricNodeConfig copyWith({
    bool? enabled,
    DspFilterType? filterType,
    double? frequencyHz,
    double? gainDb,
    double? qFactor,
  }) {
    return ParametricNodeConfig(
      enabled: enabled ?? this.enabled,
      filterType: filterType ?? this.filterType,
      frequencyHz: frequencyHz ?? this.frequencyHz,
      gainDb: gainDb ?? this.gainDb,
      qFactor: qFactor ?? this.qFactor,
    );
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'filterType': filterType.nativeCode,
        'frequencyHz': frequencyHz,
        'gainDb': gainDb,
        'qFactor': qFactor,
      };

  factory ParametricNodeConfig.fromMap(Map<String, dynamic> map) {
    return ParametricNodeConfig(
      enabled: map['enabled'] as bool? ?? false,
      filterType: DspFilterType.fromCode((map['filterType'] as num?)?.toInt() ?? 0),
      frequencyHz: (map['frequencyHz'] as num?)?.toDouble() ?? 1000.0,
      gainDb: (map['gainDb'] as num?)?.toDouble() ?? 0.0,
      qFactor: (map['qFactor'] as num?)?.toDouble() ?? 1.4,
    );
  }
}

class DynamicBandConfig {
  const DynamicBandConfig({
    this.enabled = false,
    this.frequencyHz = 1000.0,
    this.qFactor = 1.5,
    this.thresholdDb = -18.0,
    this.ratio = 2.5,
    this.attackMs = 10.0,
    this.releaseMs = 120.0,
    this.maxGainDb = -4.0,
  });

  final bool enabled;
  final double frequencyHz;
  final double qFactor;
  final double thresholdDb;
  final double ratio;
  final double attackMs;
  final double releaseMs;
  final double maxGainDb;

  DynamicBandConfig copyWith({
    bool? enabled,
    double? frequencyHz,
    double? qFactor,
    double? thresholdDb,
    double? ratio,
    double? attackMs,
    double? releaseMs,
    double? maxGainDb,
  }) {
    return DynamicBandConfig(
      enabled: enabled ?? this.enabled,
      frequencyHz: frequencyHz ?? this.frequencyHz,
      qFactor: qFactor ?? this.qFactor,
      thresholdDb: thresholdDb ?? this.thresholdDb,
      ratio: ratio ?? this.ratio,
      attackMs: attackMs ?? this.attackMs,
      releaseMs: releaseMs ?? this.releaseMs,
      maxGainDb: maxGainDb ?? this.maxGainDb,
    );
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'frequencyHz': frequencyHz,
        'qFactor': qFactor,
        'thresholdDb': thresholdDb,
        'ratio': ratio,
        'attackMs': attackMs,
        'releaseMs': releaseMs,
        'maxGainDb': maxGainDb,
      };

  factory DynamicBandConfig.fromMap(Map<String, dynamic> map) {
    return DynamicBandConfig(
      enabled: map['enabled'] as bool? ?? false,
      frequencyHz: (map['frequencyHz'] as num?)?.toDouble() ?? 1000.0,
      qFactor: (map['qFactor'] as num?)?.toDouble() ?? 1.5,
      thresholdDb: (map['thresholdDb'] as num?)?.toDouble() ?? -18.0,
      ratio: (map['ratio'] as num?)?.toDouble() ?? 2.5,
      attackMs: (map['attackMs'] as num?)?.toDouble() ?? 10.0,
      releaseMs: (map['releaseMs'] as num?)?.toDouble() ?? 120.0,
      maxGainDb: (map['maxGainDb'] as num?)?.toDouble() ?? -4.0,
    );
  }
}

class CompressorBandConfig {
  const CompressorBandConfig({
    this.thresholdDb = -18.0,
    this.ratio = 2.5,
    this.attackMs = 10.0,
    this.releaseMs = 120.0,
    this.kneeDb = 4.0,
    this.makeupGainDb = 0.0,
  });

  final double thresholdDb;
  final double ratio;
  final double attackMs;
  final double releaseMs;
  final double kneeDb;
  final double makeupGainDb;

  CompressorBandConfig copyWith({
    double? thresholdDb,
    double? ratio,
    double? attackMs,
    double? releaseMs,
    double? kneeDb,
    double? makeupGainDb,
  }) {
    return CompressorBandConfig(
      thresholdDb: thresholdDb ?? this.thresholdDb,
      ratio: ratio ?? this.ratio,
      attackMs: attackMs ?? this.attackMs,
      releaseMs: releaseMs ?? this.releaseMs,
      kneeDb: kneeDb ?? this.kneeDb,
      makeupGainDb: makeupGainDb ?? this.makeupGainDb,
    );
  }

  Map<String, dynamic> toMap() => {
        'thresholdDb': thresholdDb,
        'ratio': ratio,
        'attackMs': attackMs,
        'releaseMs': releaseMs,
        'kneeDb': kneeDb,
        'makeupGainDb': makeupGainDb,
      };

  factory CompressorBandConfig.fromMap(Map<String, dynamic> map) {
    return CompressorBandConfig(
      thresholdDb: (map['thresholdDb'] as num?)?.toDouble() ?? -18.0,
      ratio: (map['ratio'] as num?)?.toDouble() ?? 2.5,
      attackMs: (map['attackMs'] as num?)?.toDouble() ?? 10.0,
      releaseMs: (map['releaseMs'] as num?)?.toDouble() ?? 120.0,
      kneeDb: (map['kneeDb'] as num?)?.toDouble() ?? 4.0,
      makeupGainDb: (map['makeupGainDb'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class DspConfiguration {
  const DspConfiguration({
    this.schemaVersion = 1,
    this.globalBypass = false,
    this.gainStagingEnabled = true,
    this.inputGainDb = 0.0,
    this.preampDb = 0.0,
    this.graphicEqEnabled = true,
    this.graphicMode = DspGraphicMode.band6,
    this.graphicBandGainsDb = const [
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0,
    ],
    this.graphicBandFilterTypes = const [
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0,
    ],
    this.parametricEqEnabled = false,
    this.parametricNodes = _defaultParametricNodes,
    this.bassEnabled = false,
    this.subBassDb = 0.0,
    this.ultraBassDb = 0.0,
    this.extraBassDb = 0.0,
    this.punchBassIntensity = 0.0,
    this.bassClarity = 0.35,
    this.bassCrossoverHz = 110.0,
    this.bassRangeMaxHz = 140.0,
    this.bassMonoEnabled = true,
    this.bassCompressorAmount = 0.30,
    this.harmonicBassEnabled = false,
    this.harmonicIntensity = 0.0,
    this.subHarmonicAmount = 0.0,
    this.harmonicSaturation = 0.3,
    this.adaptiveBassEnabled = true,
    this.bassTightness = 0.45,
    this.bassDynamicsEnabled = true,
    this.bassCharacterId = 'balanced',
    this.vocalEnabled = false,
    this.vocalEnhanceAmount = 0.0,
    this.vocalClarityAmount = 0.0,
    this.trebleEnabled = false,
    this.trebleEnhanceDb = 0.0,
    this.highFreqDetail = 0.0,
    this.exciterEnabled = false,
    this.exciterIntensity = 0.0,
    this.exciterDrive = 0.35,
    this.exciterWarmth = 0.5,
    this.exciterPresence = 0.5,
    this.exciterHighFreqHz = 3500.0,
    this.loudnessEnabled = false,
    this.targetLufs = -14.0,
    this.autoGainMaxDb = 6.0,
    this.multibandEnabled = false,
    this.mbLowMidCrossoverHz = 220.0,
    this.mbMidHighCrossoverHz = 3200.0,
    this.mbStereoLinked = true,
    this.mbLow = const CompressorBandConfig(
      thresholdDb: -14.0,
      ratio: 2.2,
      attackMs: 18.0,
      releaseMs: 150.0,
    ),
    this.mbMid = const CompressorBandConfig(
      thresholdDb: -15.0,
      ratio: 2.0,
      attackMs: 12.0,
      releaseMs: 130.0,
    ),
    this.mbHigh = const CompressorBandConfig(
      thresholdDb: -16.0,
      ratio: 2.0,
      attackMs: 8.0,
      releaseMs: 100.0,
    ),
    this.limiterEnabled = true,
    this.limiterCeilingDb = -0.8,
    this.limiterAttackMs = 0.8,
    this.limiterReleaseMs = 55.0,
    this.limiterLookaheadMs = 2.5,
    this.stereoEnabled = false,
    this.stereoWidth = 1.0,
    this.stereoBalance = 0.0,
    this.crossfeedAmount = 0.0,
    this.virtualSurround = 0.0,
    this.hrtfSpatialEnabled = false,
    this.dynamicEqEnabled = false,
    this.dynamicBands = _defaultDynamicBands,
    this.reverbEnabled = false,
    this.reverbRoomSize = 0.45,
    this.reverbDecay = 0.4,
    this.reverbDamping = 0.45,
    this.reverbWetDry = 0.18,
    this.reverbPreDelayMs = 15.0,
    this.reverbStereoWidth = 0.85,
    this.headphoneCalibrationEnabled = false,
    this.calibrationNodes = _defaultCalibrationNodes,
    this.moduleOrder = const [0, 1, 2, 3, 4, 5, 6],
    this.funnyFxEnabled = false,
    this.funnyPitchSemitones = 0.0,
    this.funnyWobbleAmount = 0.0,
    this.funnyWobbleRateHz = 5.5,
    this.funnyRobotAmount = 0.0,
    this.funnyEchoAmount = 0.0,
  });

  static const List<ParametricNodeConfig> _defaultParametricNodes = [
    ParametricNodeConfig(frequencyHz: 32.0),
    ParametricNodeConfig(frequencyHz: 64.0),
    ParametricNodeConfig(frequencyHz: 125.0),
    ParametricNodeConfig(frequencyHz: 250.0),
    ParametricNodeConfig(frequencyHz: 500.0),
    ParametricNodeConfig(frequencyHz: 1000.0),
    ParametricNodeConfig(frequencyHz: 2000.0),
    ParametricNodeConfig(frequencyHz: 4000.0),
    ParametricNodeConfig(frequencyHz: 6500.0),
    ParametricNodeConfig(frequencyHz: 9000.0),
    ParametricNodeConfig(frequencyHz: 12000.0),
    ParametricNodeConfig(frequencyHz: 16000.0),
  ];

  static const List<DynamicBandConfig> _defaultDynamicBands = [
    DynamicBandConfig(frequencyHz: 80.0),
    DynamicBandConfig(frequencyHz: 300.0),
    DynamicBandConfig(frequencyHz: 2800.0),
    DynamicBandConfig(frequencyHz: 7500.0),
  ];

  static const List<ParametricNodeConfig> _defaultCalibrationNodes = [
    ParametricNodeConfig(frequencyHz: 60.0),
    ParametricNodeConfig(frequencyHz: 180.0),
    ParametricNodeConfig(frequencyHz: 500.0),
    ParametricNodeConfig(frequencyHz: 1500.0),
    ParametricNodeConfig(frequencyHz: 3200.0),
    ParametricNodeConfig(frequencyHz: 6000.0),
    ParametricNodeConfig(frequencyHz: 8500.0),
    ParametricNodeConfig(frequencyHz: 12500.0),
  ];

  final int schemaVersion;
  final bool globalBypass;
  final bool gainStagingEnabled;
  final double inputGainDb;
  final double preampDb;

  final bool graphicEqEnabled;
  final DspGraphicMode graphicMode;
  final List<double> graphicBandGainsDb;
  final List<int> graphicBandFilterTypes;

  final bool parametricEqEnabled;
  final List<ParametricNodeConfig> parametricNodes;

  final bool bassEnabled;
  final double subBassDb;
  final double ultraBassDb;
  final double extraBassDb;
  final double punchBassIntensity;
  final double bassClarity;
  final double bassCrossoverHz;
  final double bassRangeMaxHz;
  final bool bassMonoEnabled;
  final double bassCompressorAmount;
  final bool harmonicBassEnabled;
  final double harmonicIntensity;
  final double subHarmonicAmount;
  final double harmonicSaturation;
  final bool adaptiveBassEnabled;
  final double bassTightness;
  final bool bassDynamicsEnabled;
  final String bassCharacterId;

  final bool vocalEnabled;
  final double vocalEnhanceAmount;
  final double vocalClarityAmount;
  final bool trebleEnabled;
  final double trebleEnhanceDb;
  final double highFreqDetail;

  final bool exciterEnabled;
  final double exciterIntensity;
  final double exciterDrive;
  final double exciterWarmth;
  final double exciterPresence;
  final double exciterHighFreqHz;

  final bool loudnessEnabled;
  final double targetLufs;
  final double autoGainMaxDb;

  final bool multibandEnabled;
  final double mbLowMidCrossoverHz;
  final double mbMidHighCrossoverHz;
  final bool mbStereoLinked;
  final CompressorBandConfig mbLow;
  final CompressorBandConfig mbMid;
  final CompressorBandConfig mbHigh;

  final bool limiterEnabled;
  final double limiterCeilingDb;
  final double limiterAttackMs;
  final double limiterReleaseMs;
  final double limiterLookaheadMs;

  final bool stereoEnabled;
  final double stereoWidth;
  final double stereoBalance;
  final double crossfeedAmount;
  final double virtualSurround;
  final bool hrtfSpatialEnabled;

  final bool dynamicEqEnabled;
  final List<DynamicBandConfig> dynamicBands;

  final bool reverbEnabled;
  final double reverbRoomSize;
  final double reverbDecay;
  final double reverbDamping;
  final double reverbWetDry;
  final double reverbPreDelayMs;
  final double reverbStereoWidth;

  final bool headphoneCalibrationEnabled;
  final List<ParametricNodeConfig> calibrationNodes;

  final List<int> moduleOrder;

  final bool funnyFxEnabled;
  final double funnyPitchSemitones;
  final double funnyWobbleAmount;
  final double funnyWobbleRateHz;
  final double funnyRobotAmount;
  final double funnyEchoAmount;

  DspConfiguration copyWith({
    bool? globalBypass,
    bool? gainStagingEnabled,
    double? inputGainDb,
    double? preampDb,
    bool? graphicEqEnabled,
    DspGraphicMode? graphicMode,
    List<double>? graphicBandGainsDb,
    List<int>? graphicBandFilterTypes,
    bool? parametricEqEnabled,
    List<ParametricNodeConfig>? parametricNodes,
    bool? bassEnabled,
    double? subBassDb,
    double? ultraBassDb,
    double? extraBassDb,
    double? punchBassIntensity,
    double? bassClarity,
    double? bassCrossoverHz,
    double? bassRangeMaxHz,
    bool? bassMonoEnabled,
    double? bassCompressorAmount,
    bool? harmonicBassEnabled,
    double? harmonicIntensity,
    double? subHarmonicAmount,
    double? harmonicSaturation,
    bool? adaptiveBassEnabled,
    double? bassTightness,
    bool? bassDynamicsEnabled,
    String? bassCharacterId,
    bool? vocalEnabled,
    double? vocalEnhanceAmount,
    double? vocalClarityAmount,
    bool? trebleEnabled,
    double? trebleEnhanceDb,
    double? highFreqDetail,
    bool? exciterEnabled,
    double? exciterIntensity,
    double? exciterDrive,
    double? exciterWarmth,
    double? exciterPresence,
    double? exciterHighFreqHz,
    bool? loudnessEnabled,
    double? targetLufs,
    double? autoGainMaxDb,
    bool? multibandEnabled,
    double? mbLowMidCrossoverHz,
    double? mbMidHighCrossoverHz,
    bool? mbStereoLinked,
    CompressorBandConfig? mbLow,
    CompressorBandConfig? mbMid,
    CompressorBandConfig? mbHigh,
    bool? limiterEnabled,
    double? limiterCeilingDb,
    double? limiterAttackMs,
    double? limiterReleaseMs,
    double? limiterLookaheadMs,
    bool? stereoEnabled,
    double? stereoWidth,
    double? stereoBalance,
    double? crossfeedAmount,
    double? virtualSurround,
    bool? hrtfSpatialEnabled,
    bool? dynamicEqEnabled,
    List<DynamicBandConfig>? dynamicBands,
    bool? reverbEnabled,
    double? reverbRoomSize,
    double? reverbDecay,
    double? reverbDamping,
    double? reverbWetDry,
    double? reverbPreDelayMs,
    double? reverbStereoWidth,
    bool? headphoneCalibrationEnabled,
    List<ParametricNodeConfig>? calibrationNodes,
    List<int>? moduleOrder,
    bool? funnyFxEnabled,
    double? funnyPitchSemitones,
    double? funnyWobbleAmount,
    double? funnyWobbleRateHz,
    double? funnyRobotAmount,
    double? funnyEchoAmount,
  }) {
    return DspConfiguration(
      schemaVersion: schemaVersion,
      globalBypass: globalBypass ?? this.globalBypass,
      gainStagingEnabled: gainStagingEnabled ?? this.gainStagingEnabled,
      inputGainDb: inputGainDb ?? this.inputGainDb,
      preampDb: preampDb ?? this.preampDb,
      graphicEqEnabled: graphicEqEnabled ?? this.graphicEqEnabled,
      graphicMode: graphicMode ?? this.graphicMode,
      graphicBandGainsDb: graphicBandGainsDb ?? this.graphicBandGainsDb,
      graphicBandFilterTypes:
          graphicBandFilterTypes ?? this.graphicBandFilterTypes,
      parametricEqEnabled: parametricEqEnabled ?? this.parametricEqEnabled,
      parametricNodes: parametricNodes ?? this.parametricNodes,
      bassEnabled: bassEnabled ?? this.bassEnabled,
      subBassDb: subBassDb ?? this.subBassDb,
      ultraBassDb: ultraBassDb ?? this.ultraBassDb,
      extraBassDb: extraBassDb ?? this.extraBassDb,
      punchBassIntensity: punchBassIntensity ?? this.punchBassIntensity,
      bassClarity: bassClarity ?? this.bassClarity,
      bassCrossoverHz: bassCrossoverHz ?? this.bassCrossoverHz,
      bassRangeMaxHz: bassRangeMaxHz ?? this.bassRangeMaxHz,
      bassMonoEnabled: bassMonoEnabled ?? this.bassMonoEnabled,
      bassCompressorAmount: bassCompressorAmount ?? this.bassCompressorAmount,
      harmonicBassEnabled: harmonicBassEnabled ?? this.harmonicBassEnabled,
      harmonicIntensity: harmonicIntensity ?? this.harmonicIntensity,
      subHarmonicAmount: subHarmonicAmount ?? this.subHarmonicAmount,
      harmonicSaturation: harmonicSaturation ?? this.harmonicSaturation,
      adaptiveBassEnabled: adaptiveBassEnabled ?? this.adaptiveBassEnabled,
      bassTightness: bassTightness ?? this.bassTightness,
      bassDynamicsEnabled: bassDynamicsEnabled ?? this.bassDynamicsEnabled,
      bassCharacterId: bassCharacterId ?? this.bassCharacterId,
      vocalEnabled: vocalEnabled ?? this.vocalEnabled,
      vocalEnhanceAmount: vocalEnhanceAmount ?? this.vocalEnhanceAmount,
      vocalClarityAmount: vocalClarityAmount ?? this.vocalClarityAmount,
      trebleEnabled: trebleEnabled ?? this.trebleEnabled,
      trebleEnhanceDb: trebleEnhanceDb ?? this.trebleEnhanceDb,
      highFreqDetail: highFreqDetail ?? this.highFreqDetail,
      exciterEnabled: exciterEnabled ?? this.exciterEnabled,
      exciterIntensity: exciterIntensity ?? this.exciterIntensity,
      exciterDrive: exciterDrive ?? this.exciterDrive,
      exciterWarmth: exciterWarmth ?? this.exciterWarmth,
      exciterPresence: exciterPresence ?? this.exciterPresence,
      exciterHighFreqHz: exciterHighFreqHz ?? this.exciterHighFreqHz,
      loudnessEnabled: loudnessEnabled ?? this.loudnessEnabled,
      targetLufs: targetLufs ?? this.targetLufs,
      autoGainMaxDb: autoGainMaxDb ?? this.autoGainMaxDb,
      multibandEnabled: multibandEnabled ?? this.multibandEnabled,
      mbLowMidCrossoverHz: mbLowMidCrossoverHz ?? this.mbLowMidCrossoverHz,
      mbMidHighCrossoverHz: mbMidHighCrossoverHz ?? this.mbMidHighCrossoverHz,
      mbStereoLinked: mbStereoLinked ?? this.mbStereoLinked,
      mbLow: mbLow ?? this.mbLow,
      mbMid: mbMid ?? this.mbMid,
      mbHigh: mbHigh ?? this.mbHigh,
      limiterEnabled: limiterEnabled ?? this.limiterEnabled,
      limiterCeilingDb: limiterCeilingDb ?? this.limiterCeilingDb,
      limiterAttackMs: limiterAttackMs ?? this.limiterAttackMs,
      limiterReleaseMs: limiterReleaseMs ?? this.limiterReleaseMs,
      limiterLookaheadMs: limiterLookaheadMs ?? this.limiterLookaheadMs,
      stereoEnabled: stereoEnabled ?? this.stereoEnabled,
      stereoWidth: stereoWidth ?? this.stereoWidth,
      stereoBalance: stereoBalance ?? this.stereoBalance,
      crossfeedAmount: crossfeedAmount ?? this.crossfeedAmount,
      virtualSurround: virtualSurround ?? this.virtualSurround,
      hrtfSpatialEnabled: hrtfSpatialEnabled ?? this.hrtfSpatialEnabled,
      dynamicEqEnabled: dynamicEqEnabled ?? this.dynamicEqEnabled,
      dynamicBands: dynamicBands ?? this.dynamicBands,
      reverbEnabled: reverbEnabled ?? this.reverbEnabled,
      reverbRoomSize: reverbRoomSize ?? this.reverbRoomSize,
      reverbDecay: reverbDecay ?? this.reverbDecay,
      reverbDamping: reverbDamping ?? this.reverbDamping,
      reverbWetDry: reverbWetDry ?? this.reverbWetDry,
      reverbPreDelayMs: reverbPreDelayMs ?? this.reverbPreDelayMs,
      reverbStereoWidth: reverbStereoWidth ?? this.reverbStereoWidth,
      headphoneCalibrationEnabled:
          headphoneCalibrationEnabled ?? this.headphoneCalibrationEnabled,
      calibrationNodes: calibrationNodes ?? this.calibrationNodes,
      moduleOrder: moduleOrder ?? this.moduleOrder,
      funnyFxEnabled: funnyFxEnabled ?? this.funnyFxEnabled,
      funnyPitchSemitones: funnyPitchSemitones ?? this.funnyPitchSemitones,
      funnyWobbleAmount: funnyWobbleAmount ?? this.funnyWobbleAmount,
      funnyWobbleRateHz: funnyWobbleRateHz ?? this.funnyWobbleRateHz,
      funnyRobotAmount: funnyRobotAmount ?? this.funnyRobotAmount,
      funnyEchoAmount: funnyEchoAmount ?? this.funnyEchoAmount,
    );
  }

  Map<String, dynamic> toMap() => {
        'schemaVersion': schemaVersion,
        'globalBypass': globalBypass,
        'gainStagingEnabled': gainStagingEnabled,
        'inputGainDb': inputGainDb,
        'preampDb': preampDb,
        'graphicEqEnabled': graphicEqEnabled,
        'graphicMode': graphicMode.nativeCode,
        'graphicBandGainsDb': graphicBandGainsDb,
        'graphicBandFilterTypes': graphicBandFilterTypes,
        'parametricEqEnabled': parametricEqEnabled,
        'parametricNodes': parametricNodes.map((n) => n.toMap()).toList(),
        'bassEnabled': bassEnabled,
        'subBassDb': subBassDb,
        'ultraBassDb': ultraBassDb,
        'extraBassDb': extraBassDb,
        'punchBassIntensity': punchBassIntensity,
        'bassClarity': bassClarity,
        'bassCrossoverHz': bassCrossoverHz,
        'bassRangeMaxHz': bassRangeMaxHz,
        'bassMonoEnabled': bassMonoEnabled,
        'bassCompressorAmount': bassCompressorAmount,
        'harmonicBassEnabled': harmonicBassEnabled,
        'harmonicIntensity': harmonicIntensity,
        'subHarmonicAmount': subHarmonicAmount,
        'harmonicSaturation': harmonicSaturation,
        'adaptiveBassEnabled': adaptiveBassEnabled,
        'bassTightness': bassTightness,
        'bassDynamicsEnabled': bassDynamicsEnabled,
        'bassCharacterId': bassCharacterId,
        'vocalEnabled': vocalEnabled,
        'vocalEnhanceAmount': vocalEnhanceAmount,
        'vocalClarityAmount': vocalClarityAmount,
        'trebleEnabled': trebleEnabled,
        'trebleEnhanceDb': trebleEnhanceDb,
        'highFreqDetail': highFreqDetail,
        'exciterEnabled': exciterEnabled,
        'exciterIntensity': exciterIntensity,
        'exciterDrive': exciterDrive,
        'exciterWarmth': exciterWarmth,
        'exciterPresence': exciterPresence,
        'exciterHighFreqHz': exciterHighFreqHz,
        'loudnessEnabled': loudnessEnabled,
        'targetLufs': targetLufs,
        'autoGainMaxDb': autoGainMaxDb,
        'multibandEnabled': multibandEnabled,
        'mbLowMidCrossoverHz': mbLowMidCrossoverHz,
        'mbMidHighCrossoverHz': mbMidHighCrossoverHz,
        'mbStereoLinked': mbStereoLinked,
        'mbLow': mbLow.toMap(),
        'mbMid': mbMid.toMap(),
        'mbHigh': mbHigh.toMap(),
        'limiterEnabled': limiterEnabled,
        'limiterCeilingDb': limiterCeilingDb,
        'limiterAttackMs': limiterAttackMs,
        'limiterReleaseMs': limiterReleaseMs,
        'limiterLookaheadMs': limiterLookaheadMs,
        'stereoEnabled': stereoEnabled,
        'stereoWidth': stereoWidth,
        'stereoBalance': stereoBalance,
        'crossfeedAmount': crossfeedAmount,
        'virtualSurround': virtualSurround,
        'hrtfSpatialEnabled': hrtfSpatialEnabled,
        'dynamicEqEnabled': dynamicEqEnabled,
        'dynamicBands': dynamicBands.map((b) => b.toMap()).toList(),
        'reverbEnabled': reverbEnabled,
        'reverbRoomSize': reverbRoomSize,
        'reverbDecay': reverbDecay,
        'reverbDamping': reverbDamping,
        'reverbWetDry': reverbWetDry,
        'reverbPreDelayMs': reverbPreDelayMs,
        'reverbStereoWidth': reverbStereoWidth,
        'headphoneCalibrationEnabled': headphoneCalibrationEnabled,
        'calibrationNodes': calibrationNodes.map((n) => n.toMap()).toList(),
        'moduleOrder': moduleOrder,
        'funnyFxEnabled': funnyFxEnabled,
        'funnyPitchSemitones': funnyPitchSemitones,
        'funnyWobbleAmount': funnyWobbleAmount,
        'funnyWobbleRateHz': funnyWobbleRateHz,
        'funnyRobotAmount': funnyRobotAmount,
        'funnyEchoAmount': funnyEchoAmount,
      };

  /// Backward-compatible versioned migration parser (supports partial maps & legacy v0 10-band maps).
  factory DspConfiguration.fromMap(Map<String, dynamic> map) {
    const def = DspConfiguration();

    // Migrate legacy v0 10-band array if 31-band list isn't present
    List<double> gains = List<double>.filled(31, 0.0);
    final raw31 = map['graphicBandGainsDb'] as List?;
    final rawLegacy10 = map['eqBands10'] as List?;
    if (raw31 != null) {
      for (int i = 0; i < 31 && i < raw31.length; i++) {
        gains[i] = (raw31[i] as num).toDouble().clamp(-24.0, 24.0);
      }
    } else if (rawLegacy10 != null) {
      for (int i = 0; i < kGraphic10BandIndices.length && i < rawLegacy10.length; i++) {
        gains[kGraphic10BandIndices[i]] =
            (rawLegacy10[i] as num).toDouble().clamp(-24.0, 24.0);
      }
    }

    final rawTypes = map['graphicBandFilterTypes'] as List?;
    final types = List<int>.filled(31, 0);
    if (rawTypes != null) {
      for (int i = 0; i < 31 && i < rawTypes.length; i++) {
        types[i] = (rawTypes[i] as num).toInt().clamp(0, 4);
      }
    }

    List<ParametricNodeConfig> parseNodes(List? raw, List<ParametricNodeConfig> fallback, int targetLen) {
      final list = List<ParametricNodeConfig>.from(fallback);
      if (raw != null) {
        for (int i = 0; i < targetLen && i < raw.length; i++) {
          if (raw[i] is Map<String, dynamic>) {
            list[i] = ParametricNodeConfig.fromMap(raw[i] as Map<String, dynamic>);
          }
        }
      }
      return list;
    }

    final dynRaw = map['dynamicBands'] as List?;
    final dynBands = List<DynamicBandConfig>.from(def.dynamicBands);
    if (dynRaw != null) {
      for (int i = 0; i < 4 && i < dynRaw.length; i++) {
        if (dynRaw[i] is Map<String, dynamic>) {
          dynBands[i] = DynamicBandConfig.fromMap(dynRaw[i] as Map<String, dynamic>);
        }
      }
    }

    final orderRaw = map['moduleOrder'] as List?;
    final order = List<int>.from(def.moduleOrder);
    if (orderRaw != null && orderRaw.length == 7) {
      for (int i = 0; i < 7; i++) {
        order[i] = (orderRaw[i] as num).toInt().clamp(0, 6);
      }
    }

    return DspConfiguration(
      schemaVersion: 1,
      globalBypass: map['globalBypass'] as bool? ?? def.globalBypass,
      gainStagingEnabled:
          map['gainStagingEnabled'] as bool? ?? def.gainStagingEnabled,
      inputGainDb: (map['inputGainDb'] as num?)?.toDouble() ?? def.inputGainDb,
      preampDb: (map['preampDb'] as num?)?.toDouble() ?? def.preampDb,
      graphicEqEnabled: map['graphicEqEnabled'] as bool? ?? def.graphicEqEnabled,
      graphicMode: DspGraphicMode.fromCode(
          (map['graphicMode'] as num?)?.toInt() ?? def.graphicMode.nativeCode),
      graphicBandGainsDb: gains,
      graphicBandFilterTypes: types,
      parametricEqEnabled:
          map['parametricEqEnabled'] as bool? ?? def.parametricEqEnabled,
      parametricNodes: parseNodes(
          map['parametricNodes'] as List?, def.parametricNodes, 12),
      bassEnabled: map['bassEnabled'] as bool? ?? def.bassEnabled,
      subBassDb: (map['subBassDb'] as num?)?.toDouble() ?? def.subBassDb,
      ultraBassDb: (map['ultraBassDb'] as num?)?.toDouble() ?? def.ultraBassDb,
      extraBassDb: (map['extraBassDb'] as num?)?.toDouble() ?? def.extraBassDb,
      punchBassIntensity:
          (map['punchBassIntensity'] as num?)?.toDouble() ?? def.punchBassIntensity,
      bassClarity: (map['bassClarity'] as num?)?.toDouble() ?? def.bassClarity,
      bassCrossoverHz:
          (map['bassCrossoverHz'] as num?)?.toDouble() ?? def.bassCrossoverHz,
      bassRangeMaxHz:
          (map['bassRangeMaxHz'] as num?)?.toDouble() ?? def.bassRangeMaxHz,
      bassMonoEnabled: map['bassMonoEnabled'] as bool? ?? def.bassMonoEnabled,
      bassCompressorAmount:
          (map['bassCompressorAmount'] as num?)?.toDouble() ??
              def.bassCompressorAmount,
      harmonicBassEnabled:
          map['harmonicBassEnabled'] as bool? ?? def.harmonicBassEnabled,
      harmonicIntensity:
          (map['harmonicIntensity'] as num?)?.toDouble() ?? def.harmonicIntensity,
      subHarmonicAmount:
          (map['subHarmonicAmount'] as num?)?.toDouble() ?? def.subHarmonicAmount,
      harmonicSaturation:
          (map['harmonicSaturation'] as num?)?.toDouble() ??
              def.harmonicSaturation,
      adaptiveBassEnabled:
          map['adaptiveBassEnabled'] as bool? ?? def.adaptiveBassEnabled,
      bassTightness:
          (map['bassTightness'] as num?)?.toDouble() ?? def.bassTightness,
      bassDynamicsEnabled:
          map['bassDynamicsEnabled'] as bool? ?? def.bassDynamicsEnabled,
      bassCharacterId:
          (map['bassCharacterId'] as String?) ?? def.bassCharacterId,
      vocalEnabled: map['vocalEnabled'] as bool? ?? def.vocalEnabled,
      vocalEnhanceAmount:
          (map['vocalEnhanceAmount'] as num?)?.toDouble() ??
              def.vocalEnhanceAmount,
      vocalClarityAmount:
          (map['vocalClarityAmount'] as num?)?.toDouble() ??
              def.vocalClarityAmount,
      trebleEnabled: map['trebleEnabled'] as bool? ?? def.trebleEnabled,
      trebleEnhanceDb:
          (map['trebleEnhanceDb'] as num?)?.toDouble() ?? def.trebleEnhanceDb,
      highFreqDetail:
          (map['highFreqDetail'] as num?)?.toDouble() ?? def.highFreqDetail,
      exciterEnabled: map['exciterEnabled'] as bool? ?? def.exciterEnabled,
      exciterIntensity:
          (map['exciterIntensity'] as num?)?.toDouble() ?? def.exciterIntensity,
      exciterDrive:
          (map['exciterDrive'] as num?)?.toDouble() ?? def.exciterDrive,
      exciterWarmth:
          (map['exciterWarmth'] as num?)?.toDouble() ?? def.exciterWarmth,
      exciterPresence:
          (map['exciterPresence'] as num?)?.toDouble() ?? def.exciterPresence,
      exciterHighFreqHz:
          (map['exciterHighFreqHz'] as num?)?.toDouble() ?? def.exciterHighFreqHz,
      loudnessEnabled: map['loudnessEnabled'] as bool? ?? def.loudnessEnabled,
      targetLufs: (map['targetLufs'] as num?)?.toDouble() ?? def.targetLufs,
      autoGainMaxDb:
          (map['autoGainMaxDb'] as num?)?.toDouble() ?? def.autoGainMaxDb,
      multibandEnabled: map['multibandEnabled'] as bool? ?? def.multibandEnabled,
      mbLowMidCrossoverHz:
          (map['mbLowMidCrossoverHz'] as num?)?.toDouble() ??
              def.mbLowMidCrossoverHz,
      mbMidHighCrossoverHz:
          (map['mbMidHighCrossoverHz'] as num?)?.toDouble() ??
              def.mbMidHighCrossoverHz,
      mbStereoLinked: map['mbStereoLinked'] as bool? ?? def.mbStereoLinked,
      mbLow: map['mbLow'] is Map<String, dynamic>
          ? CompressorBandConfig.fromMap(map['mbLow'] as Map<String, dynamic>)
          : def.mbLow,
      mbMid: map['mbMid'] is Map<String, dynamic>
          ? CompressorBandConfig.fromMap(map['mbMid'] as Map<String, dynamic>)
          : def.mbMid,
      mbHigh: map['mbHigh'] is Map<String, dynamic>
          ? CompressorBandConfig.fromMap(map['mbHigh'] as Map<String, dynamic>)
          : def.mbHigh,
      limiterEnabled: map['limiterEnabled'] as bool? ?? def.limiterEnabled,
      limiterCeilingDb:
          (map['limiterCeilingDb'] as num?)?.toDouble() ?? def.limiterCeilingDb,
      limiterAttackMs:
          (map['limiterAttackMs'] as num?)?.toDouble() ?? def.limiterAttackMs,
      limiterReleaseMs:
          (map['limiterReleaseMs'] as num?)?.toDouble() ?? def.limiterReleaseMs,
      limiterLookaheadMs:
          (map['limiterLookaheadMs'] as num?)?.toDouble() ??
              def.limiterLookaheadMs,
      stereoEnabled: map['stereoEnabled'] as bool? ?? def.stereoEnabled,
      stereoWidth: (map['stereoWidth'] as num?)?.toDouble() ?? def.stereoWidth,
      stereoBalance:
          (map['stereoBalance'] as num?)?.toDouble() ?? def.stereoBalance,
      crossfeedAmount:
          (map['crossfeedAmount'] as num?)?.toDouble() ?? def.crossfeedAmount,
      virtualSurround:
          (map['virtualSurround'] as num?)?.toDouble() ?? def.virtualSurround,
      hrtfSpatialEnabled:
          map['hrtfSpatialEnabled'] as bool? ?? def.hrtfSpatialEnabled,
      dynamicEqEnabled: map['dynamicEqEnabled'] as bool? ?? def.dynamicEqEnabled,
      dynamicBands: dynBands,
      reverbEnabled: map['reverbEnabled'] as bool? ?? def.reverbEnabled,
      reverbRoomSize:
          (map['reverbRoomSize'] as num?)?.toDouble() ?? def.reverbRoomSize,
      reverbDecay: (map['reverbDecay'] as num?)?.toDouble() ?? def.reverbDecay,
      reverbDamping:
          (map['reverbDamping'] as num?)?.toDouble() ?? def.reverbDamping,
      reverbWetDry:
          (map['reverbWetDry'] as num?)?.toDouble() ?? def.reverbWetDry,
      reverbPreDelayMs:
          (map['reverbPreDelayMs'] as num?)?.toDouble() ?? def.reverbPreDelayMs,
      reverbStereoWidth:
          (map['reverbStereoWidth'] as num?)?.toDouble() ??
              def.reverbStereoWidth,
      headphoneCalibrationEnabled:
          map['headphoneCalibrationEnabled'] as bool? ??
              def.headphoneCalibrationEnabled,
      calibrationNodes: parseNodes(
          map['calibrationNodes'] as List?, def.calibrationNodes, 8),
      moduleOrder: order,
      funnyFxEnabled: map['funnyFxEnabled'] as bool? ?? def.funnyFxEnabled,
      funnyPitchSemitones:
          (map['funnyPitchSemitones'] as num?)?.toDouble() ??
              def.funnyPitchSemitones,
      funnyWobbleAmount:
          (map['funnyWobbleAmount'] as num?)?.toDouble() ??
              def.funnyWobbleAmount,
      funnyWobbleRateHz:
          (map['funnyWobbleRateHz'] as num?)?.toDouble() ??
              def.funnyWobbleRateHz,
      funnyRobotAmount:
          (map['funnyRobotAmount'] as num?)?.toDouble() ??
              def.funnyRobotAmount,
      funnyEchoAmount:
          (map['funnyEchoAmount'] as num?)?.toDouble() ?? def.funnyEchoAmount,
    );
  }

  String toJsonString() => jsonEncode(toMap());

  factory DspConfiguration.fromJsonString(String raw) =>
      DspConfiguration.fromMap(jsonDecode(raw) as Map<String, dynamic>);
}

class DspTelemetrySnapshot {
  const DspTelemetrySnapshot({
    this.inputPeakL = 0.0,
    this.inputPeakR = 0.0,
    this.outputPeakL = 0.0,
    this.outputPeakR = 0.0,
    this.inputRmsDbL = -90.0,
    this.inputRmsDbR = -90.0,
    this.outputRmsDbL = -90.0,
    this.outputRmsDbR = -90.0,
    this.truePeakDb = -90.0,
    this.shortTermLufs = -60.0,
    this.stereoCorrelation = 1.0,
    this.mbGainReductionLowDb = 0.0,
    this.mbGainReductionMidDb = 0.0,
    this.mbGainReductionHighDb = 0.0,
    this.limiterGainReductionDb = 0.0,
    this.dynamicBandReductionDb = const [0, 0, 0, 0],
    this.inputSpectrum = const [],
    this.outputSpectrum = const [],
    this.processedFrames = 0,
    this.cpuLoadPercent = 0.0,
  });

  final double inputPeakL;
  final double inputPeakR;
  final double outputPeakL;
  final double outputPeakR;
  final double inputRmsDbL;
  final double inputRmsDbR;
  final double outputRmsDbL;
  final double outputRmsDbR;
  final double truePeakDb;
  final double shortTermLufs;
  final double stereoCorrelation;
  final double mbGainReductionLowDb;
  final double mbGainReductionMidDb;
  final double mbGainReductionHighDb;
  final double limiterGainReductionDb;
  final List<double> dynamicBandReductionDb;
  final List<double> inputSpectrum;
  final List<double> outputSpectrum;
  final int processedFrames;
  final double cpuLoadPercent;
}

/// 13 curated Adaptive BassWave™ character tunings mapped directly onto C++ DSP controls.
enum BassWaveCharacter {
  balanced('balanced', 'Balanced', 0.72, 0.56, 0.30, 0.55, 0.45, 0.65, 115.0, 145.0, true, false, 0.0),
  deep('deep', 'Deep Bass', 0.85, 0.48, 0.22, 0.45, 0.40, 0.72, 105.0, 135.0, true, false, 0.0),
  punchy('punchy', 'Punchy', 0.55, 0.72, 0.40, 0.82, 0.68, 0.75, 120.0, 150.0, true, false, 0.0),
  heavy('heavy', 'Heavy', 0.90, 0.68, 0.42, 0.68, 0.38, 0.75, 120.0, 155.0, true, false, 0.0),
  tight('tight', 'Tight', 0.52, 0.60, 0.18, 0.65, 0.88, 0.85, 105.0, 130.0, true, false, 0.0),
  warm('warm', 'Warm', 0.58, 0.45, 0.45, 0.35, 0.28, 0.52, 130.0, 175.0, true, false, 0.0),
  bollywood('bollywood', 'Bollywood', 0.62, 0.55, 0.34, 0.60, 0.55, 0.78, 115.0, 145.0, true, false, 0.0),
  punjabiDhol('punjabi_dhol', 'Punjabi Dhol', 0.68, 0.76, 0.46, 0.88, 0.72, 0.82, 125.0, 160.0, true, false, 0.0),
  dj('dj', 'DJ Bass', 0.78, 0.70, 0.38, 0.78, 0.60, 0.80, 120.0, 150.0, true, false, 0.0),
  edm('edm', 'EDM', 0.86, 0.65, 0.28, 0.80, 0.70, 0.82, 112.0, 140.0, true, false, 0.0),
  hipHop('hip_hop', 'Hip-Hop', 0.92, 0.52, 0.26, 0.62, 0.42, 0.76, 108.0, 138.0, true, false, 0.0),
  lofi('lofi', 'Lo-Fi', 0.48, 0.36, 0.40, 0.25, 0.22, 0.48, 135.0, 180.0, false, true, 0.16),
  classicalNatural('classical_natural', 'Classical', 0.38, 0.26, 0.20, 0.20, 0.50, 0.65, 95.0, 125.0, false, false, 0.0);

  const BassWaveCharacter(
    this.id,
    this.label,
    this.subScale,
    this.punchDbScale,
    this.midBassScale,
    this.transientPunch,
    this.tightness,
    this.clarity,
    this.crossoverHz,
    this.rangeMaxHz,
    this.adaptiveDefault,
    this.harmonicDefault,
    this.harmonicMixDefault,
  );

  final String id;
  final String label;
  final double subScale;
  final double punchDbScale;
  final double midBassScale;
  final double transientPunch;
  final double tightness;
  final double clarity;
  final double crossoverHz;
  final double rangeMaxHz;
  final bool adaptiveDefault;
  final bool harmonicDefault;
  final double harmonicMixDefault;

  static BassWaveCharacter fromId(String? id) {
    return BassWaveCharacter.values.firstWhere(
      (c) => c.id == id,
      orElse: () => BassWaveCharacter.balanced,
    );
  }

  DspConfiguration applyToConfig(
    DspConfiguration cfg, {
    required int level,
    required bool enable,
    bool? overrideAdaptive,
    bool? overrideDynamics,
    bool? overrideHarmonic,
  }) {
    final safeLevel = level.clamp(0, 10);
    if (!enable || safeLevel == 0) {
      return cfg.copyWith(
        globalBypass: false,
        bassEnabled: false,
        bassCharacterId: id,
        subBassDb: 0.0,
        ultraBassDb: 0.0,
        extraBassDb: 0.0,
        punchBassIntensity: 0.0,
        harmonicBassEnabled: false,
        harmonicIntensity: 0.0,
        subHarmonicAmount: 0.0,
        preampDb: 0.0,
        multibandEnabled: false,
        loudnessEnabled: false,
        limiterEnabled: true,
        limiterCeilingDb: -1.0,
      );
    }

    final factor = safeLevel / 10.0;
    final subDb = double.parse((safeLevel * subScale).toStringAsFixed(2));
    final punchDb = double.parse((safeLevel * punchDbScale).toStringAsFixed(2));
    final midDb = double.parse((safeLevel * midBassScale).toStringAsFixed(2));
    final useHarmonic = overrideHarmonic ?? harmonicDefault;

    return cfg.copyWith(
      globalBypass: false,
      gainStagingEnabled: true,
      inputGainDb: 0.0,
      preampDb: 0.0,
      bassEnabled: true,
      bassCharacterId: id,
      subBassDb: subDb,
      ultraBassDb: punchDb,
      extraBassDb: midDb,
      punchBassIntensity: double.parse(
        (transientPunch * (0.35 + 0.65 * factor)).clamp(0.0, 0.92).toStringAsFixed(2),
      ),
      bassTightness: double.parse(tightness.toStringAsFixed(2)),
      bassClarity: double.parse(
        (clarity * (0.75 + 0.25 * factor)).clamp(0.40, 0.95).toStringAsFixed(2),
      ),
      bassCrossoverHz: crossoverHz,
      bassRangeMaxHz: rangeMaxHz,
      bassMonoEnabled: true,
      bassCompressorAmount: 0.30,
      adaptiveBassEnabled: overrideAdaptive ?? adaptiveDefault,
      bassDynamicsEnabled: overrideDynamics ?? true,
      harmonicBassEnabled: useHarmonic,
      harmonicIntensity: useHarmonic
          ? double.parse((harmonicMixDefault > 0 ? harmonicMixDefault : 0.24 * factor).toStringAsFixed(2))
          : 0.0,
      subHarmonicAmount: 0.0,
      harmonicSaturation: 0.28,
      multibandEnabled: false,
      loudnessEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: cfg.limiterCeilingDb > -0.7 ? -0.8 : cfg.limiterCeilingDb,
    );
  }
}
