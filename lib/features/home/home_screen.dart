import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/section_header.dart';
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
import '../settings/settings_screen.dart';

enum _HomeFilter { all, music, playlists, favourites }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onNavigateToAddMusic});

  final VoidCallback onNavigateToAddMusic;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _HomeFilter _filter = _HomeFilter.all;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();

    final songs = library.songs;
    final playlists = library.playlists;
    final recents = library.recentlyPlayedSongs;
    final favourites = library.favouriteSongs;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.oxfordBlue,
            AppColors.midnightNavy,
            AppColors.backgroundBlack,
          ],
          stops: [0.0, 0.24, 0.55],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            // Spotify-style greeting header + Profile / Favourites / Settings icons
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ProfileScreen(),
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.steelAccent,
                        child: Text(
                          auth.user?.initials ?? 'N',
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _greeting(),
                        style: Theme.of(context).textTheme.headlineMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Favourites',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const FavouritesScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.favorite_outline_rounded),
                    ),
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
              ),
            ),

            // Filter chips row ("All", "Music", "Playlists", "Favourites")
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                child: Row(
                  children: [
                    _FilterChip(
                      label: 'All',
                      selected: _filter == _HomeFilter.all,
                      onTap: () => setState(() => _filter = _HomeFilter.all),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Music',
                      selected: _filter == _HomeFilter.music,
                      onTap: () => setState(() => _filter = _HomeFilter.music),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Playlists',
                      selected: _filter == _HomeFilter.playlists,
                      onTap: () =>
                          setState(() => _filter = _HomeFilter.playlists),
                    ),
                    const SizedBox(width: 8),
                    _FilterChip(
                      label: 'Favourites',
                      selected: _filter == _HomeFilter.favourites,
                      onTap: () =>
                          setState(() => _filter = _HomeFilter.favourites),
                    ),
                  ],
                ),
              ),
            ),

            if (songs.isEmpty && playlists.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyStateView(
                  icon: Icons.library_music_outlined,
                  title: 'Your private sanctuary is ready',
                  subtitle:
                      'Paste any YouTube or YouTube Music URL to build your personal audio-only library.',
                  actionLabel: 'Add First Track',
                  onAction: widget.onNavigateToAddMusic,
                ),
              )
            else ...[
              // 2-Column Spotify Quick Pick Grid
              if (_filter == _HomeFilter.all || _filter == _HomeFilter.music)
                SliverToBoxAdapter(
                  child: _QuickPickGrid(
                    songs: recents.isNotEmpty ? recents : songs,
                    playlists: playlists,
                    onTapFavourites: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    ),
                    onTapSong: (song) => player.playSong(song, queue: songs),
                    onTapPlaylist: (playlist) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            PlaylistDetailsScreen(playlistId: playlist.id),
                      ),
                    ),
                  ),
                ),

              // Recently Played horizontal carousel
              if ((_filter == _HomeFilter.all ||
                      _filter == _HomeFilter.music) &&
                  recents.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
                SliverToBoxAdapter(
                  child: SectionHeader(
                    title: 'Recently played',
                    actionLabel: 'Play all',
                    onAction: () => player.playQueue(recents),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 186,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: recents.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (_, index) {
                        final song = recents[index];
                        return _SquareMusicCard(
                          title: song.title,
                          subtitle: song.artist,
                          imageUrl: song.thumbnailUrl,
                          isActive: player.currentSong?.id == song.id,
                          onTap: () => player.playSong(song, queue: recents),
                        );
                      },
                    ),
                  ),
                ),
              ],

              // Your Playlists horizontal carousel
              if ((_filter == _HomeFilter.all ||
                      _filter == _HomeFilter.playlists) &&
                  playlists.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
                const SliverToBoxAdapter(
                  child: SectionHeader(title: 'Made for you'),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 188,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: playlists.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (_, index) {
                        final playlist = playlists[index];
                        final pSongs = library.songsInPlaylist(playlist);
                        return _SquareMusicCard(
                          title: playlist.name,
                          subtitle: '${pSongs.length} tracks',
                          imageUrl: pSongs.isNotEmpty
                              ? pSongs.first.thumbnailUrl
                              : null,
                          fallbackIcon: Icons.queue_music_rounded,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlaylistDetailsScreen(
                                playlistId: playlist.id,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],

              // Filtered Song List ("Saved Tracks" or "Favourites")
              if (_filter != _HomeFilter.playlists) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
                SliverToBoxAdapter(
                  child: SectionHeader(
                    title: _filter == _HomeFilter.favourites
                        ? 'Your favourite tracks'
                        : 'Saved in your library',
                    actionLabel: '+ Add URL',
                    onAction: widget.onNavigateToAddMusic,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 6)),
                if (_filter == _HomeFilter.favourites && favourites.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 28,
                      ),
                      child: Text(
                        'Tap the heart icon on any track to save it to Favourites.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: _filter == _HomeFilter.favourites
                        ? favourites.length
                        : songs.length,
                    itemBuilder: (_, index) {
                      final list = _filter == _HomeFilter.favourites
                          ? favourites
                          : songs;
                      final song = list[index];
                      return SongTile(
                        song: song,
                        isActive: player.currentSong?.id == song.id,
                        isPlaying: player.isPlaying,
                        onTap: () => player.playSong(song, queue: list),
                        onToggleFavourite: () async {
                          await library.toggleFavourite(song);
                          player.syncSongsFromLibrary(library.songs);
                        },
                        onMoreTap: () => showTrackOptionsSheet(context, song),
                      );
                    },
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.steelAccent : AppColors.oxfordBlue,
          borderRadius: BorderRadius.circular(20),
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

class _QuickPickGrid extends StatelessWidget {
  const _QuickPickGrid({
    required this.songs,
    required this.playlists,
    required this.onTapFavourites,
    required this.onTapSong,
    required this.onTapPlaylist,
  });

  final List<Song> songs;
  final List<Playlist> playlists;
  final VoidCallback onTapFavourites;
  final ValueChanged<Song> onTapSong;
  final ValueChanged<Playlist> onTapPlaylist;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _QuickPickTile(
        title: 'Liked Songs',
        onTap: onTapFavourites,
        leading: Container(
          width: 54,
          height: 54,
          decoration: const BoxDecoration(
            gradient: AppColors.favouritesGradient,
            borderRadius: BorderRadius.horizontal(left: Radius.circular(6)),
          ),
          child: const Icon(
            Icons.favorite_rounded,
            color: AppColors.textPrimary,
            size: 22,
          ),
        ),
      ),
    ];

    for (final p in playlists.take(2)) {
      tiles.add(
        _QuickPickTile(
          title: p.name,
          onTap: () => onTapPlaylist(p),
          leading: Container(
            width: 54,
            height: 54,
            decoration: const BoxDecoration(
              color: AppColors.steelBlue,
              borderRadius: BorderRadius.horizontal(left: Radius.circular(6)),
            ),
            child: const Icon(
              Icons.queue_music_rounded,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      );
    }

    for (final song in songs) {
      if (tiles.length >= 6) break;
      tiles.add(
        _QuickPickTile(
          title: song.title,
          onTap: () => onTapSong(song),
          leading: ClipRRect(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(6),
            ),
            child: ArtworkImage(
              imageUrl: song.thumbnailUrl,
              size: 54,
              borderRadius: 0,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 3.1,
        children: tiles,
      ),
    );
  }
}

class _QuickPickTile extends StatelessWidget {
  const _QuickPickTile({
    required this.title,
    required this.leading,
    required this.onTap,
  });

  final String title;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.oxfordBlue.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 12.5,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SquareMusicCard extends StatelessWidget {
  const _SquareMusicCard({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onTap,
    this.isActive = false,
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onTap;
  final bool isActive;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 136,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtworkImage(
              imageUrl: imageUrl,
              size: 136,
              borderRadius: 12,
              fallbackIcon: fallbackIcon,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 13.5,
                color: isActive ? AppColors.accentBright : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
