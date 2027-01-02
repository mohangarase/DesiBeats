import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/services/global_equalizer_service.dart';
import '../data/services/local_storage_service.dart';
import '../data/services/native_dsp_player_service.dart';
import '../dsp/ffi/dsp_ffi_bindings.dart';
import '../dsp/models/audio_device_profile.dart';
import '../dsp/models/dsp_models.dart';
import '../dsp/models/dsp_presets.dart';

class DspProvider extends ChangeNotifier {
  DspProvider({
    required this._storage,
    this._nativePlayerService,
    GlobalEqualizerService? globalEqualizerService,
  }) : _globalEqService = globalEqualizerService ?? GlobalEqualizerService() {
    _loadPersistedState();
    _initNativeAndFfi();
    _initGlobalEqualizer();
  }

  static const String _kConfigKey = 'desibeats_dsp_active_config_v4';
  static const String _kPresetIdKey = 'desibeats_dsp_active_preset_v4';
  static const String _kCustomPresetsKey = 'desibeats_dsp_custom_presets_v1';
  static const String _kDeviceProfilesKey = 'desibeats_dsp_device_profiles_v4';
  static const String _kNamedDeviceProfilesKey = 'desibeats_dsp_named_devices_v2';
  static const String _kAutoSwitchDeviceKey = 'desibeats_dsp_auto_device_v1';
  static const String _kCustomCalibrationsKey = 'desibeats_dsp_custom_cals_v1';
  static const String _kActiveCalIdKey = 'desibeats_dsp_active_cal_id_v1';
  static const String _kGlobalEqEnabledKey = 'desibeats_global_eq_enabled_v1';
  static const String _kGlobalMixFallbackKey = 'desibeats_global_eq_mix_v1';

  final LocalStorageService _storage;
  final NativeDspPlayerService? _nativePlayerService;
  final GlobalEqualizerService _globalEqService;
  DspFfiBindings? _ffi;
  StreamSubscription<NativePlayerEvent>? _nativeEventSub;
  StreamSubscription<GlobalEqualizerState>? _globalEqSub;
  Timer? _telemetryTimer;
  bool _persistInFlight = false;
  bool _persistDirty = false;
  bool _globalEqInFlight = false;
  bool _globalEqDirty = false;
  int _telemetryListeners = 0;
  bool _disposed = false;

  DspConfiguration _config = const DspConfiguration();
  String _activePresetId = 'studio_reference';
  String _basePresetId = 'studio_reference';
  List<DspPreset> _customPresets = [];
  List<HeadphoneCalibrationProfile> _customCalibrations = [];
  String? _activeCalibrationId;

  bool _compareOriginalDry = false;
  bool _autoSwitchDeviceProfile = true;
  AudioDeviceRouteType _connectedRoute = AudioDeviceRouteType.mobileSpeaker;
  AudioDeviceRouteType _selectedProfileRoute = AudioDeviceRouteType.mobileSpeaker;
  String _connectedDeviceName = 'Mobile Speaker';
  List<int> _supportedSampleRates = const [48000];
  AudioEngineDiagnostics _diagnostics = const AudioEngineDiagnostics();

  final Map<AudioDeviceRouteType, AudioDeviceProfile> _deviceProfiles = {};
  final Map<String, AudioDeviceProfile> _namedDeviceProfiles = {};

  Map<String, AudioDeviceProfile> get namedDeviceProfiles =>
      Map.unmodifiable(_namedDeviceProfiles);

  String? get activeConnectedDeviceProfileKey {
    final trimmed = _connectedDeviceName.trim();
    if (trimmed.isEmpty) return null;
    return '${_connectedRoute.id}::${trimmed.toLowerCase()}';
  }

  DspTelemetrySnapshot _telemetry = const DspTelemetrySnapshot();
  final ValueNotifier<DspTelemetrySnapshot> telemetryNotifier =
      ValueNotifier<DspTelemetrySnapshot>(const DspTelemetrySnapshot());
  List<double> _frequencyResponseDb = List<double>.filled(64, 0.0);

  GlobalEqualizerState _globalEqState = const GlobalEqualizerState(supported: false);
  bool _savedGlobalEqEnabled = false;
  bool _savedGlobalMixFallback = false;

  GlobalEqualizerState get globalEqState => _globalEqState;
  bool get globalEqSupported => _globalEqService.isPlatformSupported;
  String get globalEqPlatformNote => _globalEqService.platformLimitationNote;

  DspConfiguration get config => _config;
  String get activePresetId => _activePresetId;
  bool get isNativeDspAttached => _ffi?.isAttached ?? false;
  bool get compareOriginalDry => _compareOriginalDry;
  bool get isGlobalBypass => _config.globalBypass || _compareOriginalDry;
  bool get autoSwitchDeviceProfile => _autoSwitchDeviceProfile;
  AudioDeviceRouteType get connectedRoute => _connectedRoute;
  AudioDeviceRouteType get selectedProfileRoute => _selectedProfileRoute;
  String get connectedDeviceName => _connectedDeviceName;
  List<int> get supportedSampleRates => _supportedSampleRates;
  AudioEngineDiagnostics get diagnostics => _diagnostics;
  DspTelemetrySnapshot get telemetry => _telemetry;
  List<double> get frequencyResponseDb => _frequencyResponseDb;
  String? get activeCalibrationId => _activeCalibrationId;

  List<DspPreset> get allPresets => [
        ...kBuiltInDspPresets,
        ..._customPresets,
      ];

  List<DspPreset> get customPresets => List.unmodifiable(_customPresets);

  List<HeadphoneCalibrationProfile> get allCalibrationProfiles => [
        ...kBuiltInCalibrationProfiles,
        ..._customCalibrations,
      ];

  AudioDeviceProfile profileForRoute(AudioDeviceRouteType route) {
    return _deviceProfiles[route] ??
        AudioDeviceProfile(
          routeType: route,
          deviceLabel: route.label,
          presetId: _activePresetId,
          config: _config,
          calibrationProfileId: _activeCalibrationId,
        );
  }

  DspPreset? findPresetById(String id) {
    for (final p in allPresets) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _initNativeAndFfi() async {
    _ffi = DspFfiBindings.tryLoad();
    final native = _nativePlayerService;
    if (native != null && native.isSupportedPlatform) {
      final handle = await native.getDspEngineHandle();
      if (handle != null && _ffi != null) {
        _ffi!.attachExternalHandle(handle);
        _pushConfigToNative(immediateGlobalEq: true);
      }
      final route = await native.getAudioRouteInfo();
      _connectedRoute = route.routeType;
      _connectedDeviceName = route.deviceName;
      _supportedSampleRates = route.supportedSampleRates;
      if (_autoSwitchDeviceProfile) {
        _selectedProfileRoute = _connectedRoute;
        _applyProfileForRoute(_selectedProfileRoute, persist: false);
      }

      final diag = await native.getEngineDiagnostics();
      if (_disposed) return;
      if (diag != null) _diagnostics = diag;

      _nativeEventSub = native.events.listen((evt) {
        if (_disposed) return;
        if (evt.event == 'route_changed') {
          final nextRoute = AudioDeviceRouteType.fromId(
              evt.data['routeType'] as String?);
          _connectedRoute = nextRoute;
          _connectedDeviceName =
              (evt.data['deviceName'] as String?) ?? nextRoute.label;
          final rawRates = evt.data['supportedSampleRates'] as List?;
          if (rawRates != null && rawRates.isNotEmpty) {
            _supportedSampleRates =
                rawRates.map((e) => (e as num).toInt()).toList(growable: false);
          }
          if (_autoSwitchDeviceProfile && _selectedProfileRoute != nextRoute) {
            _selectedProfileRoute = nextRoute;
            _applyProfileForRoute(nextRoute, persist: true);
          } else {
            notifyListeners();
          }
        }
      });
    } else if (_ffi != null && !_ffi!.isAttached) {
      _ffi!.createStandalone();
      _pushConfigToNative(immediateGlobalEq: true);
    }
    refreshDiagnostics();
    if (!_disposed) notifyListeners();
  }

  void _loadPersistedState() {
    _autoSwitchDeviceProfile =
        (_storage.getString(_kAutoSwitchDeviceKey) ?? 'true') == 'true';
    _savedGlobalEqEnabled =
        (_storage.getString(_kGlobalEqEnabledKey) ?? 'false') == 'true';
    _savedGlobalMixFallback =
        (_storage.getString(_kGlobalMixFallbackKey) ?? 'false') == 'true';
    _activePresetId = _storage.getString(_kPresetIdKey) ?? 'studio_reference';
    _activeCalibrationId = _storage.getString(_kActiveCalIdKey);

    final rawConfig = _storage.getString(_kConfigKey);
    if (rawConfig != null && rawConfig.isNotEmpty) {
      try {
        _config = DspConfiguration.fromJsonString(rawConfig);
      } catch (_) {}
    }

    final rawCustom = _storage.getString(_kCustomPresetsKey);
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final list = jsonDecode(rawCustom) as List;
        _customPresets = list
            .whereType<Map<String, dynamic>>()
            .map(DspPreset.fromMap)
            .toList();
      } catch (_) {}
    }

    final rawCals = _storage.getString(_kCustomCalibrationsKey);
    if (rawCals != null && rawCals.isNotEmpty) {
      try {
        final list = jsonDecode(rawCals) as List;
        _customCalibrations = list
            .whereType<Map<String, dynamic>>()
            .map(HeadphoneCalibrationProfile.fromMap)
            .toList();
      } catch (_) {}
    }

    final rawProfiles = _storage.getString(_kDeviceProfilesKey);
    if (rawProfiles != null && rawProfiles.isNotEmpty) {
      try {
        final map = jsonDecode(rawProfiles) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is Map<String, dynamic>) {
            final prof = AudioDeviceProfile.fromMap(
                entry.value as Map<String, dynamic>);
            _deviceProfiles[prof.routeType] = prof;
          }
        }
      } catch (_) {}
    }

    final rawNamed = _storage.getString(_kNamedDeviceProfilesKey);
    if (rawNamed != null && rawNamed.isNotEmpty) {
      try {
        final map = jsonDecode(rawNamed) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is Map<String, dynamic>) {
            _namedDeviceProfiles[entry.key] = AudioDeviceProfile.fromMap(
                entry.value as Map<String, dynamic>);
          }
        }
      } catch (_) {}
    }
    _ensureDefaultDeviceProfiles();
  }

  void _ensureDefaultDeviceProfiles() {
    for (final route in AudioDeviceRouteType.values) {
      _deviceProfiles.putIfAbsent(route, () {
        if (route == AudioDeviceRouteType.wiredHeadphones ||
            route == AudioDeviceRouteType.bluetooth) {
          final hp = kBuiltInDspPresets.firstWhere(
            (p) => p.id == 'headphone_optimized',
          );
          return AudioDeviceProfile(
            routeType: route,
            deviceLabel: route.label,
            presetId: hp.id,
            config: hp.config,
            calibrationProfileId: route == AudioDeviceRouteType.bluetooth
                ? 'cal_bt_sbc_rescue'
                : 'cal_iem_reference',
          );
        }
        return AudioDeviceProfile(
          routeType: route,
          deviceLabel: route.label,
          presetId: 'studio_reference',
          config: const DspConfiguration(),
          calibrationProfileId: null,
        );
      });
    }
  }

  void _pushConfigToNative({bool immediateGlobalEq = false}) {
    final effective = _compareOriginalDry
        ? _config.copyWith(globalBypass: true)
        : _config;
    _ffi?.setParameters(effective);
    if (_ffi?.isAttached == true) {
      _frequencyResponseDb = _ffi!.computeFrequencyResponse();
    }
    if (_globalEqState.enabled || _savedGlobalEqEnabled) {
      if (immediateGlobalEq) {
        unawaited(_syncGlobalEqualizerParameters());
      } else {
        _scheduleGlobalEqSync();
      }
    }
  }

  void _scheduleGlobalEqSync() {
    if (_globalEqInFlight) {
      _globalEqDirty = true;
      return;
    }
    _globalEqInFlight = true;
    Future.microtask(() async {
      try {
        do {
          _globalEqDirty = false;
          if (_disposed) break;
          if (_globalEqState.enabled || _savedGlobalEqEnabled) {
            await _syncGlobalEqualizerParameters();
          }
        } while (_globalEqDirty && !_disposed);
      } finally {
        _globalEqInFlight = false;
      }
    });
  }

  Future<void> _initGlobalEqualizer() async {
    if (!_globalEqService.isPlatformSupported) {
      _globalEqState = GlobalEqualizerState(
        supported: false,
        statusMessage: _globalEqService.platformLimitationNote,
      );
      notifyListeners();
      return;
    }

    _globalEqSub = _globalEqService.stateStream.listen((state) {
      if (_disposed) return;
      _globalEqState = state;
      if (_savedGlobalEqEnabled != state.enabled) {
        _savedGlobalEqEnabled = state.enabled;
        unawaited(_storage.setString(_kGlobalEqEnabledKey, state.enabled.toString()));
      }
      notifyListeners();
    });

    if (_savedGlobalEqEnabled) {
      _globalEqState = await _globalEqService.setEnabled(
        true,
        globalMixFallback: _savedGlobalMixFallback,
      );
      if (_disposed) return;
      await _syncGlobalEqualizerParameters();
    } else {
      _globalEqState = await _globalEqService.getStatus();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> setGlobalEqualizerEnabled(bool enabled) async {
    _savedGlobalEqEnabled = enabled;
    await _storage.setString(_kGlobalEqEnabledKey, enabled.toString());
    if (_disposed) return;
    _globalEqState = await _globalEqService.setEnabled(
      enabled,
      globalMixFallback: _savedGlobalMixFallback,
    );
    if (_disposed) return;
    if (enabled) {
      await _syncGlobalEqualizerParameters();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> setGlobalMixFallback(bool enabled) async {
    _savedGlobalMixFallback = enabled;
    await _storage.setString(_kGlobalMixFallbackKey, enabled.toString());
    if (_disposed) return;
    _globalEqState = await _globalEqService.setGlobalMixFallback(enabled);
    if (_disposed) return;
    if (_globalEqState.enabled) {
      await _syncGlobalEqualizerParameters();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> refreshGlobalEqualizerStatus() async {
    _globalEqState = await _globalEqService.getStatus();
    if (!_disposed) notifyListeners();
  }

  Future<void> _syncGlobalEqualizerParameters() async {
    if (!_globalEqService.isPlatformSupported) return;
    final iso31 = _ffi?.isAttached == true
        ? _ffi!.computeIso31CompositeResponse(_config)
        : List<double>.from(_config.graphicBandGainsDb);
    await _globalEqService.pushParameters(
      config: _config,
      iso31CompositeGainsDb: iso31,
      forceBypass: _compareOriginalDry,
    );
  }

  Future<void> _persistState() async {
    await _storage.setString(_kConfigKey, _config.toJsonString());
    await _storage.setString(_kPresetIdKey, _activePresetId);
    if (_activeCalibrationId != null) {
      await _storage.setString(_kActiveCalIdKey, _activeCalibrationId!);
    } else {
      await _storage.remove(_kActiveCalIdKey);
    }
    final profileMap = <String, dynamic>{
      for (final entry in _deviceProfiles.entries)
        entry.key.id: entry.value.toMap(),
    };
    await _storage.setString(_kDeviceProfilesKey, jsonEncode(profileMap));
    final namedMap = <String, dynamic>{
      for (final entry in _namedDeviceProfiles.entries)
        entry.key: entry.value.toMap(),
    };
    await _storage.setString(_kNamedDeviceProfilesKey, jsonEncode(namedMap));
  }

  void updateConfig(
    DspConfiguration next, {
    bool markCustomPreset = true,
  }) {
    _config = next;
    if (markCustomPreset) {
      _activePresetId = 'custom';
    }
    _deviceProfiles[_selectedProfileRoute] = profileForRoute(_selectedProfileRoute)
        .copyWith(
          presetId: _activePresetId,
          config: _config,
          calibrationProfileId: _activeCalibrationId,
        );
    final activeKey = activeConnectedDeviceProfileKey;
    if (activeKey != null && _namedDeviceProfiles.containsKey(activeKey)) {
      _namedDeviceProfiles[activeKey] = _namedDeviceProfiles[activeKey]!.copyWith(
        presetId: _activePresetId,
        config: _config,
        calibrationProfileId: _activeCalibrationId,
      );
    }
    _pushConfigToNative();
    notifyListeners();
    _schedulePersistState();
  }

  void _schedulePersistState() {
    if (_persistInFlight) {
      _persistDirty = true;
      return;
    }
    _persistInFlight = true;
    Future.microtask(() async {
      try {
        do {
          _persistDirty = false;
          if (_disposed) break;
          await _persistState();
        } while (_persistDirty && !_disposed);
      } finally {
        _persistInFlight = false;
      }
    });
  }

  void toggleCompareDry() {
    _compareOriginalDry = !_compareOriginalDry;
    _pushConfigToNative(immediateGlobalEq: true);
    notifyListeners();
  }

  void setGlobalBypass(bool bypass) {
    _compareOriginalDry = false;
    _config = _config.copyWith(globalBypass: bypass);
    _deviceProfiles[_selectedProfileRoute] = profileForRoute(_selectedProfileRoute)
        .copyWith(
          presetId: _activePresetId,
          config: _config,
          calibrationProfileId: _activeCalibrationId,
        );
    _pushConfigToNative(immediateGlobalEq: true);
    notifyListeners();
    _schedulePersistState();
  }

  void resetAll() {
    _compareOriginalDry = false;
    _activeCalibrationId = null;
    applyPreset(
      kBuiltInDspPresets.firstWhere((p) => p.id == 'studio_reference'),
    );
  }

  void resetGraphicEq() {
    updateConfig(
      _config.copyWith(
        graphicBandGainsDb: List<double>.filled(31, 0.0),
        graphicBandFilterTypes: List<int>.filled(31, 0),
        preampDb: 0.0,
      ),
    );
  }

  /// Restores the active/last applied preset's gain staging values and enables it.
  void restoreDefaultGainStaging() {
    final basePreset = findPresetById(_basePresetId) ??
        findPresetById(_activePresetId);
    updateConfig(
      _config.copyWith(
        gainStagingEnabled: true,
        inputGainDb: basePreset?.config.inputGainDb ?? 0.0,
        preampDb: basePreset?.config.preampDb ?? 0.0,
      ),
      markCustomPreset: false,
    );
  }

  /// Resets Input Trim Gain and EQ Preamp Headroom to unity 0.0 dB.
  void resetGainStagingFlat() {
    updateConfig(
      _config.copyWith(
        gainStagingEnabled: true,
        inputGainDb: 0.0,
        preampDb: 0.0,
      ),
      markCustomPreset: false,
    );
  }

  void applyPreset(DspPreset preset) {
    _compareOriginalDry = false;
    _activePresetId = preset.id;
    if (preset.id != 'custom') {
      _basePresetId = preset.id;
    }
    _config = preset.config;
    _deviceProfiles[_selectedProfileRoute] = profileForRoute(_selectedProfileRoute)
        .copyWith(
          presetId: preset.id,
          config: _config,
        );
    _pushConfigToNative(immediateGlobalEq: true);
    notifyListeners();
    unawaited(_persistState());
  }

  Future<DspPreset> saveCustomPreset({
    required String name,
    String description = 'Saved DesiBeats DSP profile',
  }) async {
    final trimmed = name.trim().isEmpty ? 'Custom Profile' : name.trim();
    final preset = DspPreset(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
      category: 'Custom',
      description: description,
      config: _config,
      isBuiltIn: false,
    );
    _customPresets = [..._customPresets, preset];
    _activePresetId = preset.id;
    await _storage.setString(
      _kCustomPresetsKey,
      jsonEncode(_customPresets.map((e) => e.toMap()).toList()),
    );
    await _persistState();
    notifyListeners();
    return preset;
  }

  Future<void> renameCustomPreset(String id, String nextName) async {
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) return;
    _customPresets = _customPresets
        .map((p) => p.id == id ? p.copyWith(name: trimmed) : p)
        .toList();
    await _storage.setString(
      _kCustomPresetsKey,
      jsonEncode(_customPresets.map((e) => e.toMap()).toList()),
    );
    notifyListeners();
  }

  Future<void> overwriteCustomPreset(String id) async {
    _customPresets = _customPresets
        .map((p) => p.id == id ? p.copyWith(config: _config) : p)
        .toList();
    await _storage.setString(
      _kCustomPresetsKey,
      jsonEncode(_customPresets.map((e) => e.toMap()).toList()),
    );
    notifyListeners();
  }

  Future<void> deleteCustomPreset(String id) async {
    _customPresets = _customPresets.where((p) => p.id != id).toList();
    if (_activePresetId == id) {
      _activePresetId = 'custom';
    }
    await _storage.setString(
      _kCustomPresetsKey,
      jsonEncode(_customPresets.map((e) => e.toMap()).toList()),
    );
    await _persistState();
    notifyListeners();
  }

  Future<DspPreset> importPresetJson(String jsonRaw) async {
    final imported = DspPreset.fromImportJson(jsonRaw).copyWith(
      id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
      isBuiltIn: false,
    );
    _customPresets = [..._customPresets, imported];
    await _storage.setString(
      _kCustomPresetsKey,
      jsonEncode(_customPresets.map((e) => e.toMap()).toList()),
    );
    applyPreset(imported);
    return imported;
  }

  void applyCalibrationProfile(HeadphoneCalibrationProfile profile) {
    _activeCalibrationId = profile.id;
    updateConfig(
      _config.copyWith(
        headphoneCalibrationEnabled: true,
        calibrationNodes: profile.nodes,
      ),
      markCustomPreset: false,
    );
  }

  Future<HeadphoneCalibrationProfile> importCalibrationJson(String jsonRaw) async {
    final profile = HeadphoneCalibrationProfile.fromImportJson(jsonRaw);
    _customCalibrations = [..._customCalibrations, profile];
    await _storage.setString(
      _kCustomCalibrationsKey,
      jsonEncode(_customCalibrations.map((e) => e.toMap()).toList()),
    );
    applyCalibrationProfile(profile);
    return profile;
  }

  void setAutoSwitchDeviceProfile(bool enabled) {
    _autoSwitchDeviceProfile = enabled;
    unawaited(_storage.setString(_kAutoSwitchDeviceKey, enabled.toString()));
    if (enabled) {
      selectDeviceProfileRoute(_connectedRoute);
    } else {
      notifyListeners();
    }
  }

  void selectDeviceProfileRoute(AudioDeviceRouteType route) {
    _selectedProfileRoute = route;
    _applyProfileForRoute(route, persist: true);
  }

  void _applyProfileForRoute(
    AudioDeviceRouteType route, {
    required bool persist,
  }) {
    final namedKey =
        (route == _connectedRoute) ? activeConnectedDeviceProfileKey : null;
    final prof = (namedKey != null && _namedDeviceProfiles.containsKey(namedKey))
        ? _namedDeviceProfiles[namedKey]!
        : profileForRoute(route);
    _config = prof.config;
    _activePresetId = prof.presetId;
    _activeCalibrationId = prof.calibrationProfileId;
    _pushConfigToNative(immediateGlobalEq: true);
    notifyListeners();
    if (persist) {
      unawaited(_persistState());
    }
  }

  Future<void> saveProfileForConnectedDevice({String? customName}) async {
    final label = (customName ?? _connectedDeviceName).trim();
    if (label.isEmpty) return;
    final key = '${_connectedRoute.id}::${label.toLowerCase()}';
    _namedDeviceProfiles[key] = AudioDeviceProfile(
      routeType: _connectedRoute,
      deviceLabel: label,
      presetId: _activePresetId,
      config: _config,
      calibrationProfileId: _activeCalibrationId,
    );
    notifyListeners();
    await _persistState();
  }

  void applyNamedDeviceProfile(String key) {
    final prof = _namedDeviceProfiles[key];
    if (prof == null) return;
    _selectedProfileRoute = prof.routeType;
    _config = prof.config;
    _activePresetId = prof.presetId;
    _activeCalibrationId = prof.calibrationProfileId;
    _pushConfigToNative(immediateGlobalEq: true);
    notifyListeners();
    unawaited(_persistState());
  }

  Future<void> deleteNamedDeviceProfile(String key) async {
    if (_namedDeviceProfiles.remove(key) == null) return;
    notifyListeners();
    await _persistState();
  }

  Future<void> refreshDiagnostics() async {
    final diag = await _nativePlayerService?.getEngineDiagnostics();
    if (_disposed) return;
    if (diag != null) {
      _diagnostics = diag;
      notifyListeners();
    }
  }

  /// Registers a visible analyzer/EQ UI listener. Telemetry polling runs ONLY
  /// while >= 1 listener is mounted to save CPU and battery.
  void attachTelemetryConsumer() {
    _telemetryListeners += 1;
    if (_telemetryListeners == 1) {
      _pollTelemetry();
      _telemetryTimer = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _pollTelemetry(),
      );
    }
  }

  void detachTelemetryConsumer() {
    if (_telemetryListeners > 0) _telemetryListeners -= 1;
    if (_telemetryListeners == 0) {
      _telemetryTimer?.cancel();
      _telemetryTimer = null;
    }
  }

  void _pollTelemetry() {
    if (_ffi == null || !_ffi!.isAttached) return;
    final next = _ffi!.readTelemetry();
    _telemetry = next;
    telemetryNotifier.value = next;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _telemetryTimer?.cancel();
    _nativeEventSub?.cancel();
    _globalEqSub?.cancel();
    _globalEqService.dispose();
    telemetryNotifier.dispose();
    _ffi?.dispose();
    super.dispose();
  }
}
