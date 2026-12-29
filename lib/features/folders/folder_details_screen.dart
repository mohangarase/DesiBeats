import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/track_card.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../player/mini_player.dart';

class FolderDetailsScreen extends StatefulWidget {
  const FolderDetailsScreen({super.key, required this.folderPath});

  final String folderPath;

  @override
  State<FolderDetailsScreen> createState() => _FolderDetailsScreenState();
}

class _FolderDetailsScreenState extends State<FolderDetailsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final folder = library.findFolderByPath(widget.folderPath);

    if (folder == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Folder not found')),
      );
    }

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? folder.songs
        : folder.songs
            .where(
              (s) =>
                  s.title.toLowerCase().contains(q) ||
                  s.artist.toLowerCase().contains(q),
            )
            .toList();

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 230,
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
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 46, 20, 16),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  ArtworkImage(
                                    imageUrl: folder.coverArtPath,
                                    size: 64,
                                    borderRadius: 14,
                                    fallbackIcon: Icons.folder_rounded,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          folder.folderName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${folder.trackCount} songs • ${DurationFormatter.format(folder.totalDuration)}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium,
                                        ),
                                        Text(
                                          folder.folderPath,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: const InputDecoration(
                              hintText: 'Filter songs in this folder',
                              prefixIcon: Icon(Icons.search_rounded),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          tooltip: 'Shuffle folder',
                          onPressed: filtered.isEmpty
                              ? null
                              : () => player.playQueue(
                                    filtered,
                                    shuffle: true,
                                    sourceLabel: folder.folderName,
                                  ),
                          icon: const Icon(
                            Icons.shuffle_rounded,
                            color: AppColors.accentSoft,
                          ),
                        ),
                        GestureDetector(
                          onTap: filtered.isEmpty
                              ? null
                              : () => player.playQueue(
                                    filtered,
                                    sourceLabel: folder.folderName,
                                  ),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.steelAccent,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 30,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (_, index) {
                    final song = filtered[index];
                    final isCurrent = player.currentSong?.id == song.id;
                    return TrackCard(
                      song: song,
                      isActive: isCurrent,
                      isPlaying: isCurrent && player.isPlaying,
                      progress: isCurrent ? player.progress : 0.0,
                      onTap: () => player.playSong(
                        song,
                        queue: filtered,
                        sourceLabel: folder.folderName,
                      ),
                      onPlayPause: () {
                        if (isCurrent) {
                          player.togglePlayPause();
                        } else {
                          player.playSong(
                            song,
                            queue: filtered,
                            sourceLabel: folder.folderName,
                          );
                        }
                      },
                      onMoreTap: () => showTrackOptionsSheet(context, song),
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
