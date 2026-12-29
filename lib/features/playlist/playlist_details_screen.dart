import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/entities/song.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../player/mini_player.dart';

class PlaylistDetailsScreen extends StatelessWidget {
  const PlaylistDetailsScreen({super.key, required this.playlistId});

  final String playlistId;

  Future<void> _renamePlaylist(BuildContext context, Playlist playlist) async {
    final controller = TextEditingController(text: playlist.name);
    final formKey = GlobalKey<FormState>();

    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Playlist'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            validator: Validators.playlistName,
            decoration: const InputDecoration(labelText: 'Playlist name'),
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
      await context.read<LibraryProvider>().renamePlaylist(
            playlist.id,
            newName,
          );
    }
  }

  Future<void> _deletePlaylist(BuildContext context, Playlist playlist) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${playlist.name}"?',
      message:
          'This removes the playlist. Saved songs will remain in your personal library.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await context.read<LibraryProvider>().deletePlaylist(playlist.id);
      if (context.mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _showAddSongsSheet(
    BuildContext context,
    Playlist playlist,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddSongsToPlaylistSheet(playlistId: playlist.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final playlist = library.findPlaylistById(playlistId);

    if (playlist == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Playlist not found')),
      );
    }

    final songs = library.songsInPlaylist(playlist);
    final totalDuration = songs.fold<Duration>(
      Duration.zero,
      (sum, s) => sum + s.duration,
    );

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 290,
                  pinned: true,
                  backgroundColor: AppColors.midnightNavy,
                  flexibleSpace: FlexibleSpaceBar(
                    background: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.steelBlue,
                            AppColors.oxfordBlue,
                            AppColors.backgroundBlack,
                          ],
                        ),
                      ),
                      child: SafeArea(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(height: 24),
                            _PlaylistMosaicCover(songs: songs),
                            const SizedBox(height: 16),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Text(
                                playlist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              totalDuration > Duration.zero
                                  ? '${songs.length} songs • ${DurationFormatter.format(totalDuration)}'
                                  : '${songs.length} songs',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    PopupMenuButton<String>(
                      color: AppColors.oxfordBlue,
                      onSelected: (value) {
                        if (value == 'rename') {
                          _renamePlaylist(context, playlist);
                        } else if (value == 'delete') {
                          _deletePlaylist(context, playlist);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'rename',
                          child: Text('Rename playlist'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            'Delete playlist',
                            style: TextStyle(color: AppColors.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // Action Row (Add Songs, Rename, Shuffle, Play)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              _showAddSongsSheet(context, playlist),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add songs'),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Rename playlist',
                          onPressed: () => _renamePlaylist(context, playlist),
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Shuffle play',
                          onPressed: songs.isEmpty
                              ? null
                              : () => player.playQueue(songs, shuffle: true),
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: player.shuffleEnabled
                                ? AppColors.accentBright
                                : AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        GestureDetector(
                          onTap: songs.isEmpty
                              ? null
                              : () => player.playQueue(songs),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: songs.isEmpty
                                  ? AppColors.steelBlue.withValues(alpha: 0.4)
                                  : AppColors.steelAccent,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 32,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                if (songs.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyStateView(
                      icon: Icons.queue_music_rounded,
                      title: 'This playlist is empty',
                      subtitle:
                          'Add tracks from your personal library to start listening.',
                      actionLabel: 'Add Songs',
                      onAction: () => _showAddSongsSheet(context, playlist),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (_, index) {
                      final song = songs[index];
                      return SongTile(
                        song: song,
                        indexLabel: '${index + 1}',
                        isActive: player.currentSong?.id == song.id,
                        isPlaying: player.isPlaying,
                        onTap: () => player.playSong(song, queue: songs),
                        onToggleFavourite: () async {
                          await library.toggleFavourite(song);
                          player.syncSongsFromLibrary(library.songs);
                        },
                        onMoreTap: () => showTrackOptionsSheet(
                          context,
                          song,
                          playlistId: playlist.id,
                        ),
                      );
                    },
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
          const MiniPlayer(),
        ],
      ),
    );
  }
}

class _PlaylistMosaicCover extends StatelessWidget {
  const _PlaylistMosaicCover({required this.songs});

  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    if (songs.length < 4) {
      return ArtworkImage(
        imageUrl: songs.isNotEmpty ? songs.first.thumbnailUrl : null,
        size: 162,
        borderRadius: 14,
        fallbackIcon: Icons.queue_music_rounded,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 162,
        height: 162,
        child: GridView.count(
          crossAxisCount: 2,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: songs
              .take(4)
              .map(
                (s) => ArtworkImage(
                  imageUrl: s.thumbnailUrl,
                  size: 81,
                  borderRadius: 0,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _AddSongsToPlaylistSheet extends StatelessWidget {
  const _AddSongsToPlaylistSheet({required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final playlist = library.findPlaylistById(playlistId);
    final allSongs = library.songs;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollController) {
        return SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.steelBlue,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Add from your library',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: allSongs.isEmpty
                    ? Center(
                        child: Text(
                          'No saved songs in your library yet.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: allSongs.length,
                        itemBuilder: (_, index) {
                          final song = allSongs[index];
                          final added =
                              playlist?.songIds.contains(song.id) ?? false;
                          return ListTile(
                            leading: ArtworkImage(
                              imageUrl: song.thumbnailUrl,
                              size: 46,
                            ),
                            title: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Icon(
                              added
                                  ? Icons.check_circle_rounded
                                  : Icons.add_circle_outline_rounded,
                              color: added
                                  ? AppColors.accentBright
                                  : AppColors.textSecondary,
                            ),
                            onTap: () async {
                              if (added) {
                                await library.removeSongFromPlaylist(
                                  playlistId,
                                  song.id,
                                );
                              } else {
                                await library.addSongToPlaylist(
                                  playlistId,
                                  song.id,
                                );
                              }
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
