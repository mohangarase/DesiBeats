import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';

enum FunnyVisualScene {
  randomMix('Shuffle', Icons.auto_awesome_rounded),
  bhangraCrew('Bhangra', Icons.music_note_rounded),
  dholakNagin('Dholak', Icons.celebration_rounded),
  tadkaChacha('Chacha', Icons.sentiment_very_satisfied_rounded),
  discoAnimals('Meme Cat', Icons.pets_rounded),
  baraatRobot('Baraat', Icons.smart_toy_rounded);

  const FunnyVisualScene(this.label, this.icon);

  final String label;
  final IconData icon;

  static List<FunnyVisualScene> get playableScenes => const [
        bhangraCrew,
        dholakNagin,
        tadkaChacha,
        discoAnimals,
        baraatRobot,
      ];
}

enum _BassDropGag {
  thugShades('DEAL WITH IT!'),
  googlyPop('BASS PHAT GAYA!'),
  laserEyes('FULL POWER!'),
  springPop('CHAKKAR AA GAYA!'),
  chaiDhamaka('GARAM CHAI!'),
  superJump('NACHO BHAI!');

  const _BassDropGag(this.caption);

  final String caption;
}

/// Real-time audio-reactive cartoon & Indian party dance visualizer driven by
/// live DSP FFT telemetry and onset / bass-drop detection.
class FunnyVisualsView extends StatefulWidget {
  const FunnyVisualsView({
    super.key,
    required this.telemetryListenable,
    required this.scene,
    required this.onSceneChanged,
    required this.isPlaying,
    required this.size,
  });

  final ValueListenable<DspTelemetrySnapshot> telemetryListenable;
  final FunnyVisualScene scene;
  final ValueChanged<FunnyVisualScene> onSceneChanged;
  final bool isPlaying;
  final double size;

  @override
  State<FunnyVisualsView> createState() => _FunnyVisualsViewState();
}

class _FunnyVisualsViewState extends State<FunnyVisualsView>
    with SingleTickerProviderStateMixin {
  static const int _binCount = 64;
  static const List<String> _indianBeatCallouts = [
    'BALLE BALLE!',
    'OH BHAI!',
    'JHAKAAS!',
    'WAH USTAD!',
    'DHOL BAJAO!',
    'MAZA AA GAYA!',
    'NACHO SAARE!',
    'HARD BASS!',
  ];

  late final Ticker _ticker;
  final math.Random _rng = math.Random();
  final List<double> _bins = List<double>.filled(_binCount, 0.0);
  final List<double> _targetBins = List<double>.filled(_binCount, 0.0);

  // Real-time band & beat state
  double _bass = 0.0;
  double _mid = 0.0;
  double _treble = 0.0;
  double _prevBass = 0.0;
  double _prevMid = 0.0;
  double _bassBaseline = 0.14;
  double _peakL = 0.0;
  double _peakR = 0.0;
  double _beatPulse = 0.0;
  double _dancePhase = 0.0;
  double _elapsedSec = 0.0;
  double _lastBeatSec = -1.0;
  double _lastDropSec = -4.0;
  double _sceneTimerSec = 0.0;
  int _beatCount = 0;
  bool _hasEnergy = false;
  Duration _lastTick = Duration.zero;

  // Bass drop & comic gag state
  double _dropStrength = 0.0;
  _BassDropGag _activeGag = _BassDropGag.thugShades;
  String _calloutText = '';
  double _calloutTimer = 0.0;

  FunnyVisualScene _activeRenderScene = FunnyVisualScene.bhangraCrew;

  @override
  void initState() {
    super.initState();
    _activeRenderScene = _resolveRenderScene(widget.scene, avoidSame: false);
    _ticker = createTicker(_onTick);
    widget.telemetryListenable.addListener(_onTelemetryUpdate);
    _ingestSnapshot(widget.telemetryListenable.value);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant FunnyVisualsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.telemetryListenable != widget.telemetryListenable) {
      oldWidget.telemetryListenable.removeListener(_onTelemetryUpdate);
      widget.telemetryListenable.addListener(_onTelemetryUpdate);
      _ingestSnapshot(widget.telemetryListenable.value);
    }
    if (oldWidget.scene != widget.scene) {
      _activeRenderScene = _resolveRenderScene(widget.scene, avoidSame: false);
      _sceneTimerSec = 0.0;
      if (widget.isPlaying) {
        _triggerComicGag(strength: 0.72, swapCaptionOnly: true);
      }
    }
    _syncTicker();
  }

  @override
  void dispose() {
    widget.telemetryListenable.removeListener(_onTelemetryUpdate);
    _ticker.dispose();
    super.dispose();
  }

  FunnyVisualScene _resolveRenderScene(
    FunnyVisualScene selected, {
    bool avoidSame = true,
  }) {
    if (selected != FunnyVisualScene.randomMix) return selected;
    final pool = FunnyVisualScene.playableScenes;
    if (!avoidSame || pool.length <= 1) {
      return pool[_rng.nextInt(pool.length)];
    }
    FunnyVisualScene pick;
    do {
      pick = pool[_rng.nextInt(pool.length)];
    } while (pick == _activeRenderScene);
    return pick;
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
        final norm = ((db + 74.0) / 72.0).clamp(0.0, 1.0);
        final weighted = math.pow(norm, 0.84).toDouble();
        _targetBins[i] = weighted;
        if (weighted > 0.01) activeSignal = true;
      }
    } else {
      for (var i = 0; i < _binCount; i++) {
        _targetBins[i] = 0.0;
      }
    }

    if (widget.isPlaying) {
      final pL = snap.outputPeakL.clamp(0.0, 1.2);
      final pR = snap.outputPeakR.clamp(0.0, 1.2);
      if (pL > 0.005 || pR > 0.005) activeSignal = true;
    }

    if (activeSignal) {
      _hasEnergy = true;
    }
  }

  void _syncTicker() {
    final shouldRun = widget.isPlaying || _hasEnergy || _dropStrength > 0.02;
    if (shouldRun && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _triggerComicGag({
    double strength = 1.0,
    bool swapCaptionOnly = false,
  }) {
    if (!swapCaptionOnly) {
      final gags = _BassDropGag.values;
      _activeGag = gags[_rng.nextInt(gags.length)];
    }
    _dropStrength = math.max(_dropStrength, strength.clamp(0.4, 1.0));
    _calloutText = swapCaptionOnly
        ? _indianBeatCallouts[_rng.nextInt(_indianBeatCallouts.length)]
        : _activeGag.caption;
    _calloutTimer = 1.45;
  }

  void _onStageTap() {
    if (widget.scene == FunnyVisualScene.randomMix) {
      _activeRenderScene = _resolveRenderScene(FunnyVisualScene.randomMix);
      _sceneTimerSec = 0.0;
    }
    _triggerComicGag(strength: 1.0);
    _beatPulse = 1.0;
    _beatCount += 1;
    _syncTicker();
    if (mounted) setState(() {});
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.004, 0.05);
    _lastTick = elapsed;
    _elapsedSec += dt;

    final attackAlpha = 1.0 - math.exp(-dt * 30.0);
    final decayAlpha = 1.0 - math.exp(-dt * 9.0);

    var bassSum = 0.0;
    var midSum = 0.0;
    var trebleSum = 0.0;
    var maxEnergy = 0.0;

    for (var i = 0; i < _binCount; i++) {
      final target = _targetBins[i];
      final current = _bins[i];
      final next = target >= current
          ? current + (target - current) * attackAlpha
          : current + (target - current) * decayAlpha;
      _bins[i] = next < 0.002 ? 0.0 : next;
      if (_bins[i] > maxEnergy) maxEnergy = _bins[i];

      if (i < 10) {
        bassSum += _bins[i];
      } else if (i < 34) {
        midSum += _bins[i];
      } else {
        trebleSum += _bins[i];
      }
    }

    final snap = widget.telemetryListenable.value;
    final rawPeakL = widget.isPlaying ? snap.outputPeakL.clamp(0.0, 1.0) : 0.0;
    final rawPeakR = widget.isPlaying ? snap.outputPeakR.clamp(0.0, 1.0) : 0.0;
    _peakL += (rawPeakL - _peakL) * attackAlpha;
    _peakR += (rawPeakR - _peakR) * attackAlpha;
    if (_peakL < 0.002) _peakL = 0.0;
    if (_peakR < 0.002) _peakR = 0.0;

    var nextBass = (bassSum / 10.0).clamp(0.0, 1.0);
    var nextMid = (midSum / 24.0).clamp(0.0, 1.0);
    var nextTreble = (trebleSum / 30.0).clamp(0.0, 1.0);

    // If FFT bins are quiet (e.g. non-FFT stream or peak-only telemetry),
    // derive genuine groove from live peak amplitude so dance stays reactive.
    final peakAvg = (_peakL + _peakR) * 0.5;
    if (widget.isPlaying && maxEnergy < 0.015 && peakAvg > 0.01) {
      nextBass = (peakAvg * 0.92).clamp(0.0, 1.0);
      nextMid = (peakAvg * 0.78).clamp(0.0, 1.0);
      nextTreble = (peakAvg * 0.65).clamp(0.0, 1.0);
      maxEnergy = peakAvg;
    }

    _bass = nextBass;
    _mid = nextMid;
    _treble = nextTreble;
    maxEnergy = math.max(maxEnergy, peakAvg);

    // Real-time onset & bass-drop detection
    final bassFlux = math.max(0.0, _bass - _prevBass);
    final midFlux = math.max(0.0, _mid - _prevMid);
    _bassBaseline += (_bass - _bassBaseline) * (1.0 - math.exp(-dt * 1.4));
    _prevBass = _bass;
    _prevMid = _mid;

    final beatDetected = widget.isPlaying &&
        (_elapsedSec - _lastBeatSec) > 0.19 &&
        ((bassFlux > 0.055 && _bass > _bassBaseline * 1.14) ||
            (midFlux > 0.095 && _mid > 0.25));

    if (beatDetected) {
      _lastBeatSec = _elapsedSec;
      _beatPulse = 1.0;
      _beatCount += 1;
      if (_calloutTimer <= 0.0 && _beatCount % 8 == 0 && _rng.nextDouble() < 0.55) {
        _calloutText = _indianBeatCallouts[_rng.nextInt(_indianBeatCallouts.length)];
        _calloutTimer = 0.95;
      }
    } else {
      _beatPulse *= math.exp(-dt * 9.5);
      if (_beatPulse < 0.01) _beatPulse = 0.0;
    }

    // Detect heavy unexpected bass drop
    final bassDropDetected = widget.isPlaying &&
        (_elapsedSec - _lastDropSec) > 2.6 &&
        _bass > 0.38 &&
        _bass > (_bassBaseline * 1.36 + 0.08) &&
        bassFlux > 0.08;

    if (bassDropDetected) {
      _lastDropSec = _elapsedSec;
      _triggerComicGag(strength: 1.0);
      if (widget.scene == FunnyVisualScene.randomMix && _sceneTimerSec > 7.5) {
        _activeRenderScene = _resolveRenderScene(FunnyVisualScene.randomMix);
        _sceneTimerSec = 0.0;
      }
    }

    if (_dropStrength > 0.0) {
      _dropStrength = math.max(0.0, _dropStrength - dt * 0.68);
    }
    if (_calloutTimer > 0.0) {
      _calloutTimer = math.max(0.0, _calloutTimer - dt);
    }

    if (widget.isPlaying && maxEnergy > 0.008) {
      final tempoFactor = 3.2 + _bass * 4.4 + _mid * 2.4 + _dropStrength * 2.2;
      _dancePhase += dt * tempoFactor;
      if (_dancePhase > math.pi * 400) {
        _dancePhase -= math.pi * 400;
      }
      if (widget.scene == FunnyVisualScene.randomMix) {
        _sceneTimerSec += dt;
        if (_sceneTimerSec >= 13.5) {
          _activeRenderScene = _resolveRenderScene(FunnyVisualScene.randomMix);
          _sceneTimerSec = 0.0;
          _triggerComicGag(strength: 0.78, swapCaptionOnly: true);
        }
      }
    }

    _hasEnergy = maxEnergy > 0.004;
    if (!_hasEnergy && !widget.isPlaying && _dropStrength <= 0.01) {
      _ticker.stop();
    }

    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final frameSize = widget.size;
    final activeLive = widget.isPlaying && (_hasEnergy || _dropStrength > 0.05);
    final isDropping = _dropStrength > 0.12;

    return Container(
      width: frameSize,
      height: frameSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.96,
          colors: [
            Color.lerp(
              const Color(0xFF28194A),
              const Color(0xFFFF2E88),
              (_bass * 0.35 + _dropStrength * 0.3).clamp(0.0, 0.7),
            )!,
            const Color(0xFF101935),
            AppColors.midnightNavy,
          ],
        ),
        border: Border.all(
          color: Color.lerp(
            AppColors.steelBlue,
            isDropping ? const Color(0xFFFFD400) : const Color(0xFF00F0FF),
            (0.25 + _bass * 0.5 + _dropStrength * 0.45).clamp(0.0, 1.0),
          )!,
          width: isDropping ? 2.0 : 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.midnightNavy.withValues(alpha: 0.88),
            blurRadius: 34,
            offset: const Offset(0, 18),
          ),
          if (activeLive)
            BoxShadow(
              color: (isDropping
                      ? const Color(0xFFFF2E88)
                      : AppColors.accentBright)
                  .withValues(alpha: 0.14 + _bass * 0.25 + _dropStrength * 0.22),
              blurRadius: 26 + _bass * 24,
              spreadRadius: 1,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Stack(
          children: [
            // Animated Funny Cartoon Stage
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _onStageTap,
                child: RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 34, 8, 50),
                    child: CustomPaint(
                      painter: _FunnyVisualsPainter(
                        scene: _activeRenderScene,
                        bass: _bass,
                        mid: _mid,
                        treble: _treble,
                        peakL: _peakL,
                        peakR: _peakR,
                        beatPulse: _beatPulse,
                        beatCount: _beatCount,
                        phase: _dancePhase,
                        dropStrength: _dropStrength,
                        activeGag: _activeGag,
                        calloutText: _calloutTimer > 0 ? _calloutText : '',
                        isPlaying: widget.isPlaying,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Top bar: Beat Status + Scene Tag + Random Surprise Button
            Positioned(
              top: 9,
              left: 10,
              right: 10,
              child: Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.midnightNavy.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDropping
                              ? const Color(0xFFFFD400)
                              : activeLive
                                  ? const Color(0xFF00F0FF).withValues(alpha: 0.7)
                                  : AppColors.chipBorder,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isDropping
                                  ? const Color(0xFFFF2E88)
                                  : activeLive
                                      ? const Color(0xFF39FF88)
                                      : AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              isDropping
                                  ? 'BASS DROP!'
                                  : activeLive
                                      ? '${_activeRenderScene.label.toUpperCase()} • BEAT'
                                      : 'TAP FOR GAG',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: isDropping
                                    ? const Color(0xFFFFD400)
                                    : AppColors.accentSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    key: const ValueKey('funny_surprise_btn'),
                    onTap: _onStageTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.midnightNavy.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFFF8C00).withValues(alpha: 0.7),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.casino_rounded,
                            size: 12,
                            color: Color(0xFFFFD400),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Drop Gag',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFFFE57F),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Scene Picker Bar
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.midnightNavy.withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.steelBlue.withValues(alpha: 0.58),
                  ),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var idx = 0;
                          idx < FunnyVisualScene.values.length;
                          idx++) ...[
                        if (idx > 0) const SizedBox(width: 4),
                        _ScenePill(
                          scene: FunnyVisualScene.values[idx],
                          selected: widget.scene == FunnyVisualScene.values[idx],
                          onTap: () => widget.onSceneChanged(
                            FunnyVisualScene.values[idx],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScenePill extends StatelessWidget {
  const _ScenePill({
    required this.scene,
    required this.selected,
    required this.onTap,
  });

  final FunnyVisualScene scene;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('funny_scene_${scene.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFF2E88) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: selected
              ? Border.all(
                  color: const Color(0xFFFFD400).withValues(alpha: 0.78),
                )
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              scene.icon,
              size: 13,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              scene.label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FunnyVisualsPainter extends CustomPainter {
  _FunnyVisualsPainter({
    required this.scene,
    required this.bass,
    required this.mid,
    required this.treble,
    required this.peakL,
    required this.peakR,
    required this.beatPulse,
    required this.beatCount,
    required this.phase,
    required this.dropStrength,
    required this.activeGag,
    required this.calloutText,
    required this.isPlaying,
  });

  final FunnyVisualScene scene;
  final double bass;
  final double mid;
  final double treble;
  final double peakL;
  final double peakR;
  final double beatPulse;
  final int beatCount;
  final double phase;
  final double dropStrength;
  final _BassDropGag activeGag;
  final String calloutText;
  final bool isPlaying;

  // Vibrant party palette
  static const Color _mango = Color(0xFFFFBE0B);
  static const Color _magenta = Color(0xFFFF2E88);
  static const Color _cyan = Color(0xFF00F5D4);
  static const Color _orange = Color(0xFFFF6D00);
  static const Color _lime = Color(0xFF9BFF00);
  static const Color _purple = Color(0xFF9B5DE5);

  final Paint _fill = Paint()..style = PaintingStyle.fill;
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final shakeX = dropStrength > 0.15
        ? math.sin(phase * 14.0) * dropStrength * 4.5
        : 0.0;
    final shakeY = dropStrength > 0.15
        ? math.cos(phase * 17.0) * dropStrength * 3.5
        : 0.0;

    canvas.save();
    canvas.translate(shakeX, shakeY);

    _paintPartyStageBackdrop(canvas, size);

    switch (scene) {
      case FunnyVisualScene.randomMix:
      case FunnyVisualScene.bhangraCrew:
        _paintBhangraCrew(canvas, size);
      case FunnyVisualScene.dholakNagin:
        _paintDholakAndNaginFrog(canvas, size);
      case FunnyVisualScene.tadkaChacha:
        _paintTadkaChacha(canvas, size);
      case FunnyVisualScene.discoAnimals:
        _paintDiscoAnimals(canvas, size);
      case FunnyVisualScene.baraatRobot:
        _paintBaraatRobotAndBull(canvas, size);
    }

    if (dropStrength > 0.08) {
      _paintDropParticles(canvas, size);
    }
    if (calloutText.isNotEmpty) {
      _paintComicCallout(canvas, size, calloutText);
    }

    canvas.restore();
  }

  void _paintPartyStageBackdrop(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.85;

    // Sweeping spotlight cones driven by treble & phase
    final beamSwing = math.sin(phase * 0.7) * w * 0.22;
    _fill.color = _cyan.withValues(alpha: 0.08 + treble * 0.14);
    final leftBeam = Path()
      ..moveTo(w * 0.18, 0)
      ..lineTo(w * 0.05 + beamSwing, floorY)
      ..lineTo(w * 0.42 + beamSwing, floorY)
      ..close();
    canvas.drawPath(leftBeam, _fill);

    _fill.color = _magenta.withValues(alpha: 0.08 + bass * 0.14);
    final rightBeam = Path()
      ..moveTo(w * 0.82, 0)
      ..lineTo(w * 0.56 - beamSwing, floorY)
      ..lineTo(w * 0.95 - beamSwing, floorY)
      ..close();
    canvas.drawPath(rightBeam, _fill);

    // Colorful dance floor shockwave rings
    _stroke.strokeWidth = 2.0 + beatPulse * 1.6;
    _stroke.color = _mango.withValues(alpha: 0.26 + bass * 0.48);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, floorY + 2),
        width: w * (0.72 + beatPulse * 0.16),
        height: 16 + bass * 10,
      ),
      _stroke,
    );

    // Checkered glowing disco floor strip
    final tileCount = 7;
    final tileW = (w * 0.78) / tileCount;
    final startX = w * 0.11;
    final palette = [_magenta, _mango, _cyan, _lime, _purple];
    for (var i = 0; i < tileCount; i++) {
      final lit = (i + beatCount) % 2 == 0;
      _fill.color = palette[(i + beatCount) % palette.length].withValues(
        alpha: lit ? (0.28 + bass * 0.45) : 0.08,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(startX + i * tileW + 2, floorY - 3, tileW - 4, 8),
          const Radius.circular(3),
        ),
        _fill,
      );
    }

    // Mini twinkling stars on treble hits
    if (treble > 0.12 || dropStrength > 0.1) {
      final starCount = 6;
      for (var i = 0; i < starCount; i++) {
        final sx = w * (0.1 + 0.8 * ((i * 37 + 13) % 100) / 100.0);
        final sy = h * (0.08 + 0.28 * ((i * 53 + 7) % 100) / 100.0) +
            math.sin(phase * 2.2 + i) * 6;
        final sr = 2.0 + treble * 3.5 + math.sin(phase * 3 + i) * 1.2;
        _fill.color = (i.isEven ? _mango : _cyan).withValues(
          alpha: (0.45 + treble * 0.5).clamp(0.0, 1.0),
        );
        canvas.drawCircle(Offset(sx, sy), math.max(1.2, sr), _fill);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // SCENE 1: BHANGRA SHER (TIGER) & LASSI PANDA
  // ---------------------------------------------------------------------------
  void _paintBhangraCrew(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.84;
    final unit = math.min(w, h) * 0.22;

    final jumpLeft = (math.sin(phase * 2.0).abs() * (0.4 + bass * 0.9) +
            (activeGag == _BassDropGag.superJump ? dropStrength * 0.9 : 0.0)) *
        unit *
        0.55;
    final jumpRight = (math.cos(phase * 2.0).abs() * (0.4 + mid * 0.85) +
            (activeGag == _BassDropGag.superJump ? dropStrength * 0.9 : 0.0)) *
        unit *
        0.55;

    final sway = math.sin(phase * 1.3) * unit * (0.18 + mid * 0.25);

    // Character A: Punjabi Sher (Tiger with colorful Pagdi)
    _drawBhangraDancer(
      canvas: canvas,
      anchor: Offset(w * 0.32 + sway * 0.5, floorY - jumpLeft),
      unit: unit,
      phase: phase,
      isTiger: true,
      shoulderPump: math.sin(phase * 3.0) * (0.45 + bass * 0.55),
      kneeHigh: math.max(0.0, math.sin(phase * 2.0)),
    );

    // Character B: Lassi Panda in bright vest
    _drawBhangraDancer(
      canvas: canvas,
      anchor: Offset(w * 0.68 - sway * 0.5, floorY - jumpRight),
      unit: unit * 0.96,
      phase: phase + 1.2,
      isTiger: false,
      shoulderPump: -math.sin(phase * 3.0) * (0.45 + mid * 0.55),
      kneeHigh: math.max(0.0, math.cos(phase * 2.0)),
    );
  }

  void _drawBhangraDancer({
    required Canvas canvas,
    required Offset anchor,
    required double unit,
    required double phase,
    required bool isTiger,
    required double shoulderPump,
    required double kneeHigh,
  }) {
    final hip = Offset(anchor.dx, anchor.dy - unit * 0.72);
    final shoulder = Offset(
      anchor.dx + math.sin(phase * 1.5) * unit * 0.14,
      hip.dy - unit * 0.62,
    );
    final headCenter = Offset(
      shoulder.dx + math.sin(phase * 2.2) * unit * 0.08,
      shoulder.dy - unit * 0.52 - beatPulse * unit * 0.08,
    );

    // Legs (classic Bhangra one-knee-up hop!)
    _stroke.strokeWidth = unit * 0.18;
    _stroke.color = isTiger ? _orange : Colors.black87;
    final leftKnee = Offset(
      hip.dx - unit * 0.25,
      hip.dy + unit * (0.38 - kneeHigh * 0.26),
    );
    final leftFoot = Offset(leftKnee.dx - unit * 0.08, anchor.dy - kneeHigh * unit * 0.34);
    final rightKnee = Offset(hip.dx + unit * 0.25, hip.dy + unit * 0.38);
    final rightFoot = Offset(rightKnee.dx + unit * 0.08, anchor.dy);

    canvas.drawLine(hip, leftKnee, _stroke);
    canvas.drawLine(leftKnee, leftFoot, _stroke);
    canvas.drawLine(hip, rightKnee, _stroke);
    canvas.drawLine(rightKnee, rightFoot, _stroke);

    // Neon sneakers
    _fill.color = isTiger ? _cyan : _magenta;
    canvas.drawOval(
      Rect.fromCenter(center: leftFoot, width: unit * 0.28, height: unit * 0.14),
      _fill,
    );
    canvas.drawOval(
      Rect.fromCenter(center: rightFoot, width: unit * 0.28, height: unit * 0.14),
      _fill,
    );

    // Chubby Kurta / Vest torso
    _fill.color = isTiger ? _magenta : _mango;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset((hip.dx + shoulder.dx) * 0.5, (hip.dy + shoulder.dy) * 0.5),
        width: unit * 0.78,
        height: unit * 0.76,
      ),
      _fill,
    );
    if (!isTiger) {
      _fill.color = Colors.white;
      canvas.drawCircle(
        Offset((hip.dx + shoulder.dx) * 0.5, (hip.dy + shoulder.dy) * 0.55),
        unit * 0.22,
        _fill,
      );
    }

    // Bhangra raised hands (W-pose arms waving!)
    _stroke.strokeWidth = unit * 0.15;
    _stroke.color = isTiger ? _orange : const Color(0xFF1F242D);
    final lElbow = Offset(
      shoulder.dx - unit * 0.48,
      shoulder.dy + shoulderPump * unit * 0.18,
    );
    final lHand = Offset(
      lElbow.dx - unit * 0.16,
      lElbow.dy - unit * 0.42 - treble * unit * 0.18,
    );
    final rElbow = Offset(
      shoulder.dx + unit * 0.48,
      shoulder.dy - shoulderPump * unit * 0.18,
    );
    final rHand = Offset(
      rElbow.dx + unit * 0.16,
      rElbow.dy - unit * 0.42 - bass * unit * 0.18,
    );
    canvas.drawLine(shoulder, lElbow, _stroke);
    canvas.drawLine(lElbow, lHand, _stroke);
    canvas.drawLine(shoulder, rElbow, _stroke);
    canvas.drawLine(rElbow, rHand, _stroke);

    // Cute round paws
    _fill.color = isTiger ? _mango : Colors.white;
    canvas.drawCircle(lHand, unit * 0.11, _fill);
    canvas.drawCircle(rHand, unit * 0.11, _fill);

    // Animal Head
    final headR = unit * 0.44;
    if (isTiger) {
      _fill.color = _orange;
      canvas.drawCircle(headCenter.translate(-headR * 0.72, -headR * 0.65), headR * 0.3, _fill);
      canvas.drawCircle(headCenter.translate(headR * 0.72, -headR * 0.65), headR * 0.3, _fill);
      canvas.drawCircle(headCenter, headR, _fill);
      // Tiger cheeks + stripes
      _fill.color = const Color(0xFFFFE0A3);
      canvas.drawOval(
        Rect.fromCenter(
          center: headCenter.translate(0, headR * 0.32),
          width: headR * 1.15,
          height: headR * 0.75,
        ),
        _fill,
      );
      _stroke.strokeWidth = 2.2;
      _stroke.color = Colors.black87;
      canvas.drawLine(headCenter.translate(-headR * 0.8, -headR * 0.1), headCenter.translate(-headR * 0.5, -headR * 0.05), _stroke);
      canvas.drawLine(headCenter.translate(headR * 0.8, -headR * 0.1), headCenter.translate(headR * 0.5, -headR * 0.05), _stroke);

      // Punjabi Pagdi (Turban) that bounces up on bass drops!
      final turbanPop = activeGag == _BassDropGag.springPop ? dropStrength * unit * 0.35 : 0.0;
      final turbanCenter = headCenter.translate(0, -headR * 0.68 - turbanPop);
      _fill.color = _cyan;
      canvas.drawOval(
        Rect.fromCenter(center: turbanCenter, width: headR * 1.75, height: headR * 0.88),
        _fill,
      );
      _fill.color = _mango;
      canvas.drawOval(
        Rect.fromCenter(
          center: turbanCenter.translate(0, -headR * 0.28),
          width: headR * 0.55,
          height: headR * 0.5,
        ),
        _fill,
      );
    } else {
      // Panda ears + white head + dark eye patches
      _fill.color = const Color(0xFF1A1D24);
      canvas.drawCircle(headCenter.translate(-headR * 0.78, -headR * 0.68), headR * 0.34, _fill);
      canvas.drawCircle(headCenter.translate(headR * 0.78, -headR * 0.68), headR * 0.34, _fill);
      _fill.color = Colors.white;
      canvas.drawCircle(headCenter, headR, _fill);
      _fill.color = const Color(0xFF1A1D24);
      canvas.drawOval(
        Rect.fromCenter(
          center: headCenter.translate(-headR * 0.36, -headR * 0.06),
          width: headR * 0.48,
          height: headR * 0.56,
        ),
        _fill,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: headCenter.translate(headR * 0.36, -headR * 0.06),
          width: headR * 0.48,
          height: headR * 0.56,
        ),
        _fill,
      );
    }

    _drawFunnyMemeFace(
      canvas: canvas,
      center: headCenter,
      radius: headR,
      hasBeardMustache: isTiger,
    );
  }

  // ---------------------------------------------------------------------------
  // SCENE 2: DHOLAK MONKEY & NAGIN FROG (DESI JUGALBANDI)
  // ---------------------------------------------------------------------------
  void _paintDholakAndNaginFrog(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.84;
    final unit = math.min(w, h) * 0.22;

    final monkeyBounce = beatPulse * unit * 0.32 + bass * unit * 0.22;
    final mCenter = Offset(w * 0.34, floorY - unit * 0.9 - monkeyBounce);

    // Curly Monkey Tail wagging to treble
    _stroke.strokeWidth = unit * 0.12;
    _stroke.color = const Color(0xFF9C5B2D);
    final tailPath = Path()
      ..moveTo(mCenter.dx - unit * 0.3, mCenter.dy + unit * 0.35)
      ..quadraticBezierTo(
        mCenter.dx - unit * 0.85,
        mCenter.dy + math.sin(phase * 3.6) * unit * 0.4,
        mCenter.dx - unit * 0.72,
        mCenter.dy - unit * 0.35 - treble * unit * 0.25,
      );
    canvas.drawPath(tailPath, _stroke);

    // Monkey body
    _fill.color = const Color(0xFF8C4A1E);
    canvas.drawOval(
      Rect.fromCenter(
        center: mCenter.translate(0, unit * 0.22),
        width: unit * 0.88,
        height: unit * 0.92,
      ),
      _fill,
    );

    // Monkey head & big round ears
    final mHead = mCenter.translate(0, -unit * 0.45);
    final mHeadR = unit * 0.46;
    _fill.color = const Color(0xFF8C4A1E);
    canvas.drawCircle(mHead.translate(-mHeadR * 0.95, 0), mHeadR * 0.36, _fill);
    canvas.drawCircle(mHead.translate(mHeadR * 0.95, 0), mHeadR * 0.36, _fill);
    _fill.color = const Color(0xFFFFC994);
    canvas.drawCircle(mHead.translate(-mHeadR * 0.95, 0), mHeadR * 0.2, _fill);
    canvas.drawCircle(mHead.translate(mHeadR * 0.95, 0), mHeadR * 0.2, _fill);
    _fill.color = const Color(0xFF8C4A1E);
    canvas.drawCircle(mHead, mHeadR, _fill);
    _fill.color = const Color(0xFFFFD6A5);
    canvas.drawOval(
      Rect.fromCenter(
        center: mHead.translate(0, mHeadR * 0.22),
        width: mHeadR * 1.38,
        height: mHeadR * 1.05,
      ),
      _fill,
    );
    _drawFunnyMemeFace(canvas: canvas, center: mHead, radius: mHeadR);

    // Giant Desi Dholak right in front of Monkey
    final dholScale = 1.0 + beatPulse * 0.12 + bass * 0.08;
    final dholCenter = Offset(mCenter.dx + unit * 0.22, mCenter.dy + unit * 0.28);
    canvas.save();
    canvas.translate(dholCenter.dx, dholCenter.dy);
    canvas.scale(dholScale);
    _fill.color = const Color(0xFFD94F04);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: unit * 1.05, height: unit * 0.68),
        Radius.circular(unit * 0.22),
      ),
      _fill,
    );
    // Dholak rope zigzags
    _stroke.strokeWidth = 2.0;
    _stroke.color = _mango;
    canvas.drawLine(Offset(-unit * 0.35, -unit * 0.32), Offset(0, unit * 0.32), _stroke);
    canvas.drawLine(Offset(0, unit * 0.32), Offset(unit * 0.35, -unit * 0.32), _stroke);
    // Drum heads
    _fill.color = const Color(0xFFFFF3D6);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(-unit * 0.48, 0), width: unit * 0.24, height: unit * 0.64),
      _fill,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(unit * 0.48, 0), width: unit * 0.24, height: unit * 0.64),
      _fill,
    );
    canvas.restore();

    // Slapping hands hammering Dholak cleanly
    final slapL = math.sin(phase * 5.0).abs() * unit * 0.25;
    final slapR = math.cos(phase * 5.0).abs() * unit * 0.25;
    _fill.color = const Color(0xFFFFC994);
    canvas.drawCircle(dholCenter.translate(-unit * 0.35, -unit * 0.15 - slapL), unit * 0.13, _fill);
    canvas.drawCircle(dholCenter.translate(unit * 0.35, -unit * 0.15 - slapR), unit * 0.13, _fill);

    // Character B: Nagin Been Frog doing snake-wave groove
    final frogX = w * 0.72 + math.sin(phase * 2.2) * unit * 0.25;
    final frogJump = (math.cos(phase * 2.5).abs() * (0.25 + mid * 0.65)) * unit * 0.42;
    final frogHip = Offset(frogX, floorY - unit * 0.55 - frogJump);

    // Splayed frog legs
    _stroke.strokeWidth = unit * 0.16;
    _stroke.color = const Color(0xFF2DC653);
    canvas.drawLine(frogHip, Offset(frogX - unit * 0.36, floorY - frogJump * 0.3), _stroke);
    canvas.drawLine(frogHip, Offset(frogX + unit * 0.36, floorY - frogJump * 0.3), _stroke);

    // Chubby green frog body
    _fill.color = const Color(0xFF38D964);
    canvas.drawOval(
      Rect.fromCenter(center: frogHip, width: unit * 0.96, height: unit * 0.84),
      _fill,
    );
    _fill.color = const Color(0xFFD8FF9E);
    canvas.drawOval(
      Rect.fromCenter(
        center: frogHip.translate(0, unit * 0.12),
        width: unit * 0.62,
        height: unit * 0.52,
      ),
      _fill,
    );

    // Frog Nagin-arms waving overhead like a cobra
    _stroke.strokeWidth = unit * 0.13;
    _stroke.color = const Color(0xFF2DC653);
    final waveL = math.sin(phase * 3.5) * unit * 0.26;
    final waveR = math.sin(phase * 3.5 + 1.0) * unit * 0.26;
    canvas.drawLine(
      frogHip.translate(-unit * 0.35, -unit * 0.1),
      frogHip.translate(-unit * 0.55 + waveL, -unit * 0.65),
      _stroke,
    );
    canvas.drawLine(
      frogHip.translate(unit * 0.35, -unit * 0.1),
      frogHip.translate(unit * 0.55 + waveR, -unit * 0.65),
      _stroke,
    );

    // Giant Frog Eye Bulbs
    final fHead = frogHip.translate(0, -unit * 0.36);
    _fill.color = const Color(0xFF38D964);
    canvas.drawCircle(fHead.translate(-unit * 0.28, -unit * 0.25), unit * 0.24, _fill);
    canvas.drawCircle(fHead.translate(unit * 0.28, -unit * 0.25), unit * 0.24, _fill);

    _drawFunnyMemeFace(
      canvas: canvas,
      center: fHead.translate(0, -unit * 0.08),
      radius: unit * 0.44,
      eyeOffsetFactor: 0.62,
      longTongue: treble > 0.32 || dropStrength > 0.25,
    );
  }

  // ---------------------------------------------------------------------------
  // SCENE 3: TADKA CHACHA BREAKDANCE (DESI UNCLE THUMKA + MUSTACHE)
  // ---------------------------------------------------------------------------
  void _paintTadkaChacha(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.84;
    final unit = math.min(w, h) * 0.24;

    final thumkaX = math.sin(phase * 2.3) * unit * (0.35 + mid * 0.45);
    final jumpY = beatPulse * unit * 0.34 +
        (activeGag == _BassDropGag.superJump ? dropStrength * unit * 0.5 : 0.0);
    final spinAngle = dropStrength > 0.45 && activeGag == _BassDropGag.springPop
        ? dropStrength * math.pi * 2.0
        : math.sin(phase * 1.4) * (0.14 + bass * 0.2);

    final center = Offset(w * 0.5 + thumkaX * 0.4, floorY - unit * 1.15 - jumpY);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(spinAngle);

    // Legs doing funky Bolly split-kick
    final kick = math.sin(phase * 3.0) * unit * 0.38;
    _stroke.strokeWidth = unit * 0.22;
    _stroke.color = Colors.white; // Dhoti / crisp pajama
    canvas.drawLine(Offset(-unit * 0.16, unit * 0.3), Offset(-unit * 0.38 + kick, unit * 1.05), _stroke);
    canvas.drawLine(Offset(unit * 0.16, unit * 0.3), Offset(unit * 0.38 - kick, unit * 1.05), _stroke);
    // Bright neon party shoes
    _fill.color = _mango;
    canvas.drawOval(Rect.fromCenter(center: Offset(-unit * 0.38 + kick, unit * 1.08), width: unit * 0.34, height: unit * 0.16), _fill);
    canvas.drawOval(Rect.fromCenter(center: Offset(unit * 0.38 - kick, unit * 1.08), width: unit * 0.34, height: unit * 0.16), _fill);

    // Vibrant Magenta Floral Kurta
    _fill.color = _magenta;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(thumkaX * 0.25, 0), width: unit * 0.94, height: unit * 0.96),
        Radius.circular(unit * 0.24),
      ),
      _fill,
    );
    // Gold kurta collar placket
    _fill.color = _mango;
    canvas.drawRect(
      Rect.fromCenter(center: Offset(thumkaX * 0.25, -unit * 0.18), width: unit * 0.14, height: unit * 0.42),
      _fill,
    );

    // Crazy disco-finger arms
    _stroke.strokeWidth = unit * 0.16;
    _stroke.color = const Color(0xFFE5A472);
    final armL = math.sin(phase * 3.8) * unit * 0.42;
    final armR = math.cos(phase * 3.8) * unit * 0.42;
    canvas.drawLine(Offset(-unit * 0.44, -unit * 0.24), Offset(-unit * 0.85, -unit * 0.35 + armL), _stroke);
    canvas.drawLine(Offset(unit * 0.44, -unit * 0.24), Offset(unit * 0.85, -unit * 0.55 - armR), _stroke);
    _fill.color = _cyan;
    canvas.drawCircle(Offset(-unit * 0.85, -unit * 0.35 + armL), unit * 0.11, _fill);
    canvas.drawCircle(Offset(unit * 0.85, -unit * 0.55 - armR), unit * 0.11, _fill);

    // Shiny Bald Head with comical side hair tufts
    final uHead = Offset(math.sin(phase * 2.5) * unit * 0.08, -unit * 0.84);
    final uR = unit * 0.46;
    _fill.color = const Color(0xFF2B2D42);
    canvas.drawCircle(uHead.translate(-uR * 0.88, -uR * 0.1), uR * 0.26, _fill);
    canvas.drawCircle(uHead.translate(uR * 0.88, -uR * 0.1), uR * 0.26, _fill);

    _fill.color = const Color(0xFFF0B27A);
    canvas.drawCircle(uHead, uR, _fill);

    // Bald head shine!
    _fill.color = Colors.white.withValues(alpha: 0.65);
    canvas.drawOval(
      Rect.fromCenter(center: uHead.translate(-uR * 0.25, -uR * 0.52), width: uR * 0.42, height: uR * 0.18),
      _fill,
    );

    _drawFunnyMemeFace(
      canvas: canvas,
      center: uHead,
      radius: uR,
      hasBeardMustache: true,
    );

    canvas.restore();
  }

  // ---------------------------------------------------------------------------
  // SCENE 4: DISCO DUCK & VIBING MEME CAT
  // ---------------------------------------------------------------------------
  void _paintDiscoAnimals(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.84;
    final unit = math.min(w, h) * 0.21;

    // Hanging Glitter Disco Ball
    final ballCenter = Offset(w * 0.5, h * 0.13 + beatPulse * 4);
    _stroke.strokeWidth = 2.0;
    _stroke.color = Colors.white54;
    canvas.drawLine(Offset(w * 0.5, 0), ballCenter, _stroke);
    _fill.color = Color.lerp(_cyan, _magenta, (math.sin(phase * 3) + 1) * 0.5)!;
    canvas.drawCircle(ballCenter, unit * 0.45 + treble * 4, _fill);
    _fill.color = Colors.white.withValues(alpha: 0.85);
    for (var i = -2; i <= 2; i++) {
      canvas.drawCircle(
        ballCenter.translate(math.sin(phase * 4 + i) * unit * 0.26, i * unit * 0.11),
        2.5,
        _fill,
      );
    }

    // Left Character: Afro Disco Duck doing Saturday Night Fever point!
    final dAnchor = Offset(
      w * 0.31 + math.sin(phase * 1.8) * unit * 0.18,
      floorY - beatPulse * unit * 0.28,
    );
    final dBody = dAnchor.translate(0, -unit * 0.72);
    // Bell-bottom legs
    _fill.color = _purple;
    canvas.drawPath(
      Path()
        ..moveTo(dBody.dx - unit * 0.18, dBody.dy + unit * 0.25)
        ..lineTo(dAnchor.dx - unit * 0.32, dAnchor.dy)
        ..lineTo(dAnchor.dx - unit * 0.05, dAnchor.dy)
        ..close(),
      _fill,
    );
    canvas.drawPath(
      Path()
        ..moveTo(dBody.dx + unit * 0.18, dBody.dy + unit * 0.25)
        ..lineTo(dAnchor.dx + unit * 0.05, dAnchor.dy)
        ..lineTo(dAnchor.dx + unit * 0.32, dAnchor.dy)
        ..close(),
      _fill,
    );
    // Yellow duck torso
    _fill.color = _mango;
    canvas.drawOval(Rect.fromCenter(center: dBody, width: unit * 0.82, height: unit * 0.86), _fill);
    // Pointing arm up & out!
    _stroke.strokeWidth = unit * 0.14;
    _stroke.color = _mango;
    final pointArm = Offset(
      dBody.dx + unit * 0.58,
      dBody.dy - unit * 0.85 - treble * unit * 0.32,
    );
    canvas.drawLine(dBody.translate(unit * 0.3, -unit * 0.2), pointArm, _stroke);
    canvas.drawLine(
      dBody.translate(-unit * 0.3, -unit * 0.1),
      dBody.translate(-unit * 0.55, unit * 0.28),
      _stroke,
    );
    // Huge rainbow afro + duck head
    final dHead = dBody.translate(0, -unit * 0.68);
    _fill.color = const Color(0xFF3A1F5D);
    canvas.drawCircle(dHead.translate(0, -unit * 0.24), unit * 0.58, _fill);
    _fill.color = _mango;
    canvas.drawCircle(dHead, unit * 0.42, _fill);
    _drawFunnyMemeFace(canvas: canvas, center: dHead, radius: unit * 0.42);
    // Orange Duck Bill
    _fill.color = _orange;
    canvas.drawOval(
      Rect.fromCenter(center: dHead.translate(0, unit * 0.18), width: unit * 0.44, height: unit * 0.2),
      _fill,
    );

    // Right Character: Furiously Vibing Meme Cat!
    final catNodY = math.sin(phase * 4.5).abs() * unit * (0.28 + bass * 0.45);
    final catAnchor = Offset(w * 0.69, floorY);
    final catBody = catAnchor.translate(0, -unit * 0.68 - beatPulse * unit * 0.18);
    _fill.color = Colors.white;
    canvas.drawOval(Rect.fromCenter(center: catBody, width: unit * 0.88, height: unit * 0.92), _fill);
    final cHead = catBody.translate(math.sin(phase * 2.2) * unit * 0.08, -unit * 0.62 + catNodY);
    final cR = unit * 0.46;
    // Pointy cat ears
    _fill.color = Colors.white;
    canvas.drawPath(
      Path()
        ..moveTo(cHead.dx - cR * 0.72, cHead.dy - cR * 0.35)
        ..lineTo(cHead.dx - cR * 0.9, cHead.dy - cR * 1.25)
        ..lineTo(cHead.dx - cR * 0.2, cHead.dy - cR * 0.75)
        ..close(),
      _fill,
    );
    canvas.drawPath(
      Path()
        ..moveTo(cHead.dx + cR * 0.72, cHead.dy - cR * 0.35)
        ..lineTo(cHead.dx + cR * 0.9, cHead.dy - cR * 1.25)
        ..lineTo(cHead.dx + cR * 0.2, cHead.dy - cR * 0.75)
        ..close(),
      _fill,
    );
    canvas.drawCircle(cHead, cR, _fill);
    // Cute cat DJ headphones
    _stroke.strokeWidth = 3.2;
    _stroke.color = _cyan;
    canvas.drawArc(
      Rect.fromCircle(center: cHead, radius: cR * 1.05),
      math.pi * 1.05,
      math.pi * 0.9,
      false,
      _stroke,
    );
    _drawFunnyMemeFace(canvas: canvas, center: cHead, radius: cR);
  }

  // ---------------------------------------------------------------------------
  // SCENE 5: CHAOS BARAAT ROBOT & FLOWER-GARLAND BULL
  // ---------------------------------------------------------------------------
  void _paintBaraatRobotAndBull(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floorY = h * 0.84;
    final unit = math.min(w, h) * 0.21;

    // Robot on Left: spring neck + chest equalizer bars!
    final rBounce = beatPulse * unit * 0.34;
    final rHip = Offset(w * 0.33, floorY - unit * 0.85 - rBounce);

    _stroke.strokeWidth = unit * 0.14;
    _stroke.color = _cyan;
    canvas.drawLine(rHip.translate(-unit * 0.2, unit * 0.32), Offset(w * 0.27, floorY), _stroke);
    canvas.drawLine(rHip.translate(unit * 0.2, unit * 0.32), Offset(w * 0.39, floorY), _stroke);

    // Metallic body box
    _fill.color = const Color(0xFF3E5C76);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: rHip, width: unit * 0.95, height: unit * 0.85),
        Radius.circular(unit * 0.15),
      ),
      _fill,
    );
    // Live glowing chest EQ bars on robot
    for (var b = 0; b < 4; b++) {
      final bh = unit * (0.15 + (b.isEven ? bass : treble) * 0.42);
      _fill.color = b.isEven ? _lime : _magenta;
      canvas.drawRect(
        Rect.fromLTWH(
          rHip.dx - unit * 0.34 + b * unit * 0.19,
          rHip.dy + unit * 0.26 - bh,
          unit * 0.13,
          bh,
        ),
        _fill,
      );
    }

    // Spring neck pops tall on bass drops!
    final springStretch = unit * (0.28 + bass * 0.25 + dropStrength * 0.65);
    final rHead = rHip.translate(math.sin(phase * 3) * unit * 0.08, -unit * 0.45 - springStretch);
    _stroke.strokeWidth = 3.0;
    _stroke.color = _mango;
    canvas.drawLine(rHip.translate(0, -unit * 0.42), rHead, _stroke);

    // Robot Head + bouncing spring antenna
    _fill.color = const Color(0xFF4F7CAC);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: rHead, width: unit * 0.92, height: unit * 0.72),
        Radius.circular(unit * 0.16),
      ),
      _fill,
    );
    _fill.color = _magenta;
    canvas.drawCircle(rHead.translate(0, -unit * 0.56 - treble * 6), unit * 0.12, _fill);
    _drawFunnyMemeFace(canvas: canvas, center: rHead, radius: unit * 0.38);

    // Right Character: Dancing Bull wearing Flower Garland
    final bJump = math.cos(phase * 2.4).abs() * (0.28 + bass * 0.6) * unit * 0.45;
    final bCenter = Offset(w * 0.68, floorY - unit * 0.75 - bJump);
    _stroke.strokeWidth = unit * 0.16;
    _stroke.color = const Color(0xFF2B2D42);
    canvas.drawLine(bCenter.translate(-unit * 0.22, unit * 0.2), Offset(w * 0.62, floorY), _stroke);
    canvas.drawLine(bCenter.translate(unit * 0.22, unit * 0.2), Offset(w * 0.74, floorY), _stroke);

    _fill.color = const Color(0xFF343A40);
    canvas.drawOval(Rect.fromCenter(center: bCenter, width: unit * 1.0, height: unit * 0.88), _fill);

    // Marigold flower garland necklace
    for (var f = -2; f <= 2; f++) {
      _fill.color = f.isEven ? _mango : _orange;
      canvas.drawCircle(
        bCenter.translate(f * unit * 0.14, -unit * 0.18 + f.abs() * unit * 0.06),
        unit * 0.11,
        _fill,
      );
    }

    final bHead = bCenter.translate(math.sin(phase * 2.6) * unit * 0.1, -unit * 0.56);
    // Curved Bull Horns!
    _stroke.strokeWidth = unit * 0.14;
    _stroke.color = const Color(0xFFFFF3D6);
    canvas.drawLine(bHead.translate(-unit * 0.3, -unit * 0.25), bHead.translate(-unit * 0.62, -unit * 0.58), _stroke);
    canvas.drawLine(bHead.translate(unit * 0.3, -unit * 0.25), bHead.translate(unit * 0.62, -unit * 0.58), _stroke);

    _fill.color = const Color(0xFF495057);
    canvas.drawCircle(bHead, unit * 0.44, _fill);
    // Nose ring!
    _stroke.strokeWidth = 2.5;
    _stroke.color = _mango;
    canvas.drawCircle(bHead.translate(0, unit * 0.26), unit * 0.12, _stroke);
    _drawFunnyMemeFace(canvas: canvas, center: bHead, radius: unit * 0.42);
  }

  // ---------------------------------------------------------------------------
  // SHARED MEME EXPRESSION + BASS-DROP GAG RENDERER
  // ---------------------------------------------------------------------------
  void _drawFunnyMemeFace({
    required Canvas canvas,
    required Offset center,
    required double radius,
    bool hasBeardMustache = false,
    double eyeOffsetFactor = 0.36,
    bool longTongue = false,
  }) {
    final eyePop = (dropStrength > 0.25 && activeGag == _BassDropGag.googlyPop)
        ? 1.0 + dropStrength * 0.65
        : 1.0 + beatPulse * 0.18;
    final eyeL = center.translate(-radius * eyeOffsetFactor, -radius * 0.12);
    final eyeR = center.translate(radius * eyeOffsetFactor, -radius * 0.12);
    final eyeRBase = radius * 0.2 * eyePop;

    if (dropStrength > 0.2 && activeGag == _BassDropGag.thugShades) {
      // Meme Deal-With-It Pixel Sunglasses!
      _fill.color = Colors.black;
      canvas.drawRect(
        Rect.fromCenter(center: eyeL, width: radius * 0.58, height: radius * 0.36),
        _fill,
      );
      canvas.drawRect(
        Rect.fromCenter(center: eyeR, width: radius * 0.58, height: radius * 0.36),
        _fill,
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset((eyeL.dx + eyeR.dx) * 0.5, eyeL.dy - radius * 0.08),
          width: radius * 1.45,
          height: radius * 0.1,
        ),
        _fill,
      );
      // White meme pixel gleam
      _fill.color = Colors.white;
      canvas.drawRect(
        Rect.fromLTWH(eyeL.dx - radius * 0.16, eyeL.dy - radius * 0.1, radius * 0.12, radius * 0.12),
        _fill,
      );
      canvas.drawRect(
        Rect.fromLTWH(eyeR.dx - radius * 0.16, eyeR.dy - radius * 0.1, radius * 0.12, radius * 0.12),
        _fill,
      );
    } else {
      // Googly cartoon eyes with jittery pupils
      _fill.color = Colors.white;
      canvas.drawCircle(eyeL, eyeRBase, _fill);
      canvas.drawCircle(eyeR, eyeRBase, _fill);

      final pupilJitterX = math.sin(phase * 5.2) * eyeRBase * 0.32;
      final pupilJitterY = math.cos(phase * 4.4) * eyeRBase * 0.25;
      _fill.color = (dropStrength > 0.22 && activeGag == _BassDropGag.laserEyes)
          ? _magenta
          : Colors.black;
      canvas.drawCircle(
        eyeL.translate(pupilJitterX, pupilJitterY),
        eyeRBase * 0.45,
        _fill,
      );
      canvas.drawCircle(
        eyeR.translate(-pupilJitterX, pupilJitterY),
        eyeRBase * 0.45,
        _fill,
      );

      // Laser beams on Laser Eye Meme Drop!
      if (dropStrength > 0.22 && activeGag == _BassDropGag.laserEyes) {
        _stroke.strokeWidth = 4.0 + dropStrength * 4.0;
        _stroke.color = _cyan.withValues(alpha: 0.9);
        canvas.drawLine(eyeL, eyeL.translate(-radius * 4.0, -radius * 1.4), _stroke);
        canvas.drawLine(eyeR, eyeR.translate(radius * 4.0, -radius * 1.4), _stroke);
      }
    }

    // Mustache bounce for Desi characters
    if (hasBeardMustache) {
      final stacheBounce = bass * radius * 0.15;
      _fill.color = const Color(0xFF1A1D24);
      final stache = Path()
        ..moveTo(center.dx, center.dy + radius * 0.18 - stacheBounce)
        ..quadraticBezierTo(
          center.dx - radius * 0.45,
          center.dy + radius * 0.05,
          center.dx - radius * 0.72,
          center.dy + radius * 0.24 + stacheBounce,
        )
        ..quadraticBezierTo(
          center.dx - radius * 0.3,
          center.dy + radius * 0.42,
          center.dx,
          center.dy + radius * 0.24,
        )
        ..quadraticBezierTo(
          center.dx + radius * 0.3,
          center.dy + radius * 0.42,
          center.dx + radius * 0.72,
          center.dy + radius * 0.24 + stacheBounce,
        )
        ..quadraticBezierTo(
          center.dx + radius * 0.45,
          center.dy + radius * 0.05,
          center.dx,
          center.dy + radius * 0.18 - stacheBounce,
        );
      canvas.drawPath(stache, _fill);
    }

    // Laughing / Singing / Shocked O-mouth synced to mid + beat!
    final mouthOpen = 0.28 + mid * 0.52 + dropStrength * 0.4;
    final mouthCenter = center.translate(0, radius * 0.44);
    if (dropStrength > 0.25) {
      // Wide shocked O-mouth on bass drop
      _fill.color = const Color(0xFF5A0B28);
      canvas.drawOval(
        Rect.fromCenter(
          center: mouthCenter,
          width: radius * 0.48,
          height: radius * 0.52 * mouthOpen,
        ),
        _fill,
      );
    } else {
      // Happy wide party grin
      _fill.color = const Color(0xFF5A0B28);
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthCenter.translate(0, -radius * 0.05),
          width: radius * 0.65,
          height: radius * 0.45 * mouthOpen,
        ),
        0,
        math.pi,
        true,
        _fill,
      );
    }

    // Silly pink tongue sticking out on frog / treble spikes!
    if (longTongue) {
      final tLen = radius * (0.45 + treble * 0.55);
      _fill.color = _magenta;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            mouthCenter.dx - radius * 0.1,
            mouthCenter.dy,
            radius * 0.2,
            tLen,
          ),
          Radius.circular(radius * 0.1),
        ),
        _fill,
      );
    }
  }

  void _paintDropParticles(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final colors = [_mango, _magenta, _cyan, _lime, _orange];
    final progress = 1.0 - dropStrength;
    final burstCount = 14;

    for (var i = 0; i < burstCount; i++) {
      final angle = (i / burstCount) * math.pi * 2.0 + phase * 0.4;
      final dist = (0.18 + progress * 0.44) * math.min(w, h);
      final px = w * 0.5 + math.cos(angle) * dist;
      final py = h * 0.45 + math.sin(angle) * dist * 0.8;
      _fill.color = colors[i % colors.length].withValues(
        alpha: dropStrength.clamp(0.0, 1.0),
      );
      if (i % 3 == 0 && activeGag == _BassDropGag.chaiDhamaka) {
        // Tiny golden steaming cup gag!
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(px, py), width: 11, height: 9),
            const Radius.circular(2),
          ),
          _fill,
        );
      } else {
        canvas.drawCircle(Offset(px, py), 3.5 + dropStrength * 3.0, _fill);
      }
    }
  }

  static final Map<String, TextPainter> _calloutCache = {};

  void _paintComicCallout(Canvas canvas, Size size, String text) {
    final bubbleCenter = Offset(size.width * 0.5, size.height * 0.18);
    final tp = _calloutCache.putIfAbsent(
      text,
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            color: Color(0xFF14112B),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );

    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: bubbleCenter,
        width: tp.width + 24,
        height: tp.height + 12,
      ),
      const Radius.circular(14),
    );
    _fill.color = dropStrength > 0.25 ? _mango : _cyan;
    canvas.drawRRect(rect, _fill);
    _stroke.strokeWidth = 2.0;
    _stroke.color = Colors.white;
    canvas.drawRRect(rect, _stroke);
    tp.paint(
      canvas,
      Offset(bubbleCenter.dx - tp.width * 0.5, bubbleCenter.dy - tp.height * 0.5),
    );
  }

  @override
  bool shouldRepaint(covariant _FunnyVisualsPainter oldDelegate) {
    return isPlaying ||
        oldDelegate.scene != scene ||
        oldDelegate.bass != bass ||
        oldDelegate.mid != mid ||
        oldDelegate.treble != treble ||
        oldDelegate.beatPulse != beatPulse ||
        oldDelegate.dropStrength != dropStrength ||
        oldDelegate.calloutText != calloutText ||
        oldDelegate.phase != phase;
  }
}
