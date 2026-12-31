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

  Future<void> setShowVisualizerInNowPlaying(bool value) async {
    final targetMode = value ? 'visualizer' : 'album';
    if (_settings.showVisualizerInNowPlaying == value &&
        _settings.nowPlayingStageMode == targetMode) {
      return;
    }
    _settings = _settings.copyWith(
      showVisualizerInNowPlaying: value,
      nowPlayingStageMode: targetMode,
    );
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setNowPlayingVisualizerStyle(String styleName) async {
    if (_settings.nowPlayingVisualizerStyle == styleName) return;
    _settings = _settings.copyWith(nowPlayingVisualizerStyle: styleName);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setNowPlayingStageMode(String mode) async {
    final normalized =
        mode == 'visualizer' || mode == 'funny' ? mode : 'album';
    if (_settings.nowPlayingStageMode == normalized) return;
    _settings = _settings.copyWith(
      nowPlayingStageMode: normalized,
      showVisualizerInNowPlaying: normalized == 'visualizer',
    );
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setFunnyVisualScene(String sceneName) async {
    if (_settings.funnyVisualScene == sceneName) return;
    _settings = _settings.copyWith(funnyVisualScene: sceneName);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setFunnyEqStyle(String styleName) async {
    if (_settings.funnyEqStyle == styleName) return;
    _settings = _settings.copyWith(funnyEqStyle: styleName);
    await _storage.saveSettings(_settings);
    notifyListeners();
  }
}
