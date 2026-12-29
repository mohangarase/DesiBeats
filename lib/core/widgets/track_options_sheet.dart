import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../domain/entities/song.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../theme/app_colors.dart';
import '../utils/validators.dart';
import 'artwork_image.dart';

Future<void> showPlaylistPickerSheet(BuildContext context, Song song) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _PlaylistPickerSheet(song: song),
  );
}

class _PlaylistPickerSheet extends StatelessWidget {
  const _PlaylistPickerSheet({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final playlists = library.playlists;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.steelBlue,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                ArtworkImage(imageUrl: song.artworkPath, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Add to playlist',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _createAndAdd(context),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentSoft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No playlists yet. Tap "New" to create one.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (_, index) {
                    final playlist = playlists[index];
                    final contains = playlist.songIds.contains(song.id);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.oxfordBlue,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.queue_music_rounded,
                          color: AppColors.accentSoft,
                        ),
                      ),
                      title: Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${playlist.songIds.length} songs',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      trailing: Icon(
                        contains
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: contains
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                      onTap: () async {
                        if (contains) {
                          await library.removeSongFromPlaylist(
                            playlist.id,
                            song.id,
                          );
                        } else {
                          await library.addSongToPlaylist(playlist.id, song.id);
                        }
                        if (context.mounted) {
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                contains
                                    ? 'Removed from "${playlist.name}"'
                                    : 'Added to "${playlist.name}"',
                              ),
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _createAndAdd(BuildContext context) async {
    final nameController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Playlist'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: nameController,
            autofocus: true,
            validator: Validators.playlistName,
            decoration: const InputDecoration(
              hintText: 'Late Night Drive',
            ),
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
                Navigator.of(ctx).pop(nameController.text.trim());
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();

    if (createdName != null && context.mounted) {
      await context.read<LibraryProvider>().createPlaylist(
            name: createdName,
            initialSongIds: [song.id],
          );
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added to "$createdName"')),
        );
      }
    }
  }
}

Future<void> showTrackOptionsSheet(
  BuildContext context,
  Song song, {
  String? playlistId,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => _TrackOptionsSheet(song: song, playlistId: playlistId),
  );
}

class _TrackOptionsSheet extends StatelessWidget {
  const _TrackOptionsSheet({required this.song, this.playlistId});

  final Song song;
  final String? playlistId;

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryProvider>();
    final player = context.read<PlayerProvider>();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.steelBlue,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                ArtworkImage(imageUrl: song.artworkPath, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.playlist_play_rounded),
              title: const Text('Play next'),
              onTap: () {
                player.playNext(song);
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Queued to play next')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_to_queue_rounded),
              title: const Text('Add to queue'),
              onTap: () {
                player.addToQueue(song);
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Added to queue')),
                );
              },
            ),
            ListTile(
              leading: Icon(
                song.isFavourite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: song.isFavourite ? AppColors.accentBright : null,
              ),
              title: Text(
                song.isFavourite
                    ? 'Remove from Favourites'
                    : 'Save to Favourites',
              ),
              onTap: () async {
                final nowFav = await library.toggleFavourite(song);
                player.syncSongsFromLibrary(library.songs);
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        nowFav
                            ? 'Saved to Favourites'
                            : 'Removed from Favourites',
                      ),
                    ),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Add to playlist'),
              onTap: () {
                Navigator.of(context).pop();
                showPlaylistPickerSheet(context, song);
              },
            ),
            if (playlistId != null)
              ListTile(
                leading: const Icon(
                  Icons.remove_circle_outline_rounded,
                  color: AppColors.warning,
                ),
                title: const Text('Remove from this playlist'),
                onTap: () async {
                  await library.removeSongFromPlaylist(playlistId!, song.id);
                  if (context.mounted) {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Removed from playlist')),
                    );
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded),
              title: Text('Play folder "${song.folderName}"'),
              onTap: () {
                final folder = library.findFolderByPath(song.folderPath);
                Navigator.of(context).pop();
                if (folder != null && folder.songs.isNotEmpty) {
                  player.playSong(
                    song,
                    queue: folder.songs,
                    sourceLabel: folder.folderName,
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.visibility_off_outlined,
                color: AppColors.error,
              ),
              title: const Text(
                'Hide from library',
                style: TextStyle(color: AppColors.error),
              ),
              onTap: () async {
                Navigator.of(context).pop();
                await library.removeSong(song.id);
                player.syncSongsFromLibrary(library.songs);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Track hidden from library (rescan to restore)'),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
