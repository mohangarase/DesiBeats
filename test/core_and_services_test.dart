import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/core/utils/duration_formatter.dart';
import 'package:velour_music/data/repositories/local_auth_repository.dart';
import 'package:velour_music/data/repositories/local_library_repository.dart';
import 'package:velour_music/data/services/local_audio_service.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/data/services/native_dsp_player_service.dart';
import 'package:velour_music/domain/entities/app_settings.dart';
import 'package:velour_music/domain/entities/audio_sync_models.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/state/library_provider.dart';
import 'package:velour_music/state/player_provider.dart';
import 'package:velour_music/state/settings_provider.dart';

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

    test('handles notification forward/rewind, seek bar, next/previous, and open NowPlaying commands', () async {
      final player = PlayerProvider();
      final s1 = _makeLocalSong(id: '1', title: 'Track 1');
      final s2 = _makeLocalSong(id: '2', title: 'Track 2');

      await player.playQueue([s1, s2], sourceLabel: 'Music');
      expect(player.position, Duration.zero);

      player.handleBackgroundCommand('forward_10');
      await Future<void>.delayed(Duration.zero);
      expect(player.position, const Duration(seconds: 10));

      player.handleBackgroundCommand('rewind_10');
      await Future<void>.delayed(Duration.zero);
      expect(player.position, Duration.zero);

      player.handleBackgroundCommand('seek:45000');
      await Future<void>.delayed(Duration.zero);
      expect(player.position, const Duration(seconds: 45));

      player.handleBackgroundCommand('pause');
      await Future<void>.delayed(Duration.zero);
      expect(player.isPlaying, isFalse);

      player.handleBackgroundCommand('play');
      await Future<void>.delayed(Duration.zero);
      expect(player.isPlaying, isTrue);

      player.handleBackgroundCommand('next');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.currentSong?.id, s2.id);

      player.handleBackgroundCommand('previous');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(player.currentSong?.id, s1.id);

      final beforeSignal = player.openNowPlayingSignal.value;
      player.handleBackgroundCommand('open_now_playing');
      expect(player.openNowPlayingSignal.value, beforeSignal + 1);

      player.dispose();
    });

    test('Smart Sleep Timer fades, extends, cancels, and respects End-of-Track finish', () async {
      final player = PlayerProvider();
      final s1 = _makeLocalSong(id: '1', title: 'Track 1');
      await player.playSong(s1);
      expect(player.isPlaying, isTrue);

      // Timed countdown with fade out
      player.startSleepTimer(
        duration: const Duration(seconds: 4),
        finishCurrentSong: false,
        fadeOut: true,
      );
      expect(player.hasActiveSleepTimer, isTrue);
      expect(player.sleepTimerRemaining, const Duration(seconds: 4));

      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(player.sleepTimerFadeGain, lessThan(1.0));

      player.extendSleepTimer(const Duration(minutes: 5));
      expect(player.sleepTimerRemaining!.inMinutes, greaterThanOrEqualTo(5));
      expect(player.sleepTimerFadeGain, 1.0);

      player.cancelSleepTimer();
      expect(player.hasActiveSleepTimer, isFalse);
      expect(player.sleepTimerRemaining, isNull);

      // Smart finish-current-song pauses cleanly when track hits 0:00
      player.startSleepTimer(
        duration: const Duration(seconds: 1),
        finishCurrentSong: true,
      );
      expect(player.hasActiveSleepTimer, isTrue);
      expect(player.sleepTimerEndOfSong, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1250));
      // Still playing until current track completes!
      expect(player.isPlaying, isTrue);

      player.dispose();
    });

    test('Auto Resume, Gapless, and Crossfade persist and restore exact position & settings', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);

      const settings = AppSettings(
        autoplayQueue: true,
        gaplessTransition: true,
        crossfadeDurationSeconds: 6,
        autoResumePlayback: true,
      );
      await storage.saveSettings(settings);
      final decodedSettings = storage.loadSettings();
      expect(decodedSettings.crossfadeDurationSeconds, 6);
      expect(decodedSettings.gaplessTransition, isTrue);
      expect(decodedSettings.autoResumePlayback, isTrue);

      final s1 = _makeLocalSong(id: 'song_1', title: 'Track 1');
      final s2 = _makeLocalSong(id: 'song_2', title: 'Track 2');

      final sessionOne = PlayerProvider(storage: storage);
      sessionOne.setGaplessEnabled(true);
      sessionOne.setCrossfadeDurationSeconds(6);
      await sessionOne.playQueue([s1, s2], sourceLabel: 'Favorites');
      await sessionOne.seekTo(const Duration(seconds: 73));
      await sessionOne.setPlaybackSpeed(1.25);
      sessionOne.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Fresh app start -> restores saved song, queue, playback speed & 01:13 position paused
      final sessionTwo = PlayerProvider(storage: storage);
      final restored = await sessionTwo.restoreLastPlaybackSession([s1, s2]);
      expect(restored, isTrue);
      expect(sessionTwo.currentSong?.id, 'song_1');
      expect(sessionTwo.queue.length, 2);
      expect(sessionTwo.activeSourceLabel, 'Favorites');
      expect(sessionTwo.position, const Duration(seconds: 73));
      expect(sessionTwo.playbackSpeed, 1.25);
      expect(sessionTwo.isPlaying, isFalse);

      // Tapping Play on restored track preserves 01:13 position and starts playback
      await sessionTwo.togglePlayPause();
      expect(sessionTwo.isPlaying, isTrue);
      expect(sessionTwo.position, const Duration(seconds: 73));

      sessionTwo.dispose();
    });

    test('SettingsProvider persists NowPlaying visualizer mode and style', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorageService(prefs);
      final settingsProvider = SettingsProvider(storage);

      expect(settingsProvider.settings.showVisualizerInNowPlaying, isFalse);
      expect(settingsProvider.settings.nowPlayingVisualizerStyle, 'circularHalo');

      await settingsProvider.setShowVisualizerInNowPlaying(true);
      await settingsProvider.setNowPlayingVisualizerStyle('rocketBlast');

      final reloaded = storage.loadSettings();
      expect(reloaded.showVisualizerInNowPlaying, isTrue);
      expect(reloaded.nowPlayingVisualizerStyle, 'rocketBlast');
    });

    test(
      'Background receiver keeps MusicForegroundService alive and ignores local notification controls while sync-locked',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        const bgChannel = MethodChannel('com.velour.music/background_playback');
        final recordedMethods = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bgChannel, (call) async {
          recordedMethods.add(call.method);
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(bgChannel, null);
        });

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final storage = LocalStorageService(prefs);
        final player = PlayerProvider(storage: storage);
        final song = _makeLocalSong(id: 'rx_1', title: 'Synced Song');
        await player.playQueue([song], sourceLabel: 'Library');
        expect(player.isPlaying, isTrue);

        final fakeObserver = _FakeReceiverLockObserver(locked: true);
        player.attachSyncObserver(fakeObserver);

        recordedMethods.clear();
        await player.stopLocalPlaybackForSyncReceiver();

        expect(player.isPlaying, isFalse);
        expect(
          recordedMethods.contains('stopService'),
          isFalse,
          reason: 'Receiver mode must keep MusicForegroundService alive for screen-off streaming',
        );

        player.handleBackgroundCommand('play');
        player.handleBackgroundCommand('seek_to:45000');
        player.handleBackgroundCommand('forward_10');
        player.handleBackgroundCommand('rewind_10');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(player.isPlaying, isFalse);
        expect(player.position, Duration.zero);

        player.dispose();
      },
    );

    test(
      'PlayerProvider reloads track cleanly when native play returns false after stop or completion',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final storage = LocalStorageService(prefs);
        final nativeSvc = _FakeNativeDspPlayerService();
        final player = PlayerProvider(
          storage: storage,
          nativePlayerService: nativeSvc,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final song = _makeLocalSong(id: 'n_1', title: 'Native Resume Test');
        await player.playQueue([song], sourceLabel: 'Library');
        expect(nativeSvc.openCount, 1);
        expect(player.isPlaying, isTrue);

        // Pause -> native source gets stopped/unloaded -> next togglePlayPause reloads automatically
        await player.togglePlayPause();
        expect(player.isPlaying, isFalse);

        nativeSvc.playShouldFail = true;
        await player.togglePlayPause();
        expect(nativeSvc.openCount, 2);
        expect(player.isPlaying, isTrue);

        player.dispose();
        nativeSvc.dispose();
      },
    );
  });
}

class _FakeNativeDspPlayerService extends NativeDspPlayerService {
  int openCount = 0;
  bool playShouldFail = false;

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<int?> getDspEngineHandle() async => 12345;

  @override
  Future<bool> openAndPlay(String uri, {bool autoPlay = true}) async {
    openCount += 1;
    return true;
  }

  @override
  Future<bool> play() async => !playShouldFail;

  @override
  Future<void> pause() async {}

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setGaplessEnabled(bool enabled) async {}

  @override
  Future<void> setSleepFadeGain(double gain) async {}
}

class _FakeReceiverLockObserver implements SyncPlaybackObserver {
  _FakeReceiverLockObserver({required this.locked});

  final bool locked;

  @override
  bool get isReceiverPlaybackLocked => locked;

  @override
  Song? consumeNextPartyQueueSong() => null;

  @override
  void onHostPlaybackEvent({
    required SyncPlaybackCommandType type,
    required Song? song,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required double playbackSpeed,
  }) {}
}
