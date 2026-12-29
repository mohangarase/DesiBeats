import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/config/firebase_bootstrap.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../state/dsp_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../../state/settings_provider.dart';
import '../equalizer/dsp_studio_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _clearRecents(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear recently played?',
      message:
          'This clears your listening history without touching your audio files.',
      confirmLabel: 'Clear History',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await context.read<LibraryProvider>().clearRecentlyPlayed();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recently played history cleared')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsProv = context.watch<SettingsProvider>();
    final settings = settingsProv.settings;
    final library = context.watch<LibraryProvider>();
    final dsp = context.watch<DspProvider>();
    final player = context.read<PlayerProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const _SectionLabel('Playback'),
          Card(
            color: AppColors.backgroundDarkGrey,
            child: Column(
              children: [
                SwitchListTile(
                  value: settings.autoplayQueue,
                  onChanged: (v) async {
                    await settingsProv.setAutoplayQueue(v);
                    player.setAutoplayEnabled(v);
                  },
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Autoplay queue'),
                  subtitle: const Text(
                    'Automatically continue to the next track when a song ends',
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.gaplessTransition,
                  onChanged: settingsProv.setGaplessTransition,
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Smooth track transitions'),
                  subtitle: const Text(
                    'Pre-load local audio transitions between tracks',
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.normalizeAudioLevel,
                  onChanged: settingsProv.setNormalizeAudioLevel,
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Audio loudness preference'),
                  subtitle: const Text(
                    'Maintain consistent playback levels across songs',
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: dsp.globalEqState.enabled,
                  onChanged: dsp.globalEqSupported
                      ? (v) => dsp.setGlobalEqualizerEnabled(v)
                      : null,
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('System-Wide Global Equalizer'),
                  subtitle: Text(
                    dsp.globalEqSupported
                        ? dsp.globalEqState.statusMessage
                        : 'External app EQ unsupported by OS sandbox',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.equalizer_rounded,
                    color: AppColors.accentBright,
                  ),
                  title: const Text('DesiBeats DSP Audio Engine'),
                  subtitle: const Text(
                    '31-band EQ, Parametric EQ, Ultra Bass, Multiband Comp & Limiter',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => DspStudioScreen.open(context),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          const _SectionLabel('Local Storage & Scanner'),
          Card(
            color: AppColors.backgroundDarkGrey,
            child: Column(
              children: [
                SwitchListTile(
                  value: settings.filterShortClips,
                  onChanged: (v) async {
                    await settingsProv.setFilterShortClips(v);
                    library.setFilterShortClips(v);
                    await library.scanDeviceMusic();
                  },
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Ignore short clips (< 5s)'),
                  subtitle: const Text(
                    'Skip short notification tones and voice blips during scan',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.accentSoft,
                  ),
                  title: const Text('Rescan device music'),
                  subtitle: Text(
                    '${library.songs.length} songs across ${library.folders.length} folders',
                  ),
                  trailing: library.isScanning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: library.isScanning
                      ? null
                      : () async {
                          if (library.hasPermission) {
                            await library.scanDeviceMusic();
                          } else {
                            await library.requestPermissionAndScan();
                          }
                        },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    FirebaseBootstrap.isFirebaseAvailable
                        ? Icons.cloud_done_outlined
                        : Icons.storage_outlined,
                    color: AppColors.accentSoft,
                  ),
                  title: const Text('Account Sync Status'),
                  subtitle: Text(
                    FirebaseBootstrap.statusMessage ??
                        'Private Device Vault',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          const _SectionLabel('Privacy & History'),
          Card(
            color: AppColors.backgroundDarkGrey,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.history_toggle_off_rounded,
                    color: AppColors.warning,
                  ),
                  title: const Text('Clear recently played'),
                  subtitle: const Text(
                    'Reset listening history without deleting audio files',
                  ),
                  onTap: () => _clearRecents(context),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          const _SectionLabel('About ${AppConfig.appName}'),
          const Card(
            color: AppColors.backgroundDarkGrey,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Local Music-Only Player',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Nocturne plays audio files stored locally on your device across All Songs and Folders, with background lock-screen controls, personal playlists, and favourites.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: AppColors.accentSoft,
          letterSpacing: 1.0,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
