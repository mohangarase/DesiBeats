import '../../domain/entities/playlist.dart';
import '../../domain/entities/recent_play.dart';
import '../../domain/entities/song.dart';

class DemoTrackPreset {
  const DemoTrackPreset({
    required this.label,
    required this.url,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    this.isFavourite = false,
  });

  final String label;
  final String url;
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final bool isFavourite;
}

class DemoTracks {
  DemoTracks._();

  static const List<DemoTrackPreset> presets = [
    DemoTrackPreset(
      label: 'Tu Mil Jaaye',
      url: 'https://music.youtube.com/watch?v=XPDec1vxj6s&si=XCDqlJUuN6Jo6Dlg&drli=1',
      videoId: 'XPDec1vxj6s',
      title: 'Tu Mil Jaaye',
      artist: 'Sachin-Jigar',
      thumbnailUrl: 'https://i.ytimg.com/vi/XPDec1vxj6s/hqdefault.jpg',
      isFavourite: true,
    ),
    DemoTrackPreset(
      label: 'Shake Karaan',
      url: 'https://youtu.be/O4GorB4N2Kg?si=m5I61DXYOQmOxysL',
      videoId: 'O4GorB4N2Kg',
      title: 'Shake Karaan | Munna Michael',
      artist: 'Sony Music India',
      thumbnailUrl: 'https://i.ytimg.com/vi/O4GorB4N2Kg/hqdefault.jpg',
    ),
    DemoTrackPreset(
      label: 'Guzarish',
      url: 'https://youtu.be/ZT0TfnjYQ40?si=gKCz3lqRehyoBOGv',
      videoId: 'ZT0TfnjYQ40',
      title: 'Guzarish - Satinder Sartaaj',
      artist: 'OFFICIAL POSITIVE MUSIC',
      thumbnailUrl: 'https://i.ytimg.com/vi/ZT0TfnjYQ40/hqdefault.jpg',
    ),
  ];

  static List<Song> buildSongs(String userId) {
    final now = DateTime.now();
    return [
      for (int i = 0; i < presets.length; i++)
        Song(
          id: presets[i].videoId,
          userId: userId,
          youtubeVideoId: presets[i].videoId,
          sourceUrl: presets[i].url,
          title: presets[i].title,
          artist: presets[i].artist,
          thumbnailUrl: presets[i].thumbnailUrl,
          durationSeconds: 0,
          addedAt: now.subtract(Duration(minutes: i)),
          isFavourite: presets[i].isFavourite,
        ),
    ];
  }

  static List<Playlist> buildPlaylists(String userId) {
    final now = DateTime.now();
    return [
      Playlist(
        id: 'demo_mix_$userId',
        userId: userId,
        name: 'Demo Mix',
        description: 'Starter tracks ready for playback',
        songIds: presets.map((p) => p.videoId).toList(),
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }

  static List<RecentPlay> buildRecents() => [
        RecentPlay(
          songId: presets.first.videoId,
          playedAt: DateTime.now(),
        ),
      ];
}
