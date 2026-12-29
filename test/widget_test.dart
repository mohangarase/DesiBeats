import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/app/app.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/data/services/youtube_metadata_service.dart';
import 'package:velour_music/features/player/mini_player.dart';
import 'package:velour_music/features/player/now_playing_screen.dart';

void main() {
  testWidgets(
      'Full music flow: Sign Up -> Add Music URL -> Play -> Now Playing -> Favourites -> Library',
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

    final mockMetadata = YouTubeMetadataService(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'title': 'Midnight Nocturne',
            'author_name': 'Luna Ensemble',
            'thumbnail_url': 'https://i.ytimg.com/vi/jfKfPfyJRdk/hqdefault.jpg',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      NocturneMusicApp(
        localStorage: storage,
        metadataServiceOverride: mockMetadata,
        skipSplashDelay: true,
      ),
    );
    await tester.pumpAndSettle();

    // Should land on Login / Signup screen
    expect(find.text('Log In'), findsOneWidget);
    expect(find.text('Sign Up'), findsOneWidget);

    // Switch to Sign Up and create an account
    await tester.tap(find.text('Sign Up'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Display name'),
      'Elena Vance',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email address'),
      'elena@nocturne.app',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );

    final createBtn = find.widgetWithText(ElevatedButton, 'Create Account');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    // Should enter Home Screen inside MainShell
    expect(find.text('Your private sanctuary is ready'), findsOneWidget);

    // Navigate to Add Music tab
    await tester.tap(find.text('Add Music'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'YouTube Music URL'),
      'https://music.youtube.com/watch?v=jfKfPfyJRdk',
    );
    await tester.tap(find.text('Fetch Song Metadata'));
    await tester.pumpAndSettle();

    expect(find.text('Midnight Nocturne'), findsOneWidget);
    expect(find.text('Luna Ensemble'), findsOneWidget);

    final addAndPlayBtn = find.text('Add & Play');
    await tester.drag(find.byType(ListView), const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.ensureVisible(addAndPlayBtn);
    await tester.pumpAndSettle();
    await tester.tap(addAndPlayBtn);
    await tester.pumpAndSettle();

    // Mini player should appear at the bottom with the playing track
    expect(find.text('Midnight Nocturne'), findsAtLeastNWidgets(1));

    // Tap Mini Player to open full-screen Now Playing
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(find.text('PLAYING FROM PERSONAL LIBRARY'), findsOneWidget);

    // Toggle Favourite inside Now Playing
    await tester.tap(
      find.descendant(
        of: find.byType(NowPlayingScreen),
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_rounded), findsAtLeastNWidgets(1));

    // Collapse Now Playing
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();

    // Switch to Library tab and verify song + Liked Songs appear
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Your Library'), findsOneWidget);
    expect(find.text('Liked Songs'), findsOneWidget);
    expect(find.text('Pinned • 1 songs'), findsOneWidget);
  });
}
