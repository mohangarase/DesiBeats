import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../dsp/models/dsp_models.dart';
import '../../dsp/models/dsp_presets.dart';
import '../../state/dsp_provider.dart';
import '../../state/player_provider.dart';
import '../../state/settings_provider.dart';
import 'panels/bass_and_dynamics_panels.dart';
import 'panels/eq_core_panels.dart';
import 'panels/presets_and_devices_panels.dart';
import 'panels/spatial_reverb_analyzer_panels.dart';
import 'widgets/bass_wave_card.dart';
import 'widgets/dsp_graphs.dart';
import 'widgets/dsp_studio_widgets.dart';
import 'widgets/easy_sound_tuner_card.dart';
import 'widgets/funny_eq_view.dart';
import 'widgets/hardware_eq_console.dart';

class DspStudioScreen extends StatefulWidget {
  const DspStudioScreen({super.key, this.initialPanel = 0});

  final int initialPanel;

  static Future<void> open(BuildContext context, {int initialPanel = 0}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DspStudioScreen(initialPanel: initialPanel),
      ),
    );
  }

  @override
  State<DspStudioScreen> createState() => _DspStudioScreenState();
}

class _DspStudioScreenState extends State<DspStudioScreen> {
  static const List<String> _panelTitles = [
    'Main EQ',
    '31-Band Graphic',
    'Parametric EQ',
    'Bass Engine',
    'Harmonic Bass',
    'Dynamic EQ',
    'Multiband Comp',
    'True-Peak Limiter',
    'Stereo Spatial',
    'Reverb & Vocal',
    'Audio Analyzer',
    'Preset Manager',
    'Device Profiles',
  ];

  late int _selectedPanel = widget.initialPanel.clamp(0, _panelTitles.length - 1);
  bool _easyMode = false;
  bool _funnyEqMode = false;
  bool _linkFunnyAudioFx = true;
  bool _settingsInitialized = false;
  FunnyEqStyle _funnyEqStyle = FunnyEqStyle.crazyDance;
  DspProvider? _dspRef;

  void _applyFunnyEqSound(FunnyEqStyle style, DspProvider dsp) {
    dsp.updateConfig(style.applyAudioProfile(dsp.config));
    _tryReadPlayer()?.setPlaybackSpeed(style.recommendedSpeed);
  }

  void _disableFunnyAudioFx(DspProvider dsp) {
    dsp.updateConfig(
      dsp.config.copyWith(
        funnyFxEnabled: false,
        funnyPitchSemitones: 0.0,
        funnyWobbleAmount: 0.0,
        funnyRobotAmount: 0.0,
        funnyEchoAmount: 0.0,
      ),
    );
    _tryReadPlayer()?.setPlaybackSpeed(1.0);
  }

  SettingsProvider? _tryReadSettings() {
    try {
      return Provider.of<SettingsProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  PlayerProvider? _tryReadPlayer() {
    try {
      return Provider.of<PlayerProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  PlayerProvider? _tryWatchPlayer() {
    try {
      return Provider.of<PlayerProvider>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = context.read<DspProvider>();
    if (_dspRef != current) {
      _dspRef?.detachTelemetryConsumer();
      _dspRef = current;
      _dspRef?.attachTelemetryConsumer();
    }
    if (!_settingsInitialized) {
      _settingsInitialized = true;
      final savedStyle = _tryReadSettings()?.settings.funnyEqStyle;
      if (savedStyle != null) {
        _funnyEqStyle = FunnyEqStyle.values.firstWhere(
          (s) => s.name == savedStyle,
          orElse: () => FunnyEqStyle.crazyDance,
        );
      }
    }
  }

  @override
  void dispose() {
    _dspRef?.detachTelemetryConsumer();
    super.dispose();
  }

  Widget _buildPanel(int index, DspProvider dsp) {
    return switch (index) {
      0 => MainEqualizerPanel(
          dsp: dsp,
          onJumpToPanel: (idx) => setState(() => _selectedPanel = idx),
        ),
      1 => GraphicEqualizerPanel(dsp: dsp),
      2 => ParametricEqualizerPanel(dsp: dsp),
      3 => BassEnhancementPanel(dsp: dsp),
      4 => HarmonicBassPanel(dsp: dsp),
      5 => DynamicEqualizerPanel(dsp: dsp),
      6 => MultibandCompressorPanel(dsp: dsp),
      7 => TruePeakLimiterPanel(dsp: dsp),
      8 => StereoSpatialPanel(dsp: dsp),
      9 => ReverbAndAmbiencePanel(dsp: dsp),
      10 => AudioAnalyzerPanel(dsp: dsp),
      11 => PresetManagerPanel(dsp: dsp),
      _ => DeviceProfilesAndCalibrationPanel(dsp: dsp),
    };
  }

  @override
  Widget build(BuildContext context) {
    final dsp = context.watch<DspProvider>();
    final cfg = dsp.config;

    return Scaffold(
      backgroundColor: AppColors.backgroundBlack,
      appBar: AppBar(
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('DesiBeats DSP'),
            Text(
              '${dsp.selectedProfileRoute.label} • ${dsp.diagnostics.sampleRate} Hz',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.accentSoft,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          // A/B Compare Original vs Processed
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text(dsp.compareOriginalDry ? 'DRY' : 'A/B'),
              selected: dsp.compareOriginalDry,
              onSelected: (_) => dsp.toggleCompareDry(),
              selectedColor: AppColors.warning.withValues(alpha: 0.3),
              labelStyle: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: dsp.compareOriginalDry
                    ? AppColors.warning
                    : AppColors.textPrimary,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Reset All DSP',
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: dsp.resetAll,
          ),
          Switch(
            value: !cfg.globalBypass,
            onChanged: (enabled) => dsp.setGlobalBypass(!enabled),
            activeThumbColor: AppColors.success,
            activeTrackColor: AppColors.steelAccent,
          ),
        ],
      ),
      body: Column(
        children: [
          // Easy + Funny EQ toggles + 13-Panel Selector Bar
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  child: ChoiceChip(
                    key: const ValueKey('dsp_easy_mode_chip'),
                    avatar: Icon(
                      Icons.auto_fix_high_rounded,
                      size: 15,
                      color: _easyMode
                          ? AppColors.textPrimary
                          : AppColors.accentBright,
                    ),
                    label: const Text('Easy'),
                    selected: _easyMode,
                    onSelected: (_) => setState(() {
                      _easyMode = !_easyMode;
                      if (_easyMode) _funnyEqMode = false;
                    }),
                    selectedColor: AppColors.steelAccent,
                    backgroundColor: AppColors.oxfordBlue,
                    side: BorderSide(
                      color: _easyMode
                          ? AppColors.accentBright
                          : AppColors.chipBorder,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _easyMode
                          ? AppColors.textPrimary
                          : AppColors.accentSoft,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: const ValueKey('dsp_funny_eq_mode_chip'),
                    avatar: Icon(
                      Icons.sentiment_very_satisfied_rounded,
                      size: 15,
                      color: _funnyEqMode
                          ? Colors.white
                          : const Color(0xFFFFD400),
                    ),
                    label: const Text('Funny EQ'),
                    selected: _funnyEqMode,
                    onSelected: (_) {
                      final next = !_funnyEqMode;
                      setState(() {
                        _funnyEqMode = next;
                        if (next) _easyMode = false;
                      });
                      if (next && _linkFunnyAudioFx) {
                        _applyFunnyEqSound(_funnyEqStyle, dsp);
                      }
                    },
                    selectedColor: const Color(0xFFFF2E88),
                    backgroundColor: AppColors.oxfordBlue,
                    side: BorderSide(
                      color: _funnyEqMode
                          ? const Color(0xFFFFD400)
                          : AppColors.chipBorder,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _funnyEqMode
                          ? Colors.white
                          : const Color(0xFFFFE57F),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    key: const ValueKey('dsp_panel_tab_bar'),
                    padding: const EdgeInsets.only(
                      left: 2,
                      right: 14,
                      top: 7,
                      bottom: 7,
                    ),
                    scrollDirection: Axis.horizontal,
                    itemCount: _panelTitles.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final selected =
                          !_easyMode && !_funnyEqMode && idx == _selectedPanel;
                      return ChoiceChip(
                        key: ValueKey('dsp_panel_tab_$idx'),
                        label: Text('${idx + 1}. ${_panelTitles[idx]}'),
                        selected: selected,
                        onSelected: (_) => setState(() {
                          _easyMode = false;
                          _funnyEqMode = false;
                          _selectedPanel = idx;
                        }),
                        selectedColor: AppColors.steelAccent,
                        backgroundColor:
                            AppColors.oxfordBlue.withValues(alpha: 0.7),
                        side: BorderSide(
                          color: selected
                              ? AppColors.accentBright
                              : AppColors.chipBorder,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: _funnyEqMode
                ? _buildFunnyEqView(dsp)
                : _easyMode
                    ? _buildEasyView(dsp)
                    : _buildPanel(_selectedPanel, dsp),
          ),
        ],
      ),
    );
  }

  Widget _buildEasyView(DspProvider dsp) {
    final cfg = dsp.config;
    final globalEq = dsp.globalEqState;
    return ListView(
      key: const ValueKey('dsp_easy_view_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        ValueListenableBuilder<DspTelemetrySnapshot>(
          valueListenable: dsp.telemetryNotifier,
          builder: (_, t, _) => FrequencyResponseGraph(
            responseDb: dsp.frequencyResponseDb,
            outputSpectrum: t.outputSpectrum,
            parametricNodes: cfg.parametricNodes,
            showParametricNodes: cfg.parametricEqEnabled,
            bypassed: dsp.isGlobalBypass,
            height: 150,
          ),
        ),
        const SizedBox(height: 12),
        EasySoundTunerCard(
          dsp: dsp,
          onSwitchToPro: () => setState(() => _easyMode = false),
        ),
        BassWaveCard(dsp: dsp),
        DspSectionCard(
          title: '10-Band Clean Equalizer',
          subtitle: 'Focused 10-band tone shaping paired with BassWave™',
          enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
          onToggle: (v) => dsp.updateConfig(
            cfg.copyWith(
              globalBypass: false,
              graphicEqEnabled: v,
              graphicMode: DspGraphicMode.band10,
            ),
          ),
          trailing: TextButton(
            onPressed: dsp.resetGraphicEq,
            child: const Text('Flat'),
          ),
          child: HardwareGraphicDeck(
            bandIndices: kGraphic10BandIndices,
            gainsDb: cfg.graphicBandGainsDb,
            filterTypes: cfg.graphicBandFilterTypes,
            preampDb: cfg.preampDb,
            enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
            onPreampChanged: (v) =>
                dsp.updateConfig(cfg.copyWith(preampDb: v)),
            onBandChanged: (bandIdx, v) {
              final next = List<double>.from(cfg.graphicBandGainsDb);
              next[bandIdx] = v;
              dsp.updateConfig(
                cfg.copyWith(
                  globalBypass: false,
                  graphicEqEnabled: true,
                  graphicMode: DspGraphicMode.band10,
                  graphicBandGainsDb: next,
                ),
              );
            },
            onFilterTypeChanged: (bandIdx, code) {
              final nextTypes = List<int>.from(cfg.graphicBandFilterTypes);
              nextTypes[bandIdx] = code;
              dsp.updateConfig(
                cfg.copyWith(graphicBandFilterTypes: nextTypes),
              );
            },
          ),
        ),
        if (globalEq.supported)
          DspSectionCard(
            title: 'External Apps Equalizer',
            subtitle: globalEq.statusMessage,
            enabled: globalEq.enabled,
            onToggle: (v) => dsp.setGlobalEqualizerEnabled(v),
            child: Text(
              dsp.globalEqPlatformNote,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFunnyEqView(DspProvider dsp) {
    final cfg = dsp.config;
    final bandGains10 = [
      for (final idx in kGraphic10BandIndices) cfg.graphicBandGainsDb[idx],
    ];
    final quickPresets = [
      kBuiltInDspPresets.firstWhere((p) => p.id == 'ultra_deep_bass'),
      kBuiltInDspPresets.firstWhere((p) => p.id == 'desi_dj'),
      kBuiltInDspPresets.firstWhere((p) => p.id == 'bollywood'),
      kBuiltInDspPresets.firstWhere((p) => p.id == 'edm'),
      kBuiltInDspPresets.firstWhere((p) => p.id == 'studio_reference'),
    ];

    return ListView(
      key: const ValueKey('dsp_funny_eq_view_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        FunnyEqView(
          key: const ValueKey('dsp_funny_eq_stage'),
          telemetryListenable: dsp.telemetryNotifier,
          bandGainsDb: bandGains10,
          style: _funnyEqStyle,
          bypassed: dsp.isGlobalBypass || !cfg.graphicEqEnabled,
          onStyleChanged: (style) {
            setState(() => _funnyEqStyle = style);
            _tryReadSettings()?.setFunnyEqStyle(style.name);
            if (_linkFunnyAudioFx) {
              _applyFunnyEqSound(style, dsp);
            }
          },
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.oxfordBlue.withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _linkFunnyAudioFx
                  ? AppColors.accentBright.withValues(alpha: 0.55)
                  : AppColors.chipBorder,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _linkFunnyAudioFx
                    ? Icons.graphic_eq_rounded
                    : Icons.visibility_outlined,
                size: 18,
                color: _linkFunnyAudioFx
                    ? const Color(0xFF00F5D4)
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _linkFunnyAudioFx
                          ? 'Live Audio FX: ${_funnyEqStyle.label}'
                          : 'Audio FX Unlinked (Visuals Only)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      _linkFunnyAudioFx
                          ? _funnyEqStyle.audioSummary
                          : 'Tap switch to apply real DSP audio effects per style',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.accentSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('funny_eq_audio_link_switch'),
                value: _linkFunnyAudioFx,
                onChanged: (enabled) {
                  setState(() => _linkFunnyAudioFx = enabled);
                  if (enabled) {
                    _applyFunnyEqSound(_funnyEqStyle, dsp);
                  } else {
                    _disableFunnyAudioFx(dsp);
                  }
                },
                activeThumbColor: const Color(0xFF00F5D4),
                activeTrackColor: AppColors.steelAccent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        DspSectionCard(
          title: 'Cartoon Voice & Funny Audio FX',
          subtitle: 'Real-time Pitch, Speed, Wobble, Robot & Echo',
          enabled: cfg.funnyFxEnabled && !dsp.isGlobalBypass,
          onToggle: (enabled) {
            setState(() => _linkFunnyAudioFx = enabled);
            if (enabled) {
              _applyFunnyEqSound(_funnyEqStyle, dsp);
            } else {
              _disableFunnyAudioFx(dsp);
            }
          },
          trailing: TextButton(
            key: const ValueKey('funny_fx_reset_normal_btn'),
            onPressed: () => _disableFunnyAudioFx(dsp),
            child: const Text('Normal 1x'),
          ),
          child: Builder(
            builder: (_) {
              final player = _tryWatchPlayer();
              final curSpeed = (player?.playbackSpeed ?? 1.0).clamp(0.5, 2.0);
              void applyVoicePreset({
                required double pitch,
                required double speed,
                double wobble = 0.0,
                double robot = 0.0,
                double echo = 0.0,
              }) {
                setState(() => _linkFunnyAudioFx = true);
                dsp.updateConfig(
                  cfg.copyWith(
                    globalBypass: false,
                    funnyFxEnabled: true,
                    funnyPitchSemitones: pitch,
                    funnyWobbleAmount: wobble,
                    funnyRobotAmount: robot,
                    funnyEchoAmount: echo,
                  ),
                );
                _tryReadPlayer()?.setPlaybackSpeed(speed);
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ActionChip(
                          key: const ValueKey('funny_voice_chipmunk'),
                          avatar: const Icon(Icons.pets_rounded, size: 15),
                          label: const Text('Chipmunk'),
                          onPressed: () => applyVoicePreset(
                            pitch: 7.5,
                            speed: 1.28,
                            wobble: 0.12,
                            echo: 0.22,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          key: const ValueKey('funny_voice_monster'),
                          avatar: const Icon(Icons.bug_report_rounded, size: 15),
                          label: const Text('Monster'),
                          onPressed: () => applyVoicePreset(
                            pitch: -7.5,
                            speed: 0.80,
                            wobble: 0.20,
                            echo: 0.35,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          key: const ValueKey('funny_voice_robot'),
                          avatar: const Icon(Icons.smart_toy_rounded, size: 15),
                          label: const Text('Alien Robot'),
                          onPressed: () => applyVoicePreset(
                            pitch: 4.0,
                            speed: 1.10,
                            wobble: 0.35,
                            robot: 0.72,
                            echo: 0.40,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ActionChip(
                          key: const ValueKey('funny_voice_wobble'),
                          avatar: const Icon(Icons.waves_rounded, size: 15),
                          label: const Text('Drunk Wobble'),
                          onPressed: () => applyVoicePreset(
                            pitch: 1.5,
                            speed: 0.96,
                            wobble: 0.95,
                            echo: 0.28,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  DspSliderTile(
                    key: const ValueKey('funny_fx_pitch_slider'),
                    label: 'Cartoon Pitch Shift',
                    valueText:
                        '${cfg.funnyPitchSemitones >= 0 ? '+' : ''}${cfg.funnyPitchSemitones.toStringAsFixed(1)} st',
                    value: cfg.funnyPitchSemitones.clamp(-12.0, 12.0),
                    min: -12.0,
                    max: 12.0,
                    onChanged: (v) => dsp.updateConfig(
                      cfg.copyWith(
                        globalBypass: false,
                        funnyFxEnabled: true,
                        funnyPitchSemitones: v,
                      ),
                    ),
                  ),
                  DspSliderTile(
                    key: const ValueKey('funny_fx_speed_slider'),
                    label: 'Playback Speed',
                    valueText: '${curSpeed.toStringAsFixed(2)}x',
                    value: curSpeed.clamp(0.60, 1.75),
                    min: 0.60,
                    max: 1.75,
                    onChanged: (v) => _tryReadPlayer()?.setPlaybackSpeed(v),
                  ),
                  DspSliderTile(
                    key: const ValueKey('funny_fx_wobble_slider'),
                    label: 'Drunk Wobble (Warble)',
                    valueText: '${(cfg.funnyWobbleAmount * 100).round()}%',
                    value: cfg.funnyWobbleAmount.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => dsp.updateConfig(
                      cfg.copyWith(
                        globalBypass: false,
                        funnyFxEnabled: true,
                        funnyWobbleAmount: v,
                      ),
                    ),
                  ),
                  DspSliderTile(
                    key: const ValueKey('funny_fx_robot_slider'),
                    label: 'Robot / Alien Voice',
                    valueText: '${(cfg.funnyRobotAmount * 100).round()}%',
                    value: cfg.funnyRobotAmount.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => dsp.updateConfig(
                      cfg.copyWith(
                        globalBypass: false,
                        funnyFxEnabled: true,
                        funnyRobotAmount: v,
                      ),
                    ),
                  ),
                  DspSliderTile(
                    key: const ValueKey('funny_fx_echo_slider'),
                    label: 'Cartoon Bouncy Echo',
                    valueText: '${(cfg.funnyEchoAmount * 100).round()}%',
                    value: cfg.funnyEchoAmount.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => dsp.updateConfig(
                      cfg.copyWith(
                        globalBypass: false,
                        funnyFxEnabled: true,
                        funnyEchoAmount: v,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        DspSectionCard(
          title: 'Live 10-Band Funny EQ Console',
          subtitle: 'Adjusting any bar changes real audio + character posture',
          enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
          onToggle: (v) => dsp.updateConfig(
            cfg.copyWith(
              globalBypass: false,
              graphicEqEnabled: v,
              graphicMode: DspGraphicMode.band10,
            ),
          ),
          trailing: TextButton(
            onPressed: dsp.resetGraphicEq,
            child: const Text('Flat'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in quickPresets) ...[
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(preset.name),
                          selected: dsp.activePresetId == preset.id,
                          onSelected: (_) => dsp.applyPreset(preset),
                          selectedColor: const Color(0xFFFF2E88),
                          labelStyle: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: dsp.activePresetId == preset.id
                                ? Colors.white
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              HardwareGraphicDeck(
                bandIndices: kGraphic10BandIndices,
                gainsDb: cfg.graphicBandGainsDb,
                filterTypes: cfg.graphicBandFilterTypes,
                preampDb: cfg.preampDb,
                enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
                onPreampChanged: (v) => dsp.updateConfig(
                  cfg.copyWith(
                    globalBypass: false,
                    graphicEqEnabled: true,
                    graphicMode: DspGraphicMode.band10,
                    preampDb: v,
                  ),
                ),
                onBandChanged: (bandIdx, v) {
                  final next = List<double>.from(cfg.graphicBandGainsDb);
                  next[bandIdx] = v;
                  dsp.updateConfig(
                    cfg.copyWith(
                      globalBypass: false,
                      graphicEqEnabled: true,
                      graphicMode: DspGraphicMode.band10,
                      graphicBandGainsDb: next,
                    ),
                  );
                },
                onFilterTypeChanged: (bandIdx, code) {
                  final nextTypes = List<int>.from(cfg.graphicBandFilterTypes);
                  nextTypes[bandIdx] = code;
                  dsp.updateConfig(
                    cfg.copyWith(
                      globalBypass: false,
                      graphicEqEnabled: true,
                      graphicMode: DspGraphicMode.band10,
                      graphicBandFilterTypes: nextTypes,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
