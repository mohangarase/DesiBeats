import 'package:flutter/material.dart';

/// Unique Midnight Steel colour palette built around the user's colour palette
/// (#0B132B, #1C2541, #3A506B, #4D6787) and Spotify-inspired dark/black surfaces.
class AppColors {
  AppColors._();

  // Core Backgrounds (Black & Dark Grey + Midnight Navy)
  static const Color backgroundBlack = Color(0xFF07090E);
  static const Color backgroundDarkGrey = Color(0xFF10131A);
  static const Color midnightNavy = Color(0xFF0B132B); // Screenshot 1 - #0B132B
  static const Color oxfordBlue = Color(0xFF1C2541); // Screenshot 1 - #1C2541
  static const Color surfaceElevated = Color(0xFF232E4D);
  static const Color steelBlue = Color(0xFF3A506B); // Screenshot 1 - #3A506B
  static const Color steelAccent = Color(0xFF4D6787); // Screenshot 2 - #4D6787

  // High-contrast tints derived from #4D6787 for dark-mode legibility & active states
  static const Color accentBright = Color(0xFF7B9CC2);
  static const Color accentSoft = Color(0xFFA8C0DC);
  static const Color chipBorder = Color(0xFF2B3B56);

  // Typography
  static const Color textPrimary = Color(0xFFF5F7FA);
  static const Color textSecondary = Color(0xFF9EACC0);
  static const Color textMuted = Color(0xFF66758C);

  // Semantic
  static const Color error = Color(0xFFE06377);
  static const Color success = Color(0xFF5FA897);
  static const Color warning = Color(0xFFD8A657);

  // Gradients
  static const LinearGradient heroHeaderGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      oxfordBlue,
      midnightNavy,
      backgroundBlack,
    ],
    stops: [0.0, 0.45, 1.0],
  );

  static const LinearGradient nowPlayingGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      steelBlue,
      oxfordBlue,
      midnightNavy,
      backgroundBlack,
    ],
    stops: [0.0, 0.35, 0.72, 1.0],
  );

  static const LinearGradient favouritesGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      steelAccent,
      steelBlue,
      oxfordBlue,
      midnightNavy,
    ],
  );
}
