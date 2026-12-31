import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../dsp/models/dsp_presets.dart';
import '../../../state/dsp_provider.dart';
import 'dsp_studio_widgets.dart';

/// Beginner-friendly 1-card DSP tuner with 1-tap safe moods and 3 core sliders
/// (Deep Bass, Kick Punch, Vocal & Clarity) that automatically maintain negative
/// preamp headroom and True-Peak Limiting so audio stays punchy without clipping.
class EasySoundTunerCard extends StatelessWidget {
  const EasySoundTunerCard({
    super.key,
    required this.dsp,
    this.onSwitchToPro,
  });

  final DspProvider dsp;
  final VoidCallback? onSwitchToPro;

  double _bassPct(DspConfiguration cfg) {
    if (!cfg.bassEnabled) return 0.0;
    return ((cfg.subBassDb / 8.0) * 0.6 + (cfg.ultraBassDb / 6.0) * 0.4)
        .clamp(0.0, 1.0);
  }

  double _punchPct(DspConfiguration cfg) {
    if (!cfg.bassEnabled) return 0.0;
    return (cfg.punchBassIntensity / 0.85).clamp(0.0, 1.0);
  }

  double _clarityPct(DspConfiguration cfg) {
    if (!cfg.vocalEnabled && !cfg.trebleEnabled) return 0.0;
    return ((cfg.vocalEnhanceAmount / 0.65) * 0.55 +
            (cfg.trebleEnhanceDb.clamp(0.0, 4.0) / 4.0) * 0.45)
        .clamp(0.0, 1.0);
  }

  void _applyEasyLevels({
    required double bassPct,
    required double punchPct,
    required double clarityPct,
  }) {
    final cfg = dsp.config;
    final safeBass = bassPct.clamp(0.0, 1.0);
    final safePunch = punchPct.clamp(0.0, 1.0);
    final safeClarity = clarityPct.clamp(0.0, 1.0);

    final enableBass = safeBass > 0.02 || safePunch > 0.02;
    final enableClarity = safeClarity > 0.02;

    // Automatic headroom staging prevents sub+punch+treble boosts from clipping
    final autoPreampDb = -((safeBass * 4.2) + (safePunch * 1.5) + (safeClarity * 0.8))
        .clamp(0.0, 6.5);

    dsp.updateConfig(
      cfg.copyWith(
        globalBypass: false,
        gainStagingEnabled: true,
        inputGainDb: 0.0,
        preampDb: double.parse(autoPreampDb.toStringAsFixed(1)),
        bassEnabled: enableBass,
        subBassDb: double.parse((safeBass * 8.0).toStringAsFixed(1)),
        ultraBassDb: double.parse((safeBass * 6.0).toStringAsFixed(1)),
        extraBassDb: double.parse((safePunch * 5.0).toStringAsFixed(1)),
        punchBassIntensity: double.parse((safePunch * 0.85).toStringAsFixed(2)),
        bassClarity: enableBass
            ? (0.45 + safeBass * 0.25).clamp(0.45, 0.75)
            : cfg.bassClarity,
        bassCompressorAmount: enableBass
            ? (0.45 + safeBass * 0.25).clamp(0.45, 0.72)
            : cfg.bassCompressorAmount,
        bassMonoEnabled: true,
        harmonicBassEnabled: safeBass > 0.15,
        harmonicIntensity: safeBass > 0.15
            ? double.parse((safeBass * 0.42).toStringAsFixed(2))
            : 0.0,
        harmonicSaturation: 0.30,
        vocalEnabled: enableClarity,
        vocalEnhanceAmount: double.parse((safeClarity * 0.65).toStringAsFixed(2)),
        vocalClarityAmount: double.parse((safeClarity * 0.55).toStringAsFixed(2)),
        trebleEnabled: enableClarity,
        trebleEnhanceDb: double.parse((safeClarity * 4.0).toStringAsFixed(1)),
        highFreqDetail: double.parse((safeClarity * 0.35).toStringAsFixed(2)),
        limiterEnabled: true,
        limiterCeilingDb: -0.8,
      ),
    );
  }

  void _applyMoodCleanFlat() {
    dsp.resetAll();
  }

  void _applyMoodDeepPunch() {
    final preset = dsp.findPresetById('deep_bass') ?? kBuiltInDspPresets[2];
    dsp.applyPreset(preset);
    _applyEasyLevels(bassPct: 0.65, punchPct: 0.65, clarityPct: 0.45);
  }

  void _applyMoodById(String id) {
    final preset = dsp.findPresetById(id);
    if (preset != null) {
      dsp.applyPreset(preset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final bassPct = _bassPct(cfg);
    final punchPct = _punchPct(cfg);
    final clarityPct = _clarityPct(cfg);

    final bool clipSafe = cfg.limiterEnabled &&
        cfg.gainStagingEnabled &&
        cfg.preampDb <= -((bassPct * 2.5) + (punchPct * 0.8) - 0.5);

    return DspSectionCard(
      title: 'Easy Tune (Clean & Punchy)',
      subtitle: 'Simple controls • Auto-headroom prevents audio clipping',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: (clipSafe ? AppColors.success : AppColors.warning)
              .withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: clipSafe ? AppColors.success : AppColors.warning,
          ),
        ),
        child: Text(
          clipSafe ? 'Anti-Clip ON' : 'Boost High',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: clipSafe ? AppColors.success : AppColors.warning,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MoodChip(
                key: const ValueKey('easy_mood_clean'),
                label: 'Clean Flat',
                selected: dsp.activePresetId == 'studio_reference' ||
                    (!cfg.bassEnabled && !cfg.vocalEnabled),
                onTap: _applyMoodCleanFlat,
              ),
              _MoodChip(
                key: const ValueKey('easy_mood_deep_punch'),
                label: 'Deep & Punchy',
                selected: cfg.bassEnabled &&
                    cfg.subBassDb >= 4.0 &&
                    cfg.punchBassIntensity >= 0.45 &&
                    cfg.preampDb <= -3.0,
                onTap: _applyMoodDeepPunch,
              ),
              _MoodChip(
                key: const ValueKey('easy_mood_desi_dj'),
                label: 'Desi DJ',
                selected: dsp.activePresetId == 'desi_dj',
                onTap: () => _applyMoodById('desi_dj'),
              ),
              _MoodChip(
                key: const ValueKey('easy_mood_vocal'),
                label: 'Vocal Clear',
                selected: dsp.activePresetId == 'vocal_pro',
                onTap: () => _applyMoodById('vocal_pro'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DspSliderTile(
            label: '1. Deep Bass (Sub + Clean Body)',
            valueText: '${(bassPct * 100).round()}%',
            value: bassPct,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => _applyEasyLevels(
              bassPct: v,
              punchPct: punchPct,
              clarityPct: clarityPct,
            ),
          ),
          DspSliderTile(
            label: '2. Kick Punch (Tight Beat Hit)',
            valueText: '${(punchPct * 100).round()}%',
            value: punchPct,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => _applyEasyLevels(
              bassPct: bassPct,
              punchPct: v,
              clarityPct: clarityPct,
            ),
          ),
          DspSliderTile(
            label: '3. Vocal & Treble Clarity',
            valueText: '${(clarityPct * 100).round()}%',
            value: clarityPct,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => _applyEasyLevels(
              bassPct: bassPct,
              punchPct: punchPct,
              clarityPct: v,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Auto Preamp: ${cfg.preampDb.toStringAsFixed(1)} dB • Limiter: ${cfg.limiterEnabled ? '${cfg.limiterCeilingDb.toStringAsFixed(1)} dBFS' : 'OFF'}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (onSwitchToPro != null)
                TextButton(
                  onPressed: onSwitchToPro,
                  child: const Text('Pro 13 Panels'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoodChip extends StatelessWidget {
  const _MoodChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.steelAccent,
      backgroundColor: AppColors.oxfordBlue,
      side: BorderSide(
        color: selected ? AppColors.accentBright : AppColors.chipBorder,
      ),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? AppColors.textPrimary : AppColors.textSecondary,
      ),
    );
  }
}
