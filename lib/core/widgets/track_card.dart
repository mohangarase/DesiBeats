import 'package:flutter/material.dart';

import '../../domain/entities/song.dart';
import '../theme/app_colors.dart';
import '../utils/duration_formatter.dart';
import 'artwork_image.dart';

/// Rounded dark glass track card matching the reference UI:
/// Artwork + Title/Artist + active waveform bars + duration + circular play/pause button.
class TrackCard extends StatelessWidget {
  const TrackCard({
    super.key,
    required this.song,
    required this.onTap,
    required this.onPlayPause,
    this.isActive = false,
    this.isPlaying = false,
    this.progress = 0.0,
    this.onLongPress,
    this.onMoreTap,
  });

  final Song song;
  final VoidCallback onTap;
  final VoidCallback onPlayPause;
  final bool isActive;
  final bool isPlaying;
  final double progress;
  final VoidCallback? onLongPress;
  final VoidCallback? onMoreTap;

  @override
  Widget build(BuildContext context) {
    final durationLabel = song.durationSeconds > 0
        ? DurationFormatter.format(song.duration)
        : 'YouTube';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Material(
        color: isActive
            ? AppColors.oxfordBlue.withValues(alpha: 0.72)
            : AppColors.backgroundDarkGrey,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress ?? onMoreTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isActive
                    ? AppColors.steelAccent.withValues(alpha: 0.75)
                    : AppColors.chipBorder.withValues(alpha: 0.55),
              ),
            ),
            child: Row(
              children: [
                ArtworkImage(
                  imageUrl: song.artworkPath,
                  size: 48,
                  borderRadius: 12,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 14.5,
                          color: isActive
                              ? AppColors.accentSoft
                              : AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isActive) ...[
                  _MiniWaveform(active: isPlaying),
                  const SizedBox(width: 8),
                ],
                Text(
                  durationLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: onPlayPause,
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (isActive)
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: CircularProgressIndicator(
                              value: progress > 0 ? progress : null,
                              strokeWidth: 2.2,
                              backgroundColor:
                                  AppColors.steelBlue.withValues(alpha: 0.35),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AppColors.accentBright,
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.steelBlue.withValues(alpha: 0.7),
                                width: 1.2,
                              ),
                            ),
                          ),
                        Icon(
                          isActive && isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 19,
                          color: AppColors.textPrimary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (onMoreTap != null) ...[
                  const SizedBox(width: 2),
                  InkWell(
                    onTap: onMoreTap,
                    borderRadius: BorderRadius.circular(16),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(
                        Icons.more_vert_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniWaveform extends StatelessWidget {
  const _MiniWaveform({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.accentBright : AppColors.textMuted;
    final heights = active ? [8.0, 15.0, 11.0, 16.0, 9.0] : [6.0, 9.0, 7.0, 9.0, 6.0];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: heights
          .map(
            (h) => Container(
              width: 2.4,
              height: h,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          )
          .toList(),
    );
  }
}
