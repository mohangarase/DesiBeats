import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../state/auth_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../favourites/favourites_screen.dart';
import '../settings/settings_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _editName(BuildContext context, String currentName) async {
    final controller = TextEditingController(text: currentName);
    final formKey = GlobalKey<FormState>();

    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Display Name'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            validator: Validators.displayName,
            decoration: const InputDecoration(labelText: 'Display name'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                Navigator.of(ctx).pop(controller.text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newName != null && context.mounted) {
      await context.read<AuthProvider>().updateDisplayName(newName);
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Sign out?',
      message:
          'Your personal music library stays private to your account and will be ready when you return.',
      confirmLabel: 'Sign Out',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;

    await context.read<PlayerProvider>().reset();
    if (!context.mounted) return;
    await context.read<AuthProvider>().signOut();
    if (context.mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final library = context.watch<LibraryProvider>();
    final user = auth.user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsScreen(),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: AppColors.heroHeaderGradient,
        ),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [AppColors.steelAccent, AppColors.steelBlue],
                  ),
                  border: Border.all(color: AppColors.accentSoft, width: 2),
                ),
                child: Center(
                  child: Text(
                    user?.initials ?? 'N',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    user?.displayName ?? 'Music Listener',
                    style: Theme.of(context).textTheme.headlineMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Edit name',
                  onPressed: user == null
                      ? null
                      : () => _editName(context, user.displayName),
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: AppColors.accentSoft,
                  ),
                ),
              ],
            ),
            Text(
              user?.email ?? '',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.oxfordBlue,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.chipBorder),
                ),
                child: Text(
                  auth.isCloudAuth
                      ? 'Private Cloud Library (Firestore)'
                      : 'Private Device Vault',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.accentSoft,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),

            // Library Stats Grid
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.9,
              children: [
                _StatCard(
                  label: 'Saved Tracks',
                  value: '${library.songs.length}',
                  icon: Icons.music_note_rounded,
                ),
                _StatCard(
                  label: 'Playlists',
                  value: '${library.playlists.length}',
                  icon: Icons.queue_music_rounded,
                ),
                _StatCard(
                  label: 'Favourites',
                  value: '${library.favouriteSongs.length}',
                  icon: Icons.favorite_rounded,
                ),
                _StatCard(
                  label: 'Recently Played',
                  value: '${library.recentlyPlayedSongs.length}',
                  icon: Icons.history_rounded,
                ),
              ],
            ),
            const SizedBox(height: 24),

            Card(
              color: AppColors.backgroundDarkGrey,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.favorite_outline_rounded,
                      color: AppColors.accentSoft,
                    ),
                    title: const Text('Liked Songs'),
                    subtitle: Text('${library.favouriteSongs.length} tracks'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.settings_outlined,
                      color: AppColors.accentSoft,
                    ),
                    title: const Text('Playback & API Settings'),
                    subtitle: const Text('Configure YouTube Data API v3 & audio'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SettingsScreen(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            OutlinedButton.icon(
              onPressed: () => _signOut(context),
              icon: const Icon(Icons.logout_rounded, color: AppColors.error),
              label: const Text(
                'Sign Out',
                style: TextStyle(color: AppColors.error),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppColors.error.withValues(alpha: 0.6)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.oxfordBlue.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.chipBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.accentBright),
              const Spacer(),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ],
          ),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
