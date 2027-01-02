import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../state/dsp_provider.dart';
import 'dsp_studio_widgets.dart';

/// Clean OnePlus BassWave™-inspired Adaptive Bass Engine card.
/// Keeps the default view super clean (0..10 dial + 1-line Bass Character strip),
/// while letting audiophiles expand "Fine-Tune" for independent Sub/Punch/Mid/Tightness/Harmonic controls.
class BassWaveCard extends StatefulWidget {
  const BassWaveCard({
    super.key,
    required this.dsp,
  });

  final DspProvider dsp;

  @override
  State<BassWaveCard> createState() => _BassWaveCardState();
}

class _BassWaveCardState extends State<BassWaveCard> {
  bool _showFineTune = false;

  DspProvider get dsp => widget.dsp;

  /// Maps current C++ subBassDb smoothly back into a clean [0..10] dial.
  int _currentLevel(DspConfiguration cfg) {
    if (!cfg.bassEnabled) return 0;
    final character = BassWaveCharacter.fromId(cfg.bassCharacterId);
    final raw = (cfg.subBassDb / character.subScale).round().clamp(0, 10);
    return raw;
  }

  void _applyBassWave(
    int level, {
    required bool enable,
    BassWaveCharacter? character,
  }) {
    final cfg = dsp.config;
    final charProfile = character ?? BassWaveCharacter.fromId(cfg.bassCharacterId);
    dsp.updateConfig(
      charProfile.applyToConfig(
        cfg,
        level: level,
        enable: enable,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final enabled = cfg.bassEnabled && !dsp.isGlobalBypass;
    final level = _currentLevel(cfg);
    final activeChar = BassWaveCharacter.fromId(cfg.bassCharacterId);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.surfaceElevated,
            AppColors.oxfordBlue,
            AppColors.midnightNavy,
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: enabled
              ? AppColors.steelAccent.withValues(alpha: 0.78)
              : AppColors.chipBorder.withValues(alpha: 0.5),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.58),
            blurRadius: 18,
            offset: const Offset(0, 8),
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.midnightNavy,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: enabled
                                  ? AppColors.accentBright
                                  : AppColors.chipBorder,
                              width: 0.9,
                            ),
                          ),
                          child: const Text(
                            'BASSWAVE™',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: enabled
                                  ? AppColors.steelAccent.withValues(alpha: 0.5)
                                  : AppColors.midnightNavy,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: enabled
                                    ? AppColors.accentSoft.withValues(alpha: 0.65)
                                    : AppColors.chipBorder,
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              !enabled
                                  ? 'OFF'
                                  : (cfg.adaptiveBassEnabled
                                      ? 'Adaptive'
                                      : 'Safe'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: enabled
                                    ? AppColors.accentBright
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Adaptive sub & kick punch without drowning vocals or crackling earbuds.',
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
          SizedBox(
            height: 32,
            child: ListView.separated(
              key: const ValueKey('bass_wave_character_bar'),
              scrollDirection: Axis.horizontal,
              itemCount: BassWaveCharacter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final c = BassWaveCharacter.values[idx];
                final isSelected = c.id == activeChar.id && enabled;
                return ChoiceChip(
                  key: ValueKey('bass_char_${c.id}'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(c.label),
                  selected: isSelected,
                  onSelected: (_) => _applyBassWave(
                    level == 0 ? 7 : level,
                    enable: true,
                    character: c,
                  ),
                  selectedColor: AppColors.steelAccent,
                  backgroundColor: AppColors.oxfordBlue.withValues(alpha: 0.7),
                  labelStyle: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                );
              },
            ),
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
                  enabled
                      ? '${activeChar.label} • Adaptive Sub + Kick Punch'
                      : 'Enable BassWave to tune depth',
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
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: FilterChip(
                  key: const ValueKey('bass_wave_adaptive_chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text(
                    'Adaptive',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5),
                  ),
                  selected: cfg.adaptiveBassEnabled,
                  onSelected: (v) => dsp.updateConfig(
                    cfg.copyWith(adaptiveBassEnabled: v),
                  ),
                  selectedColor: AppColors.steelAccent.withValues(alpha: 0.7),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                key: const ValueKey('bass_wave_finetune_toggle'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => setState(() => _showFineTune = !_showFineTune),
                icon: Icon(
                  _showFineTune
                      ? Icons.expand_less_rounded
                      : Icons.tune_rounded,
                  size: 15,
                ),
                label: Text(
                  _showFineTune ? 'Hide' : 'Fine-Tune',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (_showFineTune) ...[
            const SizedBox(height: 10),
            Divider(
              height: 1,
              color: AppColors.chipBorder.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 8),
            DspSliderTile(
              key: const ValueKey('bw_sub_bass_slider'),
              label: 'Sub-Bass (20–60 Hz)',
              valueText: '+${cfg.subBassDb.toStringAsFixed(1)} dB',
              value: cfg.subBassDb.clamp(0.0, 12.0),
              min: 0.0,
              max: 12.0,
              divisions: 24,
              onChanged: (v) => dsp.updateConfig(
                cfg.copyWith(globalBypass: false, bassEnabled: true, subBassDb: v),
              ),
            ),
            DspSliderTile(
              key: const ValueKey('bw_punch_slider'),
              label: 'Bass Punch (60–120 Hz)',
              valueText: '+${cfg.ultraBassDb.toStringAsFixed(1)} dB',
              value: cfg.ultraBassDb.clamp(0.0, 12.0),
              min: 0.0,
              max: 12.0,
              divisions: 24,
              onChanged: (v) => dsp.updateConfig(
                cfg.copyWith(
                  globalBypass: false,
                  bassEnabled: true,
                  ultraBassDb: v,
                  punchBassIntensity: (v / 12.0).clamp(0.0, 0.95),
                ),
              ),
            ),
            DspSliderTile(
              key: const ValueKey('bw_mid_bass_slider'),
              label: 'Mid-Bass Warmth (100–220 Hz)',
              valueText: '+${cfg.extraBassDb.toStringAsFixed(1)} dB',
              value: cfg.extraBassDb.clamp(0.0, 10.0),
              min: 0.0,
              max: 10.0,
              divisions: 20,
              onChanged: (v) => dsp.updateConfig(
                cfg.copyWith(globalBypass: false, bassEnabled: true, extraBassDb: v),
              ),
            ),
            DspSliderTile(
              key: const ValueKey('bw_tightness_slider'),
              label: 'Bass Tightness (Decay Control)',
              valueText: '${(cfg.bassTightness * 100).round()}%',
              value: cfg.bassTightness.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              divisions: 20,
              onChanged: (v) => dsp.updateConfig(cfg.copyWith(bassTightness: v)),
            ),
            DspSliderTile(
              key: const ValueKey('bw_clarity_slider'),
              label: 'Bass Clarity (De-Mud)',
              valueText: '${(cfg.bassClarity * 100).round()}%',
              value: cfg.bassClarity.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              divisions: 20,
              onChanged: (v) => dsp.updateConfig(cfg.copyWith(bassClarity: v)),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Frequency-Dependent Bass Dynamics',
                        style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                      ),
                      Text(
                        'Prevents sub peaks from clipping or ducking vocals',
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const ValueKey('bw_dynamics_switch'),
                  value: cfg.bassDynamicsEnabled,
                  onChanged: (v) =>
                      dsp.updateConfig(cfg.copyWith(bassDynamicsEnabled: v)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Harmonic Bass Texture (2nd/3rd Order)',
                        style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                      ),
                      Text(
                        'Optional rich overtones for tiny earbuds (OFF by default)',
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const ValueKey('bw_harmonic_switch'),
                  value: cfg.harmonicBassEnabled,
                  onChanged: (v) => dsp.updateConfig(
                    cfg.copyWith(
                      harmonicBassEnabled: v,
                      harmonicIntensity:
                          v ? (cfg.harmonicIntensity > 0.05 ? cfg.harmonicIntensity : 0.25) : 0.0,
                    ),
                  ),
                ),
              ],
            ),
            if (cfg.harmonicBassEnabled) ...[
              const SizedBox(height: 6),
              DspSliderTile(
                key: const ValueKey('bw_texture_slider'),
                label: 'Bass Texture / Harmonic Mix',
                valueText: '${(cfg.harmonicIntensity * 100).round()}%',
                value: cfg.harmonicIntensity.clamp(0.0, 1.0),
                min: 0.0,
                max: 1.0,
                divisions: 20,
                onChanged: (v) => dsp.updateConfig(
                  cfg.copyWith(harmonicBassEnabled: v > 0.01, harmonicIntensity: v),
                ),
              ),
            ],
          ],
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
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.midnightNavy,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: enabled
                    ? AppColors.steelAccent.withValues(alpha: 0.72)
                    : AppColors.chipBorder,
                width: 1.0,
              ),
            ),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                // Calibrated hardware graduation ticks (0..10) + recessed black slot
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RealisticHorizontalSlotPainter(
                      progress: (level / 10.0).clamp(0.0, 1.0),
                      enabled: enabled,
                      divisions: 10,
                    ),
                  ),
                ),
                // Sliding 3D beveled rectangular hardware fader cap (NO DOTS)
                Positioned(
                  left: 10.0 +
                      ((trackW - 44.0).clamp(0.0, trackW)) *
                          (level / 10.0).clamp(0.0, 1.0),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 24,
                    height: 26,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: enabled
                            ? const [
                                AppColors.steelAccent,
                                AppColors.oxfordBlue,
                                AppColors.midnightNavy,
                                AppColors.backgroundBlack,
                              ]
                            : const [
                                AppColors.steelBlue,
                                AppColors.midnightNavy,
                                AppColors.backgroundBlack,
                              ],
                        stops: enabled
                            ? const [0.0, 0.22, 0.72, 1.0]
                            : const [0.0, 0.55, 1.0],
                      ),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: enabled
                            ? AppColors.accentSoft.withValues(alpha: 0.85)
                            : AppColors.chipBorder,
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.85),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 2.2,
                        height: 18,
                        decoration: BoxDecoration(
                          color: enabled
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                          borderRadius: BorderRadius.circular(1),
                          boxShadow: enabled
                              ? [
                                  BoxShadow(
                                    color: AppColors.accentBright
                                        .withValues(alpha: 0.85),
                                    blurRadius: 4,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RealisticHorizontalSlotPainter extends CustomPainter {
  const _RealisticHorizontalSlotPainter({
    required this.progress,
    required this.enabled,
    required this.divisions,
  });

  final double progress;
  final bool enabled;
  final int divisions;

  @override
  void paint(Canvas canvas, Size size) {
    const double padX = 22.0;
    final double slotW = (size.width - padX * 2).clamp(10.0, size.width);
    final double cy = size.height * 0.5;

    final tickMajor = Paint()
      ..color = AppColors.accentSoft.withValues(alpha: 0.5)
      ..strokeWidth = 1.0;
    final tickMinor = Paint()
      ..color = AppColors.textSecondary.withValues(alpha: 0.28)
      ..strokeWidth = 0.7;

    for (int i = 0; i <= divisions; i++) {
      final double tx = padX + (i / divisions) * slotW;
      final bool major = i.isEven;
      final double len = major ? 5.5 : 3.5;
      final p = major ? tickMajor : tickMinor;
      canvas.drawLine(Offset(tx, cy - 6.0 - len), Offset(tx, cy - 5.5), p);
      canvas.drawLine(Offset(tx, cy + 5.5), Offset(tx, cy + 6.0 + len), p);
    }

    final slotRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(padX, cy - 3.2, slotW, 6.4),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(slotRect, Paint()..color = AppColors.backgroundBlack);
    canvas.drawRRect(
      slotRect,
      Paint()
        ..color = AppColors.chipBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    if (progress > 0.01) {
      final activeW = (slotW * progress).clamp(2.0, slotW);
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(padX + 1, cy - 1.6, activeW - 1, 3.2),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(
        fillRect,
        Paint()
          ..color = (enabled ? AppColors.accentBright : AppColors.textMuted)
              .withValues(alpha: enabled ? 0.85 : 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RealisticHorizontalSlotPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.enabled != enabled;
}
