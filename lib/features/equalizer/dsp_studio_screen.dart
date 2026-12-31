import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../dsp/models/dsp_models.dart';
import '../../dsp/models/dsp_presets.dart';
import '../../state/dsp_provider.dart';
import '../../state/settings_provider.dart';
import 'panels/bass_and_dynamics_panels.dart';
import 'panels/eq_core_panels.dart';
import 'panels/presets_and_devices_panels.dart';
import 'panels/spatial_reverb_analyzer_panels.dart';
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
  bool _settingsInitialized = false;
  FunnyEqStyle _funnyEqStyle = FunnyEqStyle.crazyDance;
  DspProvider? _dspRef;

  SettingsProvider? _tryReadSettings() {
    try {
      return Provider.of<SettingsProvider>(context, listen: false);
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
                    onSelected: (_) => setState(() {
                      _funnyEqMode = !_funnyEqMode;
                      if (_funnyEqMode) _easyMode = false;
                    }),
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
          },
        ),
        const SizedBox(height: 12),
        DspSectionCard(
          title: 'Live 10-Band Funny EQ Console',
          subtitle: 'Boost bass, wave mids, or jump treble in real time',
          enabled: cfg.graphicEqEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(graphicEqEnabled: v)),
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
                onPreampChanged: (v) =>
                    dsp.updateConfig(cfg.copyWith(preampDb: v)),
                onBandChanged: (bandIdx, v) {
                  final next = List<double>.from(cfg.graphicBandGainsDb);
                  next[bandIdx] = v;
                  dsp.updateConfig(cfg.copyWith(graphicBandGainsDb: next));
                },
                onFilterTypeChanged: (bandIdx, code) {
                  final nextTypes = List<int>.from(cfg.graphicBandFilterTypes);
                  nextTypes[bandIdx] = code;
                  dsp.updateConfig(
                    cfg.copyWith(graphicBandFilterTypes: nextTypes),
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
