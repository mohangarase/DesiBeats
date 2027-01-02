import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../dsp/models/audio_device_profile.dart';
import '../../../dsp/models/dsp_models.dart';
import '../../../dsp/models/dsp_presets.dart';
import '../../../state/dsp_provider.dart';
import '../widgets/dsp_studio_widgets.dart';

/// Panel 12: Preset Manager (17 Built-in Presets + Custom CRUD + Versioned JSON Import/Export)
class PresetManagerPanel extends StatelessWidget {
  const PresetManagerPanel({super.key, required this.dsp});

  final DspProvider dsp;

  Future<void> _showSaveDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Current DSP Preset'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Preset Name',
            hintText: 'e.g. Night Bass IEM',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (saved != null && saved.isNotEmpty) {
      await dsp.saveCustomPreset(name: saved);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved preset "$saved"')),
        );
      }
    }
  }

  Future<void> _showImportDialog(BuildContext context) async {
    final jsonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import DSP Profile JSON'),
        content: TextField(
          controller: jsonCtrl,
          maxLines: 7,
          decoration: const InputDecoration(
            hintText: 'Paste exported DesiBeats preset JSON...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    final raw = jsonCtrl.text.trim();
    jsonCtrl.dispose();
    if (ok == true && raw.isNotEmpty) {
      try {
        final imported = await dsp.importPresetJson(raw);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Imported & applied "${imported.name}"')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Invalid preset JSON: $e')),
          );
        }
      }
    }
  }

  Future<void> _exportPreset(BuildContext context, DspPreset preset) async {
    final jsonText = preset.toExportJson();
    await Clipboard.setData(ClipboardData(text: jsonText));
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Export "${preset.name}"'),
        content: SingleChildScrollView(
          child: SelectableText(
            jsonText,
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done (Copied to Clipboard)'),
          ),
        ],
      ),
    );
  }

  Future<void> _renamePreset(BuildContext context, DspPreset preset) async {
    final ctrl = TextEditingController(text: preset.name);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Preset'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next != null && next.isNotEmpty) {
      await dsp.renameCustomPreset(preset.id, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeId = dsp.activePresetId;
    final presets = dsp.allPresets;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Preset Actions',
          subtitle: 'Full multi-module DSP configuration persistence (v1 JSON)',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () => _showSaveDialog(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Save Current'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showImportDialog(context),
                icon: const Icon(Icons.file_download_outlined, size: 18),
                label: const Text('Import JSON'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportPreset(
                  context,
                  dsp.findPresetById(activeId) ??
                      DspPreset(
                        id: 'current',
                        name: 'Current Export',
                        category: 'Custom',
                        description: 'Current DesiBeats DSP setup',
                        config: dsp.config,
                      ),
                ),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Export Active'),
              ),
            ],
          ),
        ),
        DspSectionCard(
          title: 'All Presets (${presets.length})',
          subtitle: 'Includes 17 built-in studio profiles + user presets',
          child: Column(
            children: presets.map((preset) {
              final selected = preset.id == activeId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: selected
                      ? AppColors.steelBlue.withValues(alpha: 0.7)
                      : AppColors.oxfordBlue.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: selected ? AppColors.accentBright : AppColors.chipBorder,
                    ),
                  ),
                  child: ListTile(
                  onTap: () => dsp.applyPreset(preset),
                  leading: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.graphic_eq_rounded,
                    color: selected ? AppColors.accentBright : AppColors.textSecondary,
                  ),
                  title: Text(
                    preset.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${preset.category} • ${preset.description}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      if (action == 'export') {
                        await _exportPreset(context, preset);
                      } else if (action == 'rename') {
                        await _renamePreset(context, preset);
                      } else if (action == 'overwrite') {
                        await dsp.overwriteCustomPreset(preset.id);
                      } else if (action == 'delete') {
                        await dsp.deleteCustomPreset(preset.id);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'export', child: Text('Export / Share JSON')),
                      if (!preset.isBuiltIn) ...[
                        const PopupMenuItem(value: 'rename', child: Text('Rename')),
                        const PopupMenuItem(value: 'overwrite', child: Text('Save Current Here')),
                        const PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ],
                  ),
                ),
              ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

/// Panel 13: Device-Specific Profiles & Headphone Frequency Response Calibration
class DeviceProfilesAndCalibrationPanel extends StatelessWidget {
  const DeviceProfilesAndCalibrationPanel({super.key, required this.dsp});

  final DspProvider dsp;

  Future<void> _importCalDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Headphone Calibration JSON'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'Paste DesiBeats calibration JSON...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    final raw = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && raw.isNotEmpty) {
      try {
        final cal = await dsp.importCalibrationJson(raw);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Loaded calibration "${cal.name}"')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Invalid calibration JSON: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = dsp.config;
    final calibrations = dsp.allCalibrationProfiles;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        DspSectionCard(
          title: 'Earbud & Speaker Anti-Clip Safety',
          subtitle: 'Prevents Bluetooth AAC/SBC crackling when bass & vocals play loud',
          enabled: cfg.limiterEnabled,
          onToggle: (v) => dsp.updateConfig(cfg.copyWith(limiterEnabled: v)),
          child: DspSliderTile(
            key: const ValueKey('earbud_safety_ceiling_slider'),
            label: 'Earbud Safe Output Ceiling',
            valueText: '${cfg.limiterCeilingDb.toStringAsFixed(1)} dBTP',
            value: cfg.limiterCeilingDb.clamp(-3.0, -0.3),
            min: -3.0,
            max: -0.3,
            divisions: 27,
            onChanged: (v) =>
                dsp.updateConfig(cfg.copyWith(limiterCeilingDb: v)),
          ),
        ),
        DspSectionCard(
          title: 'Active Output Hardware',
          subtitle: '${dsp.connectedDeviceName} (${dsp.connectedRoute.label})',
          trailing: IconButton(
            tooltip: 'Refresh device capabilities',
            icon: const Icon(Icons.refresh_rounded, color: AppColors.accentBright),
            onPressed: dsp.refreshDiagnostics,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Native Sample Rate: ${dsp.diagnostics.sampleRate} Hz • Supported: ${dsp.supportedSampleRates.join(", ")} Hz',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: dsp.autoSwitchDeviceProfile,
                onChanged: dsp.setAutoSwitchDeviceProfile,
                title: const Text('Auto-Switch Profile on Route Change'),
                subtitle: const Text(
                  'Automatically loads saved EQ & sound profile when plugging headphones or connecting Bluetooth',
                ),
              ),
              const Divider(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AudioDeviceRouteType.values.map((route) {
                  final selected = dsp.selectedProfileRoute == route;
                  final prof = dsp.profileForRoute(route);
                  return ChoiceChip(
                    label: Text('${route.label} (${prof.presetId})'),
                    selected: selected,
                    onSelected: (_) => dsp.selectDeviceProfileRoute(route),
                    selectedColor: AppColors.steelAccent,
                    backgroundColor: AppColors.oxfordBlue,
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('save_named_device_profile_btn'),
                      icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                      label: Text('Save Profile for "${dsp.connectedDeviceName}"'),
                      onPressed: () async {
                        await dsp.saveProfileForConnectedDevice();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Saved custom profile for ${dsp.connectedDeviceName}',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (dsp.namedDeviceProfiles.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Saved Device-Specific Profiles',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentSoft,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: dsp.namedDeviceProfiles.entries.map((entry) {
                    final prof = entry.value;
                    final active = entry.key == dsp.activeConnectedDeviceProfileKey;
                    return InputChip(
                      label: Text('${prof.deviceLabel} (${prof.presetId})'),
                      selected: active,
                      selectedColor: AppColors.steelAccent,
                      onPressed: () => dsp.applyNamedDeviceProfile(entry.key),
                      onDeleted: () => dsp.deleteNamedDeviceProfile(entry.key),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        DspSectionCard(
          title: 'Headphone Calibration Correction',
          subtitle: 'Dedicated 8-band frequency response compensation layer',
          enabled: cfg.headphoneCalibrationEnabled,
          onToggle: (v) =>
              dsp.updateConfig(cfg.copyWith(headphoneCalibrationEnabled: v)),
          trailing: IconButton(
            tooltip: 'Import Calibration JSON',
            icon: const Icon(Icons.file_download_outlined, color: AppColors.accentBright),
            onPressed: () => _importCalDialog(context),
          ),
          child: Column(
            children: [
              ...calibrations.map((cal) {
                final selected = dsp.activeCalibrationId == cal.id &&
                    cfg.headphoneCalibrationEnabled;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: selected
                        ? AppColors.steelBlue.withValues(alpha: 0.7)
                        : AppColors.oxfordBlue.withValues(alpha: 0.45),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected ? AppColors.accentBright : AppColors.chipBorder,
                      ),
                    ),
                    child: ListTile(
                    onTap: () => dsp.applyCalibrationProfile(cal),
                    title: Text(cal.name),
                    subtitle: Text('${cal.deviceType} • ${cal.notes}',
                        style: const TextStyle(fontSize: 11.5)),
                    trailing: IconButton(
                      tooltip: 'Export Calibration JSON',
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: cal.toExportJson()),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Copied "${cal.name}" JSON to clipboard'),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  ),
                );
              }),
              const Divider(height: 18),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Manual Calibration Bands',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              ...List.generate(cfg.calibrationNodes.length, (i) {
                final node = cfg.calibrationNodes[i];
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Cal Band ${i + 1}: ${node.frequencyHz.round()} Hz (${node.filterType.label})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Switch(
                          value: node.enabled,
                          onChanged: (v) {
                            final next = List<ParametricNodeConfig>.from(cfg.calibrationNodes);
                            next[i] = node.copyWith(enabled: v);
                            dsp.updateConfig(cfg.copyWith(calibrationNodes: next));
                          },
                        ),
                      ],
                    ),
                    DspSliderTile(
                      label: 'Gain',
                      valueText: '${node.gainDb.toStringAsFixed(1)} dB',
                      value: node.gainDb,
                      min: -12.0,
                      max: 12.0,
                      onChanged: (v) {
                        final next = List<ParametricNodeConfig>.from(cfg.calibrationNodes);
                        next[i] = node.copyWith(gainDb: v, enabled: true);
                        dsp.updateConfig(
                          cfg.copyWith(
                            headphoneCalibrationEnabled: true,
                            calibrationNodes: next,
                          ),
                        );
                      },
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
