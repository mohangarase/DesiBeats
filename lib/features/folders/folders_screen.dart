import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/empty_state_view.dart';
import '../../core/widgets/primary_pill_button.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import 'folder_details_screen.dart';

class FoldersScreen extends StatelessWidget {
  const FoldersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final folders = library.folders;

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
          stops: [0.0, 0.32, 0.72],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Folders',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(
                          '${folders.length} folders • ${library.songs.length} local tracks',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rescan device music',
                    onPressed: library.isScanning
                        ? null
                        : () => library.hasPermission
                            ? library.scanDeviceMusic()
                            : library.requestPermissionAndScan(),
                    icon: library.isScanning
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.accentSoft,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),

            if (library.scanError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          library.scanError!,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: library.openAppSettings,
                        child: const Text('Settings'),
                      ),
                    ],
                  ),
                ),
              ),

            Expanded(
              child: !library.hasPermission && library.songs.isEmpty
                  ? EmptyStateView(
                      icon: Icons.folder_copy_outlined,
                      title: 'Allow local music access',
                      subtitle:
                          'Grant audio storage permission to scan and play all songs & folders on your phone.',
                      actionLabel: 'Scan Device Music',
                      onAction: library.requestPermissionAndScan,
                    )
                  : folders.isEmpty
                      ? EmptyStateView(
                          icon: Icons.music_off_rounded,
                          title: library.isScanning
                              ? 'Scanning your music...'
                              : 'No local audio folders found',
                          subtitle:
                              'Place MP3, M4A, AAC, FLAC, or WAV songs in your device storage and tap Scan.',
                          actionLabel: library.isScanning ? null : 'Rescan Now',
                          onAction: library.isScanning
                              ? null
                              : library.scanDeviceMusic,
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 150),
                          children: [
                            // Quick "All Local Songs" Banner Card
                            Container(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.only(bottom: 16),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    AppColors.steelBlue,
                                    AppColors.oxfordBlue,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: AppColors.accentBright.withValues(
                                    alpha: 0.35,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: AppColors.midnightNavy,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: const Icon(
                                      Icons.library_music_rounded,
                                      color: AppColors.accentSoft,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'All Device Songs',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        Text(
                                          '${library.songs.length} tracks ready',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  PrimaryPillButton(
                                    label: 'Play All',
                                    icon: Icons.play_arrow_rounded,
                                    onPressed: () => player.playQueue(
                                      library.songs,
                                      sourceLabel: 'All Songs',
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            ...folders.map((folder) {
                              final isActiveFolder =
                                  player.currentSong?.folderPath ==
                                  folder.folderPath;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Material(
                                  color: isActiveFolder
                                      ? AppColors.oxfordBlue.withValues(
                                          alpha: 0.72,
                                        )
                                      : AppColors.backgroundDarkGrey,
                                  borderRadius: BorderRadius.circular(18),
                                  child: InkWell(
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => FolderDetailsScreen(
                                          folderPath: folder.folderPath,
                                        ),
                                      ),
                                    ),
                                    borderRadius: BorderRadius.circular(18),
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: isActiveFolder
                                              ? AppColors.accentBright
                                              : AppColors.chipBorder,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          ArtworkImage(
                                            imageUrl: folder.coverArtPath,
                                            size: 54,
                                            borderRadius: 12,
                                            fallbackIcon: Icons.folder_rounded,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  folder.folderName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium,
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  '${folder.trackCount} songs • ${DurationFormatter.format(folder.totalDuration)}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall,
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Shuffle folder',
                                            onPressed: () => player.playQueue(
                                              folder.songs,
                                              shuffle: true,
                                              sourceLabel: folder.folderName,
                                            ),
                                            icon: const Icon(
                                              Icons.shuffle_rounded,
                                              size: 20,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                          GestureDetector(
                                            onTap: () => player.playQueue(
                                              folder.songs,
                                              sourceLabel: folder.folderName,
                                            ),
                                            child: Container(
                                              width: 38,
                                              height: 38,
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
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
