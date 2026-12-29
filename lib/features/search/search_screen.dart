import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/track_card.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../favourites/favourites_screen.dart';
import '../folders/folder_details_screen.dart';
import '../playlist/playlist_details_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.onNavigateToFolders,
    this.onBackToHome,
  });

  final VoidCallback onNavigateToFolders;
  final VoidCallback? onBackToHome;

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
                s.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q) ||
                s.folderName.toLowerCase().contains(q);
          }).toList();

    final matchingFolders = q.isEmpty
        ? library.folders
        : library.folders.where((f) {
            return f.folderName.toLowerCase().contains(q);
          }).toList();

    final matchingPlaylists = q.isEmpty
        ? library.playlists
        : library.playlists.where((p) {
            return p.name.toLowerCase().contains(q) ||
                p.description.toLowerCase().contains(q);
          }).toList();

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.0, -0.95),
          radius: 1.0,
          colors: [
            AppColors.oxfordBlue,
            AppColors.midnightNavy,
            AppColors.backgroundBlack,
          ],
          stops: [0.0, 0.32, 0.7],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 150),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                children: [
                  _DiscoverCircleBtn(
                    icon: Icons.chevron_left_rounded,
                    onTap: widget.onBackToHome ?? () {},
                  ),
                  Expanded(
                    child: Text(
                      'Discover',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  _DiscoverCircleBtn(
                    icon: Icons.favorite_border_rounded,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Discover',
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontSize: 28,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Search songs, artists, folders & playlists',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),

            // Pill Search Bar with right "Folders" pill
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 54,
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                decoration: BoxDecoration(
                  color: AppColors.backgroundDarkGrey,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: AppColors.chipBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        onChanged: (v) => setState(() => _query = v),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          hintText: 'Search local songs, folders, artists...',
                          hintStyle: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: AppColors.textMuted),
                        ),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _controller.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: widget.onNavigateToFolders,
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            gradient: const LinearGradient(
                              colors: [
                                AppColors.accentBright,
                                AppColors.steelAccent,
                                AppColors.oxfordBlue,
                              ],
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.folder_outlined,
                                size: 15,
                                color: AppColors.textPrimary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Folders',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 18),

            // "Daily Mix" Feature Card when query is empty
            if (q.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundDarkGrey,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AppColors.chipBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Daily Mix',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Your offline soundtrack.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          GestureDetector(
                            onTap: library.songs.isEmpty
                                ? widget.onNavigateToFolders
                                : () => player.playQueue(
                                      library.songs,
                                      shuffle: true,
                                      sourceLabel: 'Daily Mix',
                                    ),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.steelBlue,
                                ),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (library.songs.isEmpty)
                        Text(
                          'Scan your local music folders to generate your Daily Mix.',
                          style: Theme.of(context).textTheme.bodySmall,
                        )
                      else
                        Row(
                          children: List.generate(4, (i) {
                            final hasSong = i < library.songs.length;
                            final song = hasSong ? library.songs[i] : null;
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: i < 3 ? 8 : 0,
                                ),
                                child: GestureDetector(
                                  onTap: song == null
                                      ? null
                                      : () => player.playSong(
                                            song,
                                            queue: library.songs,
                                            sourceLabel: 'Daily Mix',
                                          ),
                                  child: AspectRatio(
                                    aspectRatio: 0.78,
                                    child: ArtworkImage(
                                      imageUrl: song?.artworkPath,
                                      size: 90,
                                      borderRadius: 12,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
            ],

            if (matchingSongs.isEmpty &&
                matchingPlaylists.isEmpty &&
                matchingFolders.isEmpty)
              EmptyStateView(
                icon: Icons.search_off_rounded,
                title: 'No matching local tracks',
                subtitle:
                    'Try another keyword or rescan your device folders.',
                actionLabel: 'Open Folders',
                onAction: widget.onNavigateToFolders,
              )
            else ...[
              if (q.isNotEmpty && matchingFolders.isNotEmpty) ...[
                const SectionHeader(title: 'Folders'),
                const SizedBox(height: 8),
                ...matchingFolders.map(
                  (folder) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Material(
                      color: AppColors.backgroundDarkGrey,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: AppColors.chipBorder),
                        ),
                        leading: ArtworkImage(
                          imageUrl: folder.coverArtPath,
                          size: 46,
                          borderRadius: 10,
                          fallbackIcon: Icons.folder_rounded,
                        ),
                        title: Text(folder.folderName),
                        subtitle: Text('Folder • ${folder.trackCount} songs'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FolderDetailsScreen(
                              folderPath: folder.folderPath,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (matchingPlaylists.isNotEmpty) ...[
                const SectionHeader(title: 'Playlists'),
                const SizedBox(height: 8),
                ...matchingPlaylists.map(
                  (playlist) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Material(
                      color: AppColors.backgroundDarkGrey,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: AppColors.chipBorder),
                        ),
                        leading: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: AppColors.oxfordBlue,
                            borderRadius: BorderRadius.circular(10),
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
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                PlaylistDetailsScreen(playlistId: playlist.id),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (matchingSongs.isNotEmpty) ...[
                SectionHeader(
                  title: q.isEmpty ? 'All Local Songs' : 'Matching Songs',
                  actionLabel: 'Shuffle',
                  onAction: () => player.playQueue(
                    matchingSongs,
                    shuffle: true,
                    sourceLabel: 'All Songs',
                  ),
                ),
                const SizedBox(height: 8),
                ...matchingSongs.map((song) {
                  final isCurrent = player.currentSong?.id == song.id;
                  return TrackCard(
                    song: song,
                    isActive: isCurrent,
                    isPlaying: isCurrent && player.isPlaying,
                    progress: isCurrent ? player.progress : 0.0,
                    onTap: () => player.playSong(
                      song,
                      queue: matchingSongs,
                      sourceLabel: 'Search Results',
                    ),
                    onPlayPause: () {
                      if (isCurrent) {
                        player.togglePlayPause();
                      } else {
                        player.playSong(
                          song,
                          queue: matchingSongs,
                          sourceLabel: 'Search Results',
                        );
                      }
                    },
                    onMoreTap: () => showTrackOptionsSheet(context, song),
                  );
                }),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _DiscoverCircleBtn extends StatelessWidget {
  const _DiscoverCircleBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.backgroundDarkGrey.withValues(alpha: 0.75),
          border: Border.all(color: AppColors.chipBorder),
        ),
        child: Icon(icon, size: 20, color: AppColors.textPrimary),
      ),
    );
  }
}
