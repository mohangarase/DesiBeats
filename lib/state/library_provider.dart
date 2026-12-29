import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/services/local_audio_service.dart';
import '../domain/entities/music_folder.dart';
import '../domain/entities/playlist.dart';
import '../domain/entities/recent_play.dart';
import '../domain/entities/song.dart';
import '../domain/repositories/library_repository.dart';

class LibraryProvider extends ChangeNotifier {
  LibraryProvider({
    required this._repository,
    required this._localAudioService,
  });

  final LibraryRepository _repository;
  final LocalAudioService _localAudioService;

  String? _userId;
  StreamSubscription<List<Song>>? _songsSub;
  StreamSubscription<List<Playlist>>? _playlistsSub;
  StreamSubscription<List<RecentPlay>>? _recentsSub;

  List<Song> _songs = const [];
  List<Playlist> _playlists = const [];
  List<RecentPlay> _recentPlays = const [];
  bool _isLoading = false;
  bool _isScanning = false;
  bool _hasPermission = false;
  String? _scanError;
  int _minDurationMs = 5000;

  String? get userId => _userId;
  List<Song> get songs => _songs;
  List<Playlist> get playlists => _playlists;
  List<RecentPlay> get recentPlays => _recentPlays;
  bool get isLoading => _isLoading;
  bool get isScanning => _isScanning;
  bool get hasPermission => _hasPermission;
  String? get scanError => _scanError;

  List<Song> get favouriteSongs =>
      _songs.where((s) => s.isFavourite).toList(growable: false);

  List<Song> get recentlyPlayedSongs {
    final byId = {for (final song in _songs) song.id: song};
    return _recentPlays
        .map((r) => byId[r.songId])
        .whereType<Song>()
        .toList(growable: false);
  }

  /// Groups all scanned local songs by their parent folder on device storage.
  List<MusicFolder> get folders {
    final grouped = <String, List<Song>>{};
    final folderNames = <String, String>{};
    for (final song in _songs) {
      grouped.putIfAbsent(song.folderPath, () => []).add(song);
      folderNames[song.folderPath] = song.folderName;
    }

    final result = grouped.entries.map((entry) {
      return MusicFolder(
        folderPath: entry.key,
        folderName: folderNames[entry.key] ?? 'Folder',
        songs: List<Song>.unmodifiable(entry.value),
      );
    }).toList();

    result.sort(
      (a, b) => a.folderName.toLowerCase().compareTo(b.folderName.toLowerCase()),
    );
    return result;
  }

  MusicFolder? findFolderByPath(String folderPath) {
    for (final folder in folders) {
      if (folder.folderPath == folderPath) return folder;
    }
    return null;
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

  void setFilterShortClips(bool filterShort) {
    _minDurationMs = filterShort ? 5000 : 0;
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
      _isScanning = false;
      _scanError = null;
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

    _checkAndScanOnBind();
  }

  Future<void> _checkAndScanOnBind() async {
    final permitted = await _localAudioService.hasPermission();
    _hasPermission = permitted;
    notifyListeners();
    if (permitted) {
      await scanDeviceMusic();
    }
  }

  Future<bool> requestPermissionAndScan() async {
    _scanError = null;
    final granted = await _localAudioService.requestPermission();
    _hasPermission = granted;
    notifyListeners();
    if (!granted) {
      _scanError =
          'Audio permission is required to list songs and folders from your device.';
      notifyListeners();
      return false;
    }
    await scanDeviceMusic();
    return true;
  }

  Future<void> openAppSettings() => _localAudioService.openAppSettings();

  Future<void> scanDeviceMusic() async {
    final uid = _userId;
    if (uid == null || _isScanning) return;

    _isScanning = true;
    _scanError = null;
    notifyListeners();

    try {
      final permitted = await _localAudioService.hasPermission();
      _hasPermission = permitted;
      if (!permitted) {
        _isScanning = false;
        notifyListeners();
        return;
      }

      final scanned = await _localAudioService.scanDeviceSongs(
        userId: uid,
        minDurationMs: _minDurationMs,
      );
      await _repository.replaceScannedSongs(uid, scanned);
    } catch (e) {
      _scanError = 'Could not scan device storage: $e';
    } finally {
      _isScanning = false;
      notifyListeners();
    }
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

  Future<void> clearUserLibrary() {
    final uid = _requireUserId();
    return _repository.clearUserLibrary(uid);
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
