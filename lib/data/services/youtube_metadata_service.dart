import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/utils/youtube_url_parser.dart';

class FetchedYouTubeMetadata {
  const FetchedYouTubeMetadata({
    required this.videoId,
    required this.canonicalUrl,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.durationSeconds,
    required this.sourceLabel,
  });

  final String videoId;
  final String canonicalUrl;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int durationSeconds;
  final String sourceLabel;
}

class YouTubeMetadataException implements Exception {
  const YouTubeMetadataException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Fetches track metadata via YouTube Data API v3 (`videos?part=snippet,contentDetails`)
/// with an automatic fallback to YouTube's public oEmbed endpoint if no API key is configured.
class YouTubeMetadataService {
  YouTubeMetadataService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  Future<FetchedYouTubeMetadata> fetchFromUrl(
    String rawUrl, {
    String? customApiKey,
  }) async {
    final videoId = YouTubeUrlParser.extractVideoId(rawUrl);
    if (videoId == null) {
      throw const YouTubeMetadataException(
        'Please enter a valid YouTube or YouTube Music URL.',
      );
    }

    final apiKey = (customApiKey != null && customApiKey.trim().isNotEmpty)
        ? customApiKey.trim()
        : AppConfig.youtubeApiKeyFromEnv.trim();

    if (apiKey.isNotEmpty) {
      return _fetchViaDataApiV3(videoId: videoId, apiKey: apiKey);
    }

    return _fetchViaOEmbed(videoId: videoId);
  }

  Future<FetchedYouTubeMetadata> _fetchViaDataApiV3({
    required String videoId,
    required String apiKey,
  }) async {
    final uri = Uri.https('www.googleapis.com', '/youtube/v3/videos', {
      'part': 'snippet,contentDetails,status',
      'id': videoId,
      'key': apiKey,
    });

    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      String detail = 'HTTP ${response.statusCode}';
      try {
        final err = jsonDecode(response.body) as Map<String, dynamic>;
        final msg = (err['error'] as Map<String, dynamic>?)?['message'];
        if (msg is String && msg.isNotEmpty) detail = msg;
      } catch (_) {}
      throw YouTubeMetadataException(
        'YouTube Data API error: $detail',
      );
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final items = body['items'] as List<dynamic>? ?? const [];
    if (items.isEmpty) {
      throw const YouTubeMetadataException(
        'Track not found or unavailable on YouTube.',
      );
    }

    final item = items.first as Map<String, dynamic>;
    final status = item['status'] as Map<String, dynamic>? ?? const {};
    if (status['embeddable'] == false) {
      throw const YouTubeMetadataException(
        'This track cannot be played because embedding is disabled by the rights holder.',
      );
    }

    final snippet = item['snippet'] as Map<String, dynamic>? ?? const {};
    final contentDetails =
        item['contentDetails'] as Map<String, dynamic>? ?? const {};
    final thumbnails =
        snippet['thumbnails'] as Map<String, dynamic>? ?? const {};

    final thumbUrl = _pickBestThumbnail(thumbnails, videoId);
    final rawTitle = (snippet['title'] as String?)?.trim() ?? 'Untitled Track';
    final rawChannel =
        (snippet['channelTitle'] as String?)?.trim() ?? 'Unknown Artist';
    final duration = DurationFormatter.parseIso8601(
      contentDetails['duration'] as String?,
    );

    return FetchedYouTubeMetadata(
      videoId: videoId,
      canonicalUrl: YouTubeUrlParser.canonicalWatchUrl(videoId),
      title: rawTitle,
      artist: _cleanChannelName(rawChannel),
      thumbnailUrl: thumbUrl,
      durationSeconds: duration.inSeconds,
      sourceLabel: 'YouTube Data API v3',
    );
  }

  Future<FetchedYouTubeMetadata> _fetchViaOEmbed({
    required String videoId,
  }) async {
    final watchUrl = 'https://www.youtube.com/watch?v=$videoId';
    final uri = Uri.https('www.youtube.com', '/oembed', {
      'url': watchUrl,
      'format': 'json',
    });

    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 12));

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const YouTubeMetadataException(
        'Playback embedding is restricted for this track.',
      );
    }

    if (response.statusCode != 200) {
      throw const YouTubeMetadataException(
        'Could not fetch metadata for this YouTube link. Check the URL or configure a YouTube Data API v3 key in Settings.',
      );
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final rawTitle = (body['title'] as String?)?.trim() ?? 'Untitled Track';
    final rawAuthor =
        (body['author_name'] as String?)?.trim() ?? 'Unknown Artist';
    final thumbUrl =
        (body['thumbnail_url'] as String?)?.trim() ??
        YouTubeUrlParser.highQualityThumbnailUrl(videoId);

    return FetchedYouTubeMetadata(
      videoId: videoId,
      canonicalUrl: YouTubeUrlParser.canonicalWatchUrl(videoId),
      title: rawTitle,
      artist: _cleanChannelName(rawAuthor),
      thumbnailUrl: thumbUrl,
      durationSeconds: 0,
      sourceLabel: 'YouTube Metadata Fallback (Add API v3 key in Settings)',
    );
  }

  String _pickBestThumbnail(Map<String, dynamic> thumbnails, String videoId) {
    for (final key in ['maxres', 'standard', 'high', 'medium', 'default']) {
      final entry = thumbnails[key] as Map<String, dynamic>?;
      final url = entry?['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    }
    return YouTubeUrlParser.highQualityThumbnailUrl(videoId);
  }

  String _cleanChannelName(String name) {
    return name.replaceFirst(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '');
  }
}
