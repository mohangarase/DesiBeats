enum SyncRole {
  none,
  host,
  receiver;

  static SyncRole fromWire(String? raw) {
    return switch (raw?.toLowerCase()) {
      'host' => SyncRole.host,
      'receiver' => SyncRole.receiver,
      _ => SyncRole.none,
    };
  }
}

enum SyncSessionStatus {
  idle,
  discovering,
  connecting,
  awaitingApproval,
  hostActive,
  receiverSynced,
  reconnecting,
  terminated;

  static SyncSessionStatus fromWire(String? raw) {
    return switch (raw) {
      'host_active' => SyncSessionStatus.hostActive,
      'receiver_discovering' => SyncSessionStatus.discovering,
      'connecting' || 'inviting' => SyncSessionStatus.connecting,
      'awaiting_host_approval' => SyncSessionStatus.awaitingApproval,
      'receiver_connected' => SyncSessionStatus.receiverSynced,
      'reconnecting' => SyncSessionStatus.reconnecting,
      'terminated' => SyncSessionStatus.terminated,
      _ => SyncSessionStatus.idle,
    };
  }
}

enum SyncConnectionState {
  discovered,
  pendingApproval,
  connected,
  rejected,
  disconnected,
}

enum SyncErrorCode {
  connectionFailed,
  deviceDisconnected,
  packetLoss,
  streamInterrupted,
  syncFailure,
  decodeError,
  hostUnavailable,
  permissionDenied,
  unsupportedPlatform;

  static SyncErrorCode fromWire(String? raw) {
    return switch (raw) {
      'CONNECTION_FAILED' => SyncErrorCode.connectionFailed,
      'DEVICE_DISCONNECTED' => SyncErrorCode.deviceDisconnected,
      'PACKET_LOSS' => SyncErrorCode.packetLoss,
      'STREAM_INTERRUPTED' => SyncErrorCode.streamInterrupted,
      'SYNC_FAILURE' => SyncErrorCode.syncFailure,
      'DECODE_ERROR' => SyncErrorCode.decodeError,
      'HOST_UNAVAILABLE' => SyncErrorCode.hostUnavailable,
      'PERMISSION_DENIED' => SyncErrorCode.permissionDenied,
      _ => SyncErrorCode.connectionFailed,
    };
  }
}

enum SyncPlaybackCommandType {
  play('PLAY'),
  pause('PAUSE'),
  resume('RESUME'),
  next('NEXT'),
  previous('PREVIOUS'),
  seek('SEEK'),
  setSpeed('SET_SPEED'),
  trackInfo('TRACK_INFO'),
  syncSnapshot('SYNC_SNAPSHOT'),
  terminate('TERMINATE');

  const SyncPlaybackCommandType(this.wireName);

  final String wireName;

  static SyncPlaybackCommandType fromWire(String? raw) {
    return SyncPlaybackCommandType.values.firstWhere(
      (e) => e.wireName == raw,
      orElse: () => SyncPlaybackCommandType.syncSnapshot,
    );
  }
}

class SyncPeerDevice {
  const SyncPeerDevice({
    required this.deviceId,
    required this.deviceName,
    this.sessionId,
    this.role = SyncRole.none,
    this.connectionState = SyncConnectionState.discovered,
    this.udpPort = 45892,
  });

  final String deviceId;
  final String deviceName;
  final String? sessionId;
  final SyncRole role;
  final SyncConnectionState connectionState;
  final int udpPort;

  SyncPeerDevice copyWith({
    String? deviceId,
    String? deviceName,
    String? sessionId,
    SyncRole? role,
    SyncConnectionState? connectionState,
    int? udpPort,
  }) {
    return SyncPeerDevice(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      sessionId: sessionId ?? this.sessionId,
      role: role ?? this.role,
      connectionState: connectionState ?? this.connectionState,
      udpPort: udpPort ?? this.udpPort,
    );
  }

  factory SyncPeerDevice.fromMap(
    Map<String, dynamic> map, {
    SyncConnectionState defaultState = SyncConnectionState.discovered,
  }) {
    return SyncPeerDevice(
      deviceId: (map['deviceId'] as String?) ?? '',
      deviceName: (map['deviceName'] as String?) ?? 'Nearby Device',
      sessionId: map['sessionId'] as String?,
      role: SyncRole.fromWire(map['role'] as String?),
      connectionState: defaultState,
      udpPort: (map['udpPort'] as num?)?.toInt() ?? 45892,
    );
  }
}

class SyncConnectionRequest {
  const SyncConnectionRequest({
    required this.requestId,
    required this.deviceId,
    required this.deviceName,
    required this.sessionId,
    required this.isHostInvite,
  });

  final String requestId;
  final String deviceId;
  final String deviceName;
  final String sessionId;
  final bool isHostInvite;

  factory SyncConnectionRequest.fromMap(
    Map<String, dynamic> map, {
    required bool isHostInvite,
  }) {
    return SyncConnectionRequest(
      requestId: (map['requestId'] as String?) ?? '',
      deviceId: (map['deviceId'] as String?) ?? (map['sessionId'] as String? ?? ''),
      deviceName: (map['deviceName'] as String?) ??
          (map['hostName'] as String?) ??
          'Nearby Device',
      sessionId: (map['sessionId'] as String?) ?? '',
      isHostInvite: isHostInvite,
    );
  }
}

class SyncPlaybackSnapshot {
  const SyncPlaybackSnapshot({
    this.sessionId = '',
    this.generation = 1,
    this.commandType = SyncPlaybackCommandType.syncSnapshot,
    this.trackId = '',
    this.trackTitle = '',
    this.trackArtist = '',
    this.positionMs = 0,
    this.durationMs = 0,
    this.isPlaying = false,
    this.playbackSpeed = 1.0,
    this.hostTimestampUs = 0,
    this.scheduledAtHostUs = 0,
  });

  final String sessionId;
  final int generation;
  final SyncPlaybackCommandType commandType;
  final String trackId;
  final String trackTitle;
  final String trackArtist;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final double playbackSpeed;
  final int hostTimestampUs;
  final int scheduledAtHostUs;

  Duration get position => Duration(milliseconds: positionMs < 0 ? 0 : positionMs);
  Duration get duration => Duration(milliseconds: durationMs < 0 ? 0 : durationMs);

  Map<String, dynamic> toCommandMap() => {
        'type': commandType.wireName,
        'sessionId': sessionId,
        'generation': generation,
        'trackId': trackId,
        'trackTitle': trackTitle,
        'trackArtist': trackArtist,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'isPlaying': isPlaying,
        'playbackSpeed': playbackSpeed,
      };

  factory SyncPlaybackSnapshot.fromMap(Map<String, dynamic> map) {
    return SyncPlaybackSnapshot(
      sessionId: (map['sessionId'] as String?) ?? '',
      generation: (map['generation'] as num?)?.toInt() ?? 1,
      commandType: SyncPlaybackCommandType.fromWire(map['type'] as String?),
      trackId: (map['trackId'] as String?) ?? '',
      trackTitle: (map['trackTitle'] as String?) ?? '',
      trackArtist: (map['trackArtist'] as String?) ?? '',
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      isPlaying: map['isPlaying'] as bool? ?? false,
      playbackSpeed: (map['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      hostTimestampUs: (map['hostTimestampUs'] as num?)?.toInt() ?? 0,
      scheduledAtHostUs: (map['scheduledAtHostUs'] as num?)?.toInt() ?? 0,
    );
  }
}

class SyncDiagnostics {
  const SyncDiagnostics({
    this.rttMs = 0,
    this.clockOffsetMs = 0.0,
    this.driftMs = 0,
    this.jitterBufferMs = 0,
    this.packetLossPercent = 0.0,
    this.resyncCount = 0,
  });

  final int rttMs;
  final double clockOffsetMs;
  final int driftMs;
  final int jitterBufferMs;
  final double packetLossPercent;
  final int resyncCount;

  factory SyncDiagnostics.fromMap(Map<String, dynamic> map) {
    return SyncDiagnostics(
      rttMs: (map['rttMs'] as num?)?.toInt() ?? 0,
      clockOffsetMs: (map['clockOffsetMs'] as num?)?.toDouble() ?? 0.0,
      driftMs: (map['driftMs'] as num?)?.toInt() ?? 0,
      jitterBufferMs: (map['jitterBufferMs'] as num?)?.toInt() ?? 0,
      packetLossPercent: (map['packetLossPercent'] as num?)?.toDouble() ?? 0.0,
      resyncCount: (map['resyncCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class SyncError {
  const SyncError({
    required this.code,
    required this.message,
    required this.timestamp,
  });

  final SyncErrorCode code;
  final String message;
  final DateTime timestamp;
}
