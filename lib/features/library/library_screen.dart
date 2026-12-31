import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../domain/entities/music_folder.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/entities/song.dart';
import '../../state/auth_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../favourites/favourites_screen.dart';
import '../folders/folder_details_screen.dart';
import '../playlist/playlist_details_screen.dart';
import '../profile/profile_screen.dart';

enum _LibraryFilter { all, folders, playlists, songs }

enum _LibrarySort { alphabetical, recent }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.onNavigateToFolders});

  final VoidCallback onNavigateToFolders;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.all;
  _LibrarySort _sort = _LibrarySort.alphabetical;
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
                  hintText: 'My favourite offline tracks',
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
    final activeSongId = context.select<PlayerProvider, String?>(
      (p) => p.currentSong?.id,
    );
    final isPlayerPlaying = context.select<PlayerProvider, bool>(
      (p) => p.isPlaying,
    );
    final player = context.read<PlayerProvider>();

    final folders = List<MusicFolder>.from(library.folders);
    final playlists = List<Playlist>.from(library.playlists);
    final songs = List<Song>.from(library.songs);

    if (_sort == _LibrarySort.recent) {
      songs.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    } else {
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
          // Top AppBar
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
                  tooltip: 'Scan device music',
                  onPressed: library.isScanning
                      ? null
                      : () => library.hasPermission
                          ? library.scanDeviceMusic()
                          : library.requestPermissionAndScan(),
                  icon: library.isScanning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  tooltip: 'Create Playlist',
                  onPressed: _showCreatePlaylistDialog,
                  icon: const Icon(Icons.add_rounded, size: 28),
                ),
              ],
            ),
          ),

          // Filter Chips ("All", "Folders", "Playlists", "All Songs")
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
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
                  label: 'Folders',
                  selected: _filter == _LibraryFilter.folders,
                  onTap: () => setState(() => _filter = _LibraryFilter.folders),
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
                  label: 'All Songs',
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
                      _sort = _sort == _LibrarySort.alphabetical
                          ? _LibrarySort.recent
                          : _LibrarySort.alphabetical;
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
                          _sort == _LibrarySort.alphabetical
                              ? 'Alphabetical (A-Z)'
                              : 'Date added',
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

          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 150),
              children: [
                // Pinned Liked Songs Tile
                if (_filter == _LibraryFilter.all ||
                    _filter == _LibraryFilter.playlists)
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

                // Folders Section
                if (_filter == _LibraryFilter.all ||
                    _filter == _LibraryFilter.folders) ...[
                  if (folders.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        'Folders (${folders.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    ...folders.map(
                      (folder) => ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FolderDetailsScreen(
                              folderPath: folder.folderPath,
                            ),
                          ),
                        ),
                        leading: ArtworkImage(
                          imageUrl: folder.coverArtPath,
                          size: 56,
                          borderRadius: 10,
                          fallbackIcon: Icons.folder_rounded,
                        ),
                        title: Text(
                          folder.folderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('Folder • ${folder.trackCount} songs'),
                        trailing: IconButton(
                          tooltip: 'Play folder',
                          onPressed: () => player.playQueue(
                            folder.songs,
                            sourceLabel: folder.folderName,
                          ),
                          icon: const Icon(
                            Icons.play_circle_outline_rounded,
                            color: AppColors.accentSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],

                // Playlists Section
                if (_filter == _LibraryFilter.all ||
                    _filter == _LibraryFilter.playlists) ...[
                  if (playlists.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        'Playlists (${playlists.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (_gridMode)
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
                                          ? pSongs.first.artworkPath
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
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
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
                              builder: (_) => PlaylistDetailsScreen(
                                playlistId: playlist.id,
                              ),
                            ),
                          ),
                          leading: ArtworkImage(
                            imageUrl: pSongs.isNotEmpty
                                ? pSongs.first.artworkPath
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
                ],

                // All Songs Section
                if (_filter == _LibraryFilter.all ||
                    _filter == _LibraryFilter.songs) ...[
                  if (songs.isEmpty && _filter == _LibraryFilter.songs)
                    EmptyStateView(
                      icon: Icons.music_off_rounded,
                      title: 'No local songs found',
                      subtitle:
                          'Grant audio access and scan your device storage.',
                      actionLabel: 'Open Folders',
                      onAction: widget.onNavigateToFolders,
                    )
                  else if (songs.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(
                        'All Songs (${songs.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    ...songs.map(
                      (song) => SongTile(
                        song: song,
                        isActive: activeSongId == song.id,
                        isPlaying: isPlayerPlaying,
                        onTap: () => player.playSong(
                          song,
                          queue: songs,
                          sourceLabel: 'All Songs',
                        ),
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
