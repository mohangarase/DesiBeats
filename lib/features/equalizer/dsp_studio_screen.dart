import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/dsp_provider.dart';
import '../../state/player_provider.dart';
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

  @override
  Widget build(BuildContext context) {
    final dsp = context.watch<DspProvider>();
    final player = context.watch<PlayerProvider>();
    final cfg = dsp.config;

    return Scaffold(
      backgroundColor: AppColors.backgroundBlack,
      appBar: AppBar(
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('DesiBeats DSP Studio'),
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
            padding: const EdgeInsets.only(right: 4),
            child: FilterChip(
              label: Text(dsp.compareOriginalDry ? 'ORIG (DRY)' : 'A/B Compare'),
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
          // Source & Real-Time Engine Status Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            color: AppColors.midnightNavy,
            child: Row(
              children: [
                Icon(
                  dsp.isGlobalBypass
                      ? Icons.power_settings_new_rounded
                      : (player.isCustomDspActive || !player.hasTrack
                          ? Icons.memory_rounded
                          : Icons.info_outline_rounded),
                  size: 15,
                  color: dsp.isGlobalBypass
                      ? AppColors.warning
                      : (player.isCustomDspActive || !player.hasTrack
                          ? AppColors.success
                          : AppColors.warning),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dsp.isGlobalBypass
                        ? (dsp.compareOriginalDry
                            ? 'Comparing unprocessed DRY audio signal path'
                            : 'Master DSP Bypassed (dry pass-through)')
                        : (player.hasTrack
                            ? player.dspRoutingStatus
                            : 'C++17 32-bit Float Engine Ready • Play any local track'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  'CPU ${dsp.telemetry.cpuLoadPercent.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentSoft,
                  ),
                ),
              ],
            ),
          ),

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
            child: IndexedStack(
              index: _selectedPanel,
              children: [
                MainEqualizerPanel(
                  dsp: dsp,
                  onJumpToPanel: (idx) => setState(() => _selectedPanel = idx),
                ),
                GraphicEqualizerPanel(dsp: dsp),
                ParametricEqualizerPanel(dsp: dsp),
                BassEnhancementPanel(dsp: dsp),
                HarmonicBassPanel(dsp: dsp),
                DynamicEqualizerPanel(dsp: dsp),
                MultibandCompressorPanel(dsp: dsp),
                TruePeakLimiterPanel(dsp: dsp),
                StereoSpatialPanel(dsp: dsp),
                ReverbAndAmbiencePanel(dsp: dsp),
                AudioAnalyzerPanel(dsp: dsp),
                PresetManagerPanel(dsp: dsp),
                DeviceProfilesAndCalibrationPanel(dsp: dsp),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
