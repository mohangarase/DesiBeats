import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../domain/entities/playlist.dart';
import '../../domain/entities/recent_play.dart';
import '../../domain/entities/song.dart';
import '../../domain/repositories/library_repository.dart';

/// Strict per-user Firestore repository storing all collections under
/// `users/{userId}/...` so every user's music library and playlists stay private.
class FirestoreLibraryRepository implements LibraryRepository {
  FirestoreLibraryRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();

  DocumentReference<Map<String, dynamic>> _userDoc(String userId) =>
      _firestore.collection('users').doc(userId);

  CollectionReference<Map<String, dynamic>> _songsCol(String userId) =>
      _userDoc(userId).collection('songs');

  CollectionReference<Map<String, dynamic>> _playlistsCol(String userId) =>
      _userDoc(userId).collection('playlists');

  CollectionReference<Map<String, dynamic>> _recentsCol(String userId) =>
      _userDoc(userId).collection('recently_played');

  @override
  Stream<List<Song>> watchSongs(String userId) {
    return _songsCol(userId)
        .orderBy('addedAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => Song.fromMap(doc.data(), docId: doc.id))
              .toList(),
        );
  }

  @override
  Stream<List<Playlist>> watchPlaylists(String userId) {
    return _playlistsCol(userId)
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => Playlist.fromMap(doc.data(), docId: doc.id))
              .toList(),
        );
  }

  @override
  Stream<List<RecentPlay>> watchRecentlyPlayed(String userId) {
    return _recentsCol(userId)
        .orderBy('playedAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) =>
              snap.docs.map((doc) => RecentPlay.fromMap(doc.data())).toList(),
        );
  }

  @override
  Future<bool> hasSongWithVideoId(String userId, String youtubeVideoId) async {
    final doc = await _songsCol(userId).doc(youtubeVideoId).get();
    return doc.exists;
  }

  @override
  Future<Song> addSong(String userId, Song song) async {
    final songId = song.youtubeVideoId;
    final ref = _songsCol(userId).doc(songId);
    final existing = await ref.get();
    if (existing.exists) {
      throw const DuplicateSongException(
        'This song is already in your personal library.',
      );
    }
    final saved = song.copyWith(id: songId, userId: userId);
    await ref.set(saved.toMap());
    return saved;
  }

  @override
  Future<void> removeSong(String userId, String songId) async {
    final batch = _firestore.batch();
    batch.delete(_songsCol(userId).doc(songId));
    batch.delete(_recentsCol(userId).doc(songId));

    final playlists = await _playlistsCol(userId)
        .where('songIds', arrayContains: songId)
        .get();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final doc in playlists.docs) {
      batch.update(doc.reference, {
        'songIds': FieldValue.arrayRemove([songId]),
        'updatedAt': now,
      });
    }
    await batch.commit();
  }

  @override
  Future<void> toggleFavourite(
    String userId,
    String songId,
    bool isFavourite,
  ) async {
    await _songsCol(userId).doc(songId).update({'isFavourite': isFavourite});
  }

  @override
  Future<Playlist> createPlaylist({
    required String userId,
    required String name,
    String description = '',
    List<String> initialSongIds = const [],
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    final playlist = Playlist(
      id: id,
      userId: userId,
      name: name.trim(),
      description: description.trim(),
      songIds: initialSongIds.toSet().toList(),
      createdAt: now,
      updatedAt: now,
    );
    await _playlistsCol(userId).doc(id).set(playlist.toMap());
    return playlist;
  }

  @override
  Future<void> renamePlaylist(
    String userId,
    String playlistId,
    String newName,
  ) async {
    await _playlistsCol(userId).doc(playlistId).update({
      'name': newName.trim(),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> deletePlaylist(String userId, String playlistId) async {
    await _playlistsCol(userId).doc(playlistId).delete();
  }

  @override
  Future<void> addSongToPlaylist(
    String userId,
    String playlistId,
    String songId,
  ) async {
    await _playlistsCol(userId).doc(playlistId).update({
      'songIds': FieldValue.arrayUnion([songId]),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> removeSongFromPlaylist(
    String userId,
    String playlistId,
    String songId,
  ) async {
    await _playlistsCol(userId).doc(playlistId).update({
      'songIds': FieldValue.arrayRemove([songId]),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> recordRecentPlay(String userId, String songId) async {
    await _recentsCol(userId).doc(songId).set(
          RecentPlay(songId: songId, playedAt: DateTime.now()).toMap(),
        );
  }

  @override
  Future<void> clearRecentlyPlayed(String userId) async {
    final snap = await _recentsCol(userId).get();
    final batch = _firestore.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }
}

class DuplicateSongException implements Exception {
  const DuplicateSongException(this.message);
  final String message;

  @override
  String toString() => message;
}
