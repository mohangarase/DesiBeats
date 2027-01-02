import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/app/app.dart';
import 'package:velour_music/data/services/global_equalizer_service.dart';
import 'package:velour_music/data/services/local_audio_service.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/dsp/models/audio_device_profile.dart';
import 'package:velour_music/dsp/models/dsp_models.dart';
import 'package:velour_music/dsp/models/dsp_presets.dart';
import 'package:velour_music/features/equalizer/dsp_studio_screen.dart';
import 'package:velour_music/features/equalizer/widgets/funny_eq_view.dart';
import 'package:velour_music/features/player/mini_player.dart';
import 'package:velour_music/features/player/widgets/audio_visualizer_view.dart';
import 'package:velour_music/features/player/widgets/funny_visuals_view.dart';
import 'package:velour_music/state/dsp_provider.dart';
import 'package:velour_music/state/player_provider.dart';
import 'package:velour_music/state/settings_provider.dart';

void main() {
  test('All 17 built-in presets are defined and serialize with migration support', () {
    expect(kBuiltInDspPresets.length, 17);
    final names = kBuiltInDspPresets.map((p) => p.name).toList();
    expect(
      names,
      containsAll([
        'Ultra Deep Bass',
        'Extra Bass',
        'Deep Bass',
        'Desi DJ',
        'Bollywood',
        'EDM',
        'Rock',
        'Pop',
        'Hip-Hop',
        'Club',
        'Vocal Pro',
        'Acoustic',
        'Classical',
        'Jazz',
        'Studio Reference',
        'Headphone Optimized',
        'Custom',
      ]),
    );

    final ultra = kBuiltInDspPresets.first;
    final json = ultra.toExportJson();
    final parsed = DspPreset.fromImportJson(json);
    expect(parsed.name, ultra.name);
    expect(parsed.config.subBassDb, ultra.config.subBassDb);
    expect(parsed.config.harmonicIntensity, ultra.config.harmonicIntensity);

    // Backward-compatible migration from legacy 10-band map
    final migrated = DspConfiguration.fromMap({
      'eqBands10': [6.0, 4.0, 0.0, 0.0, 0.0, 2.0, 3.0, 1.0, 0.0, -1.0],
    });
    expect(migrated.graphicBandGainsDb[kGraphic10BandIndices[0]], 6.0);
    expect(migrated.graphicBandGainsDb[kGraphic10BandIndices[6]], 3.0);
    expect(migrated.schemaVersion, 1);
  });

  test('Headphone calibration profiles export and re-import cleanly', () {
    final harman = kBuiltInCalibrationProfiles.first;
    final raw = harman.toExportJson();
    final decoded = HeadphoneCalibrationProfile.fromImportJson(raw);
    expect(decoded.name, harman.name);
    expect(decoded.nodes.length, 8);
    expect(decoded.nodes.first.enabled, isTrue);
  });

  test('DspProvider supports A/B compare, custom CRUD, and per-device profiles', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);
    final dsp = DspProvider(storage: storage);
    addTearDown(dsp.dispose);

    final desiDj = kBuiltInDspPresets.firstWhere((p) => p.id == 'desi_dj');
    dsp.applyPreset(desiDj);
    expect(dsp.activePresetId, 'desi_dj');
    expect(dsp.config.punchBassIntensity, desiDj.config.punchBassIntensity);

    dsp.toggleCompareDry();
    expect(dsp.compareOriginalDry, isTrue);
    expect(dsp.isGlobalBypass, isTrue);
    dsp.toggleCompareDry();
    expect(dsp.isGlobalBypass, isFalse);

    final saved = await dsp.saveCustomPreset(name: 'Late Night IEM');
    expect(dsp.customPresets.length, 1);
    expect(dsp.activePresetId, saved.id);
    await dsp.renameCustomPreset(saved.id, 'Midnight IEM');
    expect(dsp.customPresets.first.name, 'Midnight IEM');
    await dsp.deleteCustomPreset(saved.id);
    expect(dsp.customPresets, isEmpty);

    dsp.selectDeviceProfileRoute(AudioDeviceRouteType.bluetooth);
    expect(dsp.selectedProfileRoute, AudioDeviceRouteType.bluetooth);
    dsp.dispose();
  });

  test('GlobalEqualizerState parses external sessions and syncs mock global EQ service', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);

    final parsed = GlobalEqualizerState.fromMap({
      'supported': true,
      'enabled': true,
      'globalMixFallback': true,
      'backendName': 'Android DynamicsProcessing (31-Band + MBC + Limiter)',
      'statusMessage': 'Active on 1 external app session(s)',
      'sessions': [
        {
          'sessionId': 42,
          'packageName': 'com.spotify.music',
          'appLabel': 'Spotify',
          'backendName': 'DynamicsProcessing (31-Band + MBC + Limiter)',
          'active': true,
        },
      ],
    }, platformSupported: true);

    expect(parsed.enabled, isTrue);
    expect(parsed.sessions.length, 1);
    expect(parsed.sessions.first.appLabel, 'Spotify');
    expect(parsed.sessions.first.sessionId, 42);

    final fakeGlobalEq = _FakeGlobalEqualizerService();
    final dsp = DspProvider(
      storage: storage,
      globalEqualizerService: fakeGlobalEq,
    );
    await dsp.setGlobalEqualizerEnabled(true);
    expect(dsp.globalEqState.enabled, isTrue);
    expect(fakeGlobalEq.lastPushCount, greaterThanOrEqualTo(1));

    dsp.applyPreset(kBuiltInDspPresets.firstWhere((p) => p.id == 'desi_dj'));
    expect(fakeGlobalEq.lastBypass, isFalse);

    dsp.toggleCompareDry();
    expect(fakeGlobalEq.lastBypass, isTrue);

    await dsp.setGlobalEqualizerEnabled(false);
    expect(dsp.globalEqState.enabled, isFalse);
    dsp.dispose();
  });

  testWidgets('DspStudioScreen switches cleanly across all 5 streamlined panels', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => DspProvider(storage: storage)),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ],
        child: const MaterialApp(
          home: DspStudioScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('DesiBeats DSP'), findsOneWidget);
    expect(find.text('Vocal & Instrument Clarity'), findsOneWidget);

    for (int i = 0; i < 5; i++) {
      final tab = find.byKey(ValueKey('dsp_panel_tab_$i'));
      await tester.dragUntilVisible(
        tab,
        find.byKey(const ValueKey('dsp_panel_tab_bar')),
        const Offset(-120, 0),
      );
      await Scrollable.ensureVisible(
        tester.element(tab),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(tab);
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MainEqualizerPanel Vocal & Instrument Clarity card boosts clear vocals and instruments safely',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);
    final dsp = DspProvider(storage: storage);
    addTearDown(dsp.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: dsp),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ],
        child: const MaterialApp(
          home: DspStudioScreen(),
        ),
      ),
    );
    await tester.pump();

    final clearBoostBtn = find.byKey(const ValueKey('clarity_studio_preset_btn'));
    final mainList = find.byKey(const ValueKey('main_sound_studio_list'));
    await tester.dragUntilVisible(clearBoostBtn, mainList, const Offset(0, -180));
    await tester.ensureVisible(clearBoostBtn);
    await tester.pump();
    await tester.tap(clearBoostBtn);
    await tester.pump();

    expect(dsp.config.vocalEnabled, isTrue);
    expect(dsp.config.vocalEnhanceAmount, closeTo(0.55, 0.01));
    expect(dsp.config.vocalClarityAmount, closeTo(0.65, 0.01));
    expect(dsp.config.trebleEnabled, isTrue);
    expect(dsp.config.trebleEnhanceDb, closeTo(2.5, 0.05));
    expect(dsp.config.multibandEnabled, isFalse);
    expect(dsp.config.loudnessEnabled, isFalse);
    expect(dsp.config.limiterEnabled, isTrue);
    expect(dsp.config.limiterCeilingDb, lessThanOrEqualTo(-0.8));

    // Verify 6-Band Music Equalizer is shown and active
    final eqHeading = find.text('6-Band Music Equalizer');
    await tester.dragUntilVisible(eqHeading, mainList, const Offset(0, -180));
    expect(eqHeading, findsOneWidget);
    expect(kGraphic6BandIndices, const [5, 9, 14, 19, 23, 28]);
    expect(DspGraphicMode.band6.nativeCode, 3);
    final expanded6 = expandGraphic6To31(const [4.0, 1.0, 0.0, 2.0, 3.0, 2.5]);
    expect(expanded6[kGraphic6BandIndices[0]], 4.0);
    expect(expanded6[kGraphic6BandIndices[3]], 2.0);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'NowPlayingScreen switches between Album Photo and all 8 live DSP Audio Visualizer styles',
      (tester) async {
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
          id: 'viz_song_1',
          userId: userId,
          contentUri: 'content://media/external/audio/media/99',
          filePath: '/storage/emulated/0/Music/Desi Bass Test.mp3',
          title: 'Desi Bass Test',
          artist: 'DesiBeats Studio',
          album: 'DSP Suite',
          folderPath: '/storage/emulated/0/Music',
          folderName: 'Music',
          durationSeconds: 180,
          addedAt: DateTime(2026),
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

    // Start playing track to reveal MiniPlayer and open NowPlayingScreen
    await tester.tap(find.text('Desi Bass Test').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('now_playing_album_stage')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
      findsNothing,
    );

    // Switch to Visualizer
    await tester.tap(find.byKey(const ValueKey('now_playing_mode_visualizer')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
      findsOneWidget,
    );

    // Feed live telemetry snapshot from C++ DSP format and switch all 5 visualizer styles
    final element = tester.element(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
    );
    final dsp = Provider.of<DspProvider>(element, listen: false);
    dsp.telemetryNotifier.value = DspTelemetrySnapshot(
      outputPeakL: 0.72,
      outputPeakR: 0.68,
      truePeakDb: -2.8,
      stereoCorrelation: 0.92,
      outputSpectrum: List<double>.generate(64, (i) => -18.0 - (i * 0.7)),
    );
    await tester.pump(const Duration(milliseconds: 60));

    for (final style in AudioVisualizerStyle.values) {
      final styleFinder = find.byKey(ValueKey('viz_style_${style.name}'));
      await tester.ensureVisible(styleFinder);
      await tester.pump();
      await tester.tap(styleFinder);
      await tester.pump(const Duration(milliseconds: 60));
    }

    // Switch back to Album Photo cleanly
    await tester.tap(find.byKey(const ValueKey('now_playing_mode_album')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byKey(const ValueKey('now_playing_album_stage')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'NowPlayingScreen remembers Album Photo vs Visualizer stage and selected style across reopen',
      (tester) async {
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
          id: 'persist_song_1',
          userId: userId,
          contentUri: 'content://media/external/audio/media/101',
          filePath: '/storage/emulated/0/Music/Persist Test.mp3',
          title: 'Persist Test',
          artist: 'DesiBeats Studio',
          album: 'DSP Suite',
          folderPath: '/storage/emulated/0/Music',
          folderName: 'Music',
          durationSeconds: 180,
          addedAt: DateTime(2026),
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

    // Start playing and open NowPlayingScreen
    await tester.tap(find.text('Persist Test').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Switch to Visualizer & pick rocketBlast style
    await tester.tap(find.byKey(const ValueKey('now_playing_mode_visualizer')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    final rocketStyleFinder = find.byKey(
      ValueKey('viz_style_${AudioVisualizerStyle.rocketBlast.name}'),
    );
    await tester.ensureVisible(rocketStyleFinder);
    await tester.pump();
    await tester.tap(rocketStyleFinder);
    await tester.pump(const Duration(milliseconds: 100));

    // Close NowPlayingScreen
    final navContext = tester.element(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
    );
    Navigator.of(navContext).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    // Reopen NowPlayingScreen -> should still be in Visualizer with rocketBlast
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('now_playing_album_stage')), findsNothing);
    final vizWidget = tester.widget<AudioVisualizerView>(
      find.byKey(const ValueKey('now_playing_visualizer_stage')),
    );
    expect(vizWidget.style, AudioVisualizerStyle.rocketBlast);
    expect(storage.loadSettings().showVisualizerInNowPlaying, isTrue);
    expect(storage.loadSettings().nowPlayingVisualizerStyle, 'rocketBlast');

    // Switch back to Album Photo, close and reopen -> Album Photo stays selected
    await tester.tap(find.byKey(const ValueKey('now_playing_mode_album')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    Navigator.of(
      tester.element(find.byKey(const ValueKey('now_playing_album_stage'))),
    ).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('now_playing_album_stage')), findsOneWidget);
    expect(storage.loadSettings().showVisualizerInNowPlaying, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'NowPlayingScreen Funny Visuals renders all cartoon scenes, triggers bass drop gags, and persists across reopen',
      (tester) async {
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
          id: 'funny_song_1',
          userId: userId,
          contentUri: 'content://media/external/audio/media/202',
          filePath: '/storage/emulated/0/Music/Bhangra Drop.mp3',
          title: 'Bhangra Drop',
          artist: 'DesiBeats Party',
          album: 'Dhol Mix',
          folderPath: '/storage/emulated/0/Music',
          folderName: 'Music',
          durationSeconds: 210,
          addedAt: DateTime(2026),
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

    await tester.tap(find.text('Bhangra Drop').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Switch to Funny Visuals mode
    await tester.tap(find.byKey(const ValueKey('now_playing_mode_funny')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byKey(const ValueKey('now_playing_funny_stage')), findsOneWidget);

    // Feed real-time bass-drop FFT spike
    final stageEl = tester.element(
      find.byKey(const ValueKey('now_playing_funny_stage')),
    );
    final dsp = Provider.of<DspProvider>(stageEl, listen: false);
    dsp.telemetryNotifier.value = DspTelemetrySnapshot(
      outputPeakL: 0.2,
      outputPeakR: 0.2,
      outputSpectrum: List<double>.filled(64, -55.0),
    );
    await tester.pump(const Duration(milliseconds: 40));
    dsp.telemetryNotifier.value = DspTelemetrySnapshot(
      outputPeakL: 0.96,
      outputPeakR: 0.94,
      truePeakDb: -0.4,
      outputSpectrum: List<double>.generate(
        64,
        (i) => i < 12 ? -2.0 : (i > 36 ? -12.0 : -18.0),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));

    // Trigger manual Drop Gag & iterate through all 6 FunnyVisualScene pills
    await tester.tap(find.byKey(const ValueKey('funny_surprise_btn')));
    await tester.pump(const Duration(milliseconds: 50));

    for (final scene in FunnyVisualScene.values) {
      final sceneFinder = find.byKey(ValueKey('funny_scene_${scene.name}'));
      await tester.ensureVisible(sceneFinder);
      await tester.pump();
      await tester.tap(sceneFinder);
      await tester.pump(const Duration(milliseconds: 60));
    }

    // Lock in dholakNagin, close NowPlayingScreen, and reopen -> must persist!
    final dholakFinder = find.byKey(
      ValueKey('funny_scene_${FunnyVisualScene.dholakNagin.name}'),
    );
    await tester.ensureVisible(dholakFinder);
    await tester.pump();
    await tester.tap(dholakFinder);
    await tester.pump(const Duration(milliseconds: 60));

    Navigator.of(
      tester.element(find.byKey(const ValueKey('now_playing_funny_stage'))),
    ).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('now_playing_funny_stage')), findsOneWidget);
    final funnyWidget = tester.widget<FunnyVisualsView>(
      find.byKey(const ValueKey('now_playing_funny_stage')),
    );
    expect(funnyWidget.scene, FunnyVisualScene.dholakNagin);
    expect(storage.loadSettings().nowPlayingStageMode, 'funny');
    expect(storage.loadSettings().funnyVisualScene, 'dholakNagin');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'DspStudioScreen Funny EQ supports all 7 styles, reacts to live FFT bass drops, persists style, and works in Light & Dark themes',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);
    final dsp = DspProvider(storage: storage);
    final settings = SettingsProvider(storage);
    final player = PlayerProvider(storage: storage);
    addTearDown(dsp.dispose);
    addTearDown(settings.dispose);
    addTearDown(player.dispose);

    expect(FunnyEqStyle.values.length, 7);

    // Light theme pump first to verify Light theme support cleanly
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: dsp),
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: player),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          home: const DspStudioScreen(),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('dsp_funny_eq_mode_chip')));
    await tester.pump();
    expect(find.byKey(const ValueKey('dsp_funny_eq_stage')), findsOneWidget);
    expect(find.byKey(const ValueKey('funny_eq_canvas')), findsOneWidget);

    // Toggle Dark/Light preview button directly on FunnyEqView
    await tester.tap(find.byKey(const ValueKey('funny_eq_theme_toggle')));
    await tester.pump();

    // Feed real FFT baseline followed by heavy bass drop + high treble spike
    dsp.telemetryNotifier.value = DspTelemetrySnapshot(
      outputPeakL: 0.12,
      outputPeakR: 0.12,
      outputSpectrum: List<double>.filled(64, -62.0),
    );
    await tester.pump(const Duration(milliseconds: 40));

    dsp.telemetryNotifier.value = DspTelemetrySnapshot(
      outputPeakL: 0.94,
      outputPeakR: 0.91,
      truePeakDb: -0.6,
      outputSpectrum: List<double>.generate(
        64,
        (i) => i < 10 ? -2.0 : (i > 38 ? -8.0 : -14.0),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('BASS DROP!'), findsOneWidget);

    // Iterate all 7 Funny EQ styles and verify EACH changes real DSP audio config!
    final seenSignatures = <String>{};
    for (final style in FunnyEqStyle.values) {
      final styleFinder = find.byKey(ValueKey('funny_eq_style_${style.name}'));
      await tester.ensureVisible(styleFinder);
      await tester.pump();
      await tester.tap(styleFinder);
      await tester.pump(const Duration(milliseconds: 40));

      final cfg = dsp.config;
      expect(cfg.globalBypass, isFalse);
      expect(cfg.graphicEqEnabled, isTrue);
      expect(cfg.graphicMode, DspGraphicMode.band10);
      expect(cfg.limiterEnabled, isTrue);
      expect(cfg.preampDb, lessThan(0.0));
      seenSignatures.add(
        '${cfg.graphicBandGainsDb[kGraphic10BandIndices[0]]}:${cfg.subBassDb}:${cfg.reverbEnabled}:${cfg.exciterEnabled}',
      );
    }
    expect(
      seenSignatures.length,
      FunnyEqStyle.values.length,
      reason: 'All 7 Funny EQ styles must apply distinct real audio DSP profiles',
    );
    // Last selected Comedy Mode should have vocal clarity & treble enabled
    expect(dsp.config.vocalEnabled, isTrue);
    expect(dsp.config.trebleEnabled, isTrue);

    final mainList = find.byKey(const ValueKey('dsp_funny_eq_view_list'));

    // Unlink Audio FX -> switching to Mad Bass keeps Comedy Mode audio config intact
    final linkSwitch = find.byKey(const ValueKey('funny_eq_audio_link_switch'));
    await tester.dragUntilVisible(linkSwitch, mainList, const Offset(0, -180));
    await tester.ensureVisible(linkSwitch);
    await tester.pump();
    await tester.tap(linkSwitch);
    await tester.pump();
    final beforeUnlinkedSubBass = dsp.config.subBassDb;

    final madBassFinder = find.byKey(
      ValueKey('funny_eq_style_${FunnyEqStyle.madBass.name}'),
    );
    await tester.dragUntilVisible(madBassFinder, mainList, const Offset(0, 180));
    await tester.ensureVisible(madBassFinder);
    await tester.pump();
    await tester.tap(madBassFinder);
    await tester.pump(const Duration(milliseconds: 40));
    expect(dsp.config.subBassDb, beforeUnlinkedSubBass);

    // Re-link Audio FX -> immediately applies Mad Bass (-4.5 st, 0.88x speed, 8.0 dB subBass)
    await tester.dragUntilVisible(linkSwitch, mainList, const Offset(0, -180));
    await tester.ensureVisible(linkSwitch);
    await tester.pump();
    await tester.tap(linkSwitch);
    await tester.pump(const Duration(milliseconds: 40));
    expect(dsp.config.subBassDb, 8.0);
    expect(dsp.config.harmonicBassEnabled, isTrue);
    expect(dsp.config.funnyFxEnabled, isTrue);
    expect(dsp.config.funnyPitchSemitones, -4.5);
    expect(player.playbackSpeed, closeTo(0.88, 0.01));

    // Verify 1-tap Cartoon Voice FX chips & sliders + OFF reset
    final chipmunkChip = find.byKey(const ValueKey('funny_voice_chipmunk'));
    await tester.dragUntilVisible(chipmunkChip, mainList, const Offset(0, -180));
    await tester.ensureVisible(chipmunkChip);
    await tester.pump();
    await tester.tap(chipmunkChip);
    await tester.pump(const Duration(milliseconds: 40));
    expect(dsp.config.funnyPitchSemitones, 7.5);
    expect(player.playbackSpeed, closeTo(1.28, 0.01));

    final robotChip = find.byKey(const ValueKey('funny_voice_robot'));
    await tester.dragUntilVisible(robotChip, mainList, const Offset(0, -180));
    await tester.ensureVisible(robotChip);
    await tester.pump();
    await tester.tap(robotChip);
    await tester.pump(const Duration(milliseconds: 40));
    expect(dsp.config.funnyRobotAmount, closeTo(0.72, 0.01));
    expect(dsp.config.funnyEchoAmount, closeTo(0.40, 0.01));

    for (final k in const [
      'funny_fx_pitch_slider',
      'funny_fx_speed_slider',
      'funny_fx_wobble_slider',
      'funny_fx_robot_slider',
      'funny_fx_echo_slider',
    ]) {
      final f = find.byKey(ValueKey(k));
      await tester.dragUntilVisible(f, mainList, const Offset(0, -160));
      expect(f, findsOneWidget);
    }

    // Turning Funny Audio FX OFF restores normal 1.0x speed and clears pitch/robot/echo
    await tester.dragUntilVisible(linkSwitch, mainList, const Offset(0, 180));
    await tester.ensureVisible(linkSwitch);
    await tester.pump();
    await tester.tap(linkSwitch);
    await tester.pump(const Duration(milliseconds: 40));
    expect(dsp.config.funnyFxEnabled, isFalse);
    expect(dsp.config.funnyPitchSemitones, 0.0);
    expect(dsp.config.funnyRobotAmount, 0.0);
    expect(player.playbackSpeed, 1.0);

    // Verify last selected style persisted in SettingsProvider / LocalStorage
    expect(
      storage.loadSettings().funnyEqStyle,
      FunnyEqStyle.madBass.name,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'BassWaveCard supports Adaptive engine, all 13 Bass Characters, Fine-Tune controls, and named device profiles',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorageService(prefs);
    final dsp = DspProvider(storage: storage);
    addTearDown(dsp.dispose);

    expect(BassWaveCharacter.values.length, 13);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: dsp),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ],
        child: const MaterialApp(
          home: DspStudioScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('bass_wave_switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('bass_wave_dotted_slider')), findsOneWidget);
    // Fine-Tune stays collapsed by default to preserve clean UI
    expect(find.byKey(const ValueKey('bw_tightness_slider')), findsNothing);

    // Toggle BassWave ON
    await tester.tap(find.byKey(const ValueKey('bass_wave_switch')));
    await tester.pump();
    expect(dsp.config.bassEnabled, isTrue);
    expect(dsp.config.adaptiveBassEnabled, isTrue);
    expect(dsp.config.bassDynamicsEnabled, isTrue);
    expect(dsp.config.harmonicBassEnabled, isFalse); // OFF by default
    expect(dsp.config.multibandEnabled, isFalse);
    expect(dsp.config.limiterEnabled, isTrue);
    expect(find.text('7'), findsOneWidget);

    // Select a Bass Character (Punjabi Dhol)
    final dholChip = find.byKey(const ValueKey('bass_char_punjabi_dhol'));
    await tester.dragUntilVisible(
      dholChip,
      find.byKey(const ValueKey('bass_wave_character_bar')),
      const Offset(-140, 0),
    );
    await tester.tap(dholChip);
    await tester.pump();
    expect(dsp.config.bassCharacterId, 'punjabi_dhol');
    expect(dsp.config.bassTightness, closeTo(0.72, 0.01));

    // Switch back to Balanced & drag/tap level 10 Strong
    final balChip = find.byKey(const ValueKey('bass_char_balanced'));
    await tester.dragUntilVisible(
      balChip,
      find.byKey(const ValueKey('bass_wave_character_bar')),
      const Offset(240, 0),
    );
    await tester.tap(balChip);
    await tester.pump();

    final sliderBox = tester.getRect(
      find.byKey(const ValueKey('bass_wave_dotted_slider')),
    );
    await tester.tapAt(Offset(sliderBox.right - 6, sliderBox.center.dy));
    await tester.pump();
    expect(dsp.config.subBassDb, closeTo(7.2, 0.05));
    expect(dsp.config.ultraBassDb, closeTo(5.6, 0.05));
    expect(dsp.config.limiterCeilingDb, lessThanOrEqualTo(-0.8));
    expect(dsp.config.preampDb, greaterThanOrEqualTo(0.0)); // Zero volume drop on vocals/instruments!
    expect(find.text('10'), findsOneWidget);

    // Expand Fine-Tune drawer & toggle Harmonic Bass Texture
    await tester.tap(find.byKey(const ValueKey('bass_wave_finetune_toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('bw_tightness_slider')), findsOneWidget);
    final harmonicSwitch = find.byKey(const ValueKey('bw_harmonic_switch'));
    final mainList = find.byKey(const ValueKey('main_sound_studio_list'));
    await tester.dragUntilVisible(harmonicSwitch, mainList, const Offset(0, -160));
    await tester.tap(harmonicSwitch);
    await tester.pump();
    expect(dsp.config.harmonicBassEnabled, isTrue);
    expect(find.byKey(const ValueKey('bw_texture_slider')), findsOneWidget);

    // Save & persist named device profile
    await dsp.saveProfileForConnectedDevice(customName: 'OnePlus Buds Pro');
    expect(dsp.namedDeviceProfiles.values.first.deviceLabel, 'OnePlus Buds Pro');

    // Toggle BassWave OFF -> cleanly disables bass & resets subBassDb to 0
    final bwSwitch = find.byKey(const ValueKey('bass_wave_switch'));
    await tester.dragUntilVisible(bwSwitch, mainList, const Offset(0, 220));
    await tester.ensureVisible(bwSwitch);
    await tester.pump();
    await tester.tap(bwSwitch);
    await tester.pump();
    expect(dsp.config.bassEnabled, isFalse);
    expect(dsp.config.subBassDb, 0.0);
    expect(tester.takeException(), isNull);
  });
}

class _FakeGlobalEqualizerService extends GlobalEqualizerService {
  bool _enabled = false;
  bool _mixFallback = false;
  int lastPushCount = 0;
  bool lastBypass = false;

  @override
  bool get isPlatformSupported => true;

  @override
  Future<GlobalEqualizerState> setEnabled(
    bool enabled, {
    bool globalMixFallback = false,
  }) async {
    _enabled = enabled;
    _mixFallback = globalMixFallback;
    return GlobalEqualizerState(
      supported: true,
      enabled: _enabled,
      globalMixFallback: _mixFallback,
      statusMessage: _enabled ? 'Listening for external audio apps' : 'OFF',
    );
  }

  @override
  Future<GlobalEqualizerState> setGlobalMixFallback(bool enabled) async {
    _mixFallback = enabled;
    return GlobalEqualizerState(
      supported: true,
      enabled: _enabled,
      globalMixFallback: _mixFallback,
    );
  }

  @override
  Future<GlobalEqualizerState> getStatus() async {
    return GlobalEqualizerState(
      supported: true,
      enabled: _enabled,
      globalMixFallback: _mixFallback,
    );
  }

  @override
  Future<void> pushParameters({
    required DspConfiguration config,
    required List<double> iso31CompositeGainsDb,
    required bool forceBypass,
  }) async {
    lastPushCount += 1;
    lastBypass = forceBypass || config.globalBypass;
  }
}
