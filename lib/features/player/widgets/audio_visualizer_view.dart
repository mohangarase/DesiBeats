import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../dsp/models/dsp_models.dart';

enum AudioVisualizerStyle {
  circularHalo('Halo', Icons.blur_circular_rounded),
  spectrumBars('Bars', Icons.equalizer_rounded),
  mirrorWave('Wave', Icons.graphic_eq_rounded),
  stereoOrbit('Orbit', Icons.track_changes_rounded),
  bassMatrix('Matrix', Icons.grid_view_rounded);

  const AudioVisualizerStyle(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AudioVisualizerView extends StatefulWidget {
  const AudioVisualizerView({
    super.key,
    required this.telemetryListenable,
    required this.style,
    required this.onStyleChanged,
    required this.isPlaying,
    required this.size,
    this.artworkPath,
  });

  final ValueListenable<DspTelemetrySnapshot> telemetryListenable;
  final AudioVisualizerStyle style;
  final ValueChanged<AudioVisualizerStyle> onStyleChanged;
  final bool isPlaying;
  final double size;
  final String? artworkPath;

  @override
  State<AudioVisualizerView> createState() => _AudioVisualizerViewState();
}

class _AudioVisualizerViewState extends State<AudioVisualizerView>
    with SingleTickerProviderStateMixin {
  static const int _binCount = 64;

  late final Ticker _ticker;
  final List<double> _smoothedBins = List<double>.filled(_binCount, 0.0);
  final List<double> _targetBins = List<double>.filled(_binCount, 0.0);
  final List<double> _peakCaps = List<double>.filled(_binCount, 0.0);

  double _bassEnergy = 0.0;
  double _midEnergy = 0.0;
  double _highEnergy = 0.0;
  double _peakL = 0.0;
  double _peakR = 0.0;
  double _truePeakDb = -90.0;
  double _correlation = 1.0;
  double _orbitPhase = 0.0;
  bool _hasEnergy = false;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.telemetryListenable.addListener(_onTelemetryUpdate);
    _ingestSnapshot(widget.telemetryListenable.value);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant AudioVisualizerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.telemetryListenable != widget.telemetryListenable) {
      oldWidget.telemetryListenable.removeListener(_onTelemetryUpdate);
      widget.telemetryListenable.addListener(_onTelemetryUpdate);
      _ingestSnapshot(widget.telemetryListenable.value);
    }
    _syncTicker();
  }

  @override
  void dispose() {
    widget.telemetryListenable.removeListener(_onTelemetryUpdate);
    _ticker.dispose();
    super.dispose();
  }

  void _onTelemetryUpdate() {
    _ingestSnapshot(widget.telemetryListenable.value);
    _syncTicker();
  }

  void _ingestSnapshot(DspTelemetrySnapshot snap) {
    final spec = snap.outputSpectrum;
    var activeSignal = false;
    if (widget.isPlaying && spec.isNotEmpty) {
      for (var i = 0; i < _binCount; i++) {
        final db = i < spec.length ? spec[i] : -90.0;
        // Map real C++ FFT magnitude [-74 dB .. -2 dB] into [0.0 .. 1.0]
        final norm = ((db + 74.0) / 72.0).clamp(0.0, 1.0);
        // Gentle perceptual weighting so highs remain crisp against sub-bass
        final weighted = math.pow(norm, 0.85).toDouble();
        _targetBins[i] = weighted;
        if (weighted > 0.008) activeSignal = true;
      }
    } else {
      for (var i = 0; i < _binCount; i++) {
        _targetBins[i] = 0.0;
      }
    }

    _truePeakDb = snap.truePeakDb;
    _correlation = snap.stereoCorrelation.clamp(-1.0, 1.0);
    if (widget.isPlaying) {
      final pL = snap.outputPeakL.clamp(0.0, 1.2);
      final pR = snap.outputPeakR.clamp(0.0, 1.2);
      if (pL > 0.004 || pR > 0.004) activeSignal = true;
    }

    if (activeSignal) {
      _hasEnergy = true;
    }
  }

  void _syncTicker() {
    final shouldRun = widget.isPlaying || _hasEnergy;
    if (shouldRun && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.004, 0.05);
    _lastTick = elapsed;

    final attackAlpha = 1.0 - math.exp(-dt * 28.0);
    final decayAlpha = 1.0 - math.exp(-dt * 8.5);
    final capDecay = dt * 0.42;

    var maxRemaining = 0.0;
    var bassSum = 0.0;
    var midSum = 0.0;
    var highSum = 0.0;

    for (var i = 0; i < _binCount; i++) {
      final target = _targetBins[i];
      final current = _smoothedBins[i];
      final next = target >= current
          ? current + (target - current) * attackAlpha
          : current + (target - current) * decayAlpha;
      _smoothedBins[i] = next < 0.002 ? 0.0 : next;

      if (_smoothedBins[i] >= _peakCaps[i]) {
        _peakCaps[i] = _smoothedBins[i];
      } else {
        _peakCaps[i] = math.max(0.0, _peakCaps[i] - capDecay);
      }

      if (_smoothedBins[i] > maxRemaining) maxRemaining = _smoothedBins[i];
      if (_peakCaps[i] > maxRemaining) maxRemaining = _peakCaps[i];

      if (i < 12) {
        bassSum += _smoothedBins[i];
      } else if (i < 38) {
        midSum += _smoothedBins[i];
      } else {
        highSum += _smoothedBins[i];
      }
    }

    final snap = widget.telemetryListenable.value;
    final targetL = widget.isPlaying ? snap.outputPeakL.clamp(0.0, 1.0) : 0.0;
    final targetR = widget.isPlaying ? snap.outputPeakR.clamp(0.0, 1.0) : 0.0;
    _peakL += (targetL - _peakL) * attackAlpha;
    _peakR += (targetR - _peakR) * attackAlpha;
    if (_peakL < 0.002) _peakL = 0.0;
    if (_peakR < 0.002) _peakR = 0.0;
    maxRemaining = math.max(maxRemaining, math.max(_peakL, _peakR));

    _bassEnergy = (bassSum / 12.0).clamp(0.0, 1.0);
    _midEnergy = (midSum / 26.0).clamp(0.0, 1.0);
    _highEnergy = (highSum / 26.0).clamp(0.0, 1.0);

    // Subtle angular advance strictly proportional to live audio energy
    if (widget.isPlaying && maxRemaining > 0.01) {
      _orbitPhase += dt * (0.45 + _bassEnergy * 1.65 + _midEnergy * 0.9);
      if (_orbitPhase > math.pi * 200) {
        _orbitPhase -= math.pi * 200;
      }
    }

    _hasEnergy = maxRemaining > 0.003;
    if (!_hasEnergy && !widget.isPlaying) {
      _ticker.stop();
    }

    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final frameSize = widget.size;
    final activeLive = widget.isPlaying && _hasEnergy;

    return Container(
      width: frameSize,
      height: frameSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.95,
          colors: [
            AppColors.steelBlue.withValues(alpha: 0.24 + _bassEnergy * 0.24),
            AppColors.oxfordBlue.withValues(alpha: 0.92),
            AppColors.midnightNavy,
          ],
        ),
        border: Border.all(
          color: Color.lerp(
            AppColors.chipBorder,
            AppColors.accentBright,
            0.2 + _bassEnergy * 0.55,
          )!,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.midnightNavy.withValues(alpha: 0.85),
            blurRadius: 34,
            offset: const Offset(0, 18),
          ),
          if (activeLive)
            BoxShadow(
              color: AppColors.accentBright.withValues(
                alpha: 0.10 + _bassEnergy * 0.26,
              ),
              blurRadius: 28 + _bassEnergy * 24,
              spreadRadius: 1,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Stack(
          children: [
            // Real-time DSP Spectrum Painter
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 34, 12, 54),
                child: CustomPaint(
                  painter: _AudioVisualizerPainter(
                    style: widget.style,
                    bins: _smoothedBins,
                    peakCaps: _peakCaps,
                    bassEnergy: _bassEnergy,
                    midEnergy: _midEnergy,
                    highEnergy: _highEnergy,
                    peakL: _peakL,
                    peakR: _peakR,
                    phase: _orbitPhase,
                    correlation: _correlation,
                  ),
                ),
              ),
            ),

            // Optional floating center art disc for Halo & Orbit modes
            if (widget.style == AudioVisualizerStyle.circularHalo ||
                widget.style == AudioVisualizerStyle.stereoOrbit)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 34, 12, 54),
                  child: Center(
                    child: Transform.scale(
                      scale: 1.0 + _bassEnergy * 0.11,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.accentBright.withValues(
                              alpha: 0.35 + _bassEnergy * 0.55,
                            ),
                            width: 1.6,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accentBright.withValues(
                                alpha: 0.18 + _bassEnergy * 0.35,
                              ),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: ArtworkImage(
                            imageUrl: widget.artworkPath,
                            size: frameSize * 0.25,
                            borderRadius: frameSize * 0.15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Top telemetry bar
            Positioned(
              top: 10,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.midnightNavy.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: activeLive
                            ? AppColors.accentBright.withValues(alpha: 0.65)
                            : AppColors.chipBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: activeLive
                                ? AppColors.accentBright
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          activeLive ? 'LIVE DSP FFT' : 'STANDBY',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: AppColors.accentSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (_truePeakDb > -80.0 && widget.isPlaying)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.midnightNavy.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.chipBorder),
                      ),
                      child: Text(
                        '${_truePeakDb.toStringAsFixed(1)} dBTP',
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Bottom style picker strip
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.midnightNavy.withValues(alpha: 0.80),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.steelBlue.withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: AudioVisualizerStyle.values.map((st) {
                    final selected = st == widget.style;
                    return Expanded(
                      child: GestureDetector(
                        key: ValueKey('viz_style_${st.name}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onStyleChanged(st),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.steelAccent.withValues(alpha: 0.9)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(18),
                            border: selected
                                ? Border.all(
                                    color: AppColors.accentBright.withValues(
                                      alpha: 0.65,
                                    ),
                                  )
                                : null,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                st.icon,
                                size: 13,
                                color: selected
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary,
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  st.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioVisualizerPainter extends CustomPainter {
  const _AudioVisualizerPainter({
    required this.style,
    required this.bins,
    required this.peakCaps,
    required this.bassEnergy,
    required this.midEnergy,
    required this.highEnergy,
    required this.peakL,
    required this.peakR,
    required this.phase,
    required this.correlation,
  });

  final AudioVisualizerStyle style;
  final List<double> bins;
  final List<double> peakCaps;
  final double bassEnergy;
  final double midEnergy;
  final double highEnergy;
  final double peakL;
  final double peakR;
  final double phase;
  final double correlation;

  @override
  void paint(Canvas canvas, Size size) {
    switch (style) {
      case AudioVisualizerStyle.circularHalo:
        _paintCircularHalo(canvas, size);
      case AudioVisualizerStyle.spectrumBars:
        _paintSpectrumBars(canvas, size);
      case AudioVisualizerStyle.mirrorWave:
        _paintMirrorWave(canvas, size);
      case AudioVisualizerStyle.stereoOrbit:
        _paintStereoOrbit(canvas, size);
      case AudioVisualizerStyle.bassMatrix:
        _paintBassMatrix(canvas, size);
    }
  }

  void _paintCircularHalo(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final minDim = math.min(size.width, size.height);
    final baseRadius = minDim * 0.27 + bassEnergy * (minDim * 0.045);
    final maxSpike = minDim * 0.21;

    // Outer ambient ring pulsing with stereo L/R average
    final stereoAvg = ((peakL + peakR) * 0.5).clamp(0.0, 1.0);
    final haloPaint = Paint()
      ..color = AppColors.accentBright.withValues(alpha: 0.16 + stereoAvg * 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 + bassEnergy * 3.0;
    canvas.drawCircle(
      center,
      baseRadius + maxSpike * (0.35 + bassEnergy * 0.4),
      haloPaint,
    );

    // 64 radial spikes (mirrored symmetric 32+32 for balanced beauty)
    final barPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (minDim / 64.0).clamp(2.2, 4.2);

    final glowPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (minDim / 44.0).clamp(4.0, 7.0)
      ..color = AppColors.accentBright.withValues(alpha: 0.22);

    final innerOutline = Path();
    const spokeCount = 64;
    for (var i = 0; i < spokeCount; i++) {
      final symIdx = i < 32 ? i : (63 - i);
      final binIdx = (symIdx * 2).clamp(0, bins.length - 1);
      final mag = (bins[binIdx] * 0.72 + bins[(binIdx + 1).clamp(0, 63)] * 0.28)
          .clamp(0.0, 1.0);
      final angle = -math.pi * 0.5 + (i / spokeCount) * math.pi * 2.0 + phase * 0.15;
      final rIn = baseRadius + 4.0;
      final rOut = rIn + 4.0 + mag * maxSpike;

      final p1 = Offset(
        center.dx + math.cos(angle) * rIn,
        center.dy + math.sin(angle) * rIn,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * rOut,
        center.dy + math.sin(angle) * rOut,
      );

      barPaint.color = Color.lerp(
        AppColors.steelAccent,
        AppColors.accentSoft,
        (0.25 + mag * 0.75).clamp(0.0, 1.0),
      )!;

      if (mag > 0.15) {
        canvas.drawLine(p1, p2, glowPaint);
      }
      canvas.drawLine(p1, p2, barPaint);

      final waveR = rIn + 2.0 + mag * maxSpike * 0.45;
      final wp = Offset(
        center.dx + math.cos(angle) * waveR,
        center.dy + math.sin(angle) * waveR,
      );
      if (i == 0) {
        innerOutline.moveTo(wp.dx, wp.dy);
      } else {
        innerOutline.lineTo(wp.dx, wp.dy);
      }
    }
    innerOutline.close();
    canvas.drawPath(
      innerOutline,
      Paint()
        ..color = AppColors.accentBright.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  void _paintSpectrumBars(Canvas canvas, Size size) {
    const barCount = 32;
    final baselineY = size.height * 0.76;
    final maxBarHeight = size.height * 0.66;
    final slotWidth = size.width / barCount;
    final barWidth = (slotWidth * 0.64).clamp(3.0, 10.0);

    // Subtle horizontal grid lines
    final gridPaint = Paint()
      ..color = AppColors.steelBlue.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (final frac in const [0.25, 0.5, 0.75]) {
      final y = baselineY - maxBarHeight * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      Paint()
        ..color = AppColors.accentBright.withValues(alpha: 0.45)
        ..strokeWidth = 1.2,
    );

    final capPaint = Paint()
      ..color = AppColors.accentSoft
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.0;

    for (var i = 0; i < barCount; i++) {
      final idxA = i * 2;
      final idxB = math.min(63, idxA + 1);
      final mag = ((bins[idxA] + bins[idxB]) * 0.5).clamp(0.0, 1.0);
      final peak = ((peakCaps[idxA] + peakCaps[idxB]) * 0.5).clamp(0.0, 1.0);

      final barH = math.max(3.0, mag * maxBarHeight);
      final x = i * slotWidth + (slotWidth - barWidth) * 0.5;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, baselineY - barH, barWidth, barH),
        const Radius.circular(3),
      );

      final barPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            AppColors.steelAccent,
            AppColors.accentBright,
            AppColors.accentSoft,
          ],
        ).createShader(rect.outerRect);
      canvas.drawRRect(rect, barPaint);

      // Subtle downward glass reflection
      final reflH = barH * 0.28;
      final reflRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, baselineY + 2, barWidth, reflH),
        const Radius.circular(2),
      );
      canvas.drawRRect(
        reflRect,
        Paint()
          ..color = AppColors.accentBright.withValues(alpha: 0.10 + mag * 0.14),
      );

      // Floating peak cap
      final capY = baselineY - math.max(4.0, peak * maxBarHeight) - 3.0;
      canvas.drawLine(
        Offset(x, capY),
        Offset(x + barWidth, capY),
        capPaint,
      );
    }
  }

  void _paintMirrorWave(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final maxAmp = size.height * 0.42;
    const sampleCount = 48;

    // Baseline axis
    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = AppColors.steelBlue.withValues(alpha: 0.5)
        ..strokeWidth = 1.0,
    );

    final topPath = Path()..moveTo(0, midY);
    final bottomPath = Path()..moveTo(0, midY);
    final innerTop = Path()..moveTo(0, midY);
    final innerBottom = Path()..moveTo(0, midY);

    final stepX = size.width / (sampleCount - 1);
    for (var i = 0; i < sampleCount; i++) {
      final t = i / (sampleCount - 1);
      // Mirror symmetric bass-center mountain profile using real bins
      final sym = (t <= 0.5 ? (0.5 - t) * 2.0 : (t - 0.5) * 2.0);
      final binIdx = (sym * (bins.length - 1)).round().clamp(0, bins.length - 1);
      final mag = bins[binIdx];
      final yOff = 2.0 + mag * maxAmp;
      final x = i * stepX;

      if (i == 0) {
        topPath.lineTo(x, midY - yOff);
        bottomPath.lineTo(x, midY + yOff);
        innerTop.lineTo(x, midY - yOff * 0.52);
        innerBottom.lineTo(x, midY + yOff * 0.52);
      } else {
        final prevT = (i - 1) / (sampleCount - 1);
        final prevSym =
            (prevT <= 0.5 ? (0.5 - prevT) * 2.0 : (prevT - 0.5) * 2.0);
        final prevIdx =
            (prevSym * (bins.length - 1)).round().clamp(0, bins.length - 1);
        final prevOff = 2.0 + bins[prevIdx] * maxAmp;
        final prevX = (i - 1) * stepX;
        final cx = (prevX + x) * 0.5;

        topPath.cubicTo(cx, midY - prevOff, cx, midY - yOff, x, midY - yOff);
        bottomPath.cubicTo(cx, midY + prevOff, cx, midY + yOff, x, midY + yOff);
        innerTop.cubicTo(
          cx,
          midY - prevOff * 0.52,
          cx,
          midY - yOff * 0.52,
          x,
          midY - yOff * 0.52,
        );
        innerBottom.cubicTo(
          cx,
          midY + prevOff * 0.52,
          cx,
          midY + yOff * 0.52,
          x,
          midY + yOff * 0.52,
        );
      }
    }

    final fillArea = Path()
      ..addPath(topPath, Offset.zero)
      ..lineTo(size.width, midY);
    for (var i = sampleCount - 1; i >= 0; i--) {
      final t = i / (sampleCount - 1);
      final sym = (t <= 0.5 ? (0.5 - t) * 2.0 : (t - 0.5) * 2.0);
      final binIdx = (sym * (bins.length - 1)).round().clamp(0, bins.length - 1);
      fillArea.lineTo(i * stepX, midY + 2.0 + bins[binIdx] * maxAmp);
    }
    fillArea.close();

    canvas.drawPath(
      fillArea,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.accentBright.withValues(alpha: 0.34),
            AppColors.steelAccent.withValues(alpha: 0.08),
            AppColors.accentBright.withValues(alpha: 0.34),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    final strokePaint = Paint()
      ..color = AppColors.accentSoft
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1;
    canvas.drawPath(topPath, strokePaint);
    canvas.drawPath(bottomPath, strokePaint);

    final innerPaint = Paint()
      ..color = AppColors.accentBright.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(innerTop, innerPaint);
    canvas.drawPath(innerBottom, innerPaint);
  }

  void _paintStereoOrbit(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final maxR = math.min(size.width, size.height) * 0.45;

    final bands = [
      (radius: maxR * 0.48, energy: bassEnergy, speed: 1.0, dots: 8),
      (radius: maxR * 0.72, energy: midEnergy, speed: -1.4, dots: 12),
      (radius: maxR * 0.94, energy: highEnergy, speed: 2.1, dots: 16),
    ];

    for (final b in bands) {
      final r = b.radius * (0.94 + b.energy * 0.14);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = AppColors.accentBright.withValues(alpha: 0.16 + b.energy * 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 + b.energy * 2.2,
      );

      for (var d = 0; d < b.dots; d++) {
        final angle = phase * b.speed + (d / b.dots) * math.pi * 2.0;
        final binIdx = ((d * 63) ~/ b.dots).clamp(0, 63);
        final dotMag = bins[binIdx];
        final dotR = 2.0 + dotMag * 4.5;
        final pos = Offset(
          center.dx + math.cos(angle) * r,
          center.dy + math.sin(angle) * r,
        );
        canvas.drawCircle(
          pos,
          dotR,
          Paint()
            ..color = Color.lerp(
              AppColors.steelAccent,
              AppColors.accentSoft,
              (0.3 + dotMag * 0.7).clamp(0.0, 1.0),
            )!,
        );
      }
    }

    // Left / Right stereo balance arcs
    final lSweep = math.pi * (0.15 + peakL * 0.72);
    final rSweep = math.pi * (0.15 + peakR * 0.72);
    final arcRect = Rect.fromCircle(center: center, radius: maxR * 0.59);
    final arcPaint = Paint()
      ..color = AppColors.accentSoft.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    canvas.drawArc(arcRect, math.pi - lSweep * 0.5, lSweep, false, arcPaint);
    canvas.drawArc(arcRect, -rSweep * 0.5, rSweep, false, arcPaint);

    // Subtle correlation dot indicator at top center
    final corrX = center.dx + (1.0 - correlation) * 14.0 * ((peakL - peakR) >= 0 ? -1 : 1);
    canvas.drawCircle(
      Offset(corrX, center.dy - maxR * 0.96),
      2.6,
      Paint()..color = AppColors.accentSoft.withValues(alpha: 0.7),
    );
  }

  void _paintBassMatrix(Canvas canvas, Size size) {
    const cols = 16;
    const rows = 12;
    const gapX = 5.0;
    const gapY = 4.0;

    final cellW = (size.width - gapX * (cols - 1)) / cols;
    final cellH = (size.height - gapY * (rows - 1)) / rows;

    for (var c = 0; c < cols; c++) {
      final baseIdx = c * 4;
      final mag = ((bins[baseIdx] +
                  bins[baseIdx + 1] +
                  bins[baseIdx + 2] +
                  bins[baseIdx + 3]) *
              0.25)
          .clamp(0.0, 1.0);
      final litRows = (mag * rows).round().clamp(0, rows);
      final peakRow = (peakCaps[baseIdx] * rows).round().clamp(0, rows - 1);

      for (var r = 0; r < rows; r++) {
        final rowFromBottom = rows - 1 - r;
        final isLit = rowFromBottom < litRows;
        final isPeak = rowFromBottom == peakRow && mag > 0.04;

        final x = c * (cellW + gapX);
        final y = r * (cellH + gapY);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, cellW, cellH),
          const Radius.circular(3),
        );

        Color cellColor;
        if (isPeak) {
          cellColor = AppColors.accentSoft;
        } else if (isLit) {
          final heightRatio = rowFromBottom / (rows - 1);
          cellColor = Color.lerp(
            AppColors.steelAccent,
            AppColors.accentBright,
            heightRatio,
          )!;
        } else {
          cellColor = AppColors.steelBlue.withValues(alpha: 0.16);
        }

        canvas.drawRRect(rect, Paint()..color = cellColor);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AudioVisualizerPainter oldDelegate) => true;
}
