import 'dart:convert';

import 'dsp_models.dart';

class DspPreset {
  const DspPreset({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.config,
    this.isBuiltIn = false,
    this.version = 1,
  });

  final String id;
  final String name;
  final String category;
  final String description;
  final DspConfiguration config;
  final bool isBuiltIn;
  final int version;

  DspPreset copyWith({
    String? id,
    String? name,
    String? category,
    String? description,
    DspConfiguration? config,
    bool? isBuiltIn,
  }) {
    return DspPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      config: config ?? this.config,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      version: version,
    );
  }

  Map<String, dynamic> toMap() => {
        'format': 'desibeats_preset',
        'version': version,
        'id': id,
        'name': name,
        'category': category,
        'description': description,
        'isBuiltIn': isBuiltIn,
        'config': config.toMap(),
      };

  factory DspPreset.fromMap(Map<String, dynamic> map) {
    final configMap = map['config'] is Map<String, dynamic>
        ? map['config'] as Map<String, dynamic>
        : map;
    return DspPreset(
      id: (map['id'] as String?) ??
          'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? (map['name'] as String).trim()
          : 'Imported Preset',
      category: (map['category'] as String?) ?? 'Custom',
      description:
          (map['description'] as String?) ?? 'User DSP configuration profile',
      config: DspConfiguration.fromMap(configMap),
      isBuiltIn: false,
      version: (map['version'] as num?)?.toInt() ?? 1,
    );
  }

  String toExportJson() => const JsonEncoder.withIndent('  ').convert(toMap());

  factory DspPreset.fromImportJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Preset JSON must be an object.');
    }
    return DspPreset.fromMap(decoded);
  }
}

class HeadphoneCalibrationProfile {
  const HeadphoneCalibrationProfile({
    required this.id,
    required this.name,
    required this.deviceType,
    required this.notes,
    required this.nodes,
    this.isBuiltIn = true,
  });

  final String id;
  final String name;
  final String deviceType;
  final String notes;
  final List<ParametricNodeConfig> nodes;
  final bool isBuiltIn;

  Map<String, dynamic> toMap() => {
        'format': 'desibeats_calibration',
        'version': 1,
        'id': id,
        'name': name,
        'deviceType': deviceType,
        'notes': notes,
        'nodes': nodes.map((n) => n.toMap()).toList(),
      };

  factory HeadphoneCalibrationProfile.fromMap(Map<String, dynamic> map) {
    final raw = (map['nodes'] as List?) ?? const [];
    final parsed = List<ParametricNodeConfig>.generate(8, (i) {
      if (i < raw.length && raw[i] is Map<String, dynamic>) {
        return ParametricNodeConfig.fromMap(raw[i] as Map<String, dynamic>);
      }
      return const ParametricNodeConfig();
    });
    return HeadphoneCalibrationProfile(
      id: (map['id'] as String?) ??
          'cal_${DateTime.now().millisecondsSinceEpoch}',
      name: (map['name'] as String?) ?? 'Custom Calibration',
      deviceType: (map['deviceType'] as String?) ?? 'Custom Headphones',
      notes: (map['notes'] as String?) ?? 'Imported frequency correction',
      nodes: parsed,
      isBuiltIn: false,
    );
  }

  String toExportJson() => const JsonEncoder.withIndent('  ').convert(toMap());

  factory HeadphoneCalibrationProfile.fromImportJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Calibration JSON must be an object.');
    }
    return HeadphoneCalibrationProfile.fromMap(decoded);
  }
}

/// Expands 10-band octave gains [-24..24] smoothly onto the 31 ISO centers.
List<double> expandGraphic10To31(List<double> g10) {
  final out = List<double>.filled(31, 0.0);
  for (int i = 0; i < kGraphic10BandIndices.length && i < g10.length; i++) {
    out[kGraphic10BandIndices[i]] = g10[i];
  }
  // Smooth linear interpolation across intermediate 1/3-octave bands
  for (int i = 0; i < kGraphic10BandIndices.length - 1; i++) {
    final a = kGraphic10BandIndices[i];
    final b = kGraphic10BandIndices[i + 1];
    for (int k = a + 1; k < b; k++) {
      final t = (k - a) / (b - a);
      out[k] = out[a] * (1.0 - t) + out[b] * t;
    }
  }
  out[0] = out[2] * 0.7;
  out[1] = out[2] * 0.85;
  out[30] = out[29] * 0.8;
  return out;
}

List<double> _expand10To31(List<double> g10) => expandGraphic10To31(g10);

final List<DspPreset> kBuiltInDspPresets = [
  DspPreset(
    id: 'ultra_deep_bass',
    name: 'Ultra Deep Bass',
    category: 'Bass',
    description: 'Clean BassWave sub extension + tight punch without vocal volume drop',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([4.5, 4.0, 2.5, 0.0, -0.5, 0.5, 1.5, 2.5, 3.0, 2.0]),
      bassEnabled: true,
      subBassDb: 6.5,
      ultraBassDb: 5.0,
      extraBassDb: 2.5,
      punchBassIntensity: 0.72,
      bassClarity: 0.75,
      bassCrossoverHz: 110.0,
      bassRangeMaxHz: 140.0,
      bassMonoEnabled: true,
      bassCompressorAmount: 0.25,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.30,
      subHarmonicAmount: 0.18,
      harmonicSaturation: 0.28,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -0.3,
    ),
  ),
  DspPreset(
    id: 'extra_bass',
    name: 'Extra Bass',
    category: 'Bass',
    description: 'Punchy low-end boost tuned for energetic beats without mud',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([4.0, 3.5, 2.0, 0.0, -0.5, 0.5, 1.5, 2.0, 2.5, 1.5]),
      bassEnabled: true,
      subBassDb: 4.5,
      ultraBassDb: 4.5,
      extraBassDb: 3.0,
      punchBassIntensity: 0.68,
      bassClarity: 0.68,
      bassCompressorAmount: 0.25,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.24,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -0.3,
    ),
  ),
  DspPreset(
    id: 'deep_bass',
    name: 'Deep Bass',
    category: 'Bass',
    description: 'Warm sub-octave weight with preserved mid/vocal transparency',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -0.8,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([4.0, 3.2, 1.5, 0.0, 0.0, 0.5, 1.0, 2.0, 2.2, 1.5]),
      bassEnabled: true,
      subBassDb: 5.5,
      ultraBassDb: 3.5,
      extraBassDb: 2.0,
      punchBassIntensity: 0.55,
      bassClarity: 0.72,
      bassCompressorAmount: 0.22,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.22,
      subHarmonicAmount: 0.14,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -0.3,
    ),
  ),
  DspPreset(
    id: 'desi_dj',
    name: 'Desi DJ',
    category: 'Indian / Club',
    description: 'Dhol/kick punch, crisp percussion exciter & club stereo width',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.8,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([4.5, 4.0, 2.5, 0.5, 0.5, 1.5, 2.5, 3.2, 4.0, 3.0]),
      bassEnabled: true,
      subBassDb: 5.0,
      ultraBassDb: 4.8,
      extraBassDb: 3.0,
      punchBassIntensity: 0.78,
      bassClarity: 0.75,
      bassCompressorAmount: 0.25,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.30,
      trebleEnabled: true,
      trebleEnhanceDb: 2.5,
      highFreqDetail: 0.35,
      exciterEnabled: true,
      exciterIntensity: 0.25,
      exciterPresence: 0.55,
      multibandEnabled: false,
      stereoEnabled: true,
      stereoWidth: 1.28,
      limiterEnabled: true,
      limiterCeilingDb: -0.8,
    ),
  ),
  DspPreset(
    id: 'bollywood',
    name: 'Bollywood',
    category: 'Indian / Club',
    description: 'Rich vocals, warm strings, balanced bass & shimmering highs',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -2.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([3.5, 3.0, 1.5, 0.5, 1.5, 2.5, 3.0, 2.5, 3.0, 2.5]),
      bassEnabled: true,
      subBassDb: 2.5,
      ultraBassDb: 2.5,
      punchBassIntensity: 0.4,
      bassClarity: 0.55,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.55,
      vocalClarityAmount: 0.45,
      trebleEnabled: true,
      trebleEnhanceDb: 2.0,
      stereoEnabled: true,
      stereoWidth: 1.18,
      reverbEnabled: true,
      reverbWetDry: 0.10,
      reverbRoomSize: 0.4,
    ),
  ),
  DspPreset(
    id: 'edm',
    name: 'EDM',
    category: 'Electronic',
    description: 'Festival sub drop, tight side-chain style dynamics & airy synths',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -3.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([7.0, 5.5, 2.5, -1.0, -0.5, 1.0, 2.5, 3.5, 5.0, 4.5]),
      bassEnabled: true,
      subBassDb: 5.0,
      ultraBassDb: 4.5,
      punchBassIntensity: 0.8,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.5,
      exciterEnabled: true,
      exciterIntensity: 0.45,
      multibandEnabled: true,
      stereoEnabled: true,
      stereoWidth: 1.32,
    ),
  ),
  DspPreset(
    id: 'rock',
    name: 'Rock',
    category: 'Genre',
    description: 'Guitar bite, tight kick drum & crisp snare presence',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([4.0, 3.0, 1.5, -1.5, -1.0, 1.5, 3.0, 3.5, 3.0, 2.5]),
      bassEnabled: true,
      ultraBassDb: 2.5,
      punchBassIntensity: 0.65,
      exciterEnabled: true,
      exciterIntensity: 0.3,
      exciterWarmth: 0.6,
    ),
  ),
  DspPreset(
    id: 'pop',
    name: 'Pop',
    category: 'Genre',
    description: 'Modern radio loudness, clean vocal focus & polished top end',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([3.0, 2.5, 1.0, 0.0, 1.0, 2.0, 2.5, 2.0, 3.0, 2.5]),
      vocalEnabled: true,
      vocalEnhanceAmount: 0.45,
      vocalClarityAmount: 0.4,
      trebleEnabled: true,
      trebleEnhanceDb: 2.0,
      loudnessEnabled: true,
      targetLufs: -13.0,
    ),
  ),
  DspPreset(
    id: 'hip_hop',
    name: 'Hip-Hop',
    category: 'Genre',
    description: '808 sub sustain, crisp vocal articulation & hard punch',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -3.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([7.5, 6.0, 3.0, -0.5, 0.0, 1.5, 2.5, 2.0, 3.0, 2.0]),
      bassEnabled: true,
      subBassDb: 6.0,
      ultraBassDb: 4.0,
      punchBassIntensity: 0.75,
      harmonicBassEnabled: true,
      harmonicIntensity: 0.6,
      subHarmonicAmount: 0.3,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.4,
      vocalClarityAmount: 0.5,
    ),
  ),
  DspPreset(
    id: 'club',
    name: 'Club',
    category: 'Indian / Club',
    description: 'High-impact sound-system loudness & immersive spatial stage',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -3.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([6.0, 5.5, 3.0, 0.0, 1.0, 2.5, 3.0, 3.5, 4.0, 3.5]),
      bassEnabled: true,
      subBassDb: 4.5,
      ultraBassDb: 4.5,
      punchBassIntensity: 0.8,
      multibandEnabled: true,
      stereoEnabled: true,
      stereoWidth: 1.35,
      virtualSurround: 0.35,
      reverbEnabled: true,
      reverbWetDry: 0.14,
      reverbRoomSize: 0.6,
      loudnessEnabled: true,
      targetLufs: -12.0,
    ),
  ),
  DspPreset(
    id: 'vocal_pro',
    name: 'Vocal Pro',
    category: 'Vocal & Acoustic',
    description: 'Broadcast vocal clarity, mud trim & silky presence',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([-2.0, -1.5, 0.0, -1.5, 1.5, 3.5, 4.0, 3.0, 2.0, 1.0]),
      vocalEnabled: true,
      vocalEnhanceAmount: 0.85,
      vocalClarityAmount: 0.8,
      dynamicEqEnabled: true,
      reverbEnabled: true,
      reverbWetDry: 0.08,
      reverbRoomSize: 0.35,
    ),
  ),
  DspPreset(
    id: 'acoustic',
    name: 'Acoustic',
    category: 'Vocal & Acoustic',
    description: 'Natural string body, warm timbre & delicate room ambience',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([1.5, 2.0, 1.5, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 2.0]),
      exciterEnabled: true,
      exciterIntensity: 0.2,
      exciterWarmth: 0.7,
      reverbEnabled: true,
      reverbWetDry: 0.12,
      reverbRoomSize: 0.5,
      stereoEnabled: true,
      stereoWidth: 1.12,
    ),
  ),
  DspPreset(
    id: 'classical',
    name: 'Classical',
    category: 'Vocal & Acoustic',
    description: 'Wide orchestral soundstage, linear balance & gentle concert hall',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([1.0, 1.0, 0.5, 0.0, 0.0, 0.5, 1.0, 1.5, 2.5, 3.0]),
      stereoEnabled: true,
      stereoWidth: 1.25,
      crossfeedAmount: 0.15,
      reverbEnabled: true,
      reverbWetDry: 0.16,
      reverbRoomSize: 0.72,
      reverbDecay: 0.55,
      limiterCeilingDb: -0.5,
    ),
  ),
  DspPreset(
    id: 'jazz',
    name: 'Jazz',
    category: 'Genre',
    description: 'Upright bass definition, brass warmth & intimate club air',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([2.0, 2.5, 1.5, 1.0, 0.5, 1.5, 2.0, 1.5, 2.5, 2.0]),
      exciterEnabled: true,
      exciterIntensity: 0.25,
      exciterWarmth: 0.75,
      reverbEnabled: true,
      reverbWetDry: 0.11,
      reverbRoomSize: 0.42,
    ),
  ),
  DspPreset(
    id: 'studio_reference',
    name: 'Studio Reference',
    category: 'Reference',
    description: 'Zero coloration, flat response + protective true-peak limiter',
    isBuiltIn: true,
    config: DspConfiguration(
      graphicEqEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -0.3,
    ),
  ),
  DspPreset(
    id: 'headphone_optimized',
    name: 'Headphone Optimized',
    category: 'Reference',
    description: 'Natural crossfeed, Harman bass warmth & fatigue-free treble',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band10,
      graphicBandGainsDb: _expand10To31([3.0, 2.5, 1.0, 0.0, 0.0, 0.5, 1.5, 1.0, 1.5, 2.0]),
      stereoEnabled: true,
      stereoWidth: 1.08,
      crossfeedAmount: 0.32,
      hrtfSpatialEnabled: true,
      headphoneCalibrationEnabled: true,
      calibrationNodes: [
        ParametricNodeConfig(enabled: true, filterType: DspFilterType.lowShelf, frequencyHz: 95, gainDb: 3.0, qFactor: 0.7),
        ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 240, gainDb: -1.5, qFactor: 1.4),
        ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 3200, gainDb: 1.5, qFactor: 1.3),
        ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 6200, gainDb: -2.0, qFactor: 2.2),
        ParametricNodeConfig(enabled: false),
        ParametricNodeConfig(enabled: false),
        ParametricNodeConfig(enabled: false),
        ParametricNodeConfig(enabled: false),
      ],
    ),
  ),
  DspPreset(
    id: 'custom',
    name: 'Custom',
    category: 'Custom',
    description: 'Your manually tuned DesiBeats sound signature',
    isBuiltIn: true,
    config: const DspConfiguration(),
  ),
];

const List<HeadphoneCalibrationProfile> kBuiltInCalibrationProfiles = [
  HeadphoneCalibrationProfile(
    id: 'cal_harman_oe',
    name: 'Harman Target (Over-Ear)',
    deviceType: 'Over-Ear Headphones',
    notes: 'Adds gentle 105 Hz shelf, cleans 220 Hz upper-bass bloat & tames 6 kHz sibilance',
    nodes: [
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.lowShelf, frequencyHz: 105, gainDb: 3.5, qFactor: 0.7),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 220, gainDb: -1.8, qFactor: 1.5),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 3000, gainDb: 1.8, qFactor: 1.4),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 6000, gainDb: -2.2, qFactor: 2.4),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
    ],
  ),
  HeadphoneCalibrationProfile(
    id: 'cal_iem_reference',
    name: 'IEM Vocal Clarity Target',
    deviceType: 'In-Ear Monitors (IEM)',
    notes: 'Deep sub-bass seal lift + smooth 2.8 kHz ear-gain compensation',
    nodes: [
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.lowShelf, frequencyHz: 75, gainDb: 3.0, qFactor: 0.75),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 2800, gainDb: 2.0, qFactor: 1.5),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 7800, gainDb: -2.5, qFactor: 2.5),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highShelf, frequencyHz: 12000, gainDb: 1.5, qFactor: 0.7),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
    ],
  ),
  HeadphoneCalibrationProfile(
    id: 'cal_bt_sbc_rescue',
    name: 'Bluetooth AAC/SBC Clarity',
    deviceType: 'Wireless Earbuds / TWS',
    notes: 'Controls muddy wireless mid-bass & restores masked air harmonics',
    nodes: [
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highPass, frequencyHz: 28, gainDb: 0, qFactor: 0.7),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 160, gainDb: -2.5, qFactor: 1.3),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 4200, gainDb: 2.2, qFactor: 1.6),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highShelf, frequencyHz: 10000, gainDb: 2.5, qFactor: 0.7),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
    ],
  ),
  HeadphoneCalibrationProfile(
    id: 'cal_phone_speaker',
    name: 'Mobile Speaker Protection',
    deviceType: 'Built-in Phone Speaker',
    notes: 'High-pass sub protection below 120 Hz + vocal intelligibility lift',
    nodes: [
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highPass, frequencyHz: 120, gainDb: 0, qFactor: 0.7),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 240, gainDb: 3.0, qFactor: 1.2),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 2500, gainDb: 2.5, qFactor: 1.4),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 5500, gainDb: -1.5, qFactor: 2.0),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
      ParametricNodeConfig(enabled: false),
    ],
  ),
];
