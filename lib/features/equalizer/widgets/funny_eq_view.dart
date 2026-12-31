import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../dsp/models/dsp_presets.dart';

enum FunnyEqStyle {
  crazyDance(
    'Crazy Dance',
    Icons.directions_run_rounded,
    'Chipmunk +4.5 st • 1.12x Speed • Punch Bounce',
    1.12,
  ),
  funnyMonster(
    'Funny Monster',
    Icons.bug_report_rounded,
    'Giant Monster -6.5 st • 0.84x Speed • Cave Growl',
    0.84,
  ),
  dancingDj(
    'Dancing DJ',
    Icons.headphones_rounded,
    'DJ Tape Warble +2.5 st • 1.18x Speed • Club Bass',
    1.18,
  ),
  cartoonWave(
    'Cartoon Wave',
    Icons.waves_rounded,
    'Drunk Wobble +3.0 st • 85% Pitch Wave • Stereo Swirl',
    1.00,
  ),
  madBass(
    'Mad Bass',
    Icons.bolt_rounded,
    'Slow-Mo Beast -4.5 st • 0.88x Speed • Heavy Sub',
    0.88,
  ),
  discoParty(
    'Disco Party',
    Icons.nightlife_rounded,
    'Helium Chipmunk +6.5 st • 1.22x Speed • Disco Sparkle',
    1.22,
  ),
  comedyMode(
    'Comedy Mode',
    Icons.theater_comedy_rounded,
    'Alien Robot +5.5 st • 58% RingMod • Bouncy Echo',
    1.15,
  );

  const FunnyEqStyle(
    this.label,
    this.icon,
    this.audioSummary,
    this.recommendedSpeed,
  );

  final String label;
  final IconData icon;
  final String audioSummary;
  final double recommendedSpeed;

  /// Builds a real C++ DSP configuration (EQ + Bass/Reverb/Stereo + real-time
  /// Pitch Shift, Wobble LFO, Robot RingMod, Cartoon Slapback Echo).
  DspConfiguration applyAudioProfile(DspConfiguration base) {
    switch (this) {
      case FunnyEqStyle.crazyDance:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -3.5,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            4.5, 5.5, 3.5, 0.5, -1.5, 0.0, 2.0, 3.5, 4.5, 3.5,
          ]),
          bassEnabled: true,
          subBassDb: 4.5,
          ultraBassDb: 2.5,
          extraBassDb: 2.5,
          punchBassIntensity: 0.65,
          bassMonoEnabled: true,
          harmonicBassEnabled: false,
          vocalEnabled: false,
          trebleEnabled: true,
          trebleEnhanceDb: 3.0,
          highFreqDetail: 0.25,
          exciterEnabled: false,
          stereoEnabled: true,
          stereoWidth: 1.25,
          virtualSurround: 0.15,
          reverbEnabled: false,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: 4.5,
          funnyWobbleAmount: 0.15,
          funnyWobbleRateHz: 5.5,
          funnyRobotAmount: 0.0,
          funnyEchoAmount: 0.22,
        );

      case FunnyEqStyle.funnyMonster:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -4.8,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            7.0, 6.5, 4.0, 2.5, 1.5, -2.5, -3.5, -1.5, 1.0, 0.0,
          ]),
          bassEnabled: true,
          subBassDb: 6.5,
          ultraBassDb: 5.0,
          extraBassDb: 3.0,
          punchBassIntensity: 0.55,
          bassMonoEnabled: true,
          harmonicBassEnabled: true,
          harmonicIntensity: 0.45,
          subHarmonicAmount: 0.42,
          vocalEnabled: false,
          trebleEnabled: false,
          exciterEnabled: false,
          stereoEnabled: true,
          stereoWidth: 1.15,
          reverbEnabled: true,
          reverbRoomSize: 0.48,
          reverbDecay: 0.55,
          reverbWetDry: 0.16,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: -6.5,
          funnyWobbleAmount: 0.25,
          funnyWobbleRateHz: 3.5,
          funnyRobotAmount: 0.0,
          funnyEchoAmount: 0.35,
        );

      case FunnyEqStyle.dancingDj:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -4.5,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            5.5, 6.5, 4.5, 1.0, -1.0, 1.0, 2.5, 4.0, 5.0, 4.0,
          ]),
          bassEnabled: true,
          subBassDb: 5.5,
          ultraBassDb: 4.5,
          extraBassDb: 3.5,
          punchBassIntensity: 0.72,
          bassMonoEnabled: true,
          harmonicBassEnabled: true,
          harmonicIntensity: 0.35,
          subHarmonicAmount: 0.18,
          vocalEnabled: true,
          vocalEnhanceAmount: 0.38,
          vocalClarityAmount: 0.35,
          trebleEnabled: true,
          trebleEnhanceDb: 3.2,
          highFreqDetail: 0.30,
          exciterEnabled: false,
          stereoEnabled: true,
          stereoWidth: 1.22,
          virtualSurround: 0.18,
          reverbEnabled: false,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: 2.5,
          funnyWobbleAmount: 0.40,
          funnyWobbleRateHz: 6.5,
          funnyRobotAmount: 0.0,
          funnyEchoAmount: 0.25,
        );

      case FunnyEqStyle.cartoonWave:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -3.2,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            1.5, 2.5, 1.0, 3.5, 4.5, 3.0, 4.0, 3.5, 2.5, 1.5,
          ]),
          bassEnabled: true,
          subBassDb: 2.5,
          ultraBassDb: 1.5,
          extraBassDb: 1.5,
          punchBassIntensity: 0.45,
          bassMonoEnabled: true,
          harmonicBassEnabled: false,
          vocalEnabled: true,
          vocalEnhanceAmount: 0.50,
          vocalClarityAmount: 0.45,
          trebleEnabled: true,
          trebleEnhanceDb: 2.5,
          highFreqDetail: 0.25,
          exciterEnabled: false,
          stereoEnabled: true,
          stereoWidth: 1.42,
          virtualSurround: 0.28,
          reverbEnabled: true,
          reverbRoomSize: 0.28,
          reverbDecay: 0.32,
          reverbWetDry: 0.12,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: 3.0,
          funnyWobbleAmount: 0.85,
          funnyWobbleRateHz: 5.0,
          funnyRobotAmount: 0.0,
          funnyEchoAmount: 0.30,
        );

      case FunnyEqStyle.madBass:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -5.5,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            8.0, 7.5, 5.5, 1.5, -2.0, -1.5, 0.5, 2.0, 3.0, 2.0,
          ]),
          bassEnabled: true,
          subBassDb: 8.0,
          ultraBassDb: 6.0,
          extraBassDb: 4.5,
          punchBassIntensity: 0.85,
          bassCompressorAmount: 0.65,
          bassMonoEnabled: true,
          harmonicBassEnabled: true,
          harmonicIntensity: 0.45,
          subHarmonicAmount: 0.25,
          vocalEnabled: false,
          trebleEnabled: true,
          trebleEnhanceDb: 1.8,
          highFreqDetail: 0.15,
          exciterEnabled: false,
          stereoEnabled: false,
          reverbEnabled: false,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: -4.5,
          funnyWobbleAmount: 0.12,
          funnyWobbleRateHz: 4.0,
          funnyRobotAmount: 0.0,
          funnyEchoAmount: 0.18,
        );

      case FunnyEqStyle.discoParty:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -3.8,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            3.5, 5.0, 3.0, -0.5, 0.0, 1.5, 3.0, 4.5, 6.0, 5.0,
          ]),
          bassEnabled: true,
          subBassDb: 3.5,
          ultraBassDb: 2.5,
          extraBassDb: 2.0,
          punchBassIntensity: 0.60,
          bassMonoEnabled: true,
          harmonicBassEnabled: false,
          vocalEnabled: false,
          trebleEnabled: true,
          trebleEnhanceDb: 4.2,
          highFreqDetail: 0.35,
          exciterEnabled: true,
          exciterIntensity: 0.35,
          stereoEnabled: true,
          stereoWidth: 1.32,
          virtualSurround: 0.22,
          reverbEnabled: true,
          reverbRoomSize: 0.36,
          reverbDecay: 0.38,
          reverbWetDry: 0.14,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: 6.5,
          funnyWobbleAmount: 0.18,
          funnyWobbleRateHz: 6.0,
          funnyRobotAmount: 0.18,
          funnyEchoAmount: 0.30,
        );

      case FunnyEqStyle.comedyMode:
        return base.copyWith(
          globalBypass: false,
          gainStagingEnabled: true,
          inputGainDb: 0.0,
          preampDb: -4.0,
          graphicEqEnabled: true,
          graphicMode: DspGraphicMode.band10,
          graphicBandGainsDb: expandGraphic10To31(const [
            4.0, -2.0, 3.5, 1.0, 4.0, 5.5, 4.0, 2.0, 5.5, 6.0,
          ]),
          bassEnabled: true,
          subBassDb: 4.0,
          ultraBassDb: 1.0,
          extraBassDb: 2.5,
          punchBassIntensity: 0.70,
          bassMonoEnabled: true,
          harmonicBassEnabled: false,
          vocalEnabled: true,
          vocalEnhanceAmount: 0.65,
          vocalClarityAmount: 0.55,
          trebleEnabled: true,
          trebleEnhanceDb: 4.0,
          highFreqDetail: 0.38,
          exciterEnabled: true,
          exciterIntensity: 0.28,
          stereoEnabled: true,
          stereoWidth: 1.28,
          virtualSurround: 0.20,
          reverbEnabled: true,
          reverbRoomSize: 0.22,
          reverbDecay: 0.24,
          reverbWetDry: 0.11,
          limiterEnabled: true,
          limiterCeilingDb: -0.8,
          funnyFxEnabled: true,
          funnyPitchSemitones: 5.5,
          funnyWobbleAmount: 0.45,
          funnyWobbleRateHz: 7.0,
          funnyRobotAmount: 0.58,
          funnyEchoAmount: 0.45,
        );
    }
  }
}

/// Real-time 10-band Funny & Crazy Character Equalizer driven strictly by live
/// DSP FFT spectrum and peak telemetry at up to 60 FPS, supporting Dark & Light themes.
class FunnyEqView extends StatefulWidget {
  const FunnyEqView({
    super.key,
    required this.telemetryListenable,
    required this.bandGainsDb,
    required this.style,
    required this.onStyleChanged,
    this.bypassed = false,
    this.height = 250,
  });

  final ValueListenable<DspTelemetrySnapshot> telemetryListenable;
  final List<double> bandGainsDb;
  final FunnyEqStyle style;
  final ValueChanged<FunnyEqStyle> onStyleChanged;
  final bool bypassed;
  final double height;

  @override
  State<FunnyEqView> createState() => _FunnyEqViewState();
}

class _FunnyEqViewState extends State<FunnyEqView>
    with SingleTickerProviderStateMixin {
  static const int _barCount = 10;
  static const List<String> _bandLabels = [
    '31',
    '63',
    '125',
    '250',
    '500',
    '1k',
    '2k',
    '4k',
    '8k',
    '16k',
  ];

  // Logarithmically spaced FFT bin ranges mapping 64 linear bins into 10 EQ character bars
  static const List<(int start, int end)> _fftRanges = [
    (0, 2), // 31 Hz
    (2, 4), // 63 Hz
    (4, 7), // 125 Hz
    (7, 11), // 250 Hz
    (11, 17), // 500 Hz
    (17, 24), // 1 kHz
    (24, 33), // 2 kHz
    (33, 43), // 4 kHz
    (43, 53), // 8 kHz
    (53, 64), // 16 kHz
  ];

  static const List<String> _dropCaptions = [
    'BASS DROP!',
    'TOING!!',
    'WOBBLE TIME!',
    'BARS GONE WILD!',
    'OH TERI!',
    'SHAKALAKA!',
  ];

  late final Ticker _ticker;

  // Pre-allocated typed buffers -> zero GC churn at 60 FPS
  final Float64List _targetBars = Float64List(_barCount);
  final Float64List _bars = Float64List(_barCount);
  final Float64List _barJumpY = Float64List(_barCount);
  final Float64List _barJumpVel = Float64List(_barCount);
  final Float64List _barSquash = Float64List(_barCount);
  final Float64List _peakCaps = Float64List(_barCount);

  double _bassEnergy = 0.0;
  double _midEnergy = 0.0;
  double _trebleEnergy = 0.0;
  double _prevBass = 0.0;
  double _bassBaseline = 0.12;
  double _dropIntensity = 0.0;
  double _phase = 0.0;
  double _elapsedSec = 0.0;
  double _lastDropSec = -3.0;
  int _dropCounter = 0;
  int _frameRevision = 0;
  String _activeDropCaption = '';
  bool _hasEnergy = false;
  Duration _lastTick = Duration.zero;
  Brightness? _previewBrightnessOverride;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.telemetryListenable.addListener(_onTelemetry);
    _ingestTelemetry(widget.telemetryListenable.value);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant FunnyEqView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.telemetryListenable != widget.telemetryListenable) {
      oldWidget.telemetryListenable.removeListener(_onTelemetry);
      widget.telemetryListenable.addListener(_onTelemetry);
      _ingestTelemetry(widget.telemetryListenable.value);
    }
    _syncTicker();
  }

  @override
  void dispose() {
    widget.telemetryListenable.removeListener(_onTelemetry);
    _ticker.dispose();
    super.dispose();
  }

  void _onTelemetry() {
    _ingestTelemetry(widget.telemetryListenable.value);
    _syncTicker();
  }

  void _ingestTelemetry(DspTelemetrySnapshot snap) {
    if (widget.bypassed) {
      for (var i = 0; i < _barCount; i++) {
        _targetBars[i] = 0.0;
      }
      return;
    }

    final spec = snap.outputSpectrum;
    var activeSignal = false;
    if (spec.isNotEmpty) {
      for (var b = 0; b < _barCount; b++) {
        final (start, end) = _fftRanges[b];
        var sum = 0.0;
        var count = 0;
        for (var k = start; k < end && k < spec.length; k++) {
          final norm = ((spec[k] + 74.0) / 72.0).clamp(0.0, 1.0);
          sum += norm;
          count++;
        }
        final avg = count > 0 ? (sum / count) : 0.0;
        final weighted = math.pow(avg, 0.85).toDouble();
        _targetBars[b] = weighted;
        if (weighted > 0.008) activeSignal = true;
      }
    } else {
      for (var b = 0; b < _barCount; b++) {
        _targetBars[b] = 0.0;
      }
    }

    if (snap.outputPeakL > 0.005 || snap.outputPeakR > 0.005) {
      activeSignal = true;
    }
    if (activeSignal) {
      _hasEnergy = true;
    }
    _frameRevision += 1;
  }

  void _syncTicker() {
    final active = _hasEnergy || _dropIntensity > 0.01;
    if (active && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.004, 0.04);
    _lastTick = elapsed;
    _elapsedSec += dt;

    final attack = 1.0 - math.exp(-dt * 32.0);
    final decay = 1.0 - math.exp(-dt * 9.0);
    final capDecay = dt * 0.45;

    var bassSum = 0.0;
    var midSum = 0.0;
    var trebleSum = 0.0;
    var maxVal = 0.0;

    for (var i = 0; i < _barCount; i++) {
      final target = _targetBars[i];
      final cur = _bars[i];
      final next = target >= cur
          ? cur + (target - cur) * attack
          : cur + (target - cur) * decay;
      _bars[i] = next < 0.002 ? 0.0 : next;

      if (_bars[i] >= _peakCaps[i]) {
        _peakCaps[i] = _bars[i];
      } else {
        _peakCaps[i] = math.max(0.0, _peakCaps[i] - capDecay);
      }

      if (_bars[i] > maxVal) maxVal = _bars[i];

      if (i <= 2) {
        bassSum += _bars[i];
      } else if (i <= 6) {
        midSum += _bars[i];
      } else {
        trebleSum += _bars[i];
      }
    }

    _bassEnergy = (bassSum / 3.0).clamp(0.0, 1.0);
    _midEnergy = (midSum / 4.0).clamp(0.0, 1.0);
    _trebleEnergy = (trebleSum / 3.0).clamp(0.0, 1.0);

    // Real-time bass-drop detection via positive bass flux over rolling baseline
    final bassFlux = math.max(0.0, _bassEnergy - _prevBass);
    _bassBaseline +=
        (_bassEnergy - _bassBaseline) * (1.0 - math.exp(-dt * 1.5));
    _prevBass = _bassEnergy;

    if (!widget.bypassed &&
        (_elapsedSec - _lastDropSec) > 1.8 &&
        _bassEnergy > 0.36 &&
        _bassEnergy > (_bassBaseline * 1.32 + 0.06) &&
        bassFlux > 0.06) {
      _lastDropSec = _elapsedSec;
      _dropIntensity = 1.0;
      _dropCounter += 1;
      _activeDropCaption = _dropCaptions[_dropCounter % _dropCaptions.length];

      // Launch treble characters & bounce bass characters on genuine drop!
      for (var i = 0; i < _barCount; i++) {
        if (i <= 2) {
          _barSquash[i] = 0.55;
          _barJumpVel[i] = 1.8 + _bassEnergy * 1.2;
        } else if (i >= 7) {
          _barJumpVel[i] = 2.6 + _trebleEnergy * 1.6;
        } else {
          _barJumpVel[i] = 1.5;
        }
      }
    }

    if (_dropIntensity > 0.0) {
      _dropIntensity = math.max(0.0, _dropIntensity - dt * 0.85);
    }

    // Per-bar springy physics strictly scaled by live audio band energy:
    // - Bass bars: crazy bounce & squash
    // - Mid bars: wave phase sway
    // - Treble bars: high jumps & spark pops
    final gravity = 11.5;
    for (var i = 0; i < _barCount; i++) {
      final level = _bars[i];
      if (i >= 7 && level > 0.35 && _barJumpY[i] <= 0.01) {
        // Treble jump impulse when high frequencies spike
        _barJumpVel[i] = math.max(_barJumpVel[i], level * 2.1);
      } else if (i <= 2 && level > 0.42 && _barJumpY[i] <= 0.01) {
        // Bass trampoline pop
        _barJumpVel[i] = math.max(_barJumpVel[i], level * 1.45);
        _barSquash[i] = math.max(_barSquash[i], level * 0.42);
      }

      _barJumpY[i] += _barJumpVel[i] * dt;
      _barJumpVel[i] -= gravity * dt;
      if (_barJumpY[i] <= 0.0) {
        if (_barJumpVel[i] < -0.6) {
          _barSquash[i] = math.min(0.45, (-_barJumpVel[i]) * 0.14);
        }
        _barJumpY[i] = 0.0;
        _barJumpVel[i] = 0.0;
      }
      _barSquash[i] *= math.exp(-dt * 11.0);
    }

    if (maxVal > 0.01 || _dropIntensity > 0.02) {
      _phase += dt * (3.6 + _bassEnergy * 5.2 + _midEnergy * 3.0);
      if (_phase > math.pi * 400) {
        _phase -= math.pi * 400;
      }
    }

    var anyAirborne = false;
    for (var i = 0; i < _barCount; i++) {
      if (_barJumpY[i] > 0.004 || _barSquash[i] > 0.01 || _peakCaps[i] > 0.01) {
        anyAirborne = true;
        break;
      }
    }
    _hasEnergy = maxVal > 0.004 || anyAirborne;
    _frameRevision += 1;
    if (!_hasEnergy && _dropIntensity <= 0.01) {
      _ticker.stop();
    }

    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        _previewBrightnessOverride ?? Theme.of(context).brightness;
    final isDark = effectiveBrightness == Brightness.dark;
    final bgColors = isDark
        ? const [Color(0xFF151E3F), Color(0xFF0A1124)]
        : const [Color(0xFFF3F7FF), Color(0xFFDCE8FF)];
    final borderColor = widget.bypassed
        ? (isDark ? AppColors.chipBorder : const Color(0xFFB5C7E8))
        : Color.lerp(
            isDark ? AppColors.steelBlue : const Color(0xFF5D87D6),
            _dropIntensity > 0.15
                ? const Color(0xFFFF2E88)
                : const Color(0xFF00D4FF),
            (0.25 + _bassEnergy * 0.55 + _dropIntensity * 0.35).clamp(0.0, 1.0),
          )!;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: bgColors,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: borderColor,
          width: _dropIntensity > 0.15 ? 1.8 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF284B8C))
                .withValues(alpha: isDark ? 0.45 : 0.14),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header strip: Style badge + Bass Drop status + Light/Dark preview toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _dropIntensity > 0.15
                        ? const Color(0xFFFF2E88)
                        : (isDark
                            ? AppColors.midnightNavy.withValues(alpha: 0.78)
                            : Colors.white.withValues(alpha: 0.85)),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _dropIntensity > 0.15
                          ? const Color(0xFFFFD400)
                          : (isDark
                              ? AppColors.chipBorder
                              : const Color(0xFF9DB6E4)),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.style.icon,
                        size: 13,
                        color: _dropIntensity > 0.15
                            ? Colors.white
                            : (isDark
                                ? AppColors.accentBright
                                : const Color(0xFF1F4E9E)),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        widget.bypassed
                            ? 'DSP BYPASSED'
                            : _dropIntensity > 0.15
                                ? 'BASS DROP!'
                                : _hasEnergy
                                    ? '${widget.style.label.toUpperCase()} • LIVE FFT'
                                    : '${widget.style.label.toUpperCase()} • READY',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: _dropIntensity > 0.15
                              ? Colors.white
                              : (isDark
                                  ? AppColors.textPrimary
                                  : const Color(0xFF142240)),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: const ValueKey('funny_eq_theme_toggle'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  tooltip: isDark ? 'Switch stage to Light theme' : 'Switch stage to Dark theme',
                  icon: Icon(
                    isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    size: 17,
                    color: isDark
                        ? const Color(0xFFFFD400)
                        : const Color(0xFF284B8C),
                  ),
                  onPressed: () => setState(() {
                    _previewBrightnessOverride =
                        isDark ? Brightness.light : Brightness.dark;
                  }),
                ),
              ],
            ),
          ),

          // Main 60 FPS RepaintBoundary Character Equalizer Canvas
          SizedBox(
            height: widget.height,
            child: RepaintBoundary(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                child: CustomPaint(
                  key: const ValueKey('funny_eq_canvas'),
                  painter: _FunnyEqPainter(
                    revision: _frameRevision,
                    style: widget.style,
                    bars: _bars,
                    peakCaps: _peakCaps,
                    barJumpY: _barJumpY,
                    barSquash: _barSquash,
                    bandGainsDb: widget.bandGainsDb,
                    bassEnergy: _bassEnergy,
                    midEnergy: _midEnergy,
                    trebleEnergy: _trebleEnergy,
                    phase: _phase,
                    dropIntensity: _dropIntensity,
                    dropCaption: _dropIntensity > 0.15 ? _activeDropCaption : '',
                    isDark: isDark,
                    bypassed: widget.bypassed,
                    bandLabels: _bandLabels,
                  ),
                ),
              ),
            ),
          ),

          // 7 Animation Style Picker Strip
          Container(
            height: 40,
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.midnightNavy.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? AppColors.steelBlue.withValues(alpha: 0.55)
                    : const Color(0xFFB3C7EC),
              ),
            ),
            child: SingleChildScrollView(
              key: const ValueKey('funny_eq_style_strip'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var idx = 0; idx < FunnyEqStyle.values.length; idx++) ...[
                    if (idx > 0) const SizedBox(width: 4),
                    _FunnyEqStyleChip(
                      style: FunnyEqStyle.values[idx],
                      selected: widget.style == FunnyEqStyle.values[idx],
                      isDark: isDark,
                      onTap: () => widget.onStyleChanged(FunnyEqStyle.values[idx]),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FunnyEqStyleChip extends StatelessWidget {
  const _FunnyEqStyleChip({
    required this.style,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final FunnyEqStyle style;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeBg = isDark ? const Color(0xFFFF2E88) : const Color(0xFF2858B8);
    final inactiveText =
        isDark ? AppColors.textSecondary : const Color(0xFF394E78);
    return GestureDetector(
      key: ValueKey('funny_eq_style_${style.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: selected
              ? Border.all(
                  color: isDark
                      ? const Color(0xFFFFD400).withValues(alpha: 0.85)
                      : const Color(0xFF8BB8FF),
                )
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              style.icon,
              size: 13.5,
              color: selected ? Colors.white : inactiveText,
            ),
            const SizedBox(width: 4),
            Text(
              style.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? Colors.white : inactiveText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FunnyEqPainter extends CustomPainter {
  _FunnyEqPainter({
    required this.revision,
    required this.style,
    required this.bars,
    required this.peakCaps,
    required this.barJumpY,
    required this.barSquash,
    required this.bandGainsDb,
    required this.bassEnergy,
    required this.midEnergy,
    required this.trebleEnergy,
    required this.phase,
    required this.dropIntensity,
    required this.dropCaption,
    required this.isDark,
    required this.bypassed,
    required this.bandLabels,
  });

  final int revision;
  final FunnyEqStyle style;
  final Float64List bars;
  final Float64List peakCaps;
  final Float64List barJumpY;
  final Float64List barSquash;
  final List<double> bandGainsDb;
  final double bassEnergy;
  final double midEnergy;
  final double trebleEnergy;
  final double phase;
  final double dropIntensity;
  final String dropCaption;
  final bool isDark;
  final bool bypassed;
  final List<String> bandLabels;

  static const List<Color> _vividPalette = [
    Color(0xFFFF2E88), // 31Hz
    Color(0xFFFF5E3A), // 63Hz
    Color(0xFFFFB703), // 125Hz
    Color(0xFF9BFF00), // 250Hz
    Color(0xFF00F5D4), // 500Hz
    Color(0xFF00BBF9), // 1kHz
    Color(0xFF5E60CE), // 2kHz
    Color(0xFF9B5DE5), // 4kHz
    Color(0xFFF15BB5), // 8kHz
    Color(0xFF00F5D4), // 16kHz
  ];

  static final Map<String, TextPainter> _labelCache = {};

  final Paint _fill = Paint()..style = PaintingStyle.fill;
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h - 22.0;
    final maxBarH = (floorY - 26.0).clamp(60.0, h);

    // Subtle bass-drop camera shake
    final shakeX = dropIntensity > 0.15
        ? math.sin(phase * 15.0) * dropIntensity * 4.0
        : 0.0;
    final shakeY = dropIntensity > 0.15
        ? math.cos(phase * 18.0) * dropIntensity * 3.0
        : 0.0;

    canvas.save();
    canvas.translate(shakeX, shakeY);

    // Adaptive grid lines & ground floor
    _stroke.strokeWidth = 1.0;
    _stroke.color = (isDark ? Colors.white : const Color(0xFF284B8C))
        .withValues(alpha: isDark ? 0.08 : 0.12);
    for (var g = 1; g <= 3; g++) {
      final gy = floorY - (maxBarH * g / 4.0);
      canvas.drawLine(Offset(6, gy), Offset(w - 6, gy), _stroke);
    }
    _stroke.strokeWidth = 2.0;
    _stroke.color = (isDark ? AppColors.accentBright : const Color(0xFF2858B8))
        .withValues(alpha: 0.45 + bassEnergy * 0.4);
    canvas.drawLine(Offset(6, floorY), Offset(w - 6, floorY), _stroke);

    // Style backdrop extras (Disco ball, Mad Bass warning glow, Cartoon Wave spine)
    if (style == FunnyEqStyle.discoParty) {
      _paintDiscoBackdrop(canvas, size, floorY);
    } else if (style == FunnyEqStyle.cartoonWave) {
      _paintCartoonWaveRibbon(canvas, size, floorY, maxBarH);
    }

    // Bass-drop shockwave rings
    if (dropIntensity > 0.08) {
      _stroke.strokeWidth = 2.4;
      _stroke.color = const Color(0xFFFF2E88).withValues(alpha: dropIntensity * 0.7);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.18, floorY),
          width: w * (0.28 + (1.0 - dropIntensity) * 0.8),
          height: 14 + dropIntensity * 12,
        ),
        _stroke,
      );
    }

    final slotW = (w - 16.0) / bars.length;
    final outlineColor = isDark ? const Color(0xFF0A0E1E) : const Color(0xFF142240);

    // Paint all 10 tiny dancing EQ character bars!
    for (var i = 0; i < bars.length; i++) {
      final energy = bypassed ? 0.0 : bars[i];
      final gainRatio =
          i < bandGainsDb.length ? (bandGainsDb[i] / 15.0).clamp(-1.0, 1.0) : 0.0;

      final isBass = i <= 2;
      final isMid = i >= 3 && i <= 6;
      final isTreble = i >= 7;

      // Wave motion strictly modulated by live midEnergy & band level
      final midWaveOffset = isMid
          ? math.sin(phase * 1.8 - i * 0.75) * (midEnergy * 10.0)
          : math.sin(phase * 1.4 - i * 0.6) * (energy * 4.0);
      final shakeJitter = (style == FunnyEqStyle.madBass && isBass && energy > 0.25)
          ? math.sin(phase * 16.0 + i) * energy * 3.5
          : 0.0;

      final baseHeight = 28.0 +
          energy * (maxBarH * 0.72) +
          (gainRatio * 10.0).clamp(-8.0, 12.0) +
          (isMid ? midWaveOffset * 0.6 : 0.0);

      // Squash & Stretch (volume preserving!)
      final squash = barSquash[i];
      final stretchedH = (baseHeight * (1.0 - squash * 0.35)).clamp(24.0, maxBarH * 0.9);
      final barW = (slotW * 0.62 * (1.0 + squash * 0.32)).clamp(16.0, slotW * 0.88);
      final jumpPx = barJumpY[i] * 26.0;

      final cx = 8.0 + slotW * (i + 0.5) + shakeJitter + (isMid ? midWaveOffset * 0.35 : 0.0);
      final footY = floorY - jumpPx;
      final topY = (footY - stretchedH).clamp(14.0, floorY - 20.0);
      final barRect = Rect.fromLTWH(cx - barW * 0.5, topY, barW, footY - topY);

      final color = _barColorForStyle(i, energy);

      // Foot shadow when jumping high (especially treble sparkles/jumps!)
      if (jumpPx > 2.0) {
        _fill.color = (isDark ? Colors.black : const Color(0xFF1E3A70))
            .withValues(alpha: 0.25);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, floorY + 2),
            width: math.max(8.0, barW * (1.0 - jumpPx / 120.0)),
            height: 4.5,
          ),
          _fill,
        );
      }

      // Draw tiny kicking legs & bouncing feet!
      _drawDancingLegs(canvas, cx, footY, barW, energy, i, outlineColor, color);

      // Draw waving noodle arms (choreographed differently per band/style)
      _drawWavingArms(canvas, barRect, energy, i, outlineColor, color);

      // Draw Character Bar Body (Monster fur / Mad spiked / Glossy pill)
      _drawCharacterBody(canvas, barRect, color, outlineColor, i, energy);

      // Style accessories (DJ Headphones, Disco Afro, Comedy Propeller/Mustache, Monster Horns)
      _drawStyleAccessory(canvas, barRect, i, energy, outlineColor);

      // Funny Cartoon Eyes & Facial Expressions reacting to Bass / Mid / Treble / Drop
      _drawCartoonFace(
        canvas: canvas,
        rect: barRect,
        index: i,
        energy: energy,
        isBass: isBass,
        isTreble: isTreble,
        outlineColor: outlineColor,
      );

      // Treble sparkles + peak cap stars!
      if (isTreble && (energy > 0.24 || dropIntensity > 0.15)) {
        final sparkY = topY - 8.0 - peakCaps[i] * 14.0;
        _fill.color = const Color(0xFFFFD400).withValues(
          alpha: (0.45 + trebleEnergy * 0.55).clamp(0.0, 1.0),
        );
        canvas.drawCircle(
          Offset(cx + math.sin(phase * 4.5 + i) * 6.0, sparkY),
          2.2 + trebleEnergy * 2.4,
          _fill,
        );
      }

      // Frequency label along bottom floor
      _drawCachedLabel(
        canvas,
        bandLabels[i],
        Offset(cx, floorY + 11.0),
        fontSize: 9.0,
        color: isDark ? AppColors.textSecondary : const Color(0xFF284478),
        bold: energy > 0.45,
      );
    }

    // Bass drop comic burst caption
    if (dropCaption.isNotEmpty) {
      _paintDropBanner(canvas, size, dropCaption);
    }

    canvas.restore();
  }

  Color _barColorForStyle(int i, double energy) {
    return switch (style) {
      FunnyEqStyle.madBass => i <= 2
          ? Color.lerp(const Color(0xFFFF4D00), const Color(0xFFFF003C), energy)!
          : Color.lerp(const Color(0xFFFF9E00), const Color(0xFFFF2E88), energy)!,
      FunnyEqStyle.funnyMonster => _vividPalette[(i * 2 + 3) % _vividPalette.length],
      FunnyEqStyle.discoParty => Color.lerp(
          _vividPalette[i],
          const Color(0xFFFFE600),
          (math.sin(phase * 2.2 + i) + 1.0) * 0.22,
        )!,
      FunnyEqStyle.comedyMode => _vividPalette[(i + 5) % _vividPalette.length],
      FunnyEqStyle.cartoonWave => Color.lerp(
          const Color(0xFF00BBF9),
          const Color(0xFFFF2E88),
          i / (bars.length - 1),
        )!,
      _ => _vividPalette[i],
    };
  }

  void _paintDiscoBackdrop(Canvas canvas, Size size, double floorY) {
    final ballPos = Offset(size.width * 0.5, 16 + bassEnergy * 4);
    _stroke.strokeWidth = 1.6;
    _stroke.color = isDark ? Colors.white54 : const Color(0xFF3E5C9A);
    canvas.drawLine(Offset(size.width * 0.5, 0), ballPos, _stroke);
    _fill.color = Color.lerp(
      const Color(0xFF00F5D4),
      const Color(0xFFFF2E88),
      (math.sin(phase * 2.6) + 1) * 0.5,
    )!;
    canvas.drawCircle(ballPos, 11 + trebleEnergy * 4, _fill);

    // Sweeping light beams
    final swing = math.sin(phase * 0.9) * size.width * 0.28;
    _fill.color = const Color(0xFF00F5D4).withValues(alpha: 0.08 + trebleEnergy * 0.14);
    canvas.drawPath(
      Path()
        ..moveTo(ballPos.dx, ballPos.dy)
        ..lineTo(size.width * 0.12 + swing, floorY)
        ..lineTo(size.width * 0.38 + swing, floorY)
        ..close(),
      _fill,
    );
  }

  void _paintCartoonWaveRibbon(
    Canvas canvas,
    Size size,
    double floorY,
    double maxBarH,
  ) {
    final slotW = (size.width - 16.0) / bars.length;
    final path = Path();
    for (var i = 0; i < bars.length; i++) {
      final cx = 8.0 + slotW * (i + 0.5);
      final cy = floorY -
          (28.0 + bars[i] * maxBarH * 0.72) +
          math.sin(phase * 2.0 - i * 0.7) * (6.0 + midEnergy * 10.0);
      if (i == 0) {
        path.moveTo(cx, cy);
      } else {
        path.lineTo(cx, cy);
      }
    }
    _stroke.strokeWidth = 3.0;
    _stroke.color = const Color(0xFFFFD400).withValues(alpha: 0.45 + midEnergy * 0.4);
    canvas.drawPath(path, _stroke);
  }

  void _drawDancingLegs(
    Canvas canvas,
    double cx,
    double footY,
    double barW,
    double energy,
    int index,
    Color outline,
    Color bodyColor,
  ) {
    final kick = math.sin(phase * 3.4 + index * 0.9) * (3.0 + energy * 6.0);
    _stroke.strokeWidth = 2.4;
    _stroke.color = outline;
    canvas.drawLine(
      Offset(cx - barW * 0.22, footY - 4),
      Offset(cx - barW * 0.28 + kick * 0.4, footY + 2),
      _stroke,
    );
    canvas.drawLine(
      Offset(cx + barW * 0.22, footY - 4),
      Offset(cx + barW * 0.28 - kick * 0.4, footY + 2),
      _stroke,
    );
    // Tiny funny shoes
    _fill.color = style == FunnyEqStyle.discoParty
        ? const Color(0xFFFFD400)
        : bodyColor;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx - barW * 0.30 + kick * 0.4, footY + 2.5),
        width: 7.0,
        height: 4.0,
      ),
      _fill,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + barW * 0.30 - kick * 0.4, footY + 2.5),
        width: 7.0,
        height: 4.0,
      ),
      _fill,
    );
  }

  void _drawWavingArms(
    Canvas canvas,
    Rect rect,
    double energy,
    int index,
    Color outline,
    Color color,
  ) {
    final armWaveL = math.sin(phase * 3.2 + index * 0.8) * (4.0 + energy * 9.0);
    final armWaveR = math.cos(phase * 3.2 + index * 0.8) * (4.0 + energy * 9.0);
    final shoulderY = rect.top + rect.height * 0.46;

    _stroke.strokeWidth = 2.2;
    _stroke.color = outline;
    final lHand = Offset(rect.left - 5.5, shoulderY - armWaveL);
    final rHand = Offset(rect.right + 5.5, shoulderY - armWaveR);
    canvas.drawLine(Offset(rect.left + 1, shoulderY), lHand, _stroke);
    canvas.drawLine(Offset(rect.right - 1, shoulderY), rHand, _stroke);

    _fill.color = color;
    canvas.drawCircle(lHand, 2.5, _fill);
    canvas.drawCircle(rHand, 2.5, _fill);
  }

  void _drawCharacterBody(
    Canvas canvas,
    Rect rect,
    Color color,
    Color outline,
    int index,
    double energy,
  ) {
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(rect.width * 0.42));
    _fill.color = color;
    canvas.drawRRect(rrect, _fill);

    // Glossy cartoon belly shine
    _fill.color = Colors.white.withValues(alpha: 0.25);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          rect.left + rect.width * 0.16,
          rect.top + 5,
          rect.width * 0.24,
          math.max(6.0, rect.height - 14),
        ),
        const Radius.circular(6),
      ),
      _fill,
    );

    _stroke.strokeWidth = 1.6;
    _stroke.color = outline;
    canvas.drawRRect(rrect, _stroke);
  }

  void _drawStyleAccessory(
    Canvas canvas,
    Rect rect,
    int index,
    double energy,
    Color outline,
  ) {
    final cx = rect.center.dx;
    switch (style) {
      case FunnyEqStyle.dancingDj:
        // DJ Headphones arc + bright ear cups!
        _stroke.strokeWidth = 2.2;
        _stroke.color = const Color(0xFF00F5D4);
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx, rect.top + 8),
            width: rect.width + 6,
            height: 16,
          ),
          math.pi,
          math.pi,
          false,
          _stroke,
        );
        _fill.color = const Color(0xFFFF2E88);
        canvas.drawCircle(Offset(rect.left - 1, rect.top + 10), 3.4, _fill);
        canvas.drawCircle(Offset(rect.right + 1, rect.top + 10), 3.4, _fill);

      case FunnyEqStyle.funnyMonster:
        // Cute monster horns!
        _fill.color = const Color(0xFFFFD400);
        canvas.drawPath(
          Path()
            ..moveTo(cx - rect.width * 0.34, rect.top + 3)
            ..lineTo(cx - rect.width * 0.44, rect.top - 7)
            ..lineTo(cx - rect.width * 0.12, rect.top + 1)
            ..close(),
          _fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(cx + rect.width * 0.34, rect.top + 3)
            ..lineTo(cx + rect.width * 0.44, rect.top - 7)
            ..lineTo(cx + rect.width * 0.12, rect.top + 1)
            ..close(),
          _fill,
        );

      case FunnyEqStyle.discoParty:
        // Funky Afro puffs on alternate bars
        if (index % 2 == 0) {
          _fill.color = const Color(0xFF3A1F5D);
          canvas.drawCircle(Offset(cx, rect.top - 2), rect.width * 0.46, _fill);
        }

      case FunnyEqStyle.comedyMode:
        // Propeller hat spinning on beats!
        final spinW = (math.cos(phase * 8.0 + index) * rect.width * 0.42).abs() + 3.0;
        _fill.color = const Color(0xFFFF2E88);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, rect.top + 1), width: rect.width * 0.72, height: 10),
          math.pi,
          math.pi,
          true,
          _fill,
        );
        _stroke.strokeWidth = 2.0;
        _stroke.color = const Color(0xFFFFD400);
        canvas.drawLine(
          Offset(cx - spinW, rect.top - 6),
          Offset(cx + spinW, rect.top - 6),
          _stroke,
        );

      case FunnyEqStyle.madBass:
        // Comic anger / turbo puff on hot bass bars
        if (index <= 2 && energy > 0.35) {
          _stroke.strokeWidth = 1.6;
          _stroke.color = const Color(0xFFFFD400);
          canvas.drawCircle(Offset(rect.right - 3, rect.top - 4), 3.0, _stroke);
        }

      case FunnyEqStyle.crazyDance:
      case FunnyEqStyle.cartoonWave:
        break;
    }
  }

  void _drawCartoonFace({
    required Canvas canvas,
    required Rect rect,
    required int index,
    required double energy,
    required bool isBass,
    required bool isTreble,
    required Color outlineColor,
  }) {
    final cx = rect.center.dx;
    final faceY = rect.top + math.min(18.0, rect.height * 0.38);
    final eyeSpread = rect.width * 0.22;
    final eyeScale = 1.0 + (dropIntensity * 0.45) + (isTreble ? trebleEnergy * 0.3 : 0.0);
    final eyeR = (rect.width * 0.16 * eyeScale).clamp(2.8, 6.2);

    if (dropIntensity > 0.25 && index % 2 == 0) {
      // Meme Thug-Life Sunglasses on even bars during Bass Drops!
      _fill.color = Colors.black;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(cx, faceY),
          width: rect.width * 0.82,
          height: eyeR * 1.45,
        ),
        _fill,
      );
      _fill.color = Colors.white;
      canvas.drawRect(
        Rect.fromLTWH(cx - eyeSpread - 1, faceY - 1.5, 2.5, 2.5),
        _fill,
      );
      canvas.drawRect(
        Rect.fromLTWH(cx + eyeSpread - 1, faceY - 1.5, 2.5, 2.5),
        _fill,
      );
    } else if (style == FunnyEqStyle.funnyMonster && index % 3 == 1) {
      // Cyclops Monster giant single googly eye!
      _fill.color = Colors.white;
      canvas.drawCircle(Offset(cx, faceY), eyeR * 1.45, _fill);
      _fill.color = outlineColor;
      canvas.drawCircle(
        Offset(cx + math.sin(phase * 4 + index) * 1.5, faceY),
        eyeR * 0.65,
        _fill,
      );
    } else {
      // Googly cartoon pair of eyes
      final eyeL = Offset(cx - eyeSpread, faceY);
      final eyeRPos = Offset(cx + eyeSpread, faceY);
      _fill.color = Colors.white;
      canvas.drawCircle(eyeL, eyeR, _fill);
      canvas.drawCircle(eyeRPos, eyeR, _fill);

      final px = math.sin(phase * 4.2 + index) * eyeR * 0.32;
      final py = math.cos(phase * 3.8 + index) * eyeR * 0.22;
      _fill.color = dropIntensity > 0.25 ? const Color(0xFFFF0055) : outlineColor;
      canvas.drawCircle(eyeL.translate(px, py), eyeR * 0.48, _fill);
      canvas.drawCircle(eyeRPos.translate(-px, py), eyeR * 0.48, _fill);

      // Angry V-eyebrows in Mad Bass!
      if (style == FunnyEqStyle.madBass) {
        _stroke.strokeWidth = 1.6;
        _stroke.color = outlineColor;
        canvas.drawLine(
          eyeL.translate(-eyeR, -eyeR - 1),
          eyeL.translate(eyeR, -eyeR + 2.5),
          _stroke,
        );
        canvas.drawLine(
          eyeRPos.translate(eyeR, -eyeR - 1),
          eyeRPos.translate(-eyeR, -eyeR + 2.5),
          _stroke,
        );
      }
    }

    // Comedy Mustache
    if (style == FunnyEqStyle.comedyMode) {
      _fill.color = outlineColor;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx - 3.5, faceY + eyeR + 2.0),
          width: 7.5,
          height: 3.2,
        ),
        _fill,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx + 3.5, faceY + eyeR + 2.0),
          width: 7.5,
          height: 3.2,
        ),
        _fill,
      );
    }

    // Expressive mouth (Shocked O on Bass Drop, Singing/Tooth grin otherwise!)
    final mouthY = faceY + eyeR + 5.0;
    if (mouthY < rect.bottom - 3.0) {
      _fill.color = const Color(0xFF4B0922);
      if (dropIntensity > 0.25 || (isBass && energy > 0.6)) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, mouthY),
            width: rect.width * 0.36,
            height: (4.0 + energy * 5.0).clamp(3.0, 9.0),
          ),
          _fill,
        );
      } else {
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(cx, mouthY - 1.5),
            width: rect.width * 0.44,
            height: (3.5 + energy * 5.0).clamp(3.0, 8.0),
          ),
          0,
          math.pi,
          true,
          _fill,
        );
      }
    }
  }

  void _paintDropBanner(Canvas canvas, Size size, String caption) {
    final tp = _labelCache.putIfAbsent(
      'banner:$caption:${isDark ? 1 : 0}',
      () => TextPainter(
        text: TextSpan(
          text: caption,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.7,
            color: Color(0xFF14112B),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );

    final center = Offset(size.width * 0.5, 16.0);
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: tp.width + 22, height: tp.height + 8),
      const Radius.circular(14),
    );
    _fill.color = const Color(0xFFFFD400);
    canvas.drawRRect(pill, _fill);
    _stroke.strokeWidth = 1.8;
    _stroke.color = isDark ? Colors.white : const Color(0xFF142240);
    canvas.drawRRect(pill, _stroke);
    tp.paint(canvas, Offset(center.dx - tp.width * 0.5, center.dy - tp.height * 0.5));
  }

  void _drawCachedLabel(
    Canvas canvas,
    String text,
    Offset center, {
    required double fontSize,
    required Color color,
    bool bold = false,
  }) {
    final key = '$text:${fontSize.toStringAsFixed(1)}:${color.toARGB32()}:$bold';
    final tp = _labelCache.putIfAbsent(
      key,
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    tp.paint(canvas, Offset(center.dx - tp.width * 0.5, center.dy - tp.height * 0.5));
  }

  @override
  bool shouldRepaint(covariant _FunnyEqPainter oldDelegate) {
    return oldDelegate.revision != revision ||
        oldDelegate.style != style ||
        oldDelegate.isDark != isDark ||
        oldDelegate.bypassed != bypassed ||
        !listEquals(oldDelegate.bandGainsDb, bandGainsDb);
  }
}
