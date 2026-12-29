/// Extracts and normalizes YouTube video IDs from standard, mobile, shortened,
/// embed, shorts, and YouTube Music URLs.
class YouTubeUrlParser {
  YouTubeUrlParser._();

  static final RegExp _videoIdPattern = RegExp(r'^[_\-a-zA-Z0-9]{11}$');

  static String? extractVideoId(String rawInput) {
    final input = rawInput.trim();
    if (input.isEmpty) return null;

    if (_videoIdPattern.hasMatch(input)) {
      return input;
    }

    final uri = Uri.tryParse(input);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }

    final host = uri.host.toLowerCase();
    final isYouTubeHost =
        host == 'youtu.be' ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'youtube-nocookie.com' ||
        host.endsWith('.youtube-nocookie.com');

    if (!isYouTubeHost) return null;

    if (host == 'youtu.be') {
      final segment = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
      return _videoIdPattern.hasMatch(segment) ? segment : null;
    }

    final vParam = uri.queryParameters['v'];
    if (vParam != null && _videoIdPattern.hasMatch(vParam)) {
      return vParam;
    }

    if (uri.pathSegments.length >= 2) {
      final prefix = uri.pathSegments[0].toLowerCase();
      final candidate = uri.pathSegments[1];
      if ((prefix == 'embed' ||
              prefix == 'shorts' ||
              prefix == 'live' ||
              prefix == 'v') &&
          _videoIdPattern.hasMatch(candidate)) {
        return candidate;
      }
    }

    return null;
  }

  /// Canonical URL used for deduplication regardless of whether user pasted
  /// `youtu.be/...`, `music.youtube.com/watch?v=...`, or `youtube.com/watch?v=...`.
  static String canonicalWatchUrl(String videoId) =>
      'https://music.youtube.com/watch?v=$videoId';

  static String highQualityThumbnailUrl(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  static String maxResThumbnailUrl(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/maxresdefault.jpg';
}
