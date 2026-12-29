import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velour_music/data/services/local_storage_service.dart';
import 'package:velour_music/dsp/models/audio_device_profile.dart';
import 'package:velour_music/dsp/models/dsp_models.dart';
import 'package:velour_music/dsp/models/dsp_presets.dart';
import 'package:velour_music/features/equalizer/dsp_studio_screen.dart';
import 'package:velour_music/state/dsp_provider.dart';
import 'package:velour_music/state/player_provider.dart';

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

  testWidgets('DspStudioScreen switches cleanly across all 13 panels', (tester) async {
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

    expect(find.text('DesiBeats DSP Studio'), findsOneWidget);

    for (int i = 0; i < 13; i++) {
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
}
