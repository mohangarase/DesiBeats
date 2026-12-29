import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/artwork_image.dart';
import '../../state/player_provider.dart';

Future<void> showQueueSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const QueueSheet(),
  );
}

class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final queue = player.queue;
    final currentIndex = player.currentIndex;
    final currentSong = player.currentSong;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, scrollController) {
        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Play Queue',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    if (queue.length > 1)
                      TextButton(
                        onPressed: player.clearUpcoming,
                        child: const Text(
                          'Clear upcoming',
                          style: TextStyle(color: AppColors.accentSoft),
                        ),
                      ),
                  ],
                ),
              ),
              if (currentSong != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'NOW PLAYING',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.accentBright,
                      letterSpacing: 1.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ListTile(
                  leading: ArtworkImage(
                    imageUrl: currentSong.thumbnailUrl,
                    size: 46,
                  ),
                  title: Text(
                    currentSong.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.accentBright,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    currentSong.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Icon(
                    player.isPlaying
                        ? Icons.graphic_eq_rounded
                        : Icons.pause_circle_outline_rounded,
                    color: AppColors.accentBright,
                  ),
                ),
                const Divider(),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Text(
                  'UP NEXT (${(queue.length - 1).clamp(0, queue.length)})',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: queue.length <= 1
                    ? Center(
                        child: Text(
                          'No upcoming tracks in queue',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    : ReorderableListView.builder(
                        scrollController: scrollController,
                        itemCount: queue.length,
                        onReorderItem: player.reorderQueue,
                        itemBuilder: (_, index) {
                          final song = queue[index];
                          if (index == currentIndex) {
                            return SizedBox.shrink(
                              key: ValueKey('current_${song.id}_$index'),
                            );
                          }
                          return ListTile(
                            key: ValueKey('queue_${song.id}_$index'),
                            onTap: () => player.jumpToQueueIndex(index),
                            leading: ArtworkImage(
                              imageUrl: song.thumbnailUrl,
                              size: 44,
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
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  onPressed: () =>
                                      player.removeFromQueue(index),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const Icon(
                                  Icons.drag_handle_rounded,
                                  color: AppColors.textMuted,
                                ),
                              ],
                            ),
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
