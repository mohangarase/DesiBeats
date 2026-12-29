import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class ArtworkImage extends StatelessWidget {
  const ArtworkImage({
    super.key,
    required this.imageUrl,
    this.size = 52,
    this.borderRadius = 8,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String? imageUrl;
  final double size;
  final double borderRadius;
  final BoxFit fit;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final path = imageUrl?.trim() ?? '';
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: _buildContent(path),
      ),
    );
  }

  Widget _buildContent(String path) {
    if (path.isEmpty) {
      return _PlaceholderArt(size: size, icon: fallbackIcon);
    }
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return CachedNetworkImage(
        imageUrl: path,
        fit: fit,
        placeholder: (_, _) => _PlaceholderArt(size: size, icon: fallbackIcon),
        errorWidget: (_, _, _) => _PlaceholderArt(size: size, icon: fallbackIcon),
      );
    }
    if (!kIsWeb) {
      final file = File(path);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: fit,
          errorBuilder: (_, _, _) =>
              _PlaceholderArt(size: size, icon: fallbackIcon),
        );
      }
    }
    return _PlaceholderArt(size: size, icon: fallbackIcon);
  }
}

class _PlaceholderArt extends StatelessWidget {
  const _PlaceholderArt({required this.size, required this.icon});

  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.oxfordBlue, AppColors.midnightNavy],
        ),
      ),
      child: Center(
        child: Icon(
          icon,
          size: (size * 0.42).clamp(18.0, 64.0),
          color: AppColors.accentSoft,
        ),
      ),
    );
  }
}
