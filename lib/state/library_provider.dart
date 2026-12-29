import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/utils/youtube_url_parser.dart';
import '../data/services/youtube_metadata_service.dart';
import '../domain/entities/playlist.dart';
import '../domain/entities/recent_play.dart';
import '../domain/entities/song.dart';
import '../domain/repositories/library_repository.dart';

class LibraryProvider extends ChangeNotifier {
  LibraryProvider({
    required this._repository,
    required this._metadataService,
  });

  final LibraryRepository _repository;
  final YouTubeMetadataService _metadataService;

  String? _userId;
  StreamSubscription<List<Song>>? _songsSub;
  StreamSubscription<List<Playlist>>? _playlistsSub;
  StreamSubscription<List<RecentPlay>>? _recentsSub;

  List<Song> _songs = const [];
  List<Playlist> _playlists = const [];
  List<RecentPlay> _recentPlays = const [];
  bool _isLoading = false;

  String? get userId => _userId;
  List<Song> get songs => _songs;
  List<Playlist> get playlists => _playlists;
  List<RecentPlay> get recentPlays => _recentPlays;
  bool get isLoading => _isLoading;

  List<Song> get favouriteSongs =>
      _songs.where((s) => s.isFavourite).toList(growable: false);

  List<Song> get recentlyPlayedSongs {
    final byId = {for (final song in _songs) song.id: song};
    return _recentPlays
        .map((r) => byId[r.songId])
        .whereType<Song>()
        .toList(growable: false);
  }

  Song? findSongById(String songId) {
    for (final song in _songs) {
      if (song.id == songId) return song;
    }
    return null;
  }

  Playlist? findPlaylistById(String playlistId) {
    for (final playlist in _playlists) {
      if (playlist.id == playlistId) return playlist;
    }
    return null;
  }

  List<Song> songsInPlaylist(Playlist playlist) {
    final byId = {for (final song in _songs) song.id: song};
    return playlist.songIds
        .map((id) => byId[id])
        .whereType<Song>()
        .toList(growable: false);
  }

  void bindUser(String? newUserId) {
    if (_userId == newUserId) return;
    _cancelSubscriptions();
    _userId = newUserId;

    if (newUserId == null) {
      _songs = const [];
      _playlists = const [];
      _recentPlays = const [];
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _songsSub = _repository.watchSongs(newUserId).listen((songs) {
      _songs = songs;
      _isLoading = false;
      notifyListeners();
    });

    _playlistsSub = _repository.watchPlaylists(newUserId).listen((playlists) {
      _playlists = playlists;
      notifyListeners();
    });

    _recentsSub = _repository.watchRecentlyPlayed(newUserId).listen((recents) {
      _recentPlays = recents;
      notifyListeners();
    });
  }

  bool isDuplicateUrl(String rawUrl) {
    final videoId = YouTubeUrlParser.extractVideoId(rawUrl);
    if (videoId == null) return false;
    return _songs.any((s) => s.youtubeVideoId == videoId);
  }

  bool isDuplicateVideoId(String videoId) =>
      _songs.any((s) => s.youtubeVideoId == videoId);

  Future<FetchedYouTubeMetadata> fetchMetadata(
    String rawUrl, {
    String? customApiKey,
  }) {
    return _metadataService.fetchFromUrl(
      rawUrl,
      customApiKey: customApiKey,
    );
  }

  Future<Song> addTrackFromMetadata(
    FetchedYouTubeMetadata meta, {
    List<String> playlistIds = const [],
  }) async {
    final uid = _requireUserId();
    final song = Song(
      id: meta.videoId,
      userId: uid,
      youtubeVideoId: meta.videoId,
      sourceUrl: meta.canonicalUrl,
      title: meta.title,
      artist: meta.artist,
      thumbnailUrl: meta.thumbnailUrl,
      durationSeconds: meta.durationSeconds,
      addedAt: DateTime.now(),
      isFavourite: false,
    );
    final saved = await _repository.addSong(uid, song);
    for (final playlistId in playlistIds) {
      await _repository.addSongToPlaylist(uid, playlistId, saved.id);
    }
    return saved;
  }

  Future<void> removeSong(String songId) async {
    final uid = _requireUserId();
    await _repository.removeSong(uid, songId);
  }

  Future<bool> toggleFavourite(Song song) async {
    final uid = _requireUserId();
    final next = !song.isFavourite;
    await _repository.toggleFavourite(uid, song.id, next);
    return next;
  }

  Future<Playlist> createPlaylist({
    required String name,
    String description = '',
    List<String> initialSongIds = const [],
  }) {
    final uid = _requireUserId();
    return _repository.createPlaylist(
      userId: uid,
      name: name,
      description: description,
      initialSongIds: initialSongIds,
    );
  }

  Future<void> renamePlaylist(String playlistId, String newName) {
    final uid = _requireUserId();
    return _repository.renamePlaylist(uid, playlistId, newName);
  }

  Future<void> deletePlaylist(String playlistId) {
    final uid = _requireUserId();
    return _repository.deletePlaylist(uid, playlistId);
  }

  Future<void> addSongToPlaylist(String playlistId, String songId) {
    final uid = _requireUserId();
    return _repository.addSongToPlaylist(uid, playlistId, songId);
  }

  Future<void> removeSongFromPlaylist(String playlistId, String songId) {
    final uid = _requireUserId();
    return _repository.removeSongFromPlaylist(uid, playlistId, songId);
  }

  Future<void> recordRecentPlay(String songId) {
    final uid = _userId;
    if (uid == null) return Future.value();
    return _repository.recordRecentPlay(uid, songId);
  }

  Future<void> clearRecentlyPlayed() {
    final uid = _requireUserId();
    return _repository.clearRecentlyPlayed(uid);
  }

  String _requireUserId() {
    final uid = _userId;
    if (uid == null) {
      throw StateError('You must be signed in to modify your music library.');
    }
    return uid;
  }

  void _cancelSubscriptions() {
    _songsSub?.cancel();
    _playlistsSub?.cancel();
    _recentsSub?.cancel();
    _songsSub = null;
    _playlistsSub = null;
    _recentsSub = null;
  }

  @override
  void dispose() {
    _cancelSubscriptions();
    super.dispose();
  }
}
