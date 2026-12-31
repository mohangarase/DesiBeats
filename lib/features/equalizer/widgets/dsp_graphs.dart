import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';

class FrequencyResponseGraph extends StatelessWidget {
  const FrequencyResponseGraph({
    super.key,
    required this.responseDb,
    this.outputSpectrum = const [],
    this.parametricNodes = const [],
    this.showParametricNodes = false,
    this.bypassed = false,
    this.height = 175,
  });

  final List<double> responseDb;
  final List<double> outputSpectrum;
  final List<ParametricNodeConfig> parametricNodes;
  final bool showParametricNodes;
  final bool bypassed;
  final double height;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.backgroundBlack,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.chipBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _FrequencyResponsePainter(
            responseDb: responseDb,
            outputSpectrum: outputSpectrum,
            parametricNodes: parametricNodes,
            showParametricNodes: showParametricNodes,
            bypassed: bypassed,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _FrequencyResponsePainter extends CustomPainter {
  _FrequencyResponsePainter({
    required this.responseDb,
    required this.outputSpectrum,
    required this.parametricNodes,
    required this.showParametricNodes,
    required this.bypassed,
  });

  final List<double> responseDb;
  final List<double> outputSpectrum;
  final List<ParametricNodeConfig> parametricNodes;
  final bool showParametricNodes;
  final bool bypassed;

  static double _freqToX(double hz, double width) {
    final safe = hz.clamp(20.0, 20000.0);
    return (math.log(safe / 20.0) / math.log(1000.0)) * width;
  }

  static double _dbToY(double db, double height) {
    const minDb = -20.0;
    const maxDb = 20.0;
    final norm = ((db.clamp(minDb, maxDb) - minDb) / (maxDb - minDb));
    return height * (1.0 - norm);
  }

  static const List<double> _gridFreqs = [
    31.5, 63.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
  ];
  static const List<String> _freqLabels = [
    '31', '63', '125', '250', '500', '1k', '2k', '4k', '8k', '16k',
  ];
  static final List<TextPainter> _freqLabelPainters = _freqLabels
      .map(
        (label) => TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 9.5),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      )
      .toList(growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AppColors.chipBorder.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;

    final zeroPaint = Paint()
      ..color = AppColors.steelAccent.withValues(alpha: 0.7)
      ..strokeWidth = 1.1;

    for (int i = 0; i < _gridFreqs.length; i++) {
      final x = _freqToX(_gridFreqs[i], size.width);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      final tp = _freqLabelPainters[i];
      tp.paint(canvas, Offset((x - tp.width / 2).clamp(2.0, size.width - tp.width - 2), size.height - 14));
    }

    for (final db in [-12.0, -6.0, 0.0, 6.0, 12.0]) {
      final y = _dbToY(db, size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), db == 0.0 ? zeroPaint : gridPaint);
    }

    // Real-time FFT spectrum backdrop from C++ analyzer
    if (outputSpectrum.length >= 2) {
      final specPath = Path();
      specPath.moveTo(0, size.height);
      for (int i = 0; i < outputSpectrum.length; i++) {
        final x = (i / (outputSpectrum.length - 1)) * size.width;
        final specDb = outputSpectrum[i].clamp(-90.0, 0.0);
        final y = size.height * (1.0 - ((specDb + 90.0) / 90.0) * 0.85);
        specPath.lineTo(x, y);
      }
      specPath.lineTo(size.width, size.height);
      specPath.close();
      canvas.drawPath(
        specPath,
        Paint()..color = AppColors.steelAccent.withValues(alpha: 0.22),
      );
    }

    // Analytical EQ curve computed by C++ engine
    if (responseDb.length >= 2) {
      final path = Path();
      final fillPath = Path();
      for (int i = 0; i < responseDb.length; i++) {
        final x = (i / (responseDb.length - 1)) * size.width;
        final y = _dbToY(bypassed ? 0.0 : responseDb[i], size.height);
        if (i == 0) {
          path.moveTo(x, y);
          fillPath.moveTo(x, _dbToY(0, size.height));
          fillPath.lineTo(x, y);
        } else {
          path.lineTo(x, y);
          fillPath.lineTo(x, y);
        }
      }
      fillPath.lineTo(size.width, _dbToY(0, size.height));
      fillPath.close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..color = (bypassed ? AppColors.textMuted : AppColors.accentBright)
              .withValues(alpha: 0.18),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = bypassed ? AppColors.textMuted : AppColors.accentBright
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }

    if (showParametricNodes && !bypassed) {
      for (int i = 0; i < parametricNodes.length; i++) {
        final n = parametricNodes[i];
        if (!n.enabled) continue;
        final x = _freqToX(n.frequencyHz, size.width);
        final y = _dbToY(n.gainDb, size.height);
        canvas.drawCircle(
          Offset(x, y),
          6.0,
          Paint()..color = AppColors.accentSoft,
        );
        canvas.drawCircle(
          Offset(x, y),
          3.0,
          Paint()..color = AppColors.midnightNavy,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FrequencyResponsePainter oldDelegate) {
    return !identical(oldDelegate.responseDb, responseDb) ||
        !identical(oldDelegate.outputSpectrum, outputSpectrum) ||
        !identical(oldDelegate.parametricNodes, parametricNodes) ||
        oldDelegate.showParametricNodes != showParametricNodes ||
        oldDelegate.bypassed != bypassed;
  }
}

class DualSpectrumAnalyzer extends StatelessWidget {
  const DualSpectrumAnalyzer({
    super.key,
    required this.inputSpectrum,
    required this.outputSpectrum,
    this.height = 190,
  });

  final List<double> inputSpectrum;
  final List<double> outputSpectrum;
  final double height;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.backgroundBlack,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.chipBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _DualSpectrumPainter(
            inputSpectrum: inputSpectrum,
            outputSpectrum: outputSpectrum,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _DualSpectrumPainter extends CustomPainter {
  _DualSpectrumPainter({
    required this.inputSpectrum,
    required this.outputSpectrum,
  });

  final List<double> inputSpectrum;
  final List<double> outputSpectrum;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AppColors.chipBorder.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;

    for (final frac in [0.25, 0.5, 0.75]) {
      canvas.drawLine(
        Offset(0, size.height * frac),
        Offset(size.width, size.height * frac),
        gridPaint,
      );
    }

    final count = math.min(inputSpectrum.length, outputSpectrum.length);
    if (count < 2) return;

    final barWidth = size.width / count;
    final outPaint = Paint()..color = AppColors.accentBright.withValues(alpha: 0.82);
    final inLine = Path();

    for (int i = 0; i < count; i++) {
      final outNorm = ((outputSpectrum[i].clamp(-90.0, 0.0) + 90.0) / 90.0);
      final outH = outNorm * (size.height - 18);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * barWidth + 0.5,
            size.height - outH,
            math.max(1.5, barWidth - 1.5),
            outH,
          ),
          const Radius.circular(2),
        ),
        outPaint,
      );

      final inNorm = ((inputSpectrum[i].clamp(-90.0, 0.0) + 90.0) / 90.0);
      final inY = size.height - inNorm * (size.height - 18);
      final x = (i + 0.5) * barWidth;
      if (i == 0) {
        inLine.moveTo(x, inY);
      } else {
        inLine.lineTo(x, inY);
      }
    }

    canvas.drawPath(
      inLine,
      Paint()
        ..color = AppColors.warning.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _DualSpectrumPainter oldDelegate) {
    return !identical(oldDelegate.inputSpectrum, inputSpectrum) ||
        !identical(oldDelegate.outputSpectrum, outputSpectrum);
  }
}

class DbMeterRow extends StatelessWidget {
  const DbMeterRow({
    super.key,
    required this.label,
    required this.dbValue,
    this.minDb = -60.0,
    this.maxDb = 0.0,
    this.color = AppColors.accentBright,
  });

  final String label;
  final double dbValue;
  final double minDb;
  final double maxDb;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final norm = ((dbValue.clamp(minDb, maxDb) - minDb) / (maxDb - minDb));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${dbValue.toStringAsFixed(1)} dB',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: norm,
            minHeight: 7,
            backgroundColor: AppColors.backgroundBlack,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class GainReductionMeter extends StatelessWidget {
  const GainReductionMeter({
    super.key,
    required this.label,
    required this.grDb,
  });

  final String label;
  final double grDb;

  @override
  Widget build(BuildContext context) {
    final mag = (-grDb).clamp(0.0, 24.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${grDb.toStringAsFixed(2)} dB',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: mag > 0.2 ? AppColors.warning : AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: mag / 24.0,
            minHeight: 7,
            backgroundColor: AppColors.backgroundBlack,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.warning),
          ),
        ),
      ],
    );
  }
}

class StereoCorrelationBar extends StatelessWidget {
  const StereoCorrelationBar({
    super.key,
    required this.correlation,
  });

  final double correlation;

  @override
  Widget build(BuildContext context) {
    final clamped = correlation.clamp(-1.0, 1.0);
    final good = clamped >= 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Stereo Phase Correlation',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${clamped >= 0 ? '+' : ''}${clamped.toStringAsFixed(2)} (${good ? 'Mono Safe' : 'Phase Risk'})',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: good ? AppColors.success : AppColors.error,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (_, constraints) {
            final center = constraints.maxWidth * 0.5;
            final markerX = ((clamped + 1.0) * 0.5) * constraints.maxWidth;
            return Container(
              height: 10,
              decoration: BoxDecoration(
                color: AppColors.backgroundBlack,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.chipBorder),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: center - 0.5,
                    top: 0,
                    bottom: 0,
                    width: 1,
                    child: Container(color: AppColors.textMuted),
                  ),
                  Positioned(
                    left: math.min(center, markerX),
                    width: (markerX - center).abs().clamp(3.0, constraints.maxWidth),
                    top: 1,
                    bottom: 1,
                    child: Container(
                      decoration: BoxDecoration(
                        color: good ? AppColors.success : AppColors.error,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
