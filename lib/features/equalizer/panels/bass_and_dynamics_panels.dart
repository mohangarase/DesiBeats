import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../state/dsp_provider.dart';
import '../widgets/dsp_graphs.dart';
import '../widgets/dsp_studio_widgets.dart';

/// Panel 4: Ultra Deep Bass Engine
class BassEnhancementPanel extends StatelessWidget {
  const BassEnhancementPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Ultra Deep Bass Engine',
          subtitle: 'LR4 phase-coherent crossover + controlled dynamic bass & transient punch',
          enabled: cfg.bassEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(bassEnabled: v)),
          child: Column(
            children: [
              DspSliderTile(
                label: 'Deep Sub Bass (38 Hz Shelf)',
                valueText: '+${cfg.subBassDb.toStringAsFixed(1)} dB',
                value: cfg.subBassDb,
                min: 0.0,
                max: 14.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(subBassDb: v)),
              ),
              DspSliderTile(
                label: 'Ultra Bass (60 Hz Weight)',
                valueText: '+${cfg.ultraBassDb.toStringAsFixed(1)} dB',
                value: cfg.ultraBassDb,
                min: 0.0,
                max: 14.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(ultraBassDb: v)),
              ),
              DspSliderTile(
                label: 'Extra Bass (Upper Kick)',
                valueText: '+${cfg.extraBassDb.toStringAsFixed(1)} dB',
                value: cfg.extraBassDb,
                min: 0.0,
                max: 12.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(extraBassDb: v)),
              ),
              DspSliderTile(
                label: 'Punch Bass (Transient Enhancer)',
                valueText: '${(cfg.punchBassIntensity * 100).round()}%',
                value: cfg.punchBassIntensity,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(punchBassIntensity: v)),
              ),
              DspSliderTile(
                label: 'Bass Clarity (230 Hz Mud Trim)',
                valueText: '${(cfg.bassClarity * 100).round()}%',
                value: cfg.bassClarity,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(bassClarity: v)),
              ),
              DspSliderTile(
                label: 'Bass Compressor (Overload Protection)',
                valueText: '${(cfg.bassCompressorAmount * 100).round()}%',
                value: cfg.bassCompressorAmount,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(bassCompressorAmount: v)),
              ),
              DspSliderTile(
                label: 'Bass Crossover Frequency',
                valueText: '${cfg.bassCrossoverHz.round()} Hz',
                value: cfg.bassCrossoverHz,
                min: 55.0,
                max: 240.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(bassCrossoverHz: v)),
              ),
              DspSliderTile(
                label: 'Adjustable Bass Max Range',
                valueText: '${cfg.bassRangeMaxHz.round()} Hz',
                value: cfg.bassRangeMaxHz,
                min: 80.0,
                max: 300.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(bassRangeMaxHz: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: cfg.bassMonoEnabled,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(bassMonoEnabled: v)),
                title: const Text('Bass Mono Sum Below Crossover'),
                subtitle: const Text('Eliminates low-end phase drift on stereo systems'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 5: Psychoacoustic Harmonic Bass Synthesis
class HarmonicBassPanel extends StatelessWidget {
  const HarmonicBassPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Psychoacoustic Harmonic Bass Engine',
          subtitle: 'Real 2nd/3rd order harmonic synthesis + zero-crossing sub-octave generator',
          enabled: cfg.harmonicBassEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(harmonicBassEnabled: v)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.oxfordBlue.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.chipBorder),
                ),
                child: const Text(
                  'Generates true upper harmonics (2f & 3f) from the low-passed fundamental signal with DC blocking and band limiting so small headphones & speakers perceive deep sub bass without excursion clipping.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ),
              const SizedBox(height: 12),
              DspSliderTile(
                label: 'Harmonic Intensity (2nd & 3rd Order)',
                valueText: '${(cfg.harmonicIntensity * 100).round()}%',
                value: cfg.harmonicIntensity,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(harmonicIntensity: v)),
              ),
              DspSliderTile(
                label: 'Sub-Harmonic Octave Synthesis (f/2)',
                valueText: '${(cfg.subHarmonicAmount * 100).round()}%',
                value: cfg.subHarmonicAmount,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(subHarmonicAmount: v)),
              ),
              DspSliderTile(
                label: 'Harmonic Saturation Drive',
                valueText: '${(cfg.harmonicSaturation * 100).round()}%',
                value: cfg.harmonicSaturation,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(harmonicSaturation: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 6: Dynamic Equalizer
class DynamicEqualizerPanel extends StatelessWidget {
  const DynamicEqualizerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;

    void updateBand(int idx, DynamicBandConfig next) {
      final list = List<DynamicBandConfig>.from(cfg.dynamicBands);
      list[idx] = next;
      dsp.updateConfig(cfg.copyWith(dynamicBands: list));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Dynamic Equalizer (4 Bands)',
          subtitle: 'Threshold-triggered per-band dynamic attenuation or boost',
          enabled: cfg.dynamicEqEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(dynamicEqEnabled: v)),
          child: Column(
            children: List.generate(cfg.dynamicBands.length, (i) {
              final b = cfg.dynamicBands[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.oxfordBlue.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.chipBorder),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Band ${i + 1} (${b.frequencyHz.round()} Hz)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Switch(
                          value: b.enabled,
                          onChanged: (v) => updateBand(i, b.copyWith(enabled: v)),
                        ),
                      ],
                    ),
                    ValueListenableBuilder<DspTelemetrySnapshot>(
                      valueListenable: dsp.telemetryNotifier,
                      builder: (_, t, _) => GainReductionMeter(
                        label: 'Live Dynamic Gain',
                        grDb: i < t.dynamicBandReductionDb.length
                            ? t.dynamicBandReductionDb[i]
                            : 0.0,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DspSliderTile(
                      label: 'Frequency',
                      valueText: '${b.frequencyHz.round()} Hz',
                      value: b.frequencyHz,
                      min: 30.0,
                      max: 16000.0,
                      onChanged: (v) => updateBand(i, b.copyWith(frequencyHz: v)),
                    ),
                    DspSliderTile(
                      label: 'Threshold',
                      valueText: '${b.thresholdDb.toStringAsFixed(1)} dB',
                      value: b.thresholdDb,
                      min: -45.0,
                      max: -2.0,
                      onChanged: (v) => updateBand(i, b.copyWith(thresholdDb: v)),
                    ),
                    DspSliderTile(
                      label: 'Ratio',
                      valueText: '${b.ratio.toStringAsFixed(1)}:1',
                      value: b.ratio,
                      min: 1.0,
                      max: 10.0,
                      onChanged: (v) => updateBand(i, b.copyWith(ratio: v)),
                    ),
                    DspSliderTile(
                      label: 'Max Range',
                      valueText: '${b.maxGainDb.toStringAsFixed(1)} dB',
                      value: b.maxGainDb,
                      min: -12.0,
                      max: 12.0,
                      onChanged: (v) => updateBand(i, b.copyWith(maxGainDb: v)),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

/// Panel 7: 3-Band Multiband Compressor
class MultibandCompressorPanel extends StatelessWidget {
  const MultibandCompressorPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: '3-Band Multiband Compressor',
          subtitle: 'Phase-aligned LR4 crossovers with real-time Gain Reduction monitoring',
          enabled: cfg.multibandEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(multibandEnabled: v)),
          child: Column(
            children: [
              ValueListenableBuilder<DspTelemetrySnapshot>(
                valueListenable: dsp.telemetryNotifier,
                builder: (_, t, _) => Column(
                  children: [
                    GainReductionMeter(label: 'Low Band GR', grDb: t.mbGainReductionLowDb),
                    const SizedBox(height: 8),
                    GainReductionMeter(label: 'Mid Band GR', grDb: t.mbGainReductionMidDb),
                    const SizedBox(height: 8),
                    GainReductionMeter(label: 'High Band GR', grDb: t.mbGainReductionHighDb),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: cfg.mbStereoLinked,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(mbStereoLinked: v)),
                title: const Text('Stereo-Linked Detection'),
                subtitle: Text(cfg.mbStereoLinked ? 'Preserves L/R stereo image' : 'Independent L/R dual-mono'),
              ),
              DspSliderTile(
                label: 'Low / Mid Crossover',
                valueText: '${cfg.mbLowMidCrossoverHz.round()} Hz',
                value: cfg.mbLowMidCrossoverHz,
                min: 80.0,
                max: 650.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(mbLowMidCrossoverHz: v)),
              ),
              DspSliderTile(
                label: 'Mid / High Crossover',
                valueText: '${cfg.mbMidHighCrossoverHz.round()} Hz',
                value: cfg.mbMidHighCrossoverHz,
                min: 1200.0,
                max: 10000.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(mbMidHighCrossoverHz: v)),
              ),
            ],
          ),
        ),
        _CompBandEditor(
          title: 'Low Band',
          band: cfg.mbLow,
          onChanged: (b) => dsp.updateConfig(cfg.copyWith(mbLow: b)),
        ),
        _CompBandEditor(
          title: 'Mid Band',
          band: cfg.mbMid,
          onChanged: (b) => dsp.updateConfig(cfg.copyWith(mbMid: b)),
        ),
        _CompBandEditor(
          title: 'High Band',
          band: cfg.mbHigh,
          onChanged: (b) => dsp.updateConfig(cfg.copyWith(mbHigh: b)),
        ),
      ],
    );
  }
}

class _CompBandEditor extends StatelessWidget {
  const _CompBandEditor({
    required this.title,
    required this.band,
    required this.onChanged,
  });

  final String title;
  final CompressorBandConfig band;
  final ValueChanged<CompressorBandConfig> onChanged;

  @override
  Widget build(BuildContext context) {
    return DspSectionCard(
      title: title,
      child: Column(
        children: [
          DspSliderTile(
            label: 'Threshold',
            valueText: '${band.thresholdDb.toStringAsFixed(1)} dB',
            value: band.thresholdDb,
            min: -45.0,
            max: 0.0,
            onChanged: (v) => onChanged(band.copyWith(thresholdDb: v)),
          ),
          DspSliderTile(
            label: 'Ratio',
            valueText: '${band.ratio.toStringAsFixed(1)}:1',
            value: band.ratio,
            min: 1.0,
            max: 12.0,
            onChanged: (v) => onChanged(band.copyWith(ratio: v)),
          ),
          DspSliderTile(
            label: 'Attack / Release',
            valueText: '${band.attackMs.round()} ms / ${band.releaseMs.round()} ms',
            value: band.attackMs,
            min: 1.0,
            max: 80.0,
            onChanged: (v) => onChanged(band.copyWith(attackMs: v)),
          ),
          DspSliderTile(
            label: 'Soft Knee',
            valueText: '${band.kneeDb.toStringAsFixed(1)} dB',
            value: band.kneeDb,
            min: 0.0,
            max: 12.0,
            onChanged: (v) => onChanged(band.copyWith(kneeDb: v)),
          ),
          DspSliderTile(
            label: 'Makeup Gain',
            valueText: '+${band.makeupGainDb.toStringAsFixed(1)} dB',
            value: band.makeupGainDb,
            min: -6.0,
            max: 12.0,
            onChanged: (v) => onChanged(band.copyWith(makeupGainDb: v)),
          ),
        ],
      ),
    );
  }
}

/// Panel 8: True-Peak Limiter & LUFS Loudness Management
class TruePeakLimiterPanel extends StatelessWidget {
  const TruePeakLimiterPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: '4x Oversampled True-Peak Limiter',
          subtitle: 'Look-ahead Catmull-Rom inter-sample clipping protection',
          enabled: cfg.limiterEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(limiterEnabled: v)),
          child: Column(
            children: [
              ValueListenableBuilder<DspTelemetrySnapshot>(
                valueListenable: dsp.telemetryNotifier,
                builder: (_, t, _) => Column(
                  children: [
                    GainReductionMeter(
                      label: 'Limiter Gain Reduction',
                      grDb: t.limiterGainReductionDb,
                    ),
                    const SizedBox(height: 8),
                    DbMeterRow(
                      label: 'Measured True-Peak Level',
                      dbValue: t.truePeakDb,
                      minDb: -60.0,
                      maxDb: 0.0,
                      color: t.truePeakDb > cfg.limiterCeilingDb
                          ? AppColors.error
                          : AppColors.success,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DspSliderTile(
                label: 'Output Ceiling',
                valueText: '${cfg.limiterCeilingDb.toStringAsFixed(2)} dBTP',
                value: cfg.limiterCeilingDb,
                min: -6.0,
                max: -0.1,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(limiterCeilingDb: v)),
              ),
              DspSliderTile(
                label: 'Look-ahead Delay',
                valueText: '${cfg.limiterLookaheadMs.toStringAsFixed(1)} ms',
                value: cfg.limiterLookaheadMs,
                min: 0.5,
                max: 8.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(limiterLookaheadMs: v)),
              ),
              DspSliderTile(
                label: 'Release Time',
                valueText: '${cfg.limiterReleaseMs.round()} ms',
                value: cfg.limiterReleaseMs,
                min: 10.0,
                max: 300.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(limiterReleaseMs: v)),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'LUFS Loudness Normalization & AGC',
          subtitle: 'ITU-R BS.1770 K-weighted loudness targeting',
          enabled: cfg.loudnessEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(loudnessEnabled: v)),
          child: Column(
            children: [
              ValueListenableBuilder<DspTelemetrySnapshot>(
                valueListenable: dsp.telemetryNotifier,
                builder: (_, t, _) => DbMeterRow(
                  label: 'Short-Term Loudness (LUFS)',
                  dbValue: t.shortTermLufs,
                  minDb: -50.0,
                  maxDb: -4.0,
                ),
              ),
              const SizedBox(height: 10),
              DspSliderTile(
                label: 'Target Loudness',
                valueText: '${cfg.targetLufs.toStringAsFixed(1)} LUFS',
                value: cfg.targetLufs,
                min: -24.0,
                max: -8.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(targetLufs: v)),
              ),
              DspSliderTile(
                label: 'Auto-Gain Range',
                valueText: '±${cfg.autoGainMaxDb.toStringAsFixed(1)} dB',
                value: cfg.autoGainMaxDb,
                min: 0.0,
                max: 12.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(autoGainMaxDb: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
