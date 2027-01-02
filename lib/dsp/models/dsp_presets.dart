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

/// Expands 6-band musical gains [-24..24] smoothly onto the 31 ISO centers:
/// [63 Hz, 160 Hz, 500 Hz, 1.6 kHz, 4 kHz, 12.5 kHz].
List<double> expandGraphic6To31(List<double> g6) {
  final out = List<double>.filled(31, 0.0);
  for (int i = 0; i < kGraphic6BandIndices.length && i < g6.length; i++) {
    out[kGraphic6BandIndices[i]] = g6[i];
  }
  for (int i = 0; i < kGraphic6BandIndices.length - 1; i++) {
    final a = kGraphic6BandIndices[i];
    final b = kGraphic6BandIndices[i + 1];
    for (int k = a + 1; k < b; k++) {
      final t = (k - a) / (b - a);
      out[k] = out[a] * (1.0 - t) + out[b] * t;
    }
  }
  for (int k = 0; k < kGraphic6BandIndices.first; k++) {
    out[k] = out[kGraphic6BandIndices.first] * (0.55 + 0.09 * k);
  }
  for (int k = kGraphic6BandIndices.last + 1; k < 31; k++) {
    out[k] = out[kGraphic6BandIndices.last] * 0.8;
  }
  return out;
}

List<double> _expand6To31(List<double> g6) => expandGraphic6To31(g6);

final List<DspPreset> kBuiltInDspPresets = [
  DspPreset(
    id: 'ultra_deep_bass',
    name: 'Ultra Deep Bass',
    category: 'Bass',
    description: 'Deep BassWave sub + tight kick without vocal ducking or earbud clip',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.8,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.5, -0.5, 0.0, 1.8, 2.0, 2.0]),
      bassEnabled: true,
      subBassDb: 6.5,
      ultraBassDb: 5.0,
      extraBassDb: 2.5,
      punchBassIntensity: 0.70,
      bassClarity: 0.78,
      bassCrossoverHz: 115.0,
      bassRangeMaxHz: 145.0,
      bassMonoEnabled: true,
      bassCompressorAmount: 0.30,
      harmonicBassEnabled: false,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.32,
      vocalClarityAmount: 0.48,
      trebleEnabled: true,
      trebleEnhanceDb: 1.8,
      highFreqDetail: 0.22,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'extra_bass',
    name: 'Extra Bass',
    category: 'Bass',
    description: 'Punchy low-end boost with crisp vocals for earbuds & speakers',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.2, -0.4, 0.0, 1.6, 2.0, 1.8]),
      bassEnabled: true,
      subBassDb: 4.8,
      ultraBassDb: 4.5,
      extraBassDb: 2.8,
      punchBassIntensity: 0.65,
      bassClarity: 0.72,
      bassCrossoverHz: 115.0,
      bassCompressorAmount: 0.28,
      harmonicBassEnabled: false,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.28,
      vocalClarityAmount: 0.42,
      trebleEnabled: true,
      trebleEnhanceDb: 1.5,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'deep_bass',
    name: 'Deep Bass',
    category: 'Bass',
    description: 'Clean sub-bass extension with natural vocals and instruments',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.4,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.4, -0.3, 0.0, 1.5, 1.8, 1.5]),
      bassEnabled: true,
      subBassDb: 5.5,
      ultraBassDb: 3.5,
      extraBassDb: 1.8,
      punchBassIntensity: 0.55,
      bassClarity: 0.75,
      bassCrossoverHz: 115.0,
      bassCompressorAmount: 0.26,
      harmonicBassEnabled: false,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.30,
      vocalClarityAmount: 0.45,
      trebleEnabled: true,
      trebleEnhanceDb: 1.5,
      multibandEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'desi_dj',
    name: 'Desi DJ',
    category: 'Indian / Club',
    description: 'Tight dhol/kick punch, crisp vocals & wide stereo without clipping',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.8,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.5, 0.5, 0.5, 2.2, 2.8, 2.5]),
      bassEnabled: true,
      subBassDb: 4.5,
      ultraBassDb: 4.2,
      extraBassDb: 2.5,
      punchBassIntensity: 0.75,
      bassClarity: 0.75,
      bassCompressorAmount: 0.28,
      harmonicBassEnabled: false,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.42,
      vocalClarityAmount: 0.50,
      trebleEnabled: true,
      trebleEnhanceDb: 2.2,
      highFreqDetail: 0.25,
      exciterEnabled: false,
      multibandEnabled: false,
      stereoEnabled: true,
      stereoWidth: 1.16,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'bollywood',
    name: 'Bollywood',
    category: 'Indian / Club',
    description: 'Crystal clear vocals, crisp tabla/strings & warm balanced bass',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.5,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.2, 0.0, 1.0, 2.5, 2.2, 2.0]),
      bassEnabled: true,
      subBassDb: 3.0,
      ultraBassDb: 2.5,
      punchBassIntensity: 0.42,
      bassClarity: 0.68,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.52,
      vocalClarityAmount: 0.55,
      trebleEnabled: true,
      trebleEnhanceDb: 2.0,
      highFreqDetail: 0.20,
      stereoEnabled: true,
      stereoWidth: 1.12,
      reverbEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'edm',
    name: 'EDM',
    category: 'Electronic',
    description: 'Clean festival sub drop, punchy kicks & airy synths',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -2.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([2.2, 0.0, -0.5, 2.0, 2.8, 3.2]),
      bassEnabled: true,
      subBassDb: 5.0,
      ultraBassDb: 4.5,
      punchBassIntensity: 0.78,
      bassClarity: 0.75,
      harmonicBassEnabled: false,
      exciterEnabled: false,
      trebleEnabled: true,
      trebleEnhanceDb: 2.5,
      highFreqDetail: 0.25,
      multibandEnabled: false,
      stereoEnabled: true,
      stereoWidth: 1.18,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'rock',
    name: 'Rock',
    category: 'Genre',
    description: 'Guitar bite, tight kick drum & crisp snare presence',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.4,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([2.0, 0.5, -0.5, 2.4, 3.0, 2.2]),
      bassEnabled: true,
      ultraBassDb: 2.2,
      punchBassIntensity: 0.60,
      bassClarity: 0.65,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.30,
      vocalClarityAmount: 0.35,
      trebleEnabled: true,
      trebleEnhanceDb: 1.8,
      exciterEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'pop',
    name: 'Pop',
    category: 'Genre',
    description: 'Clear front vocals, tight punch & polished top end',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.2,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.8, 0.2, 0.8, 2.2, 2.0, 2.2]),
      bassEnabled: true,
      subBassDb: 2.5,
      ultraBassDb: 2.0,
      punchBassIntensity: 0.45,
      bassClarity: 0.60,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.45,
      vocalClarityAmount: 0.45,
      trebleEnabled: true,
      trebleEnhanceDb: 1.8,
      loudnessEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'hip_hop',
    name: 'Hip-Hop',
    category: 'Genre',
    description: 'Clean 808 sub sustain, crisp rap vocals & tight punch',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -2.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([2.2, 0.0, 0.0, 2.2, 2.0, 2.0]),
      bassEnabled: true,
      subBassDb: 5.8,
      ultraBassDb: 4.0,
      punchBassIntensity: 0.70,
      bassClarity: 0.75,
      harmonicBassEnabled: false,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.45,
      vocalClarityAmount: 0.55,
      trebleEnabled: true,
      trebleEnhanceDb: 1.8,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'club',
    name: 'Club',
    category: 'Indian / Club',
    description: 'High-impact clean sound-system punch & wide stage',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -2.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([2.0, 0.5, 0.5, 2.4, 2.8, 2.5]),
      bassEnabled: true,
      subBassDb: 4.8,
      ultraBassDb: 4.2,
      punchBassIntensity: 0.75,
      bassClarity: 0.75,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.38,
      vocalClarityAmount: 0.45,
      trebleEnabled: true,
      trebleEnhanceDb: 2.2,
      multibandEnabled: false,
      stereoEnabled: true,
      stereoWidth: 1.18,
      virtualSurround: 0.0,
      reverbEnabled: false,
      loudnessEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'vocal_pro',
    name: 'Vocal Pro',
    category: 'Vocal & Acoustic',
    description: 'Crystal vocal clarity, mud trim & silky instrument separation',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([-1.0, -1.2, 1.5, 3.2, 2.6, 1.5]),
      vocalEnabled: true,
      vocalEnhanceAmount: 0.78,
      vocalClarityAmount: 0.80,
      trebleEnabled: true,
      trebleEnhanceDb: 1.5,
      dynamicEqEnabled: false,
      reverbEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'acoustic',
    name: 'Acoustic',
    category: 'Vocal & Acoustic',
    description: 'Natural guitar & string detail, clear vocal focus',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.2, 0.0, 0.8, 2.0, 2.5, 2.2]),
      vocalEnabled: true,
      vocalEnhanceAmount: 0.35,
      vocalClarityAmount: 0.45,
      trebleEnabled: true,
      trebleEnhanceDb: 1.8,
      highFreqDetail: 0.20,
      exciterEnabled: false,
      reverbEnabled: false,
      stereoEnabled: true,
      stereoWidth: 1.08,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'classical',
    name: 'Classical',
    category: 'Vocal & Acoustic',
    description: 'Wide orchestral soundstage, natural dynamics & crisp strings',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -0.8,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.0, 0.2, 0.5, 1.2, 1.8, 2.4]),
      stereoEnabled: true,
      stereoWidth: 1.15,
      crossfeedAmount: 0.0,
      reverbEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'jazz',
    name: 'Jazz',
    category: 'Genre',
    description: 'Upright bass definition, brass clarity & intimate detail',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.0,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.8, 0.5, 0.8, 1.8, 1.8, 2.0]),
      vocalEnabled: true,
      vocalEnhanceAmount: 0.25,
      vocalClarityAmount: 0.35,
      trebleEnabled: true,
      trebleEnhanceDb: 1.5,
      exciterEnabled: false,
      reverbEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'studio_reference',
    name: 'Studio Reference',
    category: 'Reference',
    description: 'Zero coloration, flat response + Bluetooth-safe true-peak guard',
    isBuiltIn: true,
    config: DspConfiguration(
      graphicEqEnabled: false,
      graphicMode: DspGraphicMode.band6,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
    ),
  ),
  DspPreset(
    id: 'headphone_optimized',
    name: 'Headphone Optimized',
    category: 'Reference',
    description: 'Earbud-safe clarity, balanced BassWave punch & natural vocals',
    isBuiltIn: true,
    config: DspConfiguration(
      preampDb: -1.2,
      graphicEqEnabled: true,
      graphicMode: DspGraphicMode.band6,
      graphicBandGainsDb: _expand6To31([1.2, -0.5, 0.5, 1.8, 1.8, 1.5]),
      bassEnabled: true,
      subBassDb: 3.2,
      ultraBassDb: 2.2,
      punchBassIntensity: 0.45,
      bassClarity: 0.72,
      vocalEnabled: true,
      vocalEnhanceAmount: 0.35,
      vocalClarityAmount: 0.50,
      trebleEnabled: true,
      trebleEnhanceDb: 1.5,
      stereoEnabled: false,
      crossfeedAmount: 0.0,
      hrtfSpatialEnabled: false,
      headphoneCalibrationEnabled: false,
      limiterEnabled: true,
      limiterCeilingDb: -1.0,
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
    notes: 'Tames muddy wireless mid-bass & keeps vocals crystal clear without sibilance',
    nodes: [
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highPass, frequencyHz: 26, gainDb: 0, qFactor: 0.7),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 185, gainDb: -2.0, qFactor: 1.3),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.peak, frequencyHz: 2800, gainDb: 1.6, qFactor: 1.2),
      ParametricNodeConfig(enabled: true, filterType: DspFilterType.highShelf, frequencyHz: 11000, gainDb: 1.2, qFactor: 0.7),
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
