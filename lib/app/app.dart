import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../data/repositories/local_auth_repository.dart';
import '../data/repositories/local_library_repository.dart';
import '../data/services/local_audio_service.dart';
import '../data/services/local_storage_service.dart';
import '../data/services/native_dsp_player_service.dart';
import '../domain/repositories/auth_repository.dart';
import '../domain/repositories/library_repository.dart';
import '../features/shell/main_shell.dart';
import '../features/splash/splash_screen.dart';
import '../state/audio_sync_provider.dart';
import '../state/auth_provider.dart';
import '../state/dsp_provider.dart';
import '../state/library_provider.dart';
import '../state/player_provider.dart';
import '../state/settings_provider.dart';

class NocturneMusicApp extends StatelessWidget {
  const NocturneMusicApp({
    super.key,
    required this.localStorage,
    this.authRepositoryOverride,
    this.libraryRepositoryOverride,
    this.localAudioServiceOverride,
    this.skipSplashDelay = false,
  });

  final LocalStorageService localStorage;
  final AuthRepository? authRepositoryOverride;
  final LibraryRepository? libraryRepositoryOverride;
  final LocalAudioService? localAudioServiceOverride;
  final bool skipSplashDelay;

  @override
  Widget build(BuildContext context) {
    final AuthRepository authRepo =
        authRepositoryOverride ?? LocalAuthRepository(localStorage);
    final LibraryRepository libraryRepo =
        libraryRepositoryOverride ?? LocalLibraryRepository(localStorage);
    final localAudioService = localAudioServiceOverride ?? LocalAudioService();
    final nativeDspPlayerService = NativeDspPlayerService();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider(localStorage),
        ),
        ChangeNotifierProvider<DspProvider>(
          create: (_) => DspProvider(
            storage: localStorage,
            nativePlayerService: nativeDspPlayerService,
          ),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(authRepo),
        ),
        ChangeNotifierProxyProvider2<AuthProvider, SettingsProvider,
            LibraryProvider>(
          create: (_) => LibraryProvider(
            repository: libraryRepo,
            localAudioService: localAudioService,
          ),
          update: (_, auth, settings, library) {
            final lib = library!;
            lib.setFilterShortClips(settings.settings.filterShortClips);
            lib.bindUser(auth.user?.uid ?? 'device_local_user');
            return lib;
          },
        ),
        ChangeNotifierProxyProvider2<LibraryProvider, SettingsProvider,
            PlayerProvider>(
          create: (ctx) => PlayerProvider(
            nativePlayerService: nativeDspPlayerService,
            storage: localStorage,
            onTrackStarted: (songId) {
              ctx.read<LibraryProvider>().recordRecentPlay(songId);
            },
          ),
          update: (_, library, settings, player) {
            final p = player!;
            p.setAutoplayEnabled(settings.settings.autoplayQueue);
            p.setGaplessEnabled(settings.settings.gaplessTransition);
            p.setCrossfadeDurationSeconds(
              settings.settings.crossfadeDurationSeconds,
            );
            p.setAutoResumeEnabled(settings.settings.autoResumePlayback);
            p.syncSongsFromLibrary(library.songs);
            if (library.songs.isNotEmpty) {
              unawaited(p.restoreLastPlaybackSession(library.songs));
            }
            return p;
          },
        ),
        ChangeNotifierProxyProvider2<LibraryProvider, PlayerProvider,
            AudioSyncProvider>(
          create: (_) => AudioSyncProvider(),
          update: (_, library, player, sync) {
            final s = sync!;
            s.attachPlayer(player);
            s.setLibrarySongsResolver(() => library.songs);
            return s;
          },
        ),
      ],
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        home: _AppEntryGate(skipSplashDelay: skipSplashDelay),
      ),
    );
  }
}

class _AppEntryGate extends StatefulWidget {
  const _AppEntryGate({required this.skipSplashDelay});

  final bool skipSplashDelay;

  @override
  State<_AppEntryGate> createState() => _AppEntryGateState();
}

class _AppEntryGateState extends State<_AppEntryGate> {
  late bool _splashComplete = widget.skipSplashDelay;

  @override
  Widget build(BuildContext context) {
    if (!_splashComplete) {
      return SplashScreen(
        onFinished: () {
          if (mounted) setState(() => _splashComplete = true);
        },
      );
    }

    return const MainShell();
  }
}
