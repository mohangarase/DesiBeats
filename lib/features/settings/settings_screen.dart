import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/config/firebase_bootstrap.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../../state/settings_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _editApiKey(BuildContext context, String currentKey) async {
    final controller = TextEditingController(text: currentKey);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('YouTube Data API v3 Key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Optional override for fetching full track durations and snippet metadata via YouTube Data API v3.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'API Key',
                hintText: 'AIzaSy...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (saved != null && context.mounted) {
      await context.read<SettingsProvider>().setCustomYoutubeApiKey(saved);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved.isEmpty
                  ? 'Cleared custom YouTube Data API key'
                  : 'Saved YouTube Data API key',
            ),
          ),
        );
      }
    }
  }

  Future<void> _clearRecents(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear recently played?',
      message: 'This clears your listening history without deleting any saved songs.',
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
    final player = context.read<PlayerProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _SectionLabel('Playback'),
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
                    'Pre-buffer track metadata transitions between songs',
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
                    'Prefer consistent playback levels across tracks',
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.dataSaverThumbnails,
                  onChanged: settingsProv.setDataSaverThumbnails,
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Artwork data saver'),
                  subtitle: const Text(
                    'Use lighter thumbnail caches on metered connections',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          _SectionLabel('YouTube Data API v3 & Cloud Sync'),
          Card(
            color: AppColors.backgroundDarkGrey,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.key_rounded,
                    color: AppColors.accentSoft,
                  ),
                  title: const Text('YouTube Data API v3 Key'),
                  subtitle: Text(
                    settingsProv.hasYoutubeApiKey
                        ? 'Configured (${settings.customYoutubeApiKey.isNotEmpty ? 'Custom Key' : 'Environment Key'})'
                        : 'Using oEmbed fallback • Tap to add Data API v3 key',
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: () =>
                      _editApiKey(context, settings.customYoutubeApiKey),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    FirebaseBootstrap.isFirebaseAvailable
                        ? Icons.cloud_done_outlined
                        : Icons.storage_outlined,
                    color: AppColors.accentSoft,
                  ),
                  title: const Text('Backend Storage Status'),
                  subtitle: Text(
                    FirebaseBootstrap.statusMessage ??
                        'Checking Firebase status...',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          _SectionLabel('Privacy & History'),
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
                  subtitle: const Text('Reset listening history on your account'),
                  onTap: () => _clearRecents(context),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          _SectionLabel('About ${AppConfig.appName}'),
          Card(
            color: AppColors.backgroundDarkGrey,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Music-Only Streaming Policy',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Nocturne uses YouTube Data API v3 for track metadata and the official YouTube embedded player for compliant playback. No audio extraction, downloading, or video browsing feeds are included.',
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
