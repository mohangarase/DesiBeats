import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AudioSyncNativeEvent {
  const AudioSyncNativeEvent({
    required this.event,
    required this.data,
  });

  final String event;
  final Map<String, dynamic> data;
}

abstract class AudioSyncTransport {
  Stream<AudioSyncNativeEvent> get events;

  bool get isSupportedPlatform;

  Future<bool> hasPermissions();
  Future<bool> requestPermissions();
  Future<String> ensureSyncEnvironment({bool forHost = false});
  Future<bool> openWifiSettings();

  Future<bool> startHostSession({
    required String sessionId,
    required String deviceName,
  });

  Future<bool> startHotspotHostSession({
    required String sessionId,
    required String deviceName,
  });

  Future<bool> startReceiverStandby({required String deviceName});

  Future<bool> discoverPeers();

  Future<bool> sendConnectionRequest({
    required String deviceId,
    required bool asHostInvite,
  });

  Future<void> respondToRequest({
    required String requestId,
    required bool accept,
  });

  Future<void> removeReceiver(String deviceId);

  Future<void> broadcastCommand(Map<String, dynamic> commandMap);

  Future<void> stopSession({bool notifyRemote = true});

  Future<void> setReceiverVolume(double gain);

  Future<void> setSpeakerChannelMode(int mode);

  Future<void> setSyncOffsetMs(int offsetMs);

  Future<void> sendPartyMessage(
    Map<String, dynamic> message, {
    String? targetDeviceId,
  });

  Future<void> setPendingJoinCredentials({String? pinHash, String? qrToken});

  Future<void> triggerResync();

  Future<void> setAppBackgrounded(bool inBackground);

  Future<Map<String, dynamic>> startPcmDiagnostics({int durationSeconds = 8});

  Future<Map<String, dynamic>> stopPcmDiagnostics();

  void dispose();
}

/// Platform MethodChannel transport backed by Android Wi-Fi Direct (`WifiP2pManager`),
/// reliable TCP control server/client, and low-latency UDP IMA-ADPCM audio streaming.
class MethodChannelAudioSyncTransport implements AudioSyncTransport {
  MethodChannelAudioSyncTransport() {
    if (isSupportedPlatform) {
      _channel.setMethodCallHandler(_handleNativeEvent);
    }
  }

  static const MethodChannel _channel = MethodChannel(
    'com.velour.music/audio_sync',
  );

  final StreamController<AudioSyncNativeEvent> _eventController =
      StreamController<AudioSyncNativeEvent>.broadcast();

  @override
  Stream<AudioSyncNativeEvent> get events => _eventController.stream;

  @override
  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<dynamic> _handleNativeEvent(MethodCall call) async {
    if (call.method == 'onSyncEvent' && call.arguments is Map) {
      final raw = Map<String, dynamic>.from(call.arguments as Map);
      final event = raw['event'] as String? ?? '';
      final rawData = raw['data'];
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : const <String, dynamic>{};
      if (!_eventController.isClosed) {
        _eventController.add(AudioSyncNativeEvent(event: event, data: data));
      }
    }
  }

  @override
  Future<bool> hasPermissions() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermissions() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> ensureSyncEnvironment({bool forHost = false}) async {
    if (!isSupportedPlatform) return 'unsupported';
    try {
      return await _channel.invokeMethod<String>('ensureSyncEnvironment', {
            'forHost': forHost,
          }) ??
          'ready';
    } catch (_) {
      return 'ready';
    }
  }

  @override
  Future<bool> openWifiSettings() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('openWifiSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startHostSession({
    required String sessionId,
    required String deviceName,
  }) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('startHostSession', {
            'sessionId': sessionId,
            'deviceName': deviceName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startHotspotHostSession({
    required String sessionId,
    required String deviceName,
  }) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('startHotspotHostSession', {
            'sessionId': sessionId,
            'deviceName': deviceName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startReceiverStandby({required String deviceName}) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('startReceiverStandby', {
            'deviceName': deviceName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> discoverPeers() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('discoverPeers') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> sendConnectionRequest({
    required String deviceId,
    required bool asHostInvite,
  }) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('sendConnectionRequest', {
            'deviceId': deviceId,
            'asHostInvite': asHostInvite,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> respondToRequest({
    required String requestId,
    required bool accept,
  }) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('respondToRequest', {
        'requestId': requestId,
        'accept': accept,
      });
    } catch (_) {}
  }

  @override
  Future<void> removeReceiver(String deviceId) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('removeReceiver', {
        'deviceId': deviceId,
      });
    } catch (_) {}
  }

  @override
  Future<void> broadcastCommand(Map<String, dynamic> commandMap) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('broadcastCommand', commandMap);
    } catch (_) {}
  }

  @override
  Future<void> stopSession({bool notifyRemote = true}) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('stopSession', {
        'notifyRemote': notifyRemote,
      });
    } catch (_) {}
  }

  @override
  Future<void> setReceiverVolume(double gain) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setReceiverVolume', {
        'gain': gain.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  @override
  Future<void> setSpeakerChannelMode(int mode) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setSpeakerChannelMode', {
        'mode': mode.clamp(0, 2),
      });
    } catch (_) {}
  }

  @override
  Future<void> setSyncOffsetMs(int offsetMs) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setSyncOffsetMs', {
        'offsetMs': offsetMs.clamp(-120, 400),
      });
    } catch (_) {}
  }

  @override
  Future<void> sendPartyMessage(
    Map<String, dynamic> message, {
    String? targetDeviceId,
  }) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('sendPartyMessage', {
        'message': message,
        'targetDeviceId': targetDeviceId,
      });
    } catch (_) {}
  }

  @override
  Future<void> setPendingJoinCredentials({
    String? pinHash,
    String? qrToken,
  }) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setPendingJoinCredentials', {
        'pinHash': pinHash,
        'qrToken': qrToken,
      });
    } catch (_) {}
  }

  @override
  Future<void> triggerResync() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('triggerResync');
    } catch (_) {}
  }

  @override
  Future<void> setAppBackgrounded(bool inBackground) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('setAppBackgrounded', {
        'inBackground': inBackground,
      });
    } catch (_) {}
  }

  @override
  Future<Map<String, dynamic>> startPcmDiagnostics({
    int durationSeconds = 8,
  }) async {
    if (!isSupportedPlatform) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'startPcmDiagnostics',
        {'durationSeconds': durationSeconds},
      );
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<Map<String, dynamic>> stopPcmDiagnostics() async {
    if (!isSupportedPlatform) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'stopPcmDiagnostics',
      );
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  @override
  void dispose() {
    if (isSupportedPlatform) {
      _channel.setMethodCallHandler(null);
    }
    _eventController.close();
  }
}
