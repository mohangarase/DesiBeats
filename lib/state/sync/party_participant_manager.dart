import '../../domain/entities/audio_sync_models.dart';
import '../../domain/entities/party_sync_models.dart';

/// Manages group participants cleanly: prevents duplicate entries on reconnect,
/// enforces DJ permissions, supports optional L/R speaker channels, and guards
/// atomic Host Transfer so two devices never become active Host simultaneously.
class PartyParticipantManager {
  final Map<String, PartyParticipant> _participants = {};
  bool _djModeEnabled = false;
  int _transferNonce = 0;

  bool get djModeEnabled => _djModeEnabled;

  List<PartyParticipant> get participants {
    final list = _participants.values.toList();
    list.sort((a, b) {
      if (a.isHost != b.isHost) return a.isHost ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return List.unmodifiable(list);
  }

  PartyParticipant? findById(String deviceId) => _participants[deviceId];

  PartyParticipant? get currentHost {
    for (final p in _participants.values) {
      if (p.isHost) return p;
    }
    return null;
  }

  void setDjModeEnabled(bool enabled) {
    _djModeEnabled = enabled;
  }

  void reset() {
    _participants.clear();
    _djModeEnabled = false;
    _transferNonce = 0;
  }

  /// Registers or updates a participant by deterministic [deviceId], preventing
  /// duplicate participant entries across Wi-Fi Direct auto-reconnects.
  void upsertParticipant(PartyParticipant participant) {
    final existing = _participants[participant.deviceId];
    if (existing == null) {
      _participants[participant.deviceId] = participant.copyWith(
        lastSeenEpochMs: participant.lastSeenEpochMs > 0
            ? participant.lastSeenEpochMs
            : DateTime.now().millisecondsSinceEpoch,
      );
      return;
    }
    _participants[participant.deviceId] = existing.copyWith(
      displayName: participant.displayName,
      isHost: participant.isHost,
      connectionStatus: participant.connectionStatus,
      lastSeenEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void syncReceiversFromNative(List<SyncPeerDevice> nativeReceivers) {
    final activeIds = nativeReceivers.map((r) => r.deviceId).toSet();
    _participants.removeWhere(
      (id, p) => !p.isHost && !activeIds.contains(id),
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final r in nativeReceivers) {
      final existing = _participants[r.deviceId];
      if (existing != null) {
        _participants[r.deviceId] = existing.copyWith(
          displayName: r.deviceName,
          connectionStatus: ParticipantConnectionStatus.connected,
          lastSeenEpochMs: nowMs,
        );
      } else {
        _participants[r.deviceId] = PartyParticipant(
          deviceId: r.deviceId,
          displayName: r.deviceName,
          isHost: false,
          connectionStatus: ParticipantConnectionStatus.connected,
          lastSeenEpochMs: nowMs,
        );
      }
    }
  }

  bool removeParticipant(String deviceId) {
    final target = _participants[deviceId];
    if (target == null || target.isHost) return false;
    return _participants.remove(deviceId) != null;
  }

  void setConnectionStatus(
    String deviceId,
    ParticipantConnectionStatus status,
  ) {
    final existing = _participants[deviceId];
    if (existing == null) return;
    _participants[deviceId] = existing.copyWith(
      connectionStatus: status,
      lastSeenEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void setDjPermission(
    String deviceId, {
    required bool authorized,
    DjPermissions? permissions,
  }) {
    final existing = _participants[deviceId];
    if (existing == null || existing.isHost) return;
    _participants[deviceId] = existing.copyWith(
      isDjAuthorized: authorized,
      djPermissions: permissions ?? existing.djPermissions,
    );
  }

  void setSpeakerChannel(String deviceId, SpeakerChannelMode mode) {
    final existing = _participants[deviceId];
    if (existing == null) return;
    _participants[deviceId] = existing.copyWith(speakerChannel: mode);
  }

  void updateQualityMetrics(
    String deviceId, {
    required int rttMs,
    required double packetLossPercent,
    required int jitterBufferMs,
    required int driftMs,
    required ConnectionQualityLevel qualityLevel,
    required ParticipantConnectionStatus connectionStatus,
  }) {
    final existing = _participants[deviceId];
    if (existing == null) return;
    _participants[deviceId] = existing.copyWith(
      rttMs: rttMs,
      packetLossPercent: packetLossPercent,
      jitterBufferMs: jitterBufferMs,
      driftMs: driftMs,
      qualityLevel: qualityLevel,
      connectionStatus: connectionStatus,
      lastSeenEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  bool canUserControlPlayback(String deviceId) {
    final p = _participants[deviceId];
    if (p == null) return false;
    if (p.isHost) return true;
    return _djModeEnabled && p.isDjAuthorized && p.djPermissions.canControlPlayback;
  }

  bool canUserReorderQueue(String deviceId) {
    final p = _participants[deviceId];
    if (p == null) return false;
    if (p.isHost) return true;
    return _djModeEnabled && p.isDjAuthorized && p.djPermissions.canReorderQueue;
  }

  bool canUserApproveRequests(String deviceId) {
    final p = _participants[deviceId];
    if (p == null) return false;
    if (p.isHost) return true;
    return _djModeEnabled && p.isDjAuthorized && p.djPermissions.canApproveRequests;
  }

  /// Validates and atomically switches host ownership to [newHostDeviceId]
  /// ensuring exactly one participant holds `isHost = true`.
  HostTransferResult prepareHostTransfer({
    required String currentHostDeviceId,
    required String newHostDeviceId,
  }) {
    if (currentHostDeviceId == newHostDeviceId) {
      return const HostTransferResult(
        allowed: false,
        reason: 'Selected participant is already the active Host.',
      );
    }
    final cur = _participants[currentHostDeviceId];
    if (cur == null || !cur.isHost) {
      return const HostTransferResult(
        allowed: false,
        reason: 'Only the active Host can transfer Host control.',
      );
    }
    final candidate = _participants[newHostDeviceId];
    if (candidate == null ||
        candidate.connectionStatus == ParticipantConnectionStatus.disconnected) {
      return const HostTransferResult(
        allowed: false,
        reason: 'Target participant is not connected.',
      );
    }

    _transferNonce += 1;
    // Step down current host BEFORE promoting candidate (never two hosts at once)
    _participants[currentHostDeviceId] = cur.copyWith(isHost: false);
    _participants[newHostDeviceId] = candidate.copyWith(
      isHost: true,
      isDjAuthorized: false,
      connectionStatus: ParticipantConnectionStatus.connected,
    );

    return HostTransferResult(
      allowed: true,
      transferNonce: _transferNonce,
      newHostDeviceId: newHostDeviceId,
    );
  }

  void applySnapshotList(List<PartyParticipant> list) {
    String? hostIdSeen;
    _participants.clear();
    for (final p in list) {
      // Enforce single-host invariant during state hydration
      final safeHost = p.isHost && hostIdSeen == null;
      if (safeHost) hostIdSeen = p.deviceId;
      _participants[p.deviceId] = p.copyWith(isHost: safeHost);
    }
  }
}

class HostTransferResult {
  const HostTransferResult({
    required this.allowed,
    this.transferNonce = 0,
    this.newHostDeviceId = '',
    this.reason,
  });

  final bool allowed;
  final int transferNonce;
  final String newHostDeviceId;
  final String? reason;
}
