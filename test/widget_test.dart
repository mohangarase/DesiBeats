import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/app/app.dart';
import 'package:velour_music/data/services/local_audio_service.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/features/player/mini_player.dart';
import 'package:velour_music/features/player/now_playing_screen.dart';

void main() {
  testWidgets(
      'Direct launch without login: Home -> Folders -> Play -> Now Playing -> Favourite -> Library',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);

    final mockAudioService = LocalAudioService(
      hasPermissionOverride: () async => true,
      requestPermissionOverride: () async => true,
      scanOverride: (userId, _) async => [
        Song(
          id: 'song_1',
          userId: userId,
          contentUri: 'content://media/external/audio/media/1',
          filePath: '/storage/emulated/0/Music/Midnight Echo.mp3',
          title: 'Midnight Echo',
          artist: 'Luna Ensemble',
          album: 'Nocturnal',
          folderPath: '/storage/emulated/0/Music',
          folderName: 'Music',
          durationSeconds: 210,
          addedAt: DateTime.now(),
        ),
        Song(
          id: 'song_2',
          userId: userId,
          contentUri: 'content://media/external/audio/media/2',
          filePath: '/storage/emulated/0/Downloads/Ocean Drift.mp3',
          title: 'Ocean Drift',
          artist: 'Tide Collective',
          album: 'Downloads',
          folderPath: '/storage/emulated/0/Downloads',
          folderName: 'Downloads',
          durationSeconds: 180,
          addedAt: DateTime.now(),
        ),
      ],
    );

    await tester.pumpWidget(
      NocturneMusicApp(
        localStorage: storage,
        localAudioServiceOverride: mockAudioService,
        skipSplashDelay: true,
      ),
    );
    await tester.pumpAndSettle();

    // Opens directly into Home without Login screen
    expect(find.text('All Songs (2)'), findsOneWidget);
    expect(find.text('Music Folders (2)'), findsOneWidget);

    // Navigate to Folders tab
    await tester.tap(find.byKey(const ValueKey('nav_tab_Folders')));
    await tester.pumpAndSettle();
    expect(find.text('All Device Songs'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);

    // Open Music folder and play track
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    expect(find.text('Midnight Echo'), findsOneWidget);

    await tester.tap(find.text('Midnight Echo'));
    await tester.pumpAndSettle();

    // MiniPlayer appears
    expect(find.byType(MiniPlayer), findsOneWidget);

    // Open NowPlayingScreen
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(find.text('PLAYING FROM'), findsOneWidget);
    expect(find.text('Local Audio • Music'), findsOneWidget);

    // Toggle Favourite inside NowPlayingScreen
    await tester.tap(
      find.descendant(
        of: find.byType(NowPlayingScreen),
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
    );
    await tester.pumpAndSettle();

    // Collapse NowPlayingScreen and pop FolderDetailsScreen back to MainShell
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Switch to Library tab and verify Liked Songs count = 1
    await tester.tap(find.byKey(const ValueKey('nav_tab_Library')));
    await tester.pumpAndSettle();
    expect(find.text('Your Library'), findsOneWidget);
    expect(find.text('Pinned • 1 songs'), findsOneWidget);
  });
}
