import '../entities/playlist.dart';
import '../entities/recent_play.dart';
import '../entities/song.dart';

abstract class LibraryRepository {
  Stream<List<Song>> watchSongs(String userId);
  Stream<List<Playlist>> watchPlaylists(String userId);
  Stream<List<RecentPlay>> watchRecentlyPlayed(String userId);

  Future<void> replaceScannedSongs(String userId, List<Song> scannedSongs);
  Future<void> removeSong(String userId, String songId);
  Future<void> toggleFavourite(String userId, String songId, bool isFavourite);

  Future<Playlist> createPlaylist({
    required String userId,
    required String name,
    String description = '',
    List<String> initialSongIds = const [],
  });
  Future<void> renamePlaylist(String userId, String playlistId, String newName);
  Future<void> deletePlaylist(String userId, String playlistId);
  Future<void> addSongToPlaylist(String userId, String playlistId, String songId);
  Future<void> removeSongFromPlaylist(
    String userId,
    String playlistId,
    String songId,
  );

  Future<void> recordRecentPlay(String userId, String songId);
  Future<void> clearRecentlyPlayed(String userId);
  Future<void> clearUserLibrary(String userId);
}
