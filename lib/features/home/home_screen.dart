import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/track_card.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../domain/entities/song.dart';
import '../../state/audio_sync_provider.dart';
import '../../state/auth_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../equalizer/dsp_studio_screen.dart';
import '../favourites/favourites_screen.dart';
import '../folders/folder_details_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';
import '../sync/nearby_party_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onNavigateToFolders,
    required this.onNavigateToSearch,
  });

  final VoidCallback onNavigateToFolders;
  final VoidCallback onNavigateToSearch;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final sync = context.watch<AudioSyncProvider>();

    final songs = library.songs;
    final folders = library.folders;
    final recents = library.recentlyPlayedSongs;
    final featuredSongs = recents.isNotEmpty ? recents : songs;

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.15, -0.95),
          radius: 1.05,
          colors: [
            AppColors.oxfordBlue,
            AppColors.midnightNavy,
            AppColors.backgroundBlack,
          ],
          stops: [0.0, 0.36, 0.72],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            // Top Header: Avatar + "Good to see you, Name" + Favourites & Settings buttons
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ProfileScreen(),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.steelAccent.withValues(alpha: 0.7),
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.oxfordBlue,
                          child: Text(
                            auth.user?.initials ?? 'N',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ProfileScreen(),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Good to see you,',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: AppColors.textSecondary),
                            ),
                            Text(
                              auth.user?.displayName ?? 'Music Listener',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _CircleHeaderButton(
                          icon: Icons.favorite_border_rounded,
                          tooltip: 'Favourites',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const FavouritesScreen(),
                            ),
                          ),
                        ),
                        if (library.favouriteSongs.isNotEmpty)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accentBright,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${library.favouriteSongs.length}',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.midnightNavy,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    _CircleHeaderButton(
                      icon: Icons.speaker_group_rounded,
                      tooltip: 'Connect & Sync Audio',
                      onTap: () => NearbyPartyScreen.open(context),
                    ),
                    const SizedBox(width: 8),
                    _CircleHeaderButton(
                      icon: Icons.equalizer_rounded,
                      tooltip: 'DesiBeats DSP Equalizer',
                      onTap: () => DspStudioScreen.open(context),
                    ),
                    const SizedBox(width: 8),
                    _CircleHeaderButton(
                      icon: Icons.settings_outlined,
                      tooltip: 'Settings',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Hero Subtitle + Two-Line Title
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your device. Your music.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Listen to what\nmoves you',
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontSize: 30,
                        height: 1.12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Pill Search Bar + Glowing "Folders" Action Pill
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _PillSearchActionBar(
                  hintText: 'Search local songs, folders, artists...',
                  actionLabel: 'Folders',
                  actionIcon: Icons.folder_outlined,
                  onSearchTap: onNavigateToSearch,
                  onActionTap: onNavigateToFolders,
                ),
              ),
            ),

            // Direct 1-Tap Connect / Audio Sync banner (works without playing any track!)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                child: Material(
                  color: AppColors.oxfordBlue.withValues(alpha: 0.72),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: sync.isSessionActive
                          ? AppColors.accentBright.withValues(alpha: 0.7)
                          : AppColors.steelBlue.withValues(alpha: 0.45),
                    ),
                  ),
                  child: InkWell(
                    key: const ValueKey('home_direct_sync_card'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => NearbyPartyScreen.open(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.speaker_group_rounded,
                            color: sync.isSessionActive
                                ? AppColors.accentBright
                                : AppColors.accentSoft,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sync.isSessionActive
                                      ? (sync.isHost
                                          ? 'Hosting Audio Sync (${sync.connectedReceivers.length} connected)'
                                          : 'Connected to Host Audio')
                                      : 'Multi-Device Audio Sync',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  sync.isSessionActive &&
                                          sync.syncedSnapshot.trackTitle.isNotEmpty
                                      ? 'Syncing: ${sync.syncedSnapshot.trackTitle}'
                                      : 'Tap Connect to join as Receiver or Host',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.steelAccent.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              sync.isSessionActive ? 'Open' : 'Connect',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            if (!library.hasPermission && songs.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyStateView(
                  icon: Icons.library_music_outlined,
                  title: 'Allow access to device music',
                  subtitle:
                      'Scan your phone storage to play All Songs and browse Folder-wise playlists offline.',
                  actionLabel: 'Scan Device Music',
                  onAction: library.requestPermissionAndScan,
                ),
              )
            else if (songs.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyStateView(
                  icon: Icons.music_note_outlined,
                  title: library.isScanning
                      ? 'Scanning device storage...'
                      : 'No local audio files found',
                  subtitle:
                      'Add MP3, M4A, AAC, FLAC, or WAV songs to your device storage and tap Rescan.',
                  actionLabel: library.isScanning ? null : 'Rescan Storage',
                  onAction: library.isScanning ? null : library.scanDeviceMusic,
                ),
              )
            else ...[
              // Featured Carousel Cards ("In Your Rotation" / "Featured Tracks")
              SliverToBoxAdapter(
                child: SectionHeader(
                  title: recents.isNotEmpty ? 'In Your Rotation' : 'Featured Tracks',
                  actionLabel: 'See all',
                  onAction: onNavigateToSearch,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 204,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: featuredSongs.length.clamp(0, 12),
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, index) {
                      final song = featuredSongs[index];
                      return _HeroTrackCard(
                        song: song,
                        isActive: player.currentSong?.id == song.id,
                        isPlaying: player.isPlaying,
                        onTap: () => player.playSong(
                          song,
                          queue: featuredSongs,
                          sourceLabel: 'In Your Rotation',
                        ),
                        onToggleFavourite: () async {
                          await library.toggleFavourite(song);
                          player.syncSongsFromLibrary(library.songs);
                        },
                      );
                    },
                  ),
                ),
              ),

              // Music Folders Horizontal Quick Cards
              if (folders.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
                SliverToBoxAdapter(
                  child: SectionHeader(
                    title: 'Music Folders (${folders.length})',
                    actionLabel: 'All folders',
                    onAction: onNavigateToFolders,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 10)),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 62,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: folders.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, index) {
                        final folder = folders[index];
                        return InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => FolderDetailsScreen(
                                folderPath: folder.folderPath,
                              ),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.backgroundDarkGrey,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.chipBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ArtworkImage(
                                  imageUrl: folder.coverArtPath,
                                  size: 40,
                                  borderRadius: 10,
                                  fallbackIcon: Icons.folder_rounded,
                                ),
                                const SizedBox(width: 10),
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      folder.folderName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontSize: 13.5),
                                    ),
                                    Text(
                                      '${folder.trackCount} songs',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],

              // All Songs Rounded Track Cards
              const SliverToBoxAdapter(child: SizedBox(height: 22)),
              SliverToBoxAdapter(
                child: SectionHeader(
                  title: 'All Songs (${songs.length})',
                  actionLabel: 'Shuffle all',
                  onAction: () => player.playQueue(
                    songs,
                    shuffle: true,
                    sourceLabel: 'All Songs',
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (_, index) {
                  final song = songs[index];
                  final isCurrent = player.currentSong?.id == song.id;
                  return TrackCard(
                    song: song,
                    isActive: isCurrent,
                    isPlaying: isCurrent && player.isPlaying,
                    progress: isCurrent ? player.progress : 0.0,
                    onTap: () => player.playSong(
                      song,
                      queue: songs,
                      sourceLabel: 'All Songs',
                    ),
                    onPlayPause: () {
                      if (isCurrent) {
                        player.togglePlayPause();
                      } else {
                        player.playSong(
                          song,
                          queue: songs,
                          sourceLabel: 'All Songs',
                        );
                      }
                    },
                    onMoreTap: () => showTrackOptionsSheet(context, song),
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 150)),
            ],
          ],
        ),
      ),
    );
  }
}

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.backgroundDarkGrey.withValues(alpha: 0.75),
            border: Border.all(
              color: AppColors.chipBorder.withValues(alpha: 0.8),
            ),
          ),
          child: Icon(icon, size: 19, color: AppColors.textPrimary),
        ),
      ),
    );
  }
}

class _PillSearchActionBar extends StatelessWidget {
  const _PillSearchActionBar({
    required this.hintText,
    required this.actionLabel,
    required this.actionIcon,
    required this.onSearchTap,
    required this.onActionTap,
  });

  final String hintText;
  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback onSearchTap;
  final VoidCallback onActionTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.backgroundDarkGrey,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppColors.chipBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: onSearchTap,
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    size: 21,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hintText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onActionTap,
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
                border: Border.all(
                  color: AppColors.accentSoft.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(actionIcon, size: 15, color: AppColors.textPrimary),
                  const SizedBox(width: 6),
                  Text(
                    actionLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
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
    );
  }
}

class _HeroTrackCard extends StatelessWidget {
  const _HeroTrackCard({
    required this.song,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
    required this.onToggleFavourite,
  });

  final Song song;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onToggleFavourite;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 146,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isActive ? AppColors.accentBright : AppColors.chipBorder,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ArtworkImage(
                imageUrl: song.artworkPath,
                size: 204,
                borderRadius: 0,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.12),
                      Colors.black.withValues(alpha: 0.35),
                      AppColors.midnightNavy.withValues(alpha: 0.94),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: onToggleFavourite,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.52),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Icon(
                      song.isFavourite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 15,
                      color: song.isFavourite
                          ? AppColors.accentBright
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.accentBright
                            : AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        isActive && isPlaying ? 'Playing' : 'Play',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: AppColors.midnightNavy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
