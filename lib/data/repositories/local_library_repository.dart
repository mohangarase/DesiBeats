import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/config/demo_tracks.dart';
import '../../domain/entities/playlist.dart';
import '../../domain/entities/recent_play.dart';
import '../../domain/entities/song.dart';
import '../../domain/repositories/library_repository.dart';
import '../services/local_storage_service.dart';
import 'firestore_library_repository.dart' show DuplicateSongException;
import 'local_auth_repository.dart';

/// Strictly user-scoped local library repository (`nocturne_lib_{userId}_...`)
/// so every account keeps completely isolated songs, playlists, and recents
/// even when Firebase isn't attached yet.
class LocalLibraryRepository implements LibraryRepository {
  LocalLibraryRepository(this._storage);

  final LocalStorageService _storage;
  final Uuid _uuid = const Uuid();

  final Map<String, StreamController<List<Song>>> _songControllers = {};
  final Map<String, StreamController<List<Playlist>>> _playlistControllers = {};
  final Map<String, StreamController<List<RecentPlay>>> _recentControllers = {};

  String _songsKey(String uid) => 'nocturne_lib_${uid}_songs';
  String _playlistsKey(String uid) => 'nocturne_lib_${uid}_playlists';
  String _recentsKey(String uid) => 'nocturne_lib_${uid}_recents';
  String _demoSeededKey(String uid) => 'nocturne_demo_seeded_$uid';

  Future<void> _ensureDemoSeededIfNeeded(String uid) async {
    final demoUid = LocalAuthRepository.uidForEmail(AppConfig.defaultEmail);
    if (uid != demoUid) return;
    if (_storage.getString(_demoSeededKey(uid)) == '1') return;

    await _storage.setString(_demoSeededKey(uid), '1');
    if (_readSongs(uid).isEmpty) {
      await _writeSongs(uid, DemoTracks.buildSongs(uid));
    }
    if (_readPlaylists(uid).isEmpty) {
      await _writePlaylists(uid, DemoTracks.buildPlaylists(uid));
    }
    if (_readRecents(uid).isEmpty) {
      await _writeRecents(uid, DemoTracks.buildRecents());
    }
  }

  List<Song> _readSongs(String uid) {
    final raw = _storage.getString(_songsKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final songs = list
          .map((e) => Song.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      songs.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return songs;
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeSongs(String uid, List<Song> songs) async {
    await _storage.setString(
      _songsKey(uid),
      jsonEncode(songs.map((s) => s.toMap()).toList()),
    );
    _songControllers[uid]?.add(_readSongs(uid));
  }

  List<Playlist> _readPlaylists(String uid) {
    final raw = _storage.getString(_playlistsKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final playlists = list
          .map((e) => Playlist.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      playlists.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return playlists;
    } catch (_) {
      return [];
    }
  }

  Future<void> _writePlaylists(String uid, List<Playlist> playlists) async {
    await _storage.setString(
      _playlistsKey(uid),
      jsonEncode(playlists.map((p) => p.toMap()).toList()),
    );
    _playlistControllers[uid]?.add(_readPlaylists(uid));
  }

  List<RecentPlay> _readRecents(String uid) {
    final raw = _storage.getString(_recentsKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final recents = list
          .map((e) => RecentPlay.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      recents.sort((a, b) => b.playedAt.compareTo(a.playedAt));
      return recents;
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeRecents(String uid, List<RecentPlay> recents) async {
    await _storage.setString(
      _recentsKey(uid),
      jsonEncode(recents.map((r) => r.toMap()).toList()),
    );
    _recentControllers[uid]?.add(_readRecents(uid));
  }

  @override
  Stream<List<Song>> watchSongs(String userId) async* {
    await _ensureDemoSeededIfNeeded(userId);
    final controller = _songControllers.putIfAbsent(
      userId,
      () => StreamController<List<Song>>.broadcast(),
    );
    yield _readSongs(userId);
    yield* controller.stream;
  }

  @override
  Stream<List<Playlist>> watchPlaylists(String userId) async* {
    await _ensureDemoSeededIfNeeded(userId);
    final controller = _playlistControllers.putIfAbsent(
      userId,
      () => StreamController<List<Playlist>>.broadcast(),
    );
    yield _readPlaylists(userId);
    yield* controller.stream;
  }

  @override
  Stream<List<RecentPlay>> watchRecentlyPlayed(String userId) async* {
    await _ensureDemoSeededIfNeeded(userId);
    final controller = _recentControllers.putIfAbsent(
      userId,
      () => StreamController<List<RecentPlay>>.broadcast(),
    );
    yield _readRecents(userId);
    yield* controller.stream;
  }

  @override
  Future<bool> hasSongWithVideoId(String userId, String youtubeVideoId) async {
    return _readSongs(userId).any((s) => s.youtubeVideoId == youtubeVideoId);
  }

  @override
  Future<Song> addSong(String userId, Song song) async {
    final songs = _readSongs(userId);
    if (songs.any((s) => s.youtubeVideoId == song.youtubeVideoId)) {
      throw const DuplicateSongException(
        'This song is already in your personal library.',
      );
    }
    final saved = song.copyWith(id: song.youtubeVideoId, userId: userId);
    songs.insert(0, saved);
    await _writeSongs(userId, songs);
    return saved;
  }

  @override
  Future<void> removeSong(String userId, String songId) async {
    final songs = _readSongs(userId)..removeWhere((s) => s.id == songId);
    await _writeSongs(userId, songs);

    final recents = _readRecents(userId)
      ..removeWhere((r) => r.songId == songId);
    await _writeRecents(userId, recents);

    final playlists = _readPlaylists(userId);
    bool changed = false;
    final updated = playlists.map((p) {
      if (p.songIds.contains(songId)) {
        changed = true;
        return p.copyWith(
          songIds: p.songIds.where((id) => id != songId).toList(),
          updatedAt: DateTime.now(),
        );
      }
      return p;
    }).toList();
    if (changed) {
      await _writePlaylists(userId, updated);
    }
  }

  @override
  Future<void> toggleFavourite(
    String userId,
    String songId,
    bool isFavourite,
  ) async {
    final songs = _readSongs(userId).map((s) {
      return s.id == songId ? s.copyWith(isFavourite: isFavourite) : s;
    }).toList();
    await _writeSongs(userId, songs);
  }

  @override
  Future<Playlist> createPlaylist({
    required String userId,
    required String name,
    String description = '',
    List<String> initialSongIds = const [],
  }) async {
    final now = DateTime.now();
    final playlist = Playlist(
      id: _uuid.v4(),
      userId: userId,
      name: name.trim(),
      description: description.trim(),
      songIds: initialSongIds.toSet().toList(),
      createdAt: now,
      updatedAt: now,
    );
    final playlists = _readPlaylists(userId)..insert(0, playlist);
    await _writePlaylists(userId, playlists);
    return playlist;
  }

  @override
  Future<void> renamePlaylist(
    String userId,
    String playlistId,
    String newName,
  ) async {
    final playlists = _readPlaylists(userId).map((p) {
      return p.id == playlistId
          ? p.copyWith(name: newName.trim(), updatedAt: DateTime.now())
          : p;
    }).toList();
    await _writePlaylists(userId, playlists);
  }

  @override
  Future<void> deletePlaylist(String userId, String playlistId) async {
    final playlists = _readPlaylists(userId)
      ..removeWhere((p) => p.id == playlistId);
    await _writePlaylists(userId, playlists);
  }

  @override
  Future<void> addSongToPlaylist(
    String userId,
    String playlistId,
    String songId,
  ) async {
    final playlists = _readPlaylists(userId).map((p) {
      if (p.id != playlistId || p.songIds.contains(songId)) return p;
      return p.copyWith(
        songIds: [...p.songIds, songId],
        updatedAt: DateTime.now(),
      );
    }).toList();
    await _writePlaylists(userId, playlists);
  }

  @override
  Future<void> removeSongFromPlaylist(
    String userId,
    String playlistId,
    String songId,
  ) async {
    final playlists = _readPlaylists(userId).map((p) {
      if (p.id != playlistId) return p;
      return p.copyWith(
        songIds: p.songIds.where((id) => id != songId).toList(),
        updatedAt: DateTime.now(),
      );
    }).toList();
    await _writePlaylists(userId, playlists);
  }

  @override
  Future<void> recordRecentPlay(String userId, String songId) async {
    final recents = _readRecents(userId)
      ..removeWhere((r) => r.songId == songId);
    recents.insert(0, RecentPlay(songId: songId, playedAt: DateTime.now()));
    if (recents.length > 40) {
      recents.removeRange(40, recents.length);
    }
    await _writeRecents(userId, recents);
  }

  @override
  Future<void> clearRecentlyPlayed(String userId) async {
    await _writeRecents(userId, []);
  }
}
