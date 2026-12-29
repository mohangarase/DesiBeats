import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../player/mini_player.dart';

class FavouritesScreen extends StatefulWidget {
  const FavouritesScreen({super.key});

  @override
  State<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends State<FavouritesScreen> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final allFavs = library.favouriteSongs;
    final q = _filter.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allFavs
        : allFavs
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
                  expandedHeight: 220,
                  pinned: true,
                  backgroundColor: AppColors.midnightNavy,
                  flexibleSpace: FlexibleSpaceBar(
                    background: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.steelAccent,
                            AppColors.steelBlue,
                            AppColors.oxfordBlue,
                            AppColors.backgroundBlack,
                          ],
                        ),
                      ),
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 48, 20, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 60,
                                    height: 60,
                                    decoration: BoxDecoration(
                                      gradient: AppColors.favouritesGradient,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: const Icon(
                                      Icons.favorite_rounded,
                                      color: AppColors.textPrimary,
                                      size: 30,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Liked Songs',
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineMedium,
                                        ),
                                        Text(
                                          '${allFavs.length} favourite tracks',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium,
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

                if (allFavs.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: (v) => setState(() => _filter = v),
                              decoration: const InputDecoration(
                                hintText: 'Filter liked songs',
                                prefixIcon: Icon(Icons.search_rounded),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton(
                            tooltip: 'Shuffle play favourites',
                            onPressed: () =>
                                player.playQueue(filtered, shuffle: true),
                            icon: const Icon(
                              Icons.shuffle_rounded,
                              color: AppColors.accentSoft,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => player.playQueue(filtered),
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

                if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyStateView(
                      icon: Icons.favorite_border_rounded,
                      title: allFavs.isEmpty
                          ? 'No favourite songs yet'
                          : 'No matching favourites',
                      subtitle: allFavs.isEmpty
                          ? 'Tap the heart button on any song in your library to collect it here.'
                          : 'Try a different search keyword.',
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, index) {
                      final song = filtered[index];
                      return SongTile(
                        song: song,
                        isActive: player.currentSong?.id == song.id,
                        isPlaying: player.isPlaying,
                        onTap: () => player.playSong(song, queue: filtered),
                        onToggleFavourite: () async {
                          await library.toggleFavourite(song);
                          player.syncSongsFromLibrary(library.songs);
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
