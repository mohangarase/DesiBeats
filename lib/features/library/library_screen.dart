import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/entities/song.dart';
import '../../state/auth_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../favourites/favourites_screen.dart';
import '../playlist/playlist_details_screen.dart';
import '../profile/profile_screen.dart';

enum _LibraryFilter { all, playlists, songs }

enum _LibrarySort { recent, alphabetical }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.onNavigateToAddMusic});

  final VoidCallback onNavigateToAddMusic;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.all;
  _LibrarySort _sort = _LibrarySort.recent;
  bool _gridMode = false;

  Future<void> _showCreatePlaylistDialog() async {
    final controller = TextEditingController();
    final descController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Playlist'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: controller,
                autofocus: true,
                validator: Validators.playlistName,
                decoration: const InputDecoration(
                  labelText: 'Playlist name',
                  hintText: 'Midnight Focus',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: descController,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  hintText: 'Ambient & instrumental favourites',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await context.read<LibraryProvider>().createPlaylist(
            name: controller.text.trim(),
            description: descController.text.trim(),
          );
    }
    controller.dispose();
    descController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();

    final playlists = List<Playlist>.from(library.playlists);
    final songs = List<Song>.from(library.songs);

    if (_sort == _LibrarySort.alphabetical) {
      playlists.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      songs.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // Top Spotify "Your Library" AppBar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ProfileScreen(),
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 17,
                    backgroundColor: AppColors.steelAccent,
                    child: Text(
                      auth.user?.initials ?? 'N',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your Library',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Add Music URL',
                  onPressed: widget.onNavigateToAddMusic,
                  icon: const Icon(Icons.add_link_rounded),
                ),
                IconButton(
                  tooltip: 'Create Playlist',
                  onPressed: _showCreatePlaylistDialog,
                  icon: const Icon(Icons.add_rounded, size: 28),
                ),
              ],
            ),
          ),

          // Filter Chips ("All", "Playlists", "Songs")
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(
              children: [
                _LibChip(
                  label: 'All',
                  selected: _filter == _LibraryFilter.all,
                  onTap: () => setState(() => _filter = _LibraryFilter.all),
                ),
                const SizedBox(width: 8),
                _LibChip(
                  label: 'Playlists',
                  selected: _filter == _LibraryFilter.playlists,
                  onTap: () =>
                      setState(() => _filter = _LibraryFilter.playlists),
                ),
                const SizedBox(width: 8),
                _LibChip(
                  label: 'Songs',
                  selected: _filter == _LibraryFilter.songs,
                  onTap: () => setState(() => _filter = _LibraryFilter.songs),
                ),
              ],
            ),
          ),

          // Sort + View Toggle Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                InkWell(
                  onTap: () {
                    setState(() {
                      _sort = _sort == _LibrarySort.recent
                          ? _LibrarySort.alphabetical
                          : _LibrarySort.recent;
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.swap_vert_rounded,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _sort == _LibrarySort.recent
                              ? 'Recently added'
                              : 'Alphabetical',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => setState(() => _gridMode = !_gridMode),
                  icon: Icon(
                    _gridMode
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          // Body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 110),
              children: [
                // Pinned Liked Songs Tile
                if (_filter != _LibraryFilter.songs)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    ),
                    leading: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        gradient: AppColors.favouritesGradient,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.favorite_rounded,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    title: const Text('Liked Songs'),
                    subtitle: Text(
                      'Pinned • ${library.favouriteSongs.length} songs',
                    ),
                    trailing: const Icon(
                      Icons.push_pin_rounded,
                      size: 16,
                      color: AppColors.accentBright,
                    ),
                  ),

                // Playlists Section
                if (_filter != _LibraryFilter.songs) ...[
                  if (_gridMode && playlists.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: playlists.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.85,
                        ),
                        itemBuilder: (_, index) {
                          final playlist = playlists[index];
                          final pSongs = library.songsInPlaylist(playlist);
                          return GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PlaylistDetailsScreen(
                                  playlistId: playlist.id,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: ArtworkImage(
                                    imageUrl: pSongs.isNotEmpty
                                        ? pSongs.first.thumbnailUrl
                                        : null,
                                    size: double.infinity,
                                    borderRadius: 12,
                                    fallbackIcon: Icons.queue_music_rounded,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  playlist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                                Text(
                                  'Playlist • ${pSongs.length} songs',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    )
                  else
                    ...playlists.map((playlist) {
                      final pSongs = library.songsInPlaylist(playlist);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                PlaylistDetailsScreen(playlistId: playlist.id),
                          ),
                        ),
                        leading: ArtworkImage(
                          imageUrl: pSongs.isNotEmpty
                              ? pSongs.first.thumbnailUrl
                              : null,
                          size: 56,
                          borderRadius: 8,
                          fallbackIcon: Icons.queue_music_rounded,
                        ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('Playlist • ${pSongs.length} songs'),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.textMuted,
                        ),
                      );
                    }),
                ],

                // Songs Section
                if (_filter != _LibraryFilter.playlists) ...[
                  if (songs.isEmpty && _filter == _LibraryFilter.songs)
                    EmptyStateView(
                      icon: Icons.music_off_rounded,
                      title: 'No saved songs yet',
                      subtitle:
                          'Add tracks via YouTube URLs to listen anytime.',
                      actionLabel: 'Add Music URL',
                      onAction: widget.onNavigateToAddMusic,
                    )
                  else ...[
                    if (songs.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text(
                          'Songs (${songs.length})',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ...songs.map(
                      (song) => SongTile(
                        song: song,
                        isActive: player.currentSong?.id == song.id,
                        isPlaying: player.isPlaying,
                        onTap: () => player.playSong(song, queue: songs),
                        onToggleFavourite: () async {
                          await library.toggleFavourite(song);
                          player.syncSongsFromLibrary(library.songs);
                        },
                        onMoreTap: () => showTrackOptionsSheet(context, song),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibChip extends StatelessWidget {
  const _LibChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.steelAccent : AppColors.oxfordBlue,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? AppColors.accentBright : AppColors.chipBorder,
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
