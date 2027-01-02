import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import 'dsp_studio_widgets.dart';

/// Hardware-styled Preamp + Graphic Fader Deck (pure UI presentation matching the
/// brushed Midnight Steel hardware layout with circular metallic knobs and glowing spline).
class HardwareGraphicDeck extends StatelessWidget {
  const HardwareGraphicDeck({
    super.key,
    required this.bandIndices,
    required this.gainsDb,
    required this.filterTypes,
    required this.preampDb,
    required this.enabled,
    required this.onPreampChanged,
    required this.onBandChanged,
    required this.onFilterTypeChanged,
  });

  final List<int> bandIndices;
  final List<double> gainsDb;
  final List<int> filterTypes;
  final double preampDb;
  final bool enabled;
  final ValueChanged<double> onPreampChanged;
  final void Function(int bandIndex, double valueDb) onBandChanged;
  final void Function(int bandIndex, int filterTypeCode) onFilterTypeChanged;

  static String _shortFilter(DspFilterType t) {
    return switch (t) {
      DspFilterType.peak => 'PK',
      DspFilterType.lowShelf => 'LS',
      DspFilterType.highShelf => 'HS',
      DspFilterType.highPass => 'HP',
      DspFilterType.lowPass => 'LP',
      DspFilterType.notch => 'NT',
      DspFilterType.bandPass => 'BP',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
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
          color: AppColors.steelAccent.withValues(alpha: 0.7),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: SizedBox(
        height: 290,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left Preamp Hardware Deck
            SizedBox(
              width: 78,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 12, 5, 12),
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.midnightNavy,
                        border: Border.all(color: AppColors.accentBright, width: 1),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(1.5),
                                  color: enabled
                                      ? AppColors.accentBright
                                      : AppColors.textMuted,
                                  boxShadow: enabled
                                      ? [
                                          BoxShadow(
                                            color: AppColors.accentBright
                                                .withValues(alpha: 0.75),
                                            blurRadius: 5,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Flexible(
                                child: Text(
                                  'EQUALIZER',
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: TextStyle(
                                    fontSize: 9.0,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          const Text(
                            'Preamp',
                            style: TextStyle(
                              fontSize: 8,
                              color: AppColors.accentSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: _HardwarePreampSlider(
                        valueDb: preampDb.clamp(-18.0, 12.0),
                        onChanged: onPreampChanged,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Recessed vertical seam
            Container(
              width: 2.5,
              decoration: const BoxDecoration(
                color: AppColors.backgroundBlack,
                border: Border(
                  right: BorderSide(color: AppColors.chipBorder, width: 0.8),
                ),
              ),
            ),

            // Right Fader Bank + per-band filter type selector
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                child: Column(
                  children: [
                    Expanded(
                      child: HardwareFaderBank(
                        bandIndices: bandIndices,
                        gainsDb: gainsDb,
                        enabled: enabled,
                        maxGainDb: 18.0,
                        compactWidth: bandIndices.length > 10,
                        onBandChanged: onBandChanged,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 28,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: bandIndices.length,
                        itemBuilder: (_, pos) {
                          final bandIdx = bandIndices[pos];
                          final freq = kIso31CenterFrequencies[bandIdx];
                          final filterCode = filterTypes[bandIdx];
                          final filterType = DspFilterType.fromCode(filterCode);
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: PopupMenuButton<int>(
                              tooltip:
                                  '${formatFreqHz(freq)} Hz Filter: ${filterType.label}',
                              initialValue: filterCode,
                              onSelected: (code) =>
                                  onFilterTypeChanged(bandIdx, code),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 0, child: Text('Peak')),
                                PopupMenuItem(value: 1, child: Text('Low Shelf')),
                                PopupMenuItem(value: 2, child: Text('High Shelf')),
                                PopupMenuItem(value: 3, child: Text('High Pass')),
                                PopupMenuItem(value: 4, child: Text('Low Pass')),
                              ],
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.backgroundBlack,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: AppColors.chipBorder),
                                ),
                                child: Text(
                                  '${formatFreqHz(freq)} ${_shortFilter(filterType)}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.accentSoft,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HardwarePreampSlider extends StatelessWidget {
  const _HardwarePreampSlider({
    required this.valueDb,
    required this.onChanged,
  });

  final double valueDb;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final trackH = (constraints.maxHeight - 8).clamp(80.0, 240.0);
        final norm = ((valueDb + 18.0) / 30.0).clamp(0.0, 1.0);
        final knobY = (1.0 - norm) * (trackH - 12);

        void handleTouch(double localY) {
          final clampedY = (localY - 6).clamp(0.0, trackH - 12);
          final nextNorm = 1.0 - (clampedY / (trackH - 12));
          final db = (nextNorm * 30.0 - 18.0).clamp(-18.0, 12.0);
          onChanged(db);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => handleTouch(d.localPosition.dy),
          onVerticalDragUpdate: (d) => handleTouch(d.localPosition.dy),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 26,
                height: trackH,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 5,
                      height: trackH,
                      decoration: BoxDecoration(
                        color: AppColors.backgroundBlack,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: AppColors.chipBorder,
                          width: 0.6,
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 1,
                      child: Container(
                        width: 3,
                        height: (norm * (trackH - 10)).clamp(2.0, trackH),
                        decoration: BoxDecoration(
                          color: AppColors.accentBright,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      top: knobY - 2,
                      child: Container(
                        width: 26,
                        height: 15,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppColors.steelBlue,
                              AppColors.oxfordBlue,
                              AppColors.backgroundBlack,
                            ],
                            stops: [0.0, 0.48, 1.0],
                          ),
                          borderRadius: BorderRadius.circular(2.5),
                          border: Border.all(
                            color: AppColors.accentSoft.withValues(alpha: 0.72),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.82),
                              blurRadius: 6,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Container(
                            width: 20,
                            height: 2,
                            decoration: BoxDecoration(
                              color: AppColors.accentSoft,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 2),
              Flexible(
                child: SizedBox(
                  height: trackH,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '+12',
                        maxLines: 1,
                        style: TextStyle(fontSize: 8.5, color: AppColors.textSecondary),
                      ),
                      Text(
                        '${valueDb >= 0 ? '+' : ''}${valueDb.toStringAsFixed(1)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accentSoft,
                        ),
                      ),
                      const Text(
                        '-18',
                        maxLines: 1,
                        style: TextStyle(fontSize: 8.5, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Interactive horizontal fader bank with recessed vertical grooves, luminous steel-blue
/// fill bars, 3D circular metallic knobs, and a continuous glowing spline curve.
class HardwareFaderBank extends StatelessWidget {
  const HardwareFaderBank({
    super.key,
    required this.bandIndices,
    required this.gainsDb,
    required this.onBandChanged,
    this.enabled = true,
    this.maxGainDb = 18.0,
    this.compactWidth = false,
  });

  final List<int> bandIndices;
  final List<double> gainsDb;
  final void Function(int bandIndex, double valueDb) onBandChanged;
  final bool enabled;
  final double maxGainDb;
  final bool compactWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final count = bandIndices.length;
        final minSlotW = compactWidth ? 36.0 : (count <= 10 ? 25.0 : 40.0);
        final totalWidth = (count * minSlotW > constraints.maxWidth)
            ? count * minSlotW
            : constraints.maxWidth;
        final slotWidth = totalWidth / count;

        const topPad = 20.0;
        const bottomLabelH = 22.0;
        final trackHeight =
            (constraints.maxHeight - topPad - bottomLabelH).clamp(70.0, 280.0);

        final knobPoints = List<Offset>.generate(count, (i) {
          final bIdx = bandIndices[i];
          final g = gainsDb[bIdx].clamp(-maxGainDb, maxGainDb);
          final norm = (g + maxGainDb) / (2.0 * maxGainDb);
          final x = (i + 0.5) * slotWidth;
          final y = topPad + (1.0 - norm) * trackHeight;
          return Offset(x, y);
        });

        final content = SizedBox(
          width: totalWidth,
          height: constraints.maxHeight,
          child: Stack(
            children: [
              CustomPaint(
                size: Size(totalWidth, constraints.maxHeight),
                painter: _HardwareFadersPainter(
                  points: knobPoints,
                  topPad: topPad,
                  trackHeight: trackHeight,
                  enabled: enabled,
                ),
              ),
              Row(
                children: List.generate(count, (i) {
                  final bIdx = bandIndices[i];
                  final freq = kIso31CenterFrequencies[bIdx];
                  final g = gainsDb[bIdx].clamp(-maxGainDb, maxGainDb);
                  final norm = (g + maxGainDb) / (2.0 * maxGainDb);
                  final knobY = topPad + (1.0 - norm) * trackHeight;

                  void updateFromY(double localY) {
                    final clampedY = (localY - topPad).clamp(0.0, trackHeight);
                    final nextNorm = 1.0 - (clampedY / trackHeight);
                    final nextDb = (nextNorm * 2.0 * maxGainDb) - maxGainDb;
                    onBandChanged(bIdx, nextDb);
                  }

                  return SizedBox(
                    width: slotWidth,
                    height: constraints.maxHeight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => updateFromY(d.localPosition.dy),
                      onVerticalDragUpdate: (d) => updateFromY(d.localPosition.dy),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (count <= 10)
                            Positioned(
                              top: 0,
                              child: Text(
                                '${g > 0.05 ? '+' : ''}${g.toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w700,
                                  color: !enabled
                                      ? AppColors.textMuted
                                      : (g.abs() < 0.05
                                          ? AppColors.textSecondary
                                          : AppColors.accentBright),
                                ),
                              ),
                            ),
                          Positioned(
                            top: knobY - 9,
                            child: Container(
                              width: count <= 6 ? 28 : 22,
                              height: count <= 6 ? 18 : 15,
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
                                      : const [0.0, 0.5, 1.0],
                                ),
                                borderRadius: BorderRadius.circular(2.5),
                                border: Border.all(
                                  color: enabled
                                      ? AppColors.accentSoft.withValues(alpha: 0.82)
                                      : AppColors.chipBorder,
                                  width: 0.85,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.85),
                                    blurRadius: 7,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Container(
                                  width: count <= 6 ? 22 : 16,
                                  height: 2.0,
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
                          Positioned(
                            bottom: 2,
                            child: Text(
                              formatFreqHz(freq),
                              style: TextStyle(
                                fontSize: count <= 6 ? 11.0 : (count <= 10 ? 9.5 : 10.5),
                                fontWeight: FontWeight.w700,
                                color: enabled
                                    ? AppColors.textPrimary
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        );

        if (totalWidth > constraints.maxWidth) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: content,
          );
        }
        return content;
      },
    );
  }
}

class _HardwareFadersPainter extends CustomPainter {
  _HardwareFadersPainter({
    required this.points,
    required this.topPad,
    required this.trackHeight,
    required this.enabled,
  });

  final List<Offset> points;
  final double topPad;
  final double trackHeight;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final grooveBg = Paint()..color = AppColors.backgroundBlack;
    final grooveEdge = Paint()
      ..color = AppColors.chipBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    final glowColor = enabled ? AppColors.accentBright : AppColors.textMuted;

    final glowTrack = Paint()
      ..color = glowColor.withValues(alpha: enabled ? 0.55 : 0.25);

    final tickMajorPaint = Paint()
      ..color = AppColors.accentSoft.withValues(alpha: 0.50)
      ..strokeWidth = 1.0;
    final tickMinorPaint = Paint()
      ..color = AppColors.textSecondary.withValues(alpha: 0.30)
      ..strokeWidth = 0.7;

    // Subtle brushed-aluminum horizontal texture lines in dark Midnight Steel
    final brushPaint = Paint()
      ..color = AppColors.accentSoft.withValues(alpha: 0.03)
      ..strokeWidth = 0.8;
    for (double y = topPad; y <= topPad + trackHeight; y += 4.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), brushPaint);
    }

    for (final pt in points) {
      // Calibrated hardware tick marks flanking each slot (+12, +8, +4, 0, -4, -8, -12)
      const int totalDivs = 6;
      for (int t = 0; t <= totalDivs; t++) {
        final ty = topPad + (t / totalDivs) * trackHeight;
        final isCenter = t == totalDivs ~/ 2;
        final isOuter = t == 0 || t == totalDivs;
        final tickLen = isCenter ? 13.0 : (isOuter ? 11.0 : 8.0);
        final p = (isCenter || isOuter) ? tickMajorPaint : tickMinorPaint;
        canvas.drawLine(
          Offset(pt.dx - 4.5 - tickLen, ty),
          Offset(pt.dx - 4.5, ty),
          p,
        );
        canvas.drawLine(
          Offset(pt.dx + 4.5, ty),
          Offset(pt.dx + 4.5 + tickLen, ty),
          p,
        );
      }

      // Recessed dark mechanical fader slot
      final grooveRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(pt.dx - 3.0, topPad, 6.0, trackHeight),
        const Radius.circular(2.5),
      );
      canvas.drawRRect(grooveRect, grooveBg);
      canvas.drawRRect(grooveRect, grooveEdge);

      final centerLineY = topPad + trackHeight * 0.5;
      final fillTop = pt.dy < centerLineY ? pt.dy : centerLineY;
      final fillBottom = pt.dy > centerLineY ? pt.dy : centerLineY;
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(pt.dx - 1.4, fillTop, pt.dx + 1.4, fillBottom),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(fillRect, glowTrack);
    }

    if (points.length >= 2) {
      final curve = Path()..moveTo(points.first.dx, points.first.dy);
      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final midX = (p0.dx + p1.dx) * 0.5;
        curve.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      canvas.drawPath(
        curve,
        Paint()
          ..color = (enabled ? AppColors.accentSoft : glowColor)
              .withValues(alpha: enabled ? 0.42 : 0.20)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HardwareFadersPainter oldDelegate) {
    if (oldDelegate.enabled != enabled ||
        oldDelegate.points.length != points.length) {
      return true;
    }
    for (int i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}
