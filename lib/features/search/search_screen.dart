import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../favourites/favourites_screen.dart';
import '../playlist/playlist_details_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.onNavigateToAddMusic});

  final VoidCallback onNavigateToAddMusic;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final q = _query.trim().toLowerCase();

    final matchingSongs = q.isEmpty
        ? library.songs
        : library.songs.where((s) {
            return s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q);
          }).toList();

    final matchingPlaylists = q.isEmpty
        ? library.playlists
        : library.playlists.where((p) {
            return p.name.toLowerCase().contains(q) ||
                p.description.toLowerCase().contains(q);
          }).toList();

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Text(
              'Search',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _controller,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Songs, artists, or playlists in your library',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _controller.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: q.isEmpty
                ? _BrowseCollectionsView(
                    totalSongs: library.songs.length,
                    totalFavourites: library.favouriteSongs.length,
                    totalRecents: library.recentlyPlayedSongs.length,
                    totalPlaylists: library.playlists.length,
                    onTapFavourites: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    ),
                    onTapAddMusic: widget.onNavigateToAddMusic,
                    onPlayAll: () {
                      if (library.songs.isNotEmpty) {
                        player.playQueue(library.songs, shuffle: true);
                      }
                    },
                    onPlayRecents: () {
                      final recents = library.recentlyPlayedSongs;
                      if (recents.isNotEmpty) {
                        player.playQueue(recents);
                      }
                    },
                  )
                : (matchingSongs.isEmpty && matchingPlaylists.isEmpty)
                    ? EmptyStateView(
                        icon: Icons.search_off_rounded,
                        title: 'No matches in your library',
                        subtitle:
                            'Try another keyword or add new music using a YouTube URL.',
                        actionLabel: 'Add Music URL',
                        onAction: widget.onNavigateToAddMusic,
                      )
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 110),
                        children: [
                          if (matchingPlaylists.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                              child: Text(
                                'Playlists',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            ...matchingPlaylists.map(
                              (playlist) => ListTile(
                                leading: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: AppColors.oxfordBlue,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.queue_music_rounded,
                                    color: AppColors.accentSoft,
                                  ),
                                ),
                                title: Text(playlist.name),
                                subtitle: Text(
                                  'Playlist • ${playlist.songIds.length} songs',
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PlaylistDetailsScreen(
                                      playlistId: playlist.id,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (matchingSongs.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                              child: Text(
                                'Tracks',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            ...matchingSongs.map(
                              (song) => SongTile(
                                song: song,
                                isActive: player.currentSong?.id == song.id,
                                isPlaying: player.isPlaying,
                                onTap: () => player.playSong(
                                  song,
                                  queue: matchingSongs,
                                ),
                                onToggleFavourite: () async {
                                  await library.toggleFavourite(song);
                                  player.syncSongsFromLibrary(library.songs);
                                },
                                onMoreTap: () =>
                                    showTrackOptionsSheet(context, song),
                              ),
                            ),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class _BrowseCollectionsView extends StatelessWidget {
  const _BrowseCollectionsView({
    required this.totalSongs,
    required this.totalFavourites,
    required this.totalRecents,
    required this.totalPlaylists,
    required this.onTapFavourites,
    required this.onTapAddMusic,
    required this.onPlayAll,
    required this.onPlayRecents,
  });

  final int totalSongs;
  final int totalFavourites;
  final int totalRecents;
  final int totalPlaylists;
  final VoidCallback onTapFavourites;
  final VoidCallback onTapAddMusic;
  final VoidCallback onPlayAll;
  final VoidCallback onPlayRecents;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
      children: [
        Text(
          'Browse your vault',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.65,
          children: [
            _BrowseTile(
              title: 'Liked Songs',
              subtitle: '$totalFavourites tracks',
              icon: Icons.favorite_rounded,
              gradient: const [AppColors.steelAccent, AppColors.oxfordBlue],
              onTap: onTapFavourites,
            ),
            _BrowseTile(
              title: 'Shuffle All',
              subtitle: '$totalSongs saved',
              icon: Icons.shuffle_rounded,
              gradient: const [AppColors.steelBlue, AppColors.midnightNavy],
              onTap: onPlayAll,
            ),
            _BrowseTile(
              title: 'Recently Played',
              subtitle: '$totalRecents tracks',
              icon: Icons.history_rounded,
              gradient: const [AppColors.oxfordBlue, AppColors.backgroundDarkGrey],
              onTap: onPlayRecents,
            ),
            _BrowseTile(
              title: 'Import YouTube URL',
              subtitle: '$totalPlaylists playlists',
              icon: Icons.add_link_rounded,
              gradient: const [AppColors.surfaceElevated, AppColors.steelBlue],
              onTap: onTapAddMusic,
            ),
          ],
        ),
      ],
    );
  }
}

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradient,
            ),
            border: Border.all(color: AppColors.chipBorder),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: AppColors.accentSoft, size: 24),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
