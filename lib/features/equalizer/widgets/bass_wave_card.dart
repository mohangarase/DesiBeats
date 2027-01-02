import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../state/dsp_provider.dart';

/// Clean OnePlus BassWave™-inspired Dynamic Bass Control card.
/// Uses the native C++ Dynamic Headroom BassWave engine (42Hz sub + 68Hz punch +
/// 215Hz clarity cleanup + light psychoacoustic warmth) without crushing
/// vocal loudness or squashing kicks.
class BassWaveCard extends StatelessWidget {
  const BassWaveCard({
    super.key,
    required this.dsp,
  });

  final DspProvider dsp;

  /// Maps current C++ bass parameters smoothly back into a clean [0..10] dial.
  int _currentLevel(DspConfiguration cfg) {
    if (!cfg.bassEnabled) return 0;
    final raw = (cfg.subBassDb / 0.72).round().clamp(0, 10);
    return raw;
  }

  void _applyBassWave(int level, {required bool enable}) {
    final cfg = dsp.config;
    final safeLevel = level.clamp(0, 10);
    if (!enable || safeLevel == 0) {
      dsp.updateConfig(
        cfg.copyWith(
          globalBypass: false,
          bassEnabled: false,
          subBassDb: 0.0,
          ultraBassDb: 0.0,
          extraBassDb: 0.0,
          punchBassIntensity: 0.0,
          harmonicBassEnabled: false,
          harmonicIntensity: 0.0,
          subHarmonicAmount: 0.0,
          preampDb: 0.0,
          multibandEnabled: false,
          limiterEnabled: true,
          limiterCeilingDb: -0.3,
        ),
      );
      return;
    }

    // Minimal global trim so vocals/treble stay 100% loud while dynamic
    // BassWave headroom handles heavy sub peaks cleanly.
    final safePreampDb = -((safeLevel * 0.14).clamp(0.0, 1.5));

    dsp.updateConfig(
      cfg.copyWith(
        globalBypass: false,
        gainStagingEnabled: true,
        inputGainDb: 0.0,
        preampDb: double.parse(safePreampDb.toStringAsFixed(2)),
        bassEnabled: true,
        subBassDb: double.parse((safeLevel * 0.72).toStringAsFixed(2)),
        ultraBassDb: double.parse((safeLevel * 0.58).toStringAsFixed(2)),
        extraBassDb: double.parse((safeLevel * 0.34).toStringAsFixed(2)),
        punchBassIntensity:
            double.parse((0.25 + safeLevel * 0.065).clamp(0.0, 0.90).toStringAsFixed(2)),
        bassClarity:
            double.parse((0.48 + safeLevel * 0.042).clamp(0.48, 0.90).toStringAsFixed(2)),
        bassCrossoverHz: 110.0,
        bassRangeMaxHz: 140.0,
        bassMonoEnabled: true,
        bassCompressorAmount: 0.25,
        harmonicBassEnabled: safeLevel >= 2,
        harmonicIntensity:
            double.parse((safeLevel * 0.032).clamp(0.0, 0.32).toStringAsFixed(2)),
        subHarmonicAmount: safeLevel >= 6
            ? double.parse(((safeLevel - 5) * 0.04).toStringAsFixed(2))
            : 0.0,
        harmonicSaturation: 0.26,
        multibandEnabled: false,
        limiterEnabled: true,
        limiterCeilingDb: -0.3,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final enabled = cfg.bassEnabled && !dsp.isGlobalBypass;
    final level = _currentLevel(cfg);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.backgroundDarkGrey,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: enabled
              ? AppColors.accentBright.withValues(alpha: 0.65)
              : AppColors.chipBorder.withValues(alpha: 0.5),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'BassWave™',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: enabled
                                ? AppColors.steelAccent.withValues(alpha: 0.5)
                                : AppColors.oxfordBlue,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            enabled ? 'Fidelity' : 'OFF',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: enabled
                                  ? AppColors.accentBright
                                  : AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Dynamically boost bass to deliver deep bass with clarity and fidelity.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.32,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch(
                key: const ValueKey('bass_wave_switch'),
                value: enabled,
                onChanged: (nextOn) {
                  final targetLevel = level == 0 ? 7 : level;
                  _applyBassWave(targetLevel, enable: nextOn);
                },
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.accentBright,
                inactiveThumbColor: AppColors.textSecondary,
                inactiveTrackColor: AppColors.oxfordBlue,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            color: AppColors.chipBorder.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  enabled ? 'Dynamic Sub + Punch' : 'Enable BassWave to tune depth',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$level',
                key: const ValueKey('bass_wave_level_text'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _DottedBassWaveTrack(
            key: const ValueKey('bass_wave_dotted_slider'),
            level: level,
            enabled: enabled,
            onChanged: (nextLevel) => _applyBassWave(nextLevel, enable: true),
          ),
          const SizedBox(height: 6),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Weak',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
              Text(
                'Strong',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DottedBassWaveTrack extends StatelessWidget {
  const _DottedBassWaveTrack({
    super.key,
    required this.level,
    required this.enabled,
    required this.onChanged,
  });

  final int level; // 0 .. 10
  final bool enabled;
  final ValueChanged<int> onChanged;

  static const int _dotCount = 11; // Clean stepped 0..10 dots

  void _updateFromLocalX(double dx, double width) {
    if (width <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    final nextLevel = (ratio * 10.0).round().clamp(0, 10);
    if (nextLevel != level || !enabled) {
      onChanged(nextLevel);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final trackW = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocalX(d.localPosition.dx, trackW),
          onHorizontalDragStart: (d) =>
              _updateFromLocalX(d.localPosition.dx, trackW),
          onHorizontalDragUpdate: (d) =>
              _updateFromLocalX(d.localPosition.dx, trackW),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              gradient: enabled
                  ? const LinearGradient(
                      colors: [AppColors.steelAccent, AppColors.accentBright],
                    )
                  : null,
              color: enabled ? null : AppColors.oxfordBlue,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: enabled
                    ? AppColors.accentBright.withValues(alpha: 0.7)
                    : AppColors.chipBorder,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(_dotCount, (idx) {
                final isSelected = idx == level;
                final isPast = idx < level;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: isSelected ? 22 : 7,
                  height: isSelected ? 22 : 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? Colors.white
                        : Colors.white.withValues(
                            alpha: enabled ? (isPast ? 0.85 : 0.45) : 0.25,
                          ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}
