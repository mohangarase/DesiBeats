import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/dsp_provider.dart';
import 'panels/bass_and_dynamics_panels.dart';
import 'panels/eq_core_panels.dart';
import 'panels/presets_and_devices_panels.dart';
import 'panels/spatial_reverb_analyzer_panels.dart';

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
  DspProvider? _dspRef;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = context.read<DspProvider>();
    if (_dspRef != current) {
      _dspRef?.detachTelemetryConsumer();
      _dspRef = current;
      _dspRef?.attachTelemetryConsumer();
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
          // 13-Panel Selector Bar
          SizedBox(
            height: 48,
            child: ListView.separated(
              key: const ValueKey('dsp_panel_tab_bar'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              scrollDirection: Axis.horizontal,
              itemCount: _panelTitles.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final selected = idx == _selectedPanel;
                return ChoiceChip(
                  key: ValueKey('dsp_panel_tab_$idx'),
                  label: Text('${idx + 1}. ${_panelTitles[idx]}'),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedPanel = idx),
                  selectedColor: AppColors.steelAccent,
                  backgroundColor: AppColors.oxfordBlue.withValues(alpha: 0.7),
                  side: BorderSide(
                    color: selected ? AppColors.accentBright : AppColors.chipBorder,
                  ),
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                  ),
                );
              },
            ),
          ),

          Expanded(
            child: _buildPanel(_selectedPanel, dsp),
          ),
        ],
      ),
    );
  }
}
