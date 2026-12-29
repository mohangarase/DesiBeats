import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config/app_config.dart';
import '../core/config/firebase_bootstrap.dart';
import '../core/theme/app_theme.dart';
import '../data/repositories/firebase_auth_repository.dart';
import '../data/repositories/firestore_library_repository.dart';
import '../data/repositories/local_auth_repository.dart';
import '../data/repositories/local_library_repository.dart';
import '../data/services/local_storage_service.dart';
import '../data/services/youtube_metadata_service.dart';
import '../domain/repositories/auth_repository.dart';
import '../domain/repositories/library_repository.dart';
import '../features/auth/login_signup_screen.dart';
import '../features/shell/main_shell.dart';
import '../features/splash/splash_screen.dart';
import '../state/auth_provider.dart';
import '../state/library_provider.dart';
import '../state/player_provider.dart';
import '../state/settings_provider.dart';

class NocturneMusicApp extends StatelessWidget {
  const NocturneMusicApp({
    super.key,
    required this.localStorage,
    this.authRepositoryOverride,
    this.libraryRepositoryOverride,
    this.metadataServiceOverride,
    this.skipSplashDelay = false,
  });

  final LocalStorageService localStorage;
  final AuthRepository? authRepositoryOverride;
  final LibraryRepository? libraryRepositoryOverride;
  final YouTubeMetadataService? metadataServiceOverride;
  final bool skipSplashDelay;

  @override
  Widget build(BuildContext context) {
    final AuthRepository authRepo = authRepositoryOverride ??
        (FirebaseBootstrap.isFirebaseAvailable
            ? FirebaseAuthRepository()
            : LocalAuthRepository(localStorage));

    final LibraryRepository libraryRepo = libraryRepositoryOverride ??
        (FirebaseBootstrap.isFirebaseAvailable
            ? FirestoreLibraryRepository()
            : LocalLibraryRepository(localStorage));

    final metadataService = metadataServiceOverride ?? YouTubeMetadataService();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => SettingsProvider(localStorage),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(authRepo),
        ),
        ChangeNotifierProxyProvider<AuthProvider, LibraryProvider>(
          create: (_) => LibraryProvider(
            repository: libraryRepo,
            metadataService: metadataService,
          ),
          update: (_, auth, library) {
            final lib = library!;
            lib.bindUser(auth.user?.uid);
            return lib;
          },
        ),
        ChangeNotifierProxyProvider2<LibraryProvider, SettingsProvider,
            PlayerProvider>(
          create: (ctx) => PlayerProvider(
            onTrackStarted: (songId) {
              ctx.read<LibraryProvider>().recordRecentPlay(songId);
            },
          ),
          update: (_, library, settings, player) {
            final p = player!;
            p.setAutoplayEnabled(settings.settings.autoplayQueue);
            p.syncSongsFromLibrary(library.songs);
            return p;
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
    final auth = context.watch<AuthProvider>();

    if (!_splashComplete) {
      return SplashScreen(
        onFinished: () {
          if (mounted) setState(() => _splashComplete = true);
        },
      );
    }

    if (!auth.isInitialized && auth.user == null) {
      return const SplashScreen();
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: auth.isAuthenticated
          ? const MainShell(key: ValueKey('main_shell'))
          : const LoginSignupScreen(key: ValueKey('login_signup')),
    );
  }
}
