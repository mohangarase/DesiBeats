import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/core/utils/duration_formatter.dart';
import 'package:velour_music/core/utils/youtube_url_parser.dart';
import 'package:velour_music/data/repositories/firestore_library_repository.dart';
import 'package:velour_music/data/repositories/local_auth_repository.dart';
import 'package:velour_music/data/repositories/local_library_repository.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/data/services/youtube_metadata_service.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/state/player_provider.dart';

void main() {
  group('YouTubeUrlParser', () {
    test('extracts video ID from standard, music, youtu.be, and embed URLs', () {
      expect(
        YouTubeUrlParser.extractVideoId(
          'https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=abc',
        ),
        'dQw4w9WgXcQ',
      );
      expect(
        YouTubeUrlParser.extractVideoId('https://youtu.be/5qap5aO4i9A'),
        '5qap5aO4i9A',
      );
      expect(
        YouTubeUrlParser.extractVideoId(
          'https://www.youtube.com/watch?v=jfKfPfyJRdk',
        ),
        'jfKfPfyJRdk',
      );
      expect(
        YouTubeUrlParser.extractVideoId(
          'https://www.youtube.com/embed/21X5lGlDOfg',
        ),
        '21X5lGlDOfg',
      );
      expect(
        YouTubeUrlParser.extractVideoId('https://example.com/watch?v=12345678901'),
        isNull,
      );
    });
  });

  group('DurationFormatter', () {
    test('parses ISO-8601 durations and formats mm:ss', () {
      expect(
        DurationFormatter.parseIso8601('PT3M42S'),
        const Duration(minutes: 3, seconds: 42),
      );
      expect(
        DurationFormatter.parseIso8601('PT1H02M05S'),
        const Duration(hours: 1, minutes: 2, seconds: 5),
      );
      expect(
        DurationFormatter.format(const Duration(minutes: 4, seconds: 7)),
        '4:07',
      );
    });
  });

  group('YouTubeMetadataService', () {
    test('fetches metadata via YouTube Data API v3 when key provided', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'www.googleapis.com');
        expect(request.url.queryParameters['id'], 'jfKfPfyJRdk');
        expect(request.url.queryParameters['key'], 'test_api_key');

        return http.Response(
          jsonEncode({
            'items': [
              {
                'snippet': {
                  'title': 'lofi hip hop radio',
                  'channelTitle': 'Lofi Girl - Topic',
                  'thumbnails': {
                    'high': {'url': 'https://i.ytimg.com/vi/jfKfPfyJRdk/hqdefault.jpg'},
                  },
                },
                'contentDetails': {'duration': 'PT3M15S'},
                'status': {'embeddable': true},
              }
            ],
          }),
          200,
        );
      });

      final service = YouTubeMetadataService(client: client);
      final meta = await service.fetchFromUrl(
        'https://music.youtube.com/watch?v=jfKfPfyJRdk',
        customApiKey: 'test_api_key',
      );

      expect(meta.videoId, 'jfKfPfyJRdk');
      expect(meta.title, 'lofi hip hop radio');
      expect(meta.artist, 'Lofi Girl');
      expect(meta.durationSeconds, 195);
      expect(meta.sourceLabel, 'YouTube Data API v3');
    });

    test('rejects non-embeddable tracks cleanly', () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'snippet': {'title': 'Blocked', 'channelTitle': 'Artist'},
                'contentDetails': {'duration': 'PT2M00S'},
                'status': {'embeddable': false},
              }
            ],
          }),
          200,
        );
      });

      final service = YouTubeMetadataService(client: client);
      expect(
        () => service.fetchFromUrl(
          'https://youtu.be/jfKfPfyJRdk',
          customApiKey: 'test_api_key',
        ),
        throwsA(isA<YouTubeMetadataException>()),
      );
    });
  });

  group('Per-user isolation & duplicate detection', () {
    late LocalStorageService storage;
    late LocalAuthRepository authRepo;
    late LocalLibraryRepository libRepo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      storage = LocalStorageService(prefs);
      authRepo = LocalAuthRepository(storage);
      libRepo = LocalLibraryRepository(storage);
    });

    test('isolates libraries and playlists across accounts and rejects duplicates', () async {
      final userA = await authRepo.signUp(
        email: 'a@test.com',
        password: 'password123',
        displayName: 'User A',
      );
      await authRepo.signOut();
      final userB = await authRepo.signUp(
        email: 'b@test.com',
        password: 'password123',
        displayName: 'User B',
      );

      final songA = Song(
        id: 'jfKfPfyJRdk',
        userId: userA.uid,
        youtubeVideoId: 'jfKfPfyJRdk',
        sourceUrl: 'https://music.youtube.com/watch?v=jfKfPfyJRdk',
        title: 'Midnight Study',
        artist: 'Lofi Girl',
        thumbnailUrl: 'https://i.ytimg.com/vi/jfKfPfyJRdk/hqdefault.jpg',
        durationSeconds: 180,
        addedAt: DateTime.now(),
      );

      await libRepo.addSong(userA.uid, songA);
      await libRepo.createPlaylist(
        userId: userA.uid,
        name: 'A Private Mix',
        initialSongIds: [songA.id],
      );

      expect(await libRepo.hasSongWithVideoId(userA.uid, 'jfKfPfyJRdk'), isTrue);
      expect(await libRepo.hasSongWithVideoId(userB.uid, 'jfKfPfyJRdk'), isFalse);

      expect(
        () => libRepo.addSong(userA.uid, songA),
        throwsA(isA<DuplicateSongException>()),
      );

      final userBSongs = await libRepo.watchSongs(userB.uid).first;
      final userBPlaylists = await libRepo.watchPlaylists(userB.uid).first;
      expect(userBSongs, isEmpty);
      expect(userBPlaylists, isEmpty);
    });
  });

  group('PlayerProvider queue, shuffle, and repeat', () {
    Song makeSong(String id) => Song(
          id: id,
          userId: 'u1',
          youtubeVideoId: id,
          sourceUrl: 'https://music.youtube.com/watch?v=$id',
          title: 'Track $id',
          artist: 'Artist $id',
          thumbnailUrl: '',
          durationSeconds: 200,
          addedAt: DateTime.now(),
        );

    test('navigates queue, cycles repeat, and removes items cleanly', () async {
      final player = PlayerProvider();
      final s1 = makeSong('track000001');
      final s2 = makeSong('track000002');
      final s3 = makeSong('track000003');

      await player.playQueue([s1, s2, s3]);
      expect(player.currentSong?.id, s1.id);
      expect(player.isPlaying, isTrue);

      await player.next();
      expect(player.currentSong?.id, s2.id);

      await player.previous();
      expect(player.currentSong?.id, s1.id);

      player.cycleRepeatMode();
      expect(player.repeatMode, PlayerRepeatMode.all);
      player.cycleRepeatMode();
      expect(player.repeatMode, PlayerRepeatMode.one);
      player.cycleRepeatMode();
      expect(player.repeatMode, PlayerRepeatMode.off);

      player.toggleShuffle();
      expect(player.shuffleEnabled, isTrue);

      await player.removeFromQueue(1);
      expect(player.queue.length, 2);

      player.dispose();
    });
  });
}
