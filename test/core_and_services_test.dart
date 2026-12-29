import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/core/utils/duration_formatter.dart';
import 'package:velour_music/data/repositories/local_auth_repository.dart';
import 'package:velour_music/data/repositories/local_library_repository.dart';
import 'package:velour_music/data/services/local_audio_service.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/state/library_provider.dart';
import 'package:velour_music/state/player_provider.dart';

Song _makeLocalSong({
  required String id,
  required String title,
  String artist = 'Local Artist',
  String folderPath = '/storage/emulated/0/Music',
  String folderName = 'Music',
  String userId = 'u1',
}) {
  return Song(
    id: id,
    userId: userId,
    contentUri: 'content://media/external/audio/media/$id',
    filePath: '$folderPath/$title.mp3',
    title: title,
    artist: artist,
    album: folderName,
    folderPath: folderPath,
    folderName: folderName,
    durationSeconds: 185,
    addedAt: DateTime.now(),
  );
}

void main() {
  group('DurationFormatter', () {
    test('formats mm:ss and hh:mm:ss cleanly', () {
      expect(
        DurationFormatter.format(const Duration(minutes: 4, seconds: 7)),
        '4:07',
      );
      expect(
        DurationFormatter.format(
          const Duration(hours: 1, minutes: 2, seconds: 5),
        ),
        '1:02:05',
      );
    });
  });

  group('LocalLibraryRepository & per-user isolation', () {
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

    test('isolates library data by userId, preserves favourites across rescans, and resets profile',
        () async {
      const uidA = 'user_a';
      const uidB = 'user_b';

      final s1 = _makeLocalSong(id: '101', title: 'Dawn', userId: uidA);
      await libRepo.replaceScannedSongs(uidA, [s1]);
      await libRepo.toggleFavourite(uidA, s1.id, true);

      // Rescan with same song should keep isFavourite == true
      await libRepo.replaceScannedSongs(uidA, [s1]);
      final userASongs = await libRepo.watchSongs(uidA).first;
      expect(userASongs.single.isFavourite, isTrue);

      // User B remains isolated
      final userBSongs = await libRepo.watchSongs(uidB).first;
      expect(userBSongs, isEmpty);

      // Resetting profile clears custom display name and re-creates default profile
      await authRepo.updateDisplayName('Custom Name');
      expect(authRepo.currentUser?.displayName, 'Custom Name');
      await authRepo.deleteAccount();
      expect(authRepo.currentUser?.uid, 'device_local_user');
    });
  });

  group('LibraryProvider folder grouping', () {
    test('groups scanned songs into sorted folders', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final repo = LocalLibraryRepository(storage);

      final audioService = LocalAudioService(
        hasPermissionOverride: () async => true,
        scanOverride: (uid, _) async => [
          _makeLocalSong(
            id: '1',
            title: 'Track One',
            folderPath: '/storage/emulated/0/Music',
            folderName: 'Music',
            userId: uid,
          ),
          _makeLocalSong(
            id: '2',
            title: 'Track Two',
            folderPath: '/storage/emulated/0/Downloads',
            folderName: 'Downloads',
            userId: uid,
          ),
          _makeLocalSong(
            id: '3',
            title: 'Track Three',
            folderPath: '/storage/emulated/0/Music',
            folderName: 'Music',
            userId: uid,
          ),
        ],
      );

      final provider = LibraryProvider(
        repository: repo,
        localAudioService: audioService,
      );
      provider.bindUser('user_1');
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(provider.songs.length, 3);
      expect(provider.folders.length, 2);
      expect(provider.folders.first.folderName, 'Downloads');
      expect(provider.folders.last.folderName, 'Music');
      expect(provider.folders.last.trackCount, 2);

      provider.dispose();
    });
  });

  group('PlayerProvider queue, shuffle, and repeat', () {
    test('navigates queue, cycles repeat, and removes items cleanly', () async {
      final player = PlayerProvider();
      final s1 = _makeLocalSong(id: '1', title: 'Track 1');
      final s2 = _makeLocalSong(id: '2', title: 'Track 2');
      final s3 = _makeLocalSong(id: '3', title: 'Track 3');

      await player.playQueue([s1, s2, s3], sourceLabel: 'Music');
      expect(player.currentSong?.id, s1.id);
      expect(player.isPlaying, isTrue);
      expect(player.activeSourceLabel, 'Music');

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
