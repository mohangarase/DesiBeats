/// Compile-time and runtime configuration for external APIs.
class AppConfig {
  AppConfig._();

  static const String appName = 'Nocturne';
  static const String appTagline = 'Your private music sanctuary';

  // Default test account credentials pre-filled on Login for quick testing
  static const String defaultEmail = 'demo@nocturne.app';
  static const String defaultPassword = 'Nocturne@123';
  static const String defaultDisplayName = 'Demo Listener';

  /// YouTube Data API v3 key supplied via `--dart-define=YOUTUBE_API_KEY=...`.
  static const String youtubeApiKeyFromEnv = String.fromEnvironment(
    'YOUTUBE_API_KEY',
  );

  /// Optional Firebase Web/Custom options via `--dart-define`.
  static const String firebaseApiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
  );
  static const String firebaseAppId = String.fromEnvironment(
    'FIREBASE_APP_ID',
  );
  static const String firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const String firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );
  static const String firebaseAuthDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
  );
  static const String firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );

  static bool get hasDartDefineFirebaseOptions =>
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseMessagingSenderId.isNotEmpty &&
      firebaseProjectId.isNotEmpty;
}
