import 'package:flutter/foundation.dart';

import '../core/config/app_config.dart';
import '../data/services/local_storage_service.dart';
import '../domain/entities/app_settings.dart';

class SettingsProvider extends ChangeNotifier {
  SettingsProvider(this._storage) : _settings = _storage.loadSettings();

  final LocalStorageService _storage;
  AppSettings _settings;

  AppSettings get settings => _settings;

  String get effectiveYoutubeApiKey =>
      _settings.customYoutubeApiKey.trim().isNotEmpty
          ? _settings.customYoutubeApiKey.trim()
          : AppConfig.youtubeApiKeyFromEnv.trim();

  bool get hasYoutubeApiKey => effectiveYoutubeApiKey.isNotEmpty;

  Future<void> setAutoplayQueue(bool value) async {
    _settings = _settings.copyWith(autoplayQueue: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setGaplessTransition(bool value) async {
    _settings = _settings.copyWith(gaplessTransition: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setNormalizeAudioLevel(bool value) async {
    _settings = _settings.copyWith(normalizeAudioLevel: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setDataSaverThumbnails(bool value) async {
    _settings = _settings.copyWith(dataSaverThumbnails: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setCustomYoutubeApiKey(String apiKey) async {
    _settings = _settings.copyWith(customYoutubeApiKey: apiKey.trim());
    await _storage.saveSettings(_settings);
    notifyListeners();
  }
}
