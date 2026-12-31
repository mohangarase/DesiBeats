import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velour_music/core/utils/qr_matrix.dart';
import 'package:velour_music/data/services/audio_sync_service.dart';
import 'package:velour_music/domain/entities/audio_sync_models.dart';
import 'package:velour_music/domain/entities/party_sync_models.dart';
import 'package:velour_music/domain/entities/song.dart';
import 'package:velour_music/state/audio_sync_provider.dart';
import 'package:velour_music/state/player_provider.dart';
import 'package:velour_music/state/sync/connection_quality_monitor.dart';
import 'package:velour_music/state/sync/party_security_manager.dart';

Song _makeTrack(String id, String title) => Song(
      id: id,
      userId: 'device_local_user',
      contentUri: 'content://media/external/audio/media/$id',
      filePath: '/storage/emulated/0/Music/$title.mp3',
      title: title,
      artist: 'DesiBeats Artist',
      album: 'Sync Album',
      folderPath: '/storage/emulated/0/Music',
      folderName: 'Music',
      durationSeconds: 200,
      addedAt: DateTime(2026),
    );

/// Deterministic in-memory multi-device Wi-Fi Direct + UDP/TCP bus simulating a
/// real Host and multiple Receivers for end-to-end business-logic verification.
class _FakeSyncBus {
  final Map<String, _FakeTransport> nodes = {};
  final Map<String, String> activeJoinReqToPeerId = {};
  final Map<String, String> activeInviteToReceiverId = {};
  _FakeTransport? activeHost;

  void attach(String id, String name, _FakeTransport transport) {
    nodes[id] = transport;
    transport.deviceId = id;
    transport.deviceName = name;
  }

  void pushPeersToAll() {
    for (final viewer in nodes.values) {
      final list = nodes.values
          .where((other) => other.deviceId != viewer.deviceId)
          .map(
            (other) => {
              'deviceId': other.deviceId,
              'deviceName': other.deviceName,
              'sessionId': other.currentSessionId,
              'role': other.currentRole,
            },
          )
          .toList();
      viewer.emit('peers_discovered', {'peers': list});
    }
  }
}

class _FakeTransport implements AudioSyncTransport {
  _FakeTransport(this.bus, {required this.deviceId, required this.deviceName}) {
    bus.attach(deviceId, deviceName, this);
  }

  final _FakeSyncBus bus;
  String deviceId;
  String deviceName;
  String currentRole = 'none';
  String currentSessionId = '';
  bool permissionsGranted = true;
  double localVolume = 1.0;
  int speakerChannelMode = 0;
  int syncOffsetMs = 0;
  bool appBackgrounded = false;
  int resyncTriggeredCount = 0;
  String? pendingPinHash;
  String? pendingQrToken;
  final List<String> connectedReceiverIds = [];
  final List<Map<String, dynamic>> sentCommands = [];
  Map<String, dynamic>? lastBroadcast;

  final StreamController<AudioSyncNativeEvent> _controller =
      StreamController<AudioSyncNativeEvent>.broadcast();

  void emit(String event, Map<String, dynamic> data) {
    if (!_controller.isClosed) {
      _controller.add(AudioSyncNativeEvent(event: event, data: data));
    }
  }

  @override
  Stream<AudioSyncNativeEvent> get events => _controller.stream;

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<bool> hasPermissions() async => permissionsGranted;

  @override
  Future<bool> requestPermissions() async => permissionsGranted;

  bool lastEnsureForHost = false;
  bool wifiSettingsOpened = false;
  String ensureState = 'ready';

  @override
  Future<String> ensureSyncEnvironment({bool forHost = false}) async {
    lastEnsureForHost = forHost;
    return ensureState;
  }

  @override
  Future<bool> openWifiSettings() async {
    wifiSettingsOpened = true;
    return true;
  }

  @override
  Future<bool> startHostSession({
    required String sessionId,
    required String deviceName,
  }) async {
    currentRole = 'host';
    currentSessionId = sessionId;
    this.deviceName = deviceName;
    bus.activeHost = this;
    emit('session_state', {
      'state': 'host_active',
      'sessionId': sessionId,
      'role': 'host',
    });
    return true;
  }

  @override
  Future<bool> startHotspotHostSession({
    required String sessionId,
    required String deviceName,
  }) async {
    currentRole = 'host';
    currentSessionId = sessionId;
    this.deviceName = deviceName;
    bus.activeHost = this;
    emit('hotspot_credentials', {
      'ssid': 'DesiBeats_Hotspot',
      'passphrase': 'db123456',
      'ip': '192.168.49.1',
      'mode': 'local_only_hotspot',
    });
    emit('session_state', {
      'state': 'host_active',
      'sessionId': sessionId,
      'role': 'host',
    });
    return true;
  }

  @override
  Future<bool> startReceiverStandby({required String deviceName}) async {
    currentRole = 'receiver';
    this.deviceName = deviceName;
    emit('session_state', {
      'state': 'receiver_discovering',
      'sessionId': '',
      'role': 'receiver',
    });
    return true;
  }

  @override
  Future<bool> discoverPeers() async {
    bus.pushPeersToAll();
    return true;
  }

  @override
  Future<bool> sendConnectionRequest({
    required String deviceId,
    required bool asHostInvite,
  }) async {
    final target = bus.nodes[deviceId];
    if (target == null) return false;

    if (asHostInvite) {
      final reqId = 'inv_${this.deviceId}_$deviceId';
      bus.activeInviteToReceiverId[reqId] = deviceId;
      target.emit('incoming_host_invite', {
        'requestId': reqId,
        'sessionId': currentSessionId,
        'hostName': deviceName,
      });
    } else {
      final reqId = 'join_${this.deviceId}_$deviceId';
      bus.activeJoinReqToPeerId[reqId] = this.deviceId;
      target.emit('incoming_join_request', {
        'requestId': reqId,
        'deviceId': this.deviceId,
        'deviceName': deviceName,
        'sessionId': currentSessionId,
        'pinHash': pendingPinHash ?? '',
        'qrToken': pendingQrToken ?? '',
      });
    }
    return true;
  }

  @override
  Future<void> respondToRequest({
    required String requestId,
    required bool accept,
  }) async {
    if (currentRole == 'host') {
      final receiverId = bus.activeJoinReqToPeerId.remove(requestId);
      final receiver = receiverId != null ? bus.nodes[receiverId] : null;
      if (receiver == null) return;
      if (accept) {
        if (!connectedReceiverIds.contains(receiverId)) {
          connectedReceiverIds.add(receiverId!);
        }
        receiver.currentSessionId = currentSessionId;
        receiver.emit('session_state', {
          'state': 'receiver_connected',
          'sessionId': currentSessionId,
          'role': 'receiver',
        });
        // Synchronize newly joined receiver with current playback state
        if (lastBroadcast != null) {
          receiver.emit('receiver_sync_state', {
            ...lastBroadcast!,
            'type': 'SYNC_SNAPSHOT',
            'rttMs': 6,
            'driftMs': 2,
          });
        }
        _notifyReceiversChanged();
      } else {
        receiver.emit('sync_error', {
          'code': 'CONNECTION_FAILED',
          'message': 'Host declined join request',
        });
      }
    } else if (currentRole == 'receiver') {
      final targetId = bus.activeInviteToReceiverId.remove(requestId);
      final host = bus.activeHost;
      if (host == null || targetId != deviceId) return;
      host.emit('invite_response', {
        'requestId': requestId,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'accepted': accept,
      });
      if (accept) {
        if (!host.connectedReceiverIds.contains(deviceId)) {
          host.connectedReceiverIds.add(deviceId);
        }
        currentSessionId = host.currentSessionId;
        emit('session_state', {
          'state': 'receiver_connected',
          'sessionId': currentSessionId,
          'role': 'receiver',
        });
        if (host.lastBroadcast != null) {
          emit('receiver_sync_state', {
            ...host.lastBroadcast!,
            'type': 'SYNC_SNAPSHOT',
            'rttMs': 5,
            'driftMs': -1,
          });
        }
        host._notifyReceiversChanged();
      }
    }
  }

  void _notifyReceiversChanged() {
    emit('connected_receivers_changed', {
      'receivers': connectedReceiverIds
          .map((id) => {
                'deviceId': id,
                'deviceName': bus.nodes[id]?.deviceName ?? id,
                'udpPort': 45892,
              })
          .toList(),
    });
  }

  @override
  Future<void> removeReceiver(String deviceId) async {
    connectedReceiverIds.remove(deviceId);
    bus.nodes[deviceId]?.emit('sync_error', {
      'code': 'HOST_UNAVAILABLE',
      'message': 'Removed by host',
    });
    _notifyReceiversChanged();
  }

  @override
  Future<void> broadcastCommand(Map<String, dynamic> commandMap) async {
    sentCommands.add(commandMap);
    lastBroadcast = commandMap;
    for (final rid in connectedReceiverIds) {
      bus.nodes[rid]?.emit('receiver_sync_state', {
        ...commandMap,
        'rttMs': 7,
        'clockOffsetMs': 1.4,
        'driftMs': 3,
        'jitterBufferMs': 58,
        'packetLossPercent': 0.2,
        'resyncCount': 0,
      });
    }
  }

  @override
  Future<void> stopSession({bool notifyRemote = true}) async {
    if (currentRole == 'host' && notifyRemote) {
      for (final rid in List<String>.from(connectedReceiverIds)) {
        bus.nodes[rid]?.emit('sync_error', {
          'code': 'HOST_UNAVAILABLE',
          'message': 'Host ended session',
        });
      }
      connectedReceiverIds.clear();
      bus.activeHost = null;
    } else if (currentRole == 'receiver' && notifyRemote) {
      final host = bus.activeHost;
      if (host != null && host.connectedReceiverIds.remove(deviceId)) {
        host.emit('sync_error', {
          'code': 'DEVICE_DISCONNECTED',
          'message': '$deviceName left session',
        });
        host._notifyReceiversChanged();
      }
    }
    currentRole = 'none';
    currentSessionId = '';
    emit('session_state', {'state': 'idle', 'sessionId': '', 'role': 'none'});
  }

  @override
  Future<void> setReceiverVolume(double gain) async {
    localVolume = gain;
  }

  @override
  Future<void> setSpeakerChannelMode(int mode) async {
    speakerChannelMode = mode;
  }

  @override
  Future<void> setSyncOffsetMs(int offsetMs) async {
    syncOffsetMs = offsetMs;
  }

  @override
  Future<void> sendPartyMessage(
    Map<String, dynamic> message, {
    String? targetDeviceId,
  }) async {
    if (currentRole == 'host') {
      if (targetDeviceId != null) {
        bus.nodes[targetDeviceId]?.emit('party_message', message);
      } else {
        for (final rid in List<String>.from(connectedReceiverIds)) {
          bus.nodes[rid]?.emit('party_message', message);
        }
      }
    } else if (currentRole == 'receiver') {
      bus.activeHost?.emit('party_message', message);
    }
  }

  @override
  Future<void> setPendingJoinCredentials({
    String? pinHash,
    String? qrToken,
  }) async {
    pendingPinHash = pinHash;
    pendingQrToken = qrToken;
  }

  @override
  Future<void> triggerResync() async {
    resyncTriggeredCount += 1;
  }

  @override
  Future<void> setAppBackgrounded(bool inBackground) async {
    appBackgrounded = inBackground;
  }

  @override
  Future<Map<String, dynamic>> startPcmDiagnostics({
    int durationSeconds = 8,
  }) async =>
      {'running': true, 'durationSeconds': durationSeconds};

  @override
  Future<Map<String, dynamic>> stopPcmDiagnostics() async => {
        'sampleRate': 48000,
        'xruns': 0,
        'recvUnderruns': 0,
      };

  @override
  void dispose() {
    _controller.close();
  }
}

void main() {
  test(
    'Host & Receiver discovery, invite/join acceptance, playback sync, speed, and late-join snapshot',
    () async {
      final bus = _FakeSyncBus();

      final hostPlayer = PlayerProvider();
      final recv1Player = PlayerProvider();
      final recv2Player = PlayerProvider();

      final hostTransport =
          _FakeTransport(bus, deviceId: 'host_mac', deviceName: 'Moto Host');
      final recv1Transport =
          _FakeTransport(bus, deviceId: 'recv_1', deviceName: 'Pixel Recv 1');
      final recv2Transport =
          _FakeTransport(bus, deviceId: 'recv_2', deviceName: 'OnePlus Recv 2');

      final hostSync = AudioSyncProvider(
        transport: hostTransport,
        playerProvider: hostPlayer,
        localDeviceId: 'host_mac',
        localDeviceName: 'Moto Host',
      );
      final recv1Sync = AudioSyncProvider(
        transport: recv1Transport,
        playerProvider: recv1Player,
        localDeviceId: 'recv_1',
        localDeviceName: 'Pixel Recv 1',
      );
      final recv2Sync = AudioSyncProvider(
        transport: recv2Transport,
        playerProvider: recv2Player,
        localDeviceId: 'recv_2',
        localDeviceName: 'OnePlus Recv 2',
      );

      final track1 = _makeTrack('1', 'Desi Bass');
      final track2 = _makeTrack('2', 'Night Vibe');

      // Receiver 1 currently playing a local song -> must stop when synced (no duplicate audio!)
      await recv1Player.playSong(track2);
      expect(recv1Player.isPlaying, isTrue);

      // Host starts session & plays a queue
      await hostPlayer.playQueue([track1, track2], sourceLabel: 'Music');
      final started = await hostSync.startHostSession(deviceName: 'Moto Host');
      expect(started, isTrue);
      expect(hostSync.isHost, isTrue);
      expect(hostSync.sessionId, isNotEmpty);

      // Receiver 1 searches & finds Host
      await recv1Sync.startSearchingHosts(deviceName: 'Pixel Recv 1');
      await recv1Sync.discoverNearbyDevices();
      await Future<void>.delayed(Duration.zero);
      expect(recv1Sync.discoveredHosts.length, 1);
      expect(recv1Sync.discoveredHosts.first.deviceId, 'host_mac');

      // Receiver 1 requests join -> Host accepts
      await recv1Sync.requestToJoinHost(recv1Sync.discoveredHosts.first);
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.pendingRequests.length, 1);
      await hostSync.respondToIncomingJoinRequest(
        hostSync.pendingRequests.first.requestId,
        accept: true,
      );
      await Future<void>.delayed(Duration.zero);

      expect(hostSync.connectedReceivers.length, 1);
      expect(recv1Sync.isReceiverPlaybackLocked, isTrue);
      // Receiver local audio was stopped to prevent duplicate playback
      expect(recv1Player.isPlaying, isFalse);
      // Receiver got initial late-join track snapshot
      expect(recv1Sync.syncedSnapshot.trackTitle, 'Desi Bass');
      expect(recv1Sync.syncedSnapshot.isPlaying, isTrue);

      // Host seeks, pauses, resumes, changes speed, and skips next -> Receiver 1 mirrors all
      await hostPlayer.seekTo(const Duration(seconds: 42));
      await Future<void>.delayed(Duration.zero);
      expect(recv1Sync.syncedSnapshot.commandType, SyncPlaybackCommandType.seek);
      expect(recv1Sync.syncedSnapshot.positionMs, 42000);

      await hostPlayer.togglePlayPause();
      await Future<void>.delayed(Duration.zero);
      expect(recv1Sync.syncedSnapshot.commandType, SyncPlaybackCommandType.pause);
      expect(recv1Sync.syncedSnapshot.isPlaying, isFalse);

      await hostPlayer.togglePlayPause();
      await Future<void>.delayed(Duration.zero);
      expect(
        recv1Sync.syncedSnapshot.commandType,
        SyncPlaybackCommandType.resume,
      );
      expect(recv1Sync.syncedSnapshot.isPlaying, isTrue);

      await hostPlayer.setPlaybackSpeed(1.5);
      await Future<void>.delayed(Duration.zero);
      expect(
        recv1Sync.syncedSnapshot.commandType,
        SyncPlaybackCommandType.setSpeed,
      );
      expect(recv1Sync.syncedSnapshot.playbackSpeed, 1.5);

      await hostPlayer.next();
      await Future<void>.delayed(Duration.zero);
      expect(recv1Sync.syncedSnapshot.commandType, SyncPlaybackCommandType.next);
      expect(recv1Sync.syncedSnapshot.trackTitle, 'Night Vibe');

      await hostPlayer.previous();
      await Future<void>.delayed(Duration.zero);
      expect(
        recv1Sync.syncedSnapshot.commandType,
        SyncPlaybackCommandType.previous,
      );
      expect(recv1Sync.syncedSnapshot.trackTitle, 'Desi Bass');

      // Rule 8: Receiver cannot override playback independently while synced
      await recv1Player.togglePlayPause();
      await recv1Player.playSong(track2);
      await recv1Player.seekTo(const Duration(seconds: 120));
      await recv1Player.setPlaybackSpeed(0.75);
      expect(recv1Player.isPlaying, isFalse);
      expect(recv1Player.playbackSpeed, 1.0);

      // Multi-receiver invite flow: Host invites Receiver 2 mid-playback -> Receiver 2 accepts
      await recv2Sync.startSearchingHosts(deviceName: 'OnePlus Recv 2');
      await hostSync.discoverNearbyDevices();
      await hostSync.sendConnectionRequest('recv_2');
      await Future<void>.delayed(Duration.zero);
      expect(recv2Sync.pendingRequests.length, 1);
      await recv2Sync.respondToHostInvite(
        recv2Sync.pendingRequests.first.requestId,
        accept: true,
      );
      await Future<void>.delayed(Duration.zero);

      expect(hostSync.connectedReceivers.length, 2);
      // Late joiner immediately syncs to Host's current song and speed!
      expect(recv2Sync.syncedSnapshot.trackTitle, 'Desi Bass');
      expect(recv2Sync.syncedSnapshot.playbackSpeed, 1.5);
      expect(recv2Sync.diagnostics.rttMs, greaterThan(0));

      // Host removes Receiver 1 -> lock clears on Receiver 1 cleanly
      await hostSync.removeReceiver('recv_1');
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.connectedReceivers.length, 1);
      expect(recv1Sync.lastError?.code, SyncErrorCode.hostUnavailable);
      expect(recv1Sync.isReceiverPlaybackLocked, isFalse);

      // Host ends session -> Receiver 2 receives hostUnavailable & unlocks
      await hostSync.endSession();
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.isSessionActive, isFalse);
      expect(recv2Sync.lastError?.code, SyncErrorCode.hostUnavailable);
      expect(recv2Sync.isReceiverPlaybackLocked, isFalse);

      hostSync.dispose();
      recv1Sync.dispose();
      recv2Sync.dispose();
      hostPlayer.dispose();
      recv1Player.dispose();
      recv2Player.dispose();
    },
  );

  test(
    'Rejects unauthorized permissions & surfaces packet loss / decode errors cleanly',
    () async {
      final bus = _FakeSyncBus();
      final t = _FakeTransport(bus, deviceId: 'dev_x', deviceName: 'Locked Device')
        ..permissionsGranted = false;
      final sync = AudioSyncProvider(transport: t);

      final hostOk = await sync.startHostSession();
      expect(hostOk, isFalse);
      expect(sync.lastError?.code, SyncErrorCode.permissionDenied);

      t.emit('sync_error', {
        'code': 'PACKET_LOSS',
        'message': 'High Wi-Fi Direct packet loss: 14.5%',
      });
      await Future<void>.delayed(Duration.zero);
      expect(sync.lastError?.code, SyncErrorCode.packetLoss);

      t.emit('sync_error', {
        'code': 'DECODE_ERROR',
        'message': 'Corrupt UDP packet',
      });
      await Future<void>.delayed(Duration.zero);
      expect(sync.lastError?.code, SyncErrorCode.decodeError);

      sync.dispose();
    },
  );

  test(
    'Party features: Private PIN + QR Join, Queue + Voting + Ranking + Override, DJ Mode, Volume, L/R Speaker, Reactions, Quality Monitor & Host Transfer',
    () async {
      final bus = _FakeSyncBus();
      final hostPlayer = PlayerProvider();
      final recv1Player = PlayerProvider();

      final hostTransport =
          _FakeTransport(bus, deviceId: 'host_dev', deviceName: 'Host Phone');
      final recvTransport =
          _FakeTransport(bus, deviceId: 'recv_dev', deviceName: 'Guest Phone');

      final hostSync = AudioSyncProvider(
        transport: hostTransport,
        playerProvider: hostPlayer,
        localDeviceId: 'host_dev',
        localDeviceName: 'Host Phone',
      );
      final recvSync = AudioSyncProvider(
        transport: recvTransport,
        playerProvider: recv1Player,
        localDeviceId: 'recv_dev',
        localDeviceName: 'Guest Phone',
      );

      final sA = _makeTrack('sA', 'Song Alpha');
      final sB = _makeTrack('sB', 'Song Beta');
      final sC = _makeTrack('sC', 'Song Gamma');
      hostSync.setLibrarySongsResolver(() => [sA, sB, sC]);
      await hostPlayer.playSong(sA);

      // 1 & 2 & 9: Private PIN Host session + QR code + ISO QR Matrix check
      final started = await hostSync.startHostSession(
        isPrivate: true,
        pin: '4321',
        requireHostApproval: false,
      );
      expect(started, isTrue);
      final qr = hostSync.generateSessionQr()!;
      expect(qr.isPrivate, isTrue);
      final qrMatrix = QrMatrix.encode(qr.toUriString());
      expect(qrMatrix.size, greaterThanOrEqualTo(25));
      expect(qrMatrix.isDark(0, 0), isTrue); // Finder pattern top-left corner

      // Wrong PIN must be rejected cleanly
      await recvSync.joinSessionFromQr(rawQr: qr.toUriString(), pin: '9999');
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.connectedReceivers, isEmpty);
      expect(hostSync.lastError?.code, SyncErrorCode.permissionDenied);

      // Correct PIN + valid QR auto-joins and prevents duplicate participants on reconnect
      await recvSync.joinSessionFromQr(rawQr: qr.toUriString(), pin: '4321');
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.connectedReceivers.length, 1);
      expect(hostSync.participants.length, 2);

      // 3 & 5: Collaborative Queue, Duplicate Prevention, Voting & Host Override
      await recvSync.requestAddSongToQueue(sB);
      await Future<void>.delayed(Duration.zero);
      // Pending until Host approves
      expect(hostSync.sharedQueuePending.length, 1);
      expect(hostSync.sharedQueuePending.first.addedByName, 'Guest Phone');
      await hostSync.approveQueueItem(hostSync.sharedQueuePending.first.queueItemId);
      await Future<void>.delayed(Duration.zero);

      await hostSync.requestAddSongToQueue(sC);
      // Duplicate prevention rejects adding sC twice
      final dupRes = await hostSync.requestAddSongToQueue(sC);
      expect(dupRes.added, isFalse);

      // Receiver votes for sC -> sC (2 votes) ranks above sB (1 vote); duplicate vote blocked!
      final sCItem = hostSync.sharedQueueApproved.firstWhere((e) => e.songId == 'sC');
      expect(await recvSync.voteForQueueItem(sCItem.queueItemId), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(await recvSync.voteForQueueItem(sCItem.queueItemId), isFalse);
      expect(hostSync.sharedQueueApproved.first.songId, 'sC');

      // Host override pins sB back to #1
      final sBItem = hostSync.sharedQueueApproved.firstWhere((e) => e.songId == 'sB');
      await hostSync.hostOverridePinQueueItem(sBItem.queueItemId);
      expect(hostSync.sharedQueueApproved.first.songId, 'sB');

      // Auto-advance picks pinned sB next
      final nextCollab = hostSync.consumeNextPartyQueueSong();
      expect(nextCollab?.id, 'sB');

      // 4: DJ Mode permissions
      expect(await recvSync.sendDjPlaybackControl(type: SyncPlaybackCommandType.pause), isFalse);
      await hostSync.setDjModeEnabled(true);
      await hostSync.setParticipantDjPermission(
        'recv_dev',
        authorized: true,
        permissions: const DjPermissions(canControlPlayback: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(recvSync.canLocalControlPlayback, isTrue);
      expect(await recvSync.sendDjPlaybackControl(type: SyncPlaybackCommandType.pause), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(hostPlayer.isPlaying, isFalse);

      // 6: Individual local volume doesn't modify Host volume
      await recvSync.setLocalReceiverVolume(0.45);
      expect(recvTransport.localVolume, closeTo(0.45, 0.001));
      expect(hostTransport.localVolume, 1.0);

      // 13: Multi-Speaker Left / Right separation
      hostSync.setMultiSpeakerAdvancedEnabled(true);
      await hostSync.assignParticipantSpeakerChannel(
        'host_dev',
        SpeakerChannelMode.leftOnly,
      );
      await hostSync.assignParticipantSpeakerChannel(
        'recv_dev',
        SpeakerChannelMode.rightOnly,
      );
      await Future<void>.delayed(Duration.zero);
      expect(hostTransport.speakerChannelMode, 1);
      expect(recvTransport.speakerChannelMode, 2);

      // 10: Listen Together Reactions
      await recvSync.sendReaction(PartyReactionType.fire);
      await Future<void>.delayed(Duration.zero);
      expect(hostSync.recentReactions.last.type, PartyReactionType.fire);

      // 11: Connection Quality Monitoring + auto resync trigger
      hostTransport.emit('receiver_quality_report', {
        'deviceId': 'recv_dev',
        'rttMs': 210,
        'packetLossPercent': 14.2,
        'jitterBufferMs': 12,
        'driftMs': 160,
      });
      await Future<void>.delayed(Duration.zero);
      final monitoredRecv = hostSync.participants.firstWhere((p) => p.deviceId == 'recv_dev');
      expect(monitoredRecv.qualityLevel, ConnectionQualityLevel.critical);
      expect(monitoredRecv.connectionStatus, ParticipantConnectionStatus.unstable);
      expect(hostTransport.resyncTriggeredCount, 1);

      // 12: Battery lifecycle transition pauses background radio work
      hostSync.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(hostTransport.appBackgrounded, isTrue);
      hostSync.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(hostTransport.appBackgrounded, isFalse);

      // 8: Atomic Host Transfer -> single host invariant preserved!
      final transferRes = await hostSync.transferHost('recv_dev');
      await Future<void>.delayed(Duration.zero);
      expect(transferRes.allowed, isTrue);
      expect(hostSync.isHost, isFalse);
      expect(recvSync.isHost, isTrue);

      // Expired QR validation check
      final secMgr = PartySecurityManager();
      final expiredQr = SessionQrPayload(
        sessionId: 'OLD12345',
        hostDeviceId: 'h',
        hostName: 'Old',
        isPrivate: false,
        token: 'abc',
        issuedAtEpochMs: 1000,
        expiresAtEpochMs: 2000,
      );
      expect(
        secMgr.validateScannedQr(payload: expiredQr, now: DateTime.fromMillisecondsSinceEpoch(5000)).allowed,
        isFalse,
      );

      // Monitor directly verifies unstable vs excellent thresholds
      final mon = ConnectionQualityMonitor();
      expect(
        mon.evaluate(
          deviceId: 'd1',
          rttMs: 12,
          packetLossPercent: 0.1,
          jitterBufferMs: 60,
          driftMs: 4,
        ).qualityLevel,
        ConnectionQualityLevel.excellent,
      );

      hostSync.dispose();
      recvSync.dispose();
      hostPlayer.dispose();
      recv1Player.dispose();
    },
  );

  test(
    'Hotspot host session publishes SSID/password/IP credentials and ensures host-mode bypass',
    () async {
      final bus = _FakeSyncBus();
      final hostTransport = _FakeTransport(bus, deviceId: 'h_hot', deviceName: 'Phone 1');
      final hostSync = AudioSyncProvider(
        transport: hostTransport,
        localDeviceId: 'h_hot',
        localDeviceName: 'Phone 1',
      );

      expect(await hostSync.startHostSession(), isTrue);
      expect(hostTransport.lastEnsureForHost, isTrue);
      await hostSync.endSession();

      expect(await hostSync.startHotspotHostSession(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(hostSync.isHost, isTrue);
      expect(hostSync.hotspotShareInfo?.ssid, 'DesiBeats_Hotspot');
      expect(hostSync.hotspotShareInfo?.passphrase, 'db123456');
      expect(hostSync.hotspotShareInfo?.ip, '192.168.49.1');

      expect(await hostSync.openWifiSettings(), isTrue);
      expect(hostTransport.wifiSettingsOpened, isTrue);

      await hostSync.endSession();
      expect(hostSync.hotspotShareInfo, isNull);

      hostTransport.ensureState = 'hotspot_prompted';
      expect(await hostSync.startHostSession(), isFalse);
      expect(hostSync.lastError?.message, contains('Mobile Hotspot'));

      hostTransport.ensureState = 'wifi_prompted';
      expect(await hostSync.startSearchingHosts(), isFalse);
      expect(hostSync.lastError?.message, contains('Wi-Fi is OFF'));

      await hostSync.setSyncOffsetMs(160);
      expect(hostSync.syncOffsetMs, 160);
      expect(hostTransport.syncOffsetMs, 160);

      await hostSync.setSyncOffsetMs(900);
      expect(hostSync.syncOffsetMs, 400);
      expect(hostTransport.syncOffsetMs, 400);

      await hostSync.setSyncOffsetMs(-300);
      expect(hostSync.syncOffsetMs, -120);
      expect(hostTransport.syncOffsetMs, -120);

      hostSync.dispose();
    },
  );
}
