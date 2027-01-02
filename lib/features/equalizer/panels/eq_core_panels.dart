import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../dsp/models/dsp_presets.dart';
import '../../../state/dsp_provider.dart';
import '../widgets/bass_wave_card.dart';
import '../widgets/dsp_graphs.dart';
import '../widgets/dsp_studio_widgets.dart';
import '../widgets/hardware_eq_console.dart';

/// Panel 1: Main Sound Studio (BassWave, Vocal & Instrument Clarity, Presets, 10-Band EQ)
class MainEqualizerPanel extends StatelessWidget {
  const MainEqualizerPanel({
    super.key,
    required this.dsp,
    required this.onJumpToPanel,
  });

  final DspProvider dsp;
  final ValueChanged<int> onJumpToPanel;

  void _applyClarityProfile(
    DspConfiguration cfg, {
    required bool enabled,
    required double vocalAmt,
    required double clarityAmt,
    required double trebleDb,
    required double detailAmt,
  }) {
    dsp.updateConfig(
      cfg.copyWith(
        globalBypass: false,
        vocalEnabled: enabled && (vocalAmt > 0.01 || clarityAmt > 0.01),
        vocalEnhanceAmount: vocalAmt,
        vocalClarityAmount: clarityAmt,
        trebleEnabled: enabled && (trebleDb.abs() > 0.05 || detailAmt > 0.01),
        trebleEnhanceDb: trebleDb,
        highFreqDetail: detailAmt,
        exciterEnabled: false,
        multibandEnabled: false,
        loudnessEnabled: false,
        limiterEnabled: true,
        limiterCeilingDb: cfg.limiterCeilingDb > -0.8 ? -1.0 : cfg.limiterCeilingDb,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final activePreset = dsp.findPresetById(dsp.activePresetId);
    final globalEq = dsp.globalEqState;
    final clarityOn = (cfg.vocalEnabled || cfg.trebleEnabled) && !dsp.isGlobalBypass;
    final vocalPct = cfg.vocalEnabled ? cfg.vocalEnhanceAmount.clamp(0.0, 1.0) : 0.0;
    final instrumentPct = cfg.trebleEnabled
        ? ((cfg.trebleEnhanceDb.clamp(0.0, 6.0) / 6.0) * 0.65 +
                cfg.highFreqDetail.clamp(0.0, 1.0) * 0.35)
            .clamp(0.0, 1.0)
        : 0.0;

    return ListView(
      key: const ValueKey('main_sound_studio_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        ValueListenableBuilder<DspTelemetrySnapshot>(
          valueListenable: dsp.telemetryNotifier,
          builder: (_, t, _) => FrequencyResponseGraph(
            responseDb: dsp.frequencyResponseDb,
            outputSpectrum: t.outputSpectrum,
            parametricNodes: cfg.parametricNodes,
            showParametricNodes: false,
            bypassed: dsp.isGlobalBypass,
            height: 125,
          ),
        ),
        const SizedBox(height: 12),
        BassWaveCard(dsp: dsp),
        DspSectionCard(
          title: 'Vocal & Instrument Clarity',
          subtitle: 'Clear front vocals & crisp instruments without harshness',
          enabled: clarityOn,
          onToggle: (on) {
            if (on) {
              _applyClarityProfile(
                cfg,
                enabled: true,
                vocalAmt: vocalPct > 0.05 ? vocalPct : 0.45,
                clarityAmt: 0.55,
                trebleDb: instrumentPct > 0.05 ? instrumentPct * 5.0 : 2.2,
                detailAmt: 0.30,
              );
            } else {
              _applyClarityProfile(
                cfg,
                enabled: false,
                vocalAmt: 0.0,
                clarityAmt: 0.0,
                trebleDb: 0.0,
                detailAmt: 0.0,
              );
            }
          },
          trailing: TextButton(
            key: const ValueKey('clarity_studio_preset_btn'),
            onPressed: () => _applyClarityProfile(
              cfg,
              enabled: true,
              vocalAmt: 0.55,
              clarityAmt: 0.65,
              trebleDb: 2.5,
              detailAmt: 0.35,
            ),
            child: const Text('Clear Boost'),
          ),
          child: Column(
            children: [
              DspSliderTile(
                key: const ValueKey('vocal_presence_slider'),
                label: 'Vocal Clarity (Voice + De-Mud)',
                valueText: '${(vocalPct * 100).round()}%',
                value: vocalPct,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                onChanged: (v) => _applyClarityProfile(
                  cfg,
                  enabled: v > 0.01 || instrumentPct > 0.01,
                  vocalAmt: v,
                  clarityAmt: (v * 0.85 + 0.15).clamp(0.0, 1.0),
                  trebleDb: instrumentPct * 5.0,
                  detailAmt: instrumentPct * 0.5,
                ),
              ),
              DspSliderTile(
                key: const ValueKey('instrument_air_slider'),
                label: 'Instrument Detail (Guitar / Tabla / Hi-Hats)',
                valueText: '${(instrumentPct * 100).round()}%',
                value: instrumentPct,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                onChanged: (v) => _applyClarityProfile(
                  cfg,
                  enabled: vocalPct > 0.01 || v > 0.01,
                  vocalAmt: vocalPct,
                  clarityAmt: vocalPct > 0.01 ? (vocalPct * 0.85 + 0.15) : 0.35,
                  trebleDb: double.parse((v * 5.0).toStringAsFixed(1)),
                  detailAmt: double.parse((v * 0.5).toStringAsFixed(2)),
                ),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Sound Presets',
          subtitle: activePreset?.description ?? 'Custom DesiBeats tuning',
          trailing: TextButton(
            onPressed: () => onJumpToPanel(3),
            child: const Text('Manage'),
          ),
          child: SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kBuiltInDspPresets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final preset = kBuiltInDspPresets[idx];
                final selected = dsp.activePresetId == preset.id;
                return ChoiceChip(
                  key: ValueKey('quick_preset_${preset.id}'),
                  label: Text(preset.name),
                  selected: selected,
                  onSelected: (_) => dsp.applyPreset(preset),
                  selectedColor: AppColors.steelAccent,
                  backgroundColor: AppColors.oxfordBlue,
                  labelStyle: TextStyle(
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
        ),
        DspSectionCard(
          title: '6-Band Music Equalizer',
          subtitle: '63 Hz • 160 Hz • 500 Hz • 1.6 kHz • 4 kHz • 12.5 kHz',
          enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
          onToggle: (v) => dsp.updateConfig(
            cfg.copyWith(
              globalBypass: false,
              graphicEqEnabled: v,
              graphicMode: DspGraphicMode.band6,
            ),
          ),
          trailing: TextButton(
            onPressed: dsp.resetGraphicEq,
            child: const Text('Flat'),
          ),
          child: HardwareGraphicDeck(
            bandIndices: kGraphic6BandIndices,
            gainsDb: cfg.graphicBandGainsDb,
            filterTypes: cfg.graphicBandFilterTypes,
            preampDb: cfg.preampDb,
            enabled: cfg.graphicEqEnabled && !dsp.isGlobalBypass,
            onPreampChanged: (v) =>
                dsp.updateConfig(cfg.copyWith(preampDb: v)),
            onBandChanged: (bandIdx, v) {
              final next = List<double>.from(cfg.graphicBandGainsDb);
              next[bandIdx] = v;
              var maxBoost = 0.0;
              for (final idx in kGraphic6BandIndices) {
                if (next[idx] > maxBoost) maxBoost = next[idx];
              }
              final bassTrim = cfg.bassEnabled ? 0.8 : 0.0;
              final autoPreamp =
                  -((maxBoost * 0.40) + bassTrim).clamp(0.0, 5.5);
              dsp.updateConfig(
                cfg.copyWith(
                  globalBypass: false,
                  gainStagingEnabled: true,
                  preampDb: double.parse(autoPreamp.toStringAsFixed(2)),
                  graphicEqEnabled: true,
                  graphicMode: DspGraphicMode.band6,
                  graphicBandGainsDb: next,
                  limiterEnabled: true,
                  limiterCeilingDb:
                      cfg.limiterCeilingDb > -0.8 ? -1.0 : cfg.limiterCeilingDb,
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
        DspSectionCard(
          title: 'System-Wide Global Equalizer',
          subtitle: globalEq.supported
              ? globalEq.statusMessage
              : 'External app EQ unavailable on this OS',
          enabled: globalEq.supported ? globalEq.enabled : null,
          onToggle: globalEq.supported
              ? (v) => dsp.setGlobalEqualizerEnabled(v)
              : null,
          trailing: globalEq.supported
              ? IconButton(
                  tooltip: 'Refresh external sessions',
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 19,
                    color: AppColors.accentSoft,
                  ),
                  onPressed: dsp.refreshGlobalEqualizerStatus,
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dsp.globalEqPlatformNote,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
              if (globalEq.supported) ...[
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: globalEq.globalMixFallback,
                  onChanged: dsp.setGlobalMixFallback,
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text(
                    'Global Mix Fallback (Session 0)',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Compatibility mode for players that do not broadcast an audio session ID (device dependent)',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 2: 10 / 15 / 31-Band ISO Graphic Equalizer with per-band filter types
class GraphicEqualizerPanel extends StatelessWidget {
  const GraphicEqualizerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  List<int> _visibleIndices(DspGraphicMode mode) {
    switch (mode) {
      case DspGraphicMode.band6:
        return kGraphic6BandIndices;
      case DspGraphicMode.band10:
        return kGraphic10BandIndices;
      case DspGraphicMode.band15:
        return kGraphic15BandIndices;
      case DspGraphicMode.band31:
        return List<int>.generate(31, (i) => i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final indices = _visibleIndices(cfg.graphicMode);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        ValueListenableBuilder<DspTelemetrySnapshot>(
          valueListenable: dsp.telemetryNotifier,
          builder: (_, t, _) => FrequencyResponseGraph(
            responseDb: dsp.frequencyResponseDb,
            outputSpectrum: t.outputSpectrum,
            bypassed: dsp.isGlobalBypass || !cfg.graphicEqEnabled,
            height: 155,
          ),
        ),
        const SizedBox(height: 12),
        DspSectionCard(
          title: 'Graphic Equalizer (${cfg.graphicMode.label})',
          subtitle: 'ISO 1/3-octave RBJ Biquads • Peaking / Shelf / HPF / LPF',
          enabled: cfg.graphicEqEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(graphicEqEnabled: v)),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<DspGraphicMode>(
                      segments: const [
                        ButtonSegment(value: DspGraphicMode.band10, label: Text('10')),
                        ButtonSegment(value: DspGraphicMode.band15, label: Text('15')),
                        ButtonSegment(value: DspGraphicMode.band31, label: Text('31')),
                      ],
                      selected: {cfg.graphicMode},
                      onSelectionChanged: (sel) => dsp.updateConfig(
                        cfg.copyWith(graphicMode: sel.first),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: dsp.resetGraphicEq,
                    child: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              HardwareGraphicDeck(
                bandIndices: indices,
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
                      cfg.copyWith(graphicBandFilterTypes: nextTypes));
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Panel 3: Multi-Node Parametric Equalizer
class ParametricEqualizerPanel extends StatefulWidget {
  const ParametricEqualizerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  @override
  State<ParametricEqualizerPanel> createState() => _ParametricEqualizerPanelState();
}

class _ParametricEqualizerPanelState extends State<ParametricEqualizerPanel> {
  int _selectedIdx = 0;

  @override
  Widget build(BuildContext context) {
    final dsp = widget.dsp;
    final cfg = dsp.config;
    final nodes = cfg.parametricNodes;
    final selected = nodes[_selectedIdx];

    void updateNode(int index, ParametricNodeConfig nextNode) {
      final updated = List<ParametricNodeConfig>.from(nodes);
      updated[index] = nextNode;
      dsp.updateConfig(cfg.copyWith(parametricNodes: updated));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        FrequencyResponseGraph(
          responseDb: dsp.frequencyResponseDb,
          parametricNodes: nodes,
          showParametricNodes: true,
          bypassed: dsp.isGlobalBypass || !cfg.parametricEqEnabled,
          height: 170,
        ),
        const SizedBox(height: 12),
        DspSectionCard(
          title: 'Parametric Equalizer (12 Nodes)',
          subtitle: 'Peak, Low/High Shelf, HPF, LPF, Notch, Band Pass',
          enabled: cfg.parametricEqEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(parametricEqEnabled: v)),
          trailing: IconButton(
            tooltip: 'Enable next inactive node',
            icon: const Icon(Icons.add_circle_outline_rounded, color: AppColors.accentBright),
            onPressed: () {
              final nextOff = nodes.indexWhere((n) => !n.enabled);
              if (nextOff != -1) {
                setState(() => _selectedIdx = nextOff);
                updateNode(nextOff, nodes[nextOff].copyWith(enabled: true));
              }
            },
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(nodes.length, (i) {
                  final n = nodes[i];
                  final isSel = i == _selectedIdx;
                  return ChoiceChip(
                    label: Text('N${i + 1} ${formatFreqHz(n.frequencyHz)}'),
                    selected: isSel,
                    onSelected: (_) => setState(() => _selectedIdx = i),
                    selectedColor: AppColors.steelAccent,
                    backgroundColor: n.enabled
                        ? AppColors.oxfordBlue
                        : AppColors.backgroundBlack,
                    side: BorderSide(
                      color: n.enabled ? AppColors.accentBright : AppColors.chipBorder,
                    ),
                  );
                }),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<DspFilterType>(
                      initialValue: selected.filterType,
                      decoration: const InputDecoration(
                        labelText: 'Filter Type',
                        isDense: true,
                      ),
                      items: DspFilterType.values
                          .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                          .toList(),
                      onChanged: (t) {
                        if (t != null) {
                          updateNode(_selectedIdx, selected.copyWith(filterType: t));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    children: [
                      const Text('Active', style: TextStyle(fontSize: 11)),
                      Switch(
                        value: selected.enabled,
                        onChanged: (v) =>
                            updateNode(_selectedIdx, selected.copyWith(enabled: v)),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Reset & disable node',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                    onPressed: () => updateNode(
                      _selectedIdx,
                      selected.copyWith(enabled: false, gainDb: 0.0, qFactor: 1.4),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DspSliderTile(
                label: 'Center Frequency',
                valueText: '${selected.frequencyHz.round()} Hz',
                value: selected.frequencyHz,
                min: 20.0,
                max: 20000.0,
                onChanged: (v) =>
                    updateNode(_selectedIdx, selected.copyWith(frequencyHz: v, enabled: true)),
              ),
              DspSliderTile(
                label: 'Gain',
                valueText: '${selected.gainDb.toStringAsFixed(1)} dB',
                value: selected.gainDb,
                min: -24.0,
                max: 24.0,
                divisions: 96,
                onChanged: (v) =>
                    updateNode(_selectedIdx, selected.copyWith(gainDb: v, enabled: true)),
              ),
              DspSliderTile(
                label: 'Q Factor (Bandwidth)',
                valueText: selected.qFactor.toStringAsFixed(2),
                value: selected.qFactor,
                min: 0.2,
                max: 16.0,
                onChanged: (v) =>
                    updateNode(_selectedIdx, selected.copyWith(qFactor: v, enabled: true)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
