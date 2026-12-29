import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'app_config.dart';

/// Safely initializes Firebase when native config (`google-services.json` /
/// `GoogleService-Info.plist`) or `--dart-define` Firebase options are present.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _initialized = false;
  static String? _statusMessage;

  static bool get isFirebaseAvailable => _initialized;
  static String? get statusMessage => _statusMessage;

  static Future<void> initialize() async {
    if (_initialized) return;

    try {
      if (AppConfig.hasDartDefineFirebaseOptions) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: AppConfig.firebaseApiKey,
            appId: AppConfig.firebaseAppId,
            messagingSenderId: AppConfig.firebaseMessagingSenderId,
            projectId: AppConfig.firebaseProjectId,
            authDomain: AppConfig.firebaseAuthDomain.isNotEmpty
                ? AppConfig.firebaseAuthDomain
                : null,
            storageBucket: AppConfig.firebaseStorageBucket.isNotEmpty
                ? AppConfig.firebaseStorageBucket
                : null,
          ),
        );
      } else {
        await Firebase.initializeApp();
      }
      _initialized = true;
      _statusMessage = 'Connected to Firebase Auth & Cloud Firestore';
    } catch (e) {
      _initialized = false;
      _statusMessage = kDebugMode
          ? 'Local Private Mode (Firebase not configured: $e)'
          : 'Local Private Mode (Add Firebase config to enable cloud sync)';
    }
  }
}
