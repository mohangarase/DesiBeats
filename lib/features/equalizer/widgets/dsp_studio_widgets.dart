import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class DspSectionCard extends StatelessWidget {
  const DspSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.enabled,
    this.onToggle,
    this.trailing,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final bool? enabled;
  final ValueChanged<bool>? onToggle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: AppColors.backgroundDarkGrey,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: (enabled ?? true)
                ? AppColors.steelBlue.withValues(alpha: 0.65)
                : AppColors.chipBorder.withValues(alpha: 0.45),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: AppColors.textPrimary,
                              ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                  if (enabled != null && onToggle != null)
                    Switch(
                      value: enabled!,
                      onChanged: onToggle,
                      activeThumbColor: AppColors.accentSoft,
                      activeTrackColor: AppColors.steelAccent,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class DspSliderTile extends StatelessWidget {
  const DspSliderTile({
    super.key,
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    final safe = value.clamp(min, max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                    ),
              ),
            ),
            Text(
              valueText,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.accentBright,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4.5,
            activeTrackColor: AppColors.accentBright,
            inactiveTrackColor: AppColors.backgroundBlack,
            thumbColor: const Color(0xFFECEFF6),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: safe,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

String formatFreqHz(double hz) {
  if (hz >= 1000) {
    final k = hz / 1000.0;
    return k == k.roundToDouble()
        ? '${k.toInt()}k'
        : '${k.toStringAsFixed(1)}k';
  }
  return hz >= 100 || hz == hz.roundToDouble()
      ? '${hz.round()}'
      : hz.toStringAsFixed(1);
}
