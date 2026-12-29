import 'song.dart';

class MusicFolder {
  const MusicFolder({
    required this.folderPath,
    required this.folderName,
    required this.songs,
  });

  final String folderPath;
  final String folderName;
  final List<Song> songs;

  int get trackCount => songs.length;

  Duration get totalDuration => songs.fold<Duration>(
        Duration.zero,
        (sum, s) => sum + s.duration,
      );

  String? get coverArtPath {
    for (final s in songs) {
      if (s.artworkPath != null && s.artworkPath!.isNotEmpty) {
        return s.artworkPath;
      }
    }
    return null;
  }
}
