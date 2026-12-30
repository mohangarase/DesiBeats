import 'package:flutter/foundation.dart';

import '../data/services/local_storage_service.dart';
import '../domain/entities/app_settings.dart';

class SettingsProvider extends ChangeNotifier {
  SettingsProvider(this._storage) : _settings = _storage.loadSettings();

  final LocalStorageService _storage;
  AppSettings _settings;

  AppSettings get settings => _settings;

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

  Future<void> setFilterShortClips(bool value) async {
    _settings = _settings.copyWith(filterShortClips: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setCrossfadeDurationSeconds(int seconds) async {
    _settings = _settings.copyWith(
      crossfadeDurationSeconds: seconds.clamp(0, 12),
    );
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setAutoResumePlayback(bool value) async {
    _settings = _settings.copyWith(autoResumePlayback: value);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }
}
