import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../dsp/models/dsp_presets.dart';
import '../../../state/dsp_provider.dart';
import '../widgets/dsp_graphs.dart';
import '../widgets/dsp_studio_widgets.dart';

/// Panel 1: Main Equalizer (Master Overview, Preamp, Interactive Curve, Quick Toggles, Pipeline Order)
class MainEqualizerPanel extends StatelessWidget {
  const MainEqualizerPanel({
    super.key,
    required this.dsp,
    required this.onJumpToPanel,
  });

  final DspProvider dsp;
  final ValueChanged<int> onJumpToPanel;

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final activePreset = dsp.findPresetById(dsp.activePresetId);
    final globalEq = dsp.globalEqState;

    return ListView(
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
            height: 170,
          ),
        ),
        const SizedBox(height: 12),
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
                if (globalEq.enabled && globalEq.sessions.isNotEmpty) ...[
                  const Divider(height: 12),
                  const Text(
                    'Attached External Apps',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentSoft,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...globalEq.sessions.map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(
                            s.active
                                ? Icons.graphic_eq_rounded
                                : Icons.warning_amber_rounded,
                            size: 16,
                            color: s.active ? AppColors.success : AppColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${s.appLabel} (#${s.sessionId}) • ${s.backendName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        DspSectionCard(
          title: 'Active Preset & Gain Staging',
          subtitle: activePreset?.name ?? 'Custom',
          trailing: TextButton(
            onPressed: () => onJumpToPanel(11),
            child: const Text('All Presets'),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: kBuiltInDspPresets.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final preset = kBuiltInDspPresets[idx];
                    final selected = dsp.activePresetId == preset.id;
                    return ChoiceChip(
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
              const SizedBox(height: 10),
              DspSliderTile(
                label: 'Input Trim Gain',
                valueText: '${cfg.inputGainDb.toStringAsFixed(1)} dB',
                value: cfg.inputGainDb,
                min: -18.0,
                max: 12.0,
                divisions: 60,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(inputGainDb: v)),
              ),
              DspSliderTile(
                label: 'EQ Preamp Headroom',
                valueText: '${cfg.preampDb.toStringAsFixed(1)} dB',
                value: cfg.preampDb,
                min: -18.0,
                max: 12.0,
                divisions: 60,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(preampDb: v)),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'DSP Modules Quick Matrix',
          subtitle: 'Individual real-time enable/bypass switches',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ModulePill(
                label: 'Graphic EQ',
                enabled: cfg.graphicEqEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(graphicEqEnabled: !cfg.graphicEqEnabled),
                ),
                onOpen: () => onJumpToPanel(1),
              ),
              _ModulePill(
                label: 'Parametric EQ',
                enabled: cfg.parametricEqEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(parametricEqEnabled: !cfg.parametricEqEnabled),
                ),
                onOpen: () => onJumpToPanel(2),
              ),
              _ModulePill(
                label: 'Ultra Bass',
                enabled: cfg.bassEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(bassEnabled: !cfg.bassEnabled),
                ),
                onOpen: () => onJumpToPanel(3),
              ),
              _ModulePill(
                label: 'Harmonic Bass',
                enabled: cfg.harmonicBassEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(harmonicBassEnabled: !cfg.harmonicBassEnabled),
                ),
                onOpen: () => onJumpToPanel(4),
              ),
              _ModulePill(
                label: 'Dynamic EQ',
                enabled: cfg.dynamicEqEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(dynamicEqEnabled: !cfg.dynamicEqEnabled),
                ),
                onOpen: () => onJumpToPanel(5),
              ),
              _ModulePill(
                label: 'Multiband Comp',
                enabled: cfg.multibandEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(multibandEnabled: !cfg.multibandEnabled),
                ),
                onOpen: () => onJumpToPanel(6),
              ),
              _ModulePill(
                label: 'Limiter',
                enabled: cfg.limiterEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(limiterEnabled: !cfg.limiterEnabled),
                ),
                onOpen: () => onJumpToPanel(7),
              ),
              _ModulePill(
                label: 'Stereo Spatial',
                enabled: cfg.stereoEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(stereoEnabled: !cfg.stereoEnabled),
                ),
                onOpen: () => onJumpToPanel(8),
              ),
              _ModulePill(
                label: 'Reverb / Vocal / Exciter',
                enabled: cfg.reverbEnabled || cfg.vocalEnabled || cfg.exciterEnabled,
                onToggle: () => dsp.updateConfig(
                  cfg.copyWith(reverbEnabled: !cfg.reverbEnabled),
                ),
                onOpen: () => onJumpToPanel(9),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'Configurable Signal Chain Order',
          subtitle: 'Input/Preamp first • Reorder modular stages • True-Peak Limiter last',
          trailing: TextButton(
            onPressed: () => dsp.updateConfig(
              cfg.copyWith(moduleOrder: const [0, 1, 2, 3, 4, 5, 6]),
            ),
            child: const Text('Default'),
          ),
          child: ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cfg.moduleOrder.length,
            onReorderItem: (oldIndex, newIndex) {
              final nextOrder = List<int>.from(cfg.moduleOrder);
              final item = nextOrder.removeAt(oldIndex);
              nextOrder.insert(newIndex, item);
              dsp.updateConfig(cfg.copyWith(moduleOrder: nextOrder));
            },
            itemBuilder: (_, idx) {
              final stage = DspPipelineStage.fromId(cfg.moduleOrder[idx]);
              return Container(
                key: ValueKey('stage_${stage.nativeId}'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.oxfordBlue.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.chipBorder),
                ),
                child: Row(
                  children: [
                    Text(
                      '${idx + 1}.',
                      style: const TextStyle(
                        color: AppColors.accentBright,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        stage.label,
                        style: const TextStyle(color: AppColors.textPrimary),
                      ),
                    ),
                    const Icon(Icons.drag_handle_rounded, color: AppColors.textSecondary, size: 18),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ModulePill extends StatelessWidget {
  const _ModulePill({
    required this.label,
    required this.enabled,
    required this.onToggle,
    required this.onOpen,
  });

  final String label;
  final bool enabled;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      onLongPress: onOpen,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: enabled ? AppColors.steelBlue : AppColors.oxfordBlue.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: enabled ? AppColors.accentBright : AppColors.chipBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              enabled ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
              size: 15,
              color: enabled ? AppColors.success : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: enabled ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Panel 2: 10 / 15 / 31-Band ISO Graphic Equalizer with per-band filter types
class GraphicEqualizerPanel extends StatelessWidget {
  const GraphicEqualizerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  List<int> _visibleIndices(DspGraphicMode mode) {
    switch (mode) {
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
              DspSliderTile(
                label: 'Preamp',
                valueText: '${cfg.preampDb.toStringAsFixed(1)} dB',
                value: cfg.preampDb,
                min: -18.0,
                max: 12.0,
                divisions: 60,
                onChanged: (v) => dsp.updateConfig(cfg.copyWith(preampDb: v)),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 270,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: indices.length,
                  itemBuilder: (_, pos) {
                    final bandIdx = indices[pos];
                    final freq = kIso31CenterFrequencies[bandIdx];
                    final gain = cfg.graphicBandGainsDb[bandIdx];
                    final filterCode = cfg.graphicBandFilterTypes[bandIdx];
                    final filterType = DspFilterType.fromCode(filterCode);

                    return Container(
                      width: 56,
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      decoration: BoxDecoration(
                        color: AppColors.oxfordBlue.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.chipBorder),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: gain.abs() > 0.1
                                  ? AppColors.accentBright
                                  : AppColors.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: gain.clamp(-18.0, 18.0),
                                min: -18.0,
                                max: 18.0,
                                onChanged: (v) {
                                  final next = List<double>.from(cfg.graphicBandGainsDb);
                                  next[bandIdx] = v;
                                  dsp.updateConfig(cfg.copyWith(graphicBandGainsDb: next));
                                },
                              ),
                            ),
                          ),
                          Text(
                            formatFreqHz(freq),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          PopupMenuButton<int>(
                            tooltip: 'Filter Type: ${filterType.label}',
                            initialValue: filterCode,
                            onSelected: (code) {
                              final nextTypes = List<int>.from(cfg.graphicBandFilterTypes);
                              nextTypes[bandIdx] = code;
                              dsp.updateConfig(
                                  cfg.copyWith(graphicBandFilterTypes: nextTypes));
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 0, child: Text('Peak')),
                              PopupMenuItem(value: 1, child: Text('Low Shelf')),
                              PopupMenuItem(value: 2, child: Text('High Shelf')),
                              PopupMenuItem(value: 3, child: Text('High Pass')),
                              PopupMenuItem(value: 4, child: Text('Low Pass')),
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.midnightNavy,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _shortFilter(filterType),
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: AppColors.accentSoft,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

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
