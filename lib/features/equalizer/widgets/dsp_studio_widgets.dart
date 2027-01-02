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
    final isEnabled = enabled ?? true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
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
            color: isEnabled
                ? AppColors.steelAccent.withValues(alpha: 0.72)
                : AppColors.chipBorder.withValues(alpha: 0.45),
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
        child: Material(
          type: MaterialType.transparency,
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
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.midnightNavy,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: isEnabled
                                    ? AppColors.accentBright.withValues(alpha: 0.85)
                                    : AppColors.chipBorder,
                                width: 0.9,
                              ),
                            ),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.3,
                                  ),
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 5),
                            Text(
                              subtitle!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppColors.accentSoft,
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
                Container(
                  height: 2,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: const BoxDecoration(
                    color: AppColors.backgroundBlack,
                    border: Border(
                      bottom: BorderSide(color: AppColors.chipBorder, width: 0.6),
                    ),
                  ),
                ),
                child,
              ],
            ),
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
            trackHeight: 6.0,
            trackShape: const _HardwareGrooveTrackShape(),
            thumbShape: const _HardwareBlockThumbShape(),
            tickMarkShape: SliderTickMarkShape.noTickMark,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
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

class _HardwareGrooveTrackShape extends SliderTrackShape {
  const _HardwareGrooveTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackH = sliderTheme.trackHeight ?? 5.5;
    final left = offset.dx + 10;
    final top = offset.dy + (parentBox.size.height - trackH) * 0.5;
    final width = (parentBox.size.width - 20).clamp(0.0, parentBox.size.width);
    return Rect.fromLTWH(left, top, width, trackH);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final tickPaint = Paint()
      ..color = AppColors.textSecondary.withValues(alpha: 0.32)
      ..strokeWidth = 0.75;
    for (int i = 0; i <= 10; i++) {
      final tx = rect.left + (i / 10.0) * rect.width;
      final len = i % 5 == 0 ? 4.5 : 2.8;
      canvas.drawLine(
        Offset(tx, rect.top - len - 1.5),
        Offset(tx, rect.top - 1.5),
        tickPaint,
      );
      canvas.drawLine(
        Offset(tx, rect.bottom + 1.5),
        Offset(tx, rect.bottom + len + 1.5),
        tickPaint,
      );
    }

    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2.5));
    canvas.drawRRect(rrect, Paint()..color = AppColors.backgroundBlack);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = AppColors.chipBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    final activeEnd = thumbCenter.dx.clamp(rect.left, rect.right);
    if (activeEnd > rect.left + 1) {
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.left + 1, rect.top + 1.2, activeEnd - rect.left - 1, rect.height - 2.4),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(
        fillRect,
        Paint()..color = AppColors.accentBright.withValues(alpha: 0.82),
      );
    }
  }
}

/// 3D beveled rectangular anodized hardware fader block cap (matches Realistic EQ faders).
class _HardwareBlockThumbShape extends SliderComponentShape {
  const _HardwareBlockThumbShape();

  static const double _w = 16.0;
  static const double _h = 22.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size(_w, _h);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final rect = Rect.fromCenter(center: center, width: _w, height: _h);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2.5));

    // Cast shadow beneath block cap
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.82)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // Beveled dark Midnight Steel block body
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.steelAccent,
            AppColors.oxfordBlue,
            AppColors.midnightNavy,
            AppColors.backgroundBlack,
          ],
          stops: [0.0, 0.24, 0.72, 1.0],
        ).createShader(rect),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..color = AppColors.accentSoft.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    // Crisp vertical center index bar
    canvas.drawLine(
      Offset(center.dx, rect.top + 3.5),
      Offset(center.dx, rect.bottom - 3.5),
      Paint()
        ..color = AppColors.textPrimary
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round,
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
