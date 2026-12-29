import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../state/dsp_provider.dart';
import '../widgets/dsp_graphs.dart';
import '../widgets/dsp_studio_widgets.dart';

/// Panel 9: Stereo Spatial Processing & Phase Correlation Monitoring
class StereoSpatialPanel extends StatelessWidget {
  const StereoSpatialPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Stereo Spatial Processing',
          subtitle: 'Mid-Side width, Bauer headphone crossfeed, virtual surround & HRTF cues',
          enabled: cfg.stereoEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(stereoEnabled: v)),
          child: Column(
            children: [
              ValueListenableBuilder<DspTelemetrySnapshot>(
                valueListenable: dsp.telemetryNotifier,
                builder: (_, t, _) =>
                    StereoCorrelationBar(correlation: t.stereoCorrelation),
              ),
              const SizedBox(height: 12),
              DspSliderTile(
                label: 'Mid-Side Stereo Width',
                valueText: '${(cfg.stereoWidth * 100).round()}%',
                value: cfg.stereoWidth,
                min: 0.0,
                max: 2.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(stereoWidth: v)),
              ),
              DspSliderTile(
                label: 'L/R Balance',
                valueText: cfg.stereoBalance == 0
                    ? 'Center'
                    : (cfg.stereoBalance < 0
                        ? 'L ${(-cfg.stereoBalance * 100).round()}%'
                        : 'R ${(cfg.stereoBalance * 100).round()}%'),
                value: cfg.stereoBalance,
                min: -1.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(stereoBalance: v)),
              ),
              DspSliderTile(
                label: 'Headphone Crossfeed',
                valueText: '${(cfg.crossfeedAmount * 100).round()}%',
                value: cfg.crossfeedAmount,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(crossfeedAmount: v)),
              ),
              DspSliderTile(
                label: '3D Virtual Surround',
                valueText: '${(cfg.virtualSurround * 100).round()}%',
                value: cfg.virtualSurround,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(virtualSurround: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: cfg.hrtfSpatialEnabled,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(hrtfSpatialEnabled: v)),
                title: const Text('HRTF ITD & Pinna Spectral Cues'),
                subtitle: const Text(
                  'Adds subtle ear-contour delay & notch spatialization',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 10: Reverb & Ambience + Vocal Enhancement + Treble + Harmonic Exciter
class ReverbAndAmbiencePanel extends StatelessWidget {
  const ReverbAndAmbiencePanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Advanced Stereo Reverb & Ambience',
          subtitle: '8-Comb + 4-Allpass algorithmic stereo tank with pre-delay',
          enabled: cfg.reverbEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(reverbEnabled: v)),
          child: Column(
            children: [
              DspSliderTile(
                label: 'Wet / Dry Mix',
                valueText: '${(cfg.reverbWetDry * 100).round()}%',
                value: cfg.reverbWetDry,
                min: 0.0,
                max: 0.85,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(reverbWetDry: v)),
              ),
              DspSliderTile(
                label: 'Room Size',
                valueText: '${(cfg.reverbRoomSize * 100).round()}%',
                value: cfg.reverbRoomSize,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(reverbRoomSize: v)),
              ),
              DspSliderTile(
                label: 'Decay Time',
                valueText: '${(cfg.reverbDecay * 100).round()}%',
                value: cfg.reverbDecay,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(reverbDecay: v)),
              ),
              DspSliderTile(
                label: 'High-Frequency Damping',
                valueText: '${(cfg.reverbDamping * 100).round()}%',
                value: cfg.reverbDamping,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(reverbDamping: v)),
              ),
              DspSliderTile(
                label: 'Pre-Delay',
                valueText: '${cfg.reverbPreDelayMs.round()} ms',
                value: cfg.reverbPreDelayMs,
                min: 0.0,
                max: 120.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(reverbPreDelayMs: v)),
              ),
              DspSliderTile(
                label: 'Reverb Stereo Width',
                valueText: '${(cfg.reverbStereoWidth * 100).round()}%',
                value: cfg.reverbStereoWidth,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(reverbStereoWidth: v)),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Vocal Enhancement & Clarity',
          subtitle: '2.6 kHz vocal presence lift & 290 Hz mud reduction',
          enabled: cfg.vocalEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(vocalEnabled: v)),
          child: Column(
            children: [
              DspSliderTile(
                label: 'Vocal Presence',
                valueText: '${(cfg.vocalEnhanceAmount * 100).round()}%',
                value: cfg.vocalEnhanceAmount,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(vocalEnhanceAmount: v)),
              ),
              DspSliderTile(
                label: 'Vocal Clarity (De-mud)',
                valueText: '${(cfg.vocalClarityAmount * 100).round()}%',
                value: cfg.vocalClarityAmount,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(vocalClarityAmount: v)),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Treble & High-Frequency Detail',
          subtitle: '8.5 kHz air shelf + 12 kHz sparkle peak',
          enabled: cfg.trebleEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(trebleEnabled: v)),
          child: Column(
            children: [
              DspSliderTile(
                label: 'Treble Air Shelf',
                valueText: '${cfg.trebleEnhanceDb.toStringAsFixed(1)} dB',
                value: cfg.trebleEnhanceDb,
                min: -12.0,
                max: 14.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(trebleEnhanceDb: v)),
              ),
              DspSliderTile(
                label: 'High-Frequency Detail',
                valueText: '${(cfg.highFreqDetail * 100).round()}%',
                value: cfg.highFreqDetail,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(highFreqDetail: v)),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Harmonic Exciter',
          subtitle: 'High-passed nonlinear harmonic saturation for air & warmth',
          enabled: cfg.exciterEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(exciterEnabled: v)),
          child: Column(
            children: [
              DspSliderTile(
                label: 'Exciter Intensity',
                valueText: '${(cfg.exciterIntensity * 100).round()}%',
                value: cfg.exciterIntensity,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(exciterIntensity: v)),
              ),
              DspSliderTile(
                label: 'Harmonic Drive',
                valueText: '${(cfg.exciterDrive * 100).round()}%',
                value: cfg.exciterDrive,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(exciterDrive: v)),
              ),
              DspSliderTile(
                label: 'Warmth (Even) / Presence (Odd)',
                valueText: '${(cfg.exciterWarmth * 100).round()}% / ${(cfg.exciterPresence * 100).round()}%',
                value: cfg.exciterWarmth,
                min: 0.0,
                max: 1.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(exciterWarmth: v)),
              ),
              DspSliderTile(
                label: 'Crossover High-Pass',
                valueText: '${cfg.exciterHighFreqHz.round()} Hz',
                value: cfg.exciterHighFreqHz,
                min: 1500.0,
                max: 9000.0,
                onChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(exciterHighFreqHz: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 11: Real-Time Audio Analyzer (512-pt FFT, RMS, Peak, True-Peak, LUFS, GR)
class AudioAnalyzerPanel extends StatelessWidget {
  const AudioAnalyzerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  Widget build(BuildContext context) {
    final diag = dsp.diagnostics;

    double peakToDb(double lin) {
      if (lin <= 1e-6) return -90.0;
      return (20.0 * _log10(lin)).clamp(-90.0, 6.0);
    }

    return ValueListenableBuilder<DspTelemetrySnapshot>(
      valueListenable: dsp.telemetryNotifier,
      builder: (_, t, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
        DspSectionCard(
          title: 'Real-Time Dual FFT Spectrum (Input vs Output)',
          subtitle: 'Amber line = dry input • Blue bars = processed DSP output',
          child: Column(
            children: [
              DualSpectrumAnalyzer(
                inputSpectrum: t.inputSpectrum,
                outputSpectrum: t.outputSpectrum,
                height: 195,
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<DspTelemetrySnapshot>(
                valueListenable: dsp.telemetryNotifier,
                builder: (_, t, _) =>
                    StereoCorrelationBar(correlation: t.stereoCorrelation),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Input & Output Metering',
          child: Column(
            children: [
              DbMeterRow(
                label: 'Input RMS L / R',
                dbValue: 0.5 * (t.inputRmsDbL + t.inputRmsDbR),
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 8),
              DbMeterRow(
                label: 'Output RMS L',
                dbValue: t.outputRmsDbL,
              ),
              const SizedBox(height: 8),
              DbMeterRow(
                label: 'Output RMS R',
                dbValue: t.outputRmsDbR,
              ),
              const SizedBox(height: 8),
              DbMeterRow(
                label: 'Output Sample Peak',
                dbValue: peakToDb(
                  t.outputPeakL > t.outputPeakR ? t.outputPeakL : t.outputPeakR,
                ),
                color: AppColors.accentSoft,
              ),
              const SizedBox(height: 8),
              DbMeterRow(
                label: '4x Oversampled True Peak',
                dbValue: t.truePeakDb,
                color: AppColors.success,
              ),
              const SizedBox(height: 8),
              DbMeterRow(
                label: 'Short-Term K-Weighted Loudness (LUFS)',
                dbValue: t.shortTermLufs,
                minDb: -50,
                maxDb: -4,
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Dynamics Gain Reduction & Engine Performance',
          child: Column(
            children: [
              GainReductionMeter(label: 'Multiband Low GR', grDb: t.mbGainReductionLowDb),
              const SizedBox(height: 6),
              GainReductionMeter(label: 'Multiband Mid GR', grDb: t.mbGainReductionMidDb),
              const SizedBox(height: 6),
              GainReductionMeter(label: 'Multiband High GR', grDb: t.mbGainReductionHighDb),
              const SizedBox(height: 6),
              GainReductionMeter(label: 'True-Peak Limiter GR', grDb: t.limiterGainReductionDb),
              const Divider(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _StatChip('Sample Rate', '${diag.sampleRate} Hz'),
                  _StatChip('Burst Size', '${diag.framesPerBurst} frames'),
                  _StatChip('Est. Latency', '${diag.estimatedLatencyMs.toStringAsFixed(1)} ms'),
                  _StatChip('DSP CPU Load', '${t.cpuLoadPercent.toStringAsFixed(2)}%'),
                  _StatChip('XRuns', '${diag.xrunCount}'),
                  _StatChip('Processed Frames', '${t.processedFrames}'),
                ],
              ),
            ],
          ),
        ),
        ],
      ),
    );
  }

  static double _log10(double x) {
    // Natural log approximation divided by ln(10)
    int k = 0;
    double m = x;
    while (m > 2.0) {
      m *= 0.5;
      k++;
    }
    while (m < 1.0) {
      m *= 2.0;
      k--;
    }
    final y = (m - 1.0) / (m + 1.0);
    final y2 = y * y;
    double sum = 0.0;
    double yp = y;
    for (int n = 1; n <= 15; n += 2) {
      sum += yp / n;
      yp *= y2;
    }
    final ln = 2.0 * sum + k * 0.6931471805599453;
    return ln / 2.302585092994046;
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.oxfordBlue.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.chipBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
