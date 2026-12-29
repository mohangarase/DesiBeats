import 'package:flutter/material.dart';

import '../../domain/entities/song.dart';
import '../theme/app_colors.dart';
import '../utils/duration_formatter.dart';
import 'artwork_image.dart';

class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.isActive = false,
    this.isPlaying = false,
    this.onToggleFavourite,
    this.onMoreTap,
    this.trailing,
    this.indexLabel,
  });

  final Song song;
  final VoidCallback onTap;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback? onToggleFavourite;
  final VoidCallback? onMoreTap;
  final Widget? trailing;
  final String? indexLabel;

  @override
  Widget build(BuildContext context) {
    final titleColor =
        isActive ? AppColors.accentBright : AppColors.textPrimary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            if (indexLabel != null) ...[
              SizedBox(
                width: 24,
                child: Text(
                  indexLabel!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isActive
                        ? AppColors.accentBright
                        : AppColors.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Stack(
              alignment: Alignment.center,
              children: [
                ArtworkImage(
                  imageUrl: song.thumbnailUrl,
                  size: 52,
                  borderRadius: 8,
                ),
                if (isActive)
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.midnightNavy.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.pause_rounded,
                      color: AppColors.accentSoft,
                      size: 22,
                    ),
                  ),
              ],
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
                      color: titleColor,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      if (song.durationSeconds > 0) ...[
                        Text(
                          ' • ${DurationFormatter.format(song.duration)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (onToggleFavourite != null)
              IconButton(
                onPressed: onToggleFavourite,
                tooltip: song.isFavourite
                    ? 'Remove from Favourites'
                    : 'Add to Favourites',
                icon: Icon(
                  song.isFavourite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 20,
                  color: song.isFavourite
                      ? AppColors.accentBright
                      : AppColors.textMuted,
                ),
              ),
            ?trailing,
            if (onMoreTap != null)
              IconButton(
                onPressed: onMoreTap,
                tooltip: 'More options',
                icon: const Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
