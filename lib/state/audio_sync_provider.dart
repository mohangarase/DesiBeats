import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';

import '../data/services/audio_sync_service.dart';
import '../domain/entities/audio_sync_models.dart';
import '../domain/entities/party_sync_models.dart';
import '../domain/entities/song.dart';
import 'player_provider.dart';
import 'sync/collaborative_queue_manager.dart';
import 'sync/connection_quality_monitor.dart';
import 'sync/party_participant_manager.dart';
import 'sync/party_security_manager.dart';

class HotspotShareInfo {
  const HotspotShareInfo({
    required this.ssid,
    required this.passphrase,
    required this.ip,
    required this.mode,
  });

  final String ssid;
  final String passphrase;
  final String ip;
  final String mode;
}

/// Master coordinator for Local Multi-Device Audio Sync & Nearby Music Party.
/// Delegates domain logic to focused managers:
/// - [PartyParticipantManager] (group roster, DJ permissions, host transfer)
/// - [CollaborativeQueueManager] (shared queue, approvals, voting, ranking)
/// - [PartySecurityManager] (PIN/password hash, QR payloads, join validation)
/// - [ConnectionQualityMonitor] (RTT/loss/drift monitoring & resync triggers)
class AudioSyncProvider extends ChangeNotifier
    with WidgetsBindingObserver
    implements SyncPlaybackObserver {
  AudioSyncProvider({
    AudioSyncTransport? transport,
    PlayerProvider? playerProvider,
    Uuid? uuid,
    String? localDeviceId,
    String? localDeviceName,
  })  : _transport = transport ?? MethodChannelAudioSyncTransport(),
        _player = playerProvider,
        _uuid = uuid ?? const Uuid(),
        _localDeviceId = localDeviceId ?? (uuid ?? const Uuid()).v4(),
        _localDeviceName = localDeviceName ?? 'DesiBeats Device' {
    _eventSub = _transport.events.listen(_onNativeSyncEvent);
    _player?.attachSyncObserver(this);
    try {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleObserverAttached = true;
    } catch (_) {}
  }

  final AudioSyncTransport _transport;
  final Uuid _uuid;
  final PartyParticipantManager _participantManager = PartyParticipantManager();
  final CollaborativeQueueManager _queueManager = CollaborativeQueueManager();
  final PartySecurityManager _securityManager = PartySecurityManager();
  final ConnectionQualityMonitor _qualityMonitor = ConnectionQualityMonitor();

  PlayerProvider? _player;
  List<Song> Function()? _librarySongsResolver;
  StreamSubscription<AudioSyncNativeEvent>? _eventSub;
  Timer? _discoveryPollTimer;
  String? _pendingResumeAction;
  bool _pendingResumePrivate = false;
  String? _pendingResumePin;
  bool _pendingResumeRequireApproval = false;
  bool _lifecycleObserverAttached = false;
  bool _disposed = false;

  final String _localDeviceId;
  String _localDeviceName;

  SyncRole _role = SyncRole.none;
  SyncSessionStatus _status = SyncSessionStatus.idle;
  String _sessionId = '';
  int _generation = 1;

  List<SyncPeerDevice> _discoveredPeers = const [];
  List<SyncPeerDevice> _connectedReceivers = const [];
  final List<SyncConnectionRequest> _pendingRequests = [];
  final Set<String> _invitedDeviceIds = {};
  final List<PartyReactionEvent> _recentReactions = [];

  double _localReceiverVolume = 1.0;
  int _syncOffsetMs = 0;
  SpeakerChannelMode _localSpeakerChannel = SpeakerChannelMode.stereo;
  bool _multiSpeakerAdvancedEnabled = false;

  SyncPlaybackSnapshot _syncedSnapshot = const SyncPlaybackSnapshot();
  SyncDiagnostics _diagnostics = const SyncDiagnostics();
  SyncError? _lastError;
  HotspotShareInfo? _hotspotShareInfo;
  String? _connectingDeviceId;
  bool _pcmDiagnosticsRunning = false;
  Map<String, dynamic>? _lastPcmDiagnosticReport;

  // Core Sync Getters
  SyncRole get role => _role;
  SyncSessionStatus get status => _status;
  String get sessionId => _sessionId;
  String get localDeviceId => _localDeviceId;
  String get localDeviceName => _localDeviceName;
  int get generation => _generation;
  HotspotShareInfo? get hotspotShareInfo => _hotspotShareInfo;
  String? get connectingDeviceId => _connectingDeviceId;
  bool get pcmDiagnosticsRunning => _pcmDiagnosticsRunning;
  Map<String, dynamic>? get lastPcmDiagnosticReport =>
      _lastPcmDiagnosticReport;
  bool get isSessionActive =>
      _role != SyncRole.none && _status != SyncSessionStatus.idle;
  bool get isHost => _role == SyncRole.host;
  bool get isReceiver => _role == SyncRole.receiver;
  bool get isSupportedPlatform => _transport.isSupportedPlatform;

  List<SyncPeerDevice> get discoveredPeers =>
      List.unmodifiable(_discoveredPeers);
  List<SyncPeerDevice> get discoveredHosts => List.unmodifiable(
        _discoveredPeers.where((p) => p.role == SyncRole.host),
      );
  List<SyncPeerDevice> get connectableNearbyDevices {
    final sorted = _discoveredPeers
        .where((p) => p.role != SyncRole.receiver)
        .toList()
      ..sort((a, b) {
        final aHost = a.role == SyncRole.host ? 0 : 1;
        final bHost = b.role == SyncRole.host ? 0 : 1;
        if (aHost != bHost) return aHost.compareTo(bHost);
        return a.deviceName.toLowerCase().compareTo(b.deviceName.toLowerCase());
      });
    return List.unmodifiable(sorted);
  }
  String? get statusHintMessage => _pendingResumeAction != null
      ? 'Please enable Wi-Fi / Location — scanning will start automatically when you return.'
      : null;
  List<SyncPeerDevice> get connectedReceivers =>
      List.unmodifiable(_connectedReceivers);
  List<SyncConnectionRequest> get pendingRequests =>
      List.unmodifiable(_pendingRequests);
  Set<String> get invitedDeviceIds => Set.unmodifiable(_invitedDeviceIds);

  SyncPlaybackSnapshot get syncedSnapshot => _syncedSnapshot;
  SyncDiagnostics get diagnostics => _diagnostics;
  SyncError? get lastError => _lastError;

  // Advanced Party Getters
  List<PartyParticipant> get participants => _participantManager.participants;
  bool get djModeEnabled => _participantManager.djModeEnabled;
  bool get canLocalControlPlayback {
    if (!isSessionActive) return true;
    if (isHost) return true;
    return _participantManager.canUserControlPlayback(_localDeviceId);
  }

  List<SharedQueueItem> get sharedQueueApproved =>
      _queueManager.approvedQueue;
  List<SharedQueueItem> get sharedQueuePending =>
      _queueManager.pendingRequests;
  bool get preventDuplicateQueueSongs => _queueManager.preventDuplicates;

  SessionSecurityConfig get securityConfig => _securityManager.config;
  double get localReceiverVolume => _localReceiverVolume;
  int get syncOffsetMs => _syncOffsetMs;
  SpeakerChannelMode get localSpeakerChannel => _localSpeakerChannel;
  bool get multiSpeakerAdvancedEnabled => _multiSpeakerAdvancedEnabled;
  List<PartyReactionEvent> get recentReactions =>
      List.unmodifiable(_recentReactions);

  @override
  bool get isReceiverPlaybackLocked =>
      _role == SyncRole.receiver &&
      (_status == SyncSessionStatus.receiverSynced ||
          _status == SyncSessionStatus.awaitingApproval ||
          _status == SyncSessionStatus.connecting ||
          _status == SyncSessionStatus.reconnecting);

  void attachPlayer(PlayerProvider player) {
    if (_player == player) return;
    _player?.attachSyncObserver(null);
    _player = player;
    player.attachSyncObserver(this);
  }

  void setLibrarySongsResolver(List<Song> Function() resolver) {
    _librarySongsResolver = resolver;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingResumeAction != null) {
      final act = _pendingResumeAction;
      _pendingResumeAction = null;
      if (act == 'host') {
        unawaited(
          startHostSession(
            isPrivate: _pendingResumePrivate,
            pin: _pendingResumePin,
            requireHostApproval: _pendingResumeRequireApproval,
          ),
        );
      } else if (act == 'receiver_scan') {
        unawaited(startSearchingHosts());
      }
      return;
    }
    if (!isSessionActive) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_transport.setAppBackgrounded(true));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_transport.setAppBackgrounded(false));
    }
  }

  Future<bool> _preparePermissionsAndEnvironment({
    required String actionOnResume,
    bool forHost = false,
    bool isPrivate = false,
    String? pin,
    bool requireHostApproval = false,
  }) async {
    if (!_transport.isSupportedPlatform) {
      _recordError(
        SyncErrorCode.unsupportedPlatform,
        'Wi-Fi Direct / Hotspot audio sync requires Android hardware.',
      );
      notifyListeners();
      return false;
    }
    var granted = await _transport.hasPermissions();
    if (!granted) {
      granted = await _transport.requestPermissions();
    }
    if (!granted) {
      _recordError(
        SyncErrorCode.permissionDenied,
        'Nearby Wi-Fi permissions were denied. Please allow them to connect.',
      );
      notifyListeners();
      return false;
    }
    final envState = await _transport.ensureSyncEnvironment(forHost: forHost);
    if (envState != 'ready') {
      _pendingResumeAction = actionOnResume;
      _pendingResumePrivate = isPrivate;
      _pendingResumePin = pin;
      _pendingResumeRequireApproval = requireHostApproval;
      _recordError(
        SyncErrorCode.connectionFailed,
        switch (envState) {
          'hotspot_prompted' || 'hotspot_off' =>
            'Hotspot is OFF. Please turn ON Mobile Hotspot — hosting will start automatically when you return.',
          'location_prompted' || 'location_off' =>
            'Please turn ON Location so Android can scan nearby Wi-Fi devices.',
          _ =>
            'Wi-Fi is OFF. Please turn ON Wi-Fi and connect to the Host Hotspot — scanning will start automatically.',
        },
      );
      notifyListeners();
      return false;
    }
    _pendingResumeAction = null;
    return true;
  }

  void _startAutoDiscoveryLoop() {
    _discoveryPollTimer?.cancel();
    _discoveryPollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (_disposed || _status != SyncSessionStatus.discovering) {
        _discoveryPollTimer?.cancel();
        return;
      }
      unawaited(_transport.discoverPeers());
    });
  }

  void _stopAutoDiscoveryLoop() {
    _discoveryPollTimer?.cancel();
    _discoveryPollTimer = null;
  }

  // ---------------------------------------------------------------------------
  // Host & Security & QR Code Join
  // ---------------------------------------------------------------------------

  Future<bool> startHostSession({
    String? deviceName,
    bool isPrivate = false,
    String? pin,
    bool requireHostApproval = true,
  }) async {
    _clearError();
    final ready = await _preparePermissionsAndEnvironment(
      actionOnResume: 'host',
      forHost: true,
      isPrivate: isPrivate,
      pin: pin,
      requireHostApproval: requireHostApproval,
    );
    if (!ready) return false;
    return _beginHostSessionInternal(
      deviceName: deviceName,
      isPrivate: isPrivate,
      pin: pin,
      requireHostApproval: requireHostApproval,
      useLocalHotspot: false,
    );
  }

  /// Starts an Android LocalOnlyHotspot host session directly inside the app
  /// (or uses the phone's already-active Mobile Hotspot) so Receiver phone can
  /// join this phone's Wi-Fi Hotspot without any router or internet.
  Future<bool> startHotspotHostSession({
    String? deviceName,
    bool isPrivate = false,
    String? pin,
    bool requireHostApproval = false,
  }) async {
    _clearError();
    if (!_transport.isSupportedPlatform) {
      _recordError(
        SyncErrorCode.unsupportedPlatform,
        'Hotspot audio sync requires Android hardware.',
      );
      notifyListeners();
      return false;
    }
    var granted = await _transport.hasPermissions();
    if (!granted) {
      granted = await _transport.requestPermissions();
    }
    if (!granted) {
      _recordError(
        SyncErrorCode.permissionDenied,
        'Nearby Wi-Fi permission is required to start Hotspot Host.',
      );
      notifyListeners();
      return false;
    }
    return _beginHostSessionInternal(
      deviceName: deviceName,
      isPrivate: isPrivate,
      pin: pin,
      requireHostApproval: requireHostApproval,
      useLocalHotspot: true,
    );
  }

  Future<bool> openWifiSettings() => _transport.openWifiSettings();

  Future<void> startPcmDiagnostics({int durationSeconds = 8}) async {
    _pcmDiagnosticsRunning = true;
    notifyListeners();
    final res = await _transport.startPcmDiagnostics(
      durationSeconds: durationSeconds,
    );
    if (res.isEmpty) {
      _pcmDiagnosticsRunning = false;
      notifyListeners();
    }
  }

  Future<void> stopPcmDiagnostics() async {
    final report = await _transport.stopPcmDiagnostics();
    _pcmDiagnosticsRunning = false;
    if (report.isNotEmpty) {
      _lastPcmDiagnosticReport = report;
    }
    notifyListeners();
  }

  Future<bool> _beginHostSessionInternal({
    String? deviceName,
    required bool isPrivate,
    String? pin,
    required bool requireHostApproval,
    required bool useLocalHotspot,
  }) async {
    _stopAutoDiscoveryLoop();
    _hotspotShareInfo = null;

    if (deviceName != null && deviceName.trim().isNotEmpty) {
      _localDeviceName = deviceName.trim();
    }
    _sessionId = _uuid.v4().substring(0, 8).toUpperCase();
    _generation = 1;
    _role = SyncRole.host;
    _status = SyncSessionStatus.hostActive;
    _connectedReceivers = const [];
    _pendingRequests.clear();
    _invitedDeviceIds.clear();
    _queueManager.reset();
    _participantManager.reset();
    _qualityMonitor.clear();
    _recentReactions.clear();

    _securityManager.configureSession(
      sessionId: _sessionId,
      isPrivate: isPrivate,
      rawPin: pin,
      requireHostApproval: requireHostApproval,
    );

    _participantManager.upsertParticipant(
      PartyParticipant(
        deviceId: _localDeviceId,
        displayName: _localDeviceName,
        isHost: true,
        connectionStatus: ParticipantConnectionStatus.connected,
        qualityLevel: ConnectionQualityLevel.excellent,
        speakerChannel: _localSpeakerChannel,
      ),
    );

    final ok = useLocalHotspot
        ? await _transport.startHotspotHostSession(
            sessionId: _sessionId,
            deviceName: _localDeviceName,
          )
        : await _transport.startHostSession(
            sessionId: _sessionId,
            deviceName: _localDeviceName,
          );
    if (!ok) {
      _resetSessionState(status: SyncSessionStatus.idle);
      return false;
    }

    final player = _player;
    if (player != null && player.hasTrack) {
      await _broadcastHostState(
        type: SyncPlaybackCommandType.syncSnapshot,
        song: player.currentSong,
        positionMs: player.position.inMilliseconds,
        durationMs: player.duration.inMilliseconds,
        isPlaying: player.isPlaying,
        playbackSpeed: player.playbackSpeed,
      );
    }

    notifyListeners();
    return true;
  }

  SessionQrPayload? generateSessionQr({
    Duration validFor = const Duration(hours: 2),
  }) {
    if (!isHost || _sessionId.isEmpty) return null;
    return _securityManager.generateQrPayload(
      sessionId: _sessionId,
      hostDeviceId: _localDeviceId,
      hostName: _localDeviceName,
      validFor: validFor,
    );
  }

  Future<bool> joinSessionFromQr({
    required String rawQr,
    String? pin,
    String? deviceName,
  }) async {
    final parsed = SessionQrPayload.tryParse(rawQr);
    if (parsed == null) {
      _recordError(
        SyncErrorCode.connectionFailed,
        'Invalid QR code format for DesiBeats session.',
      );
      notifyListeners();
      return false;
    }
    final validation = _securityManager.validateScannedQr(payload: parsed);
    if (!validation.allowed) {
      _recordError(
        SyncErrorCode.connectionFailed,
        validation.reason ?? 'QR session expired or unavailable.',
      );
      notifyListeners();
      return false;
    }
    if (parsed.isPrivate && (pin == null || pin.trim().isEmpty)) {
      _recordError(
        SyncErrorCode.permissionDenied,
        'Private session requires a PIN or password.',
      );
      notifyListeners();
      return false;
    }

    final pinHash = (parsed.isPrivate && pin != null)
        ? PartySecurityManager.hashPin(pin, parsed.sessionId)
        : '';
    await _transport.setPendingJoinCredentials(
      pinHash: pinHash,
      qrToken: parsed.token,
    );

    final started = await startSearchingHosts(deviceName: deviceName);
    if (!started) return false;
    await _transport.discoverPeers();

    final matchingHost = discoveredHosts.cast<SyncPeerDevice?>().firstWhere(
          (h) =>
              h != null &&
              (h.sessionId == parsed.sessionId ||
                  h.deviceId == parsed.hostDeviceId),
          orElse: () => null,
        );

    final target = matchingHost ??
        SyncPeerDevice(
          deviceId: parsed.hostDeviceId,
          deviceName: parsed.hostName,
          sessionId: parsed.sessionId,
          role: SyncRole.host,
        );
    if (target.deviceId.isEmpty) {
      _recordError(
        SyncErrorCode.hostUnavailable,
        'Session Host (${parsed.sessionId}) was not found nearby.',
      );
      notifyListeners();
      return false;
    }
    return requestToJoinHost(target, pin: pin);
  }

  Future<bool> discoverNearbyDevices() async {
    _clearError();
    var granted = await _transport.hasPermissions();
    if (!granted) {
      granted = await _transport.requestPermissions();
    }
    if (!granted) {
      _recordError(
        SyncErrorCode.permissionDenied,
        'Wi-Fi Direct permission is required to search nearby devices.',
      );
      return false;
    }
    return _transport.discoverPeers();
  }

  Future<bool> sendConnectionRequest(String deviceId) async {
    if (_role != SyncRole.host) return false;
    _invitedDeviceIds.add(deviceId);
    final ok = await _transport.sendConnectionRequest(
      deviceId: deviceId,
      asHostInvite: true,
    );
    if (!ok) {
      _invitedDeviceIds.remove(deviceId);
      _recordError(
        SyncErrorCode.connectionFailed,
        'Failed to send invitation to device $deviceId.',
      );
    }
    notifyListeners();
    return ok;
  }

  Future<void> respondToIncomingJoinRequest(
    String requestId, {
    required bool accept,
  }) async {
    final idx = _pendingRequests.indexWhere((r) => r.requestId == requestId);
    final req = idx >= 0 ? _pendingRequests.removeAt(idx) : null;
    await _transport.respondToRequest(requestId: requestId, accept: accept);
    if (accept && req != null) {
      _participantManager.upsertParticipant(
        PartyParticipant(
          deviceId: req.deviceId,
          displayName: req.deviceName,
          isHost: false,
          connectionStatus: ParticipantConnectionStatus.connected,
        ),
      );
      await _broadcastPartyStateSync();
    }
    notifyListeners();
  }

  Future<void> removeReceiver(String deviceId) async {
    if (_role != SyncRole.host) return;
    _participantManager.removeParticipant(deviceId);
    _connectedReceivers = _connectedReceivers
        .where((r) => r.deviceId != deviceId)
        .toList(growable: false);
    await _transport.removeReceiver(deviceId);
    await _broadcastPartyStateSync();
    notifyListeners();
  }

  Future<bool> startSearchingHosts({String? deviceName}) async {
    _clearError();
    final ready = await _preparePermissionsAndEnvironment(
      actionOnResume: 'receiver_scan',
    );
    if (!ready) return false;

    if (deviceName != null && deviceName.trim().isNotEmpty) {
      _localDeviceName = deviceName.trim();
    }
    await _player?.stopLocalPlaybackForSyncReceiver();

    _role = SyncRole.receiver;
    _status = SyncSessionStatus.discovering;
    _connectingDeviceId = null;
    _pendingRequests.clear();
    _connectedReceivers = const [];
    _queueManager.reset();
    _participantManager.reset();

    final ok = await _transport.startReceiverStandby(
      deviceName: _localDeviceName,
    );
    if (!ok) {
      _role = SyncRole.none;
      _status = SyncSessionStatus.idle;
    } else {
      _startAutoDiscoveryLoop();
    }
    notifyListeners();
    return ok;
  }

  Future<bool> requestToJoinHost(
    SyncPeerDevice hostDevice, {
    String? pin,
  }) async {
    if (_role != SyncRole.receiver) {
      final started = await startSearchingHosts();
      if (!started) return false;
    }
    await _player?.stopLocalPlaybackForSyncReceiver();
    _sessionId = hostDevice.sessionId ?? _sessionId;
    if (pin != null && pin.trim().isNotEmpty && _sessionId.isNotEmpty) {
      await _transport.setPendingJoinCredentials(
        pinHash: PartySecurityManager.hashPin(pin, _sessionId),
      );
    }
    _status = SyncSessionStatus.connecting;
    _connectingDeviceId = hostDevice.deviceId;
    notifyListeners();

    final ok = await _transport.sendConnectionRequest(
      deviceId: hostDevice.deviceId,
      asHostInvite: false,
    );
    if (!ok) {
      _connectingDeviceId = null;
      _status = SyncSessionStatus.discovering;
      _recordError(
        SyncErrorCode.connectionFailed,
        'Could not connect to Host ${hostDevice.deviceName}.',
      );
      notifyListeners();
    }
    return ok;
  }

  Future<void> respondToHostInvite(
    String requestId, {
    required bool accept,
  }) async {
    final idx = _pendingRequests.indexWhere((r) => r.requestId == requestId);
    final req = idx >= 0 ? _pendingRequests.removeAt(idx) : null;
    if (accept) {
      await _player?.stopLocalPlaybackForSyncReceiver();
      _role = SyncRole.receiver;
      if (req != null && req.sessionId.isNotEmpty) {
        _sessionId = req.sessionId;
      }
      _status = SyncSessionStatus.receiverSynced;
    } else {
      _status = SyncSessionStatus.idle;
      _role = SyncRole.none;
    }
    await _transport.respondToRequest(requestId: requestId, accept: accept);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Collaborative Queue, Voting & Host Overrides
  // ---------------------------------------------------------------------------

  void setPreventDuplicateQueueSongs(bool enabled) {
    _queueManager.setPreventDuplicates(enabled);
    notifyListeners();
  }

  Future<SharedQueueAddResult> requestAddSongToQueue(Song song) async {
    if (!isSessionActive) {
      return const SharedQueueAddResult(
        added: false,
        reason: 'Start or join a group session first.',
      );
    }

    if (isHost) {
      final res = _queueManager.addSongRequest(
        song: song,
        addedByDeviceId: _localDeviceId,
        addedByName: _localDeviceName,
        autoApprove: true,
      );
      if (res.added) {
        await _broadcastPartyStateSync();
        notifyListeners();
      }
      return res;
    }

    // Receiver submits song request to Host over reliable TCP control
    final reqItem = SharedQueueItem(
      queueItemId: _uuid.v4(),
      songId: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      durationSeconds: song.durationSeconds,
      addedByDeviceId: _localDeviceId,
      addedByName: _localDeviceName,
      isApproved: false,
      voterIds: [_localDeviceId],
      createdAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _transport.sendPartyMessage({
      'type': 'PARTY_QUEUE_REQUEST',
      'senderDeviceId': _localDeviceId,
      'item': reqItem.toMap(),
    });
    return SharedQueueAddResult(added: true, item: reqItem);
  }

  Future<void> approveQueueItem(String queueItemId) async {
    if (!isHost && !_participantManager.canUserApproveRequests(_localDeviceId)) {
      return;
    }
    if (isHost) {
      if (_queueManager.approveRequest(queueItemId)) {
        await _broadcastPartyStateSync();
        notifyListeners();
      }
    } else {
      await _transport.sendPartyMessage({
        'type': 'PARTY_QUEUE_APPROVE',
        'senderDeviceId': _localDeviceId,
        'queueItemId': queueItemId,
      });
    }
  }

  Future<void> rejectQueueItem(String queueItemId) async {
    if (!isHost && !_participantManager.canUserApproveRequests(_localDeviceId)) {
      return;
    }
    if (isHost) {
      if (_queueManager.rejectOrRemoveItem(queueItemId)) {
        await _broadcastPartyStateSync();
        notifyListeners();
      }
    } else {
      await _transport.sendPartyMessage({
        'type': 'PARTY_QUEUE_REJECT',
        'senderDeviceId': _localDeviceId,
        'queueItemId': queueItemId,
      });
    }
  }

  Future<bool> voteForQueueItem(String queueItemId) async {
    if (!isSessionActive) return false;
    if (isHost) {
      final changed = _queueManager.toggleVote(
        queueItemId: queueItemId,
        voterDeviceId: _localDeviceId,
      );
      if (changed) {
        await _broadcastPartyStateSync();
        notifyListeners();
      }
      return changed;
    }
    final target = _queueManager.allItems.cast<SharedQueueItem?>().firstWhere(
          (i) => i?.queueItemId == queueItemId,
          orElse: () => null,
        );
    if (target != null && target.hasVoted(_localDeviceId)) {
      return false; // Local fast-check preventing duplicate vote
    }
    await _transport.sendPartyMessage({
      'type': 'PARTY_QUEUE_VOTE',
      'senderDeviceId': _localDeviceId,
      'queueItemId': queueItemId,
    });
    return true;
  }

  Future<void> hostOverridePinQueueItem(String queueItemId) async {
    if (!isHost) return;
    if (_queueManager.hostOverridePin(queueItemId, pinned: true)) {
      await _broadcastPartyStateSync();
      notifyListeners();
    }
  }

  Future<void> reorderSharedQueue(int oldIndex, int newIndex) async {
    if (!isHost && !_participantManager.canUserReorderQueue(_localDeviceId)) {
      return;
    }
    if (isHost) {
      if (_queueManager.reorderApproved(oldIndex, newIndex)) {
        await _broadcastPartyStateSync();
        notifyListeners();
      }
    } else {
      await _transport.sendPartyMessage({
        'type': 'PARTY_QUEUE_REORDER',
        'senderDeviceId': _localDeviceId,
        'oldIndex': oldIndex,
        'newIndex': newIndex,
      });
    }
  }

  // ---------------------------------------------------------------------------
  // DJ Mode, Host Transfer, Individual Volume, Speaker Mode & Reactions
  // ---------------------------------------------------------------------------

  Future<void> setDjModeEnabled(bool enabled) async {
    if (!isHost) return;
    _participantManager.setDjModeEnabled(enabled);
    await _broadcastPartyStateSync();
    notifyListeners();
  }

  Future<void> setParticipantDjPermission(
    String deviceId, {
    required bool authorized,
    DjPermissions? permissions,
  }) async {
    if (!isHost) return;
    _participantManager.setDjPermission(
      deviceId,
      authorized: authorized,
      permissions: permissions,
    );
    await _broadcastPartyStateSync();
    notifyListeners();
  }

  Future<bool> sendDjPlaybackControl({
    required SyncPlaybackCommandType type,
    int? seekPositionMs,
    double? speed,
  }) async {
    if (!isSessionActive) return false;
    if (isHost) {
      await _executeControlCommandLocally(
        type: type,
        seekPositionMs: seekPositionMs,
        speed: speed,
      );
      return true;
    }
    if (!_participantManager.canUserControlPlayback(_localDeviceId)) {
      _recordError(
        SyncErrorCode.permissionDenied,
        'Only Host or authorized DJs can control playback.',
      );
      notifyListeners();
      return false;
    }
    await _transport.sendPartyMessage({
      'type': 'PARTY_DJ_CONTROL',
      'senderDeviceId': _localDeviceId,
      'commandType': type.wireName,
      'seekPositionMs': seekPositionMs,
      'speed': speed,
    });
    return true;
  }

  Future<HostTransferResult> transferHost(String newHostDeviceId) async {
    if (!isHost) {
      return const HostTransferResult(
        allowed: false,
        reason: 'Only current Host can transfer control.',
      );
    }
    final res = _participantManager.prepareHostTransfer(
      currentHostDeviceId: _localDeviceId,
      newHostDeviceId: newHostDeviceId,
    );
    if (!res.allowed) return res;

    await _transport.sendPartyMessage({
      'type': 'HOST_TRANSFER',
      'newHostDeviceId': newHostDeviceId,
      'transferNonce': res.transferNonce,
      'sessionId': _sessionId,
      'generation': _generation,
      'queue': _queueManager.allItems.map((e) => e.toMap()).toList(),
      'participants':
          _participantManager.participants.map((p) => p.toMap()).toList(),
      'djModeEnabled': _participantManager.djModeEnabled,
      'playbackSnapshot': _syncedSnapshot.toCommandMap(),
    });

    // Step down current Host gracefully without sending TERMINATE to receivers
    await _transport.stopSession(notifyRemote: false);
    _role = SyncRole.receiver;
    _status = SyncSessionStatus.connecting;
    notifyListeners();
    return res;
  }

  /// Independent local volume on each Receiver (never touches Host or other Receivers).
  Future<void> setLocalReceiverVolume(double volume) async {
    _localReceiverVolume = volume.clamp(0.0, 1.0);
    await _transport.setReceiverVolume(_localReceiverVolume);
    notifyListeners();
  }

  /// Live speaker alignment offset in ms (-120..+400):
  /// positive values delay Receiver playback if Receiver sounds ahead of Host.
  Future<void> setSyncOffsetMs(int offsetMs) async {
    _syncOffsetMs = offsetMs.clamp(-120, 400);
    await _transport.setSyncOffsetMs(_syncOffsetMs);
    notifyListeners();
  }

  void setMultiSpeakerAdvancedEnabled(bool enabled) {
    _multiSpeakerAdvancedEnabled = enabled;
    if (!enabled) {
      _localSpeakerChannel = SpeakerChannelMode.stereo;
      unawaited(_transport.setSpeakerChannelMode(0));
    }
    notifyListeners();
  }

  Future<void> assignParticipantSpeakerChannel(
    String deviceId,
    SpeakerChannelMode mode,
  ) async {
    if (!isHost && deviceId != _localDeviceId) return;
    _participantManager.setSpeakerChannel(deviceId, mode);
    if (deviceId == _localDeviceId) {
      _localSpeakerChannel = mode;
      await _transport.setSpeakerChannelMode(mode.nativeCode);
    }
    if (isHost) {
      await _transport.sendPartyMessage(
        {
          'type': 'PARTY_SPEAKER_ASSIGN',
          'targetDeviceId': deviceId,
          'channelMode': mode.nativeCode,
        },
        targetDeviceId: deviceId == _localDeviceId ? null : deviceId,
      );
      await _broadcastPartyStateSync();
    }
    notifyListeners();
  }

  Future<void> sendReaction(PartyReactionType type) async {
    if (!isSessionActive) return;
    final evt = PartyReactionEvent(
      reactionId: _uuid.v4(),
      type: type,
      senderDeviceId: _localDeviceId,
      senderName: _localDeviceName,
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
    _appendReaction(evt);
    await _transport.sendPartyMessage({
      'type': 'PARTY_REACTION',
      ...evt.toMap(),
    });
    notifyListeners();
  }

  Future<void> endSession() async {
    await _transport.stopSession(notifyRemote: true);
    _resetSessionState(status: SyncSessionStatus.idle);
  }

  void _resetSessionState({required SyncSessionStatus status}) {
    _stopAutoDiscoveryLoop();
    _pendingResumeAction = null;
    _hotspotShareInfo = null;
    _connectingDeviceId = null;
    _role = SyncRole.none;
    _status = status;
    _sessionId = '';
    _generation = 1;
    _discoveredPeers = const [];
    _connectedReceivers = const [];
    _pendingRequests.clear();
    _invitedDeviceIds.clear();
    _recentReactions.clear();
    _participantManager.reset();
    _queueManager.reset();
    _securityManager.reset();
    _qualityMonitor.clear();
    _localReceiverVolume = 1.0;
    _localSpeakerChannel = SpeakerChannelMode.stereo;
    _syncedSnapshot = const SyncPlaybackSnapshot();
    _diagnostics = const SyncDiagnostics();
    unawaited(_transport.setSpeakerChannelMode(0));
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Host Playback Sync & Collaborative Queue Auto-Advance
  // ---------------------------------------------------------------------------

  @override
  void onHostPlaybackEvent({
    required SyncPlaybackCommandType type,
    required Song? song,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required double playbackSpeed,
  }) {
    if (_role != SyncRole.host || _status != SyncSessionStatus.hostActive) {
      return;
    }
    unawaited(
      _broadcastHostState(
        type: type,
        song: song,
        positionMs: positionMs,
        durationMs: durationMs,
        isPlaying: isPlaying,
        playbackSpeed: playbackSpeed,
      ),
    );
  }

  @override
  Song? consumeNextPartyQueueSong() {
    if (!isHost) return null;
    final nextItem = _queueManager.popNextApproved();
    if (nextItem == null) return null;
    unawaited(_broadcastPartyStateSync());

    final librarySongs = _librarySongsResolver?.call() ?? const [];
    for (final s in librarySongs) {
      if (s.id == nextItem.songId) return s;
    }
    for (final s in _player?.queue ?? const <Song>[]) {
      if (s.id == nextItem.songId) return s;
    }
    return Song(
      id: nextItem.songId,
      userId: 'device_local_user',
      contentUri: '',
      filePath: '',
      title: nextItem.title,
      artist: nextItem.artist,
      album: nextItem.album,
      folderPath: '',
      folderName: 'Nearby Party Queue',
      durationSeconds: nextItem.durationSeconds,
      addedAt: DateTime.now(),
    );
  }

  Future<void> _broadcastHostState({
    required SyncPlaybackCommandType type,
    required Song? song,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required double playbackSpeed,
  }) async {
    if (type == SyncPlaybackCommandType.next ||
        type == SyncPlaybackCommandType.previous ||
        type == SyncPlaybackCommandType.seek ||
        type == SyncPlaybackCommandType.trackInfo) {
      _generation += 1;
    }

    final snapshot = SyncPlaybackSnapshot(
      sessionId: _sessionId,
      generation: _generation,
      commandType: type,
      trackId: song?.id ?? '',
      trackTitle: song?.title ?? 'DesiBeats',
      trackArtist: song?.artist ?? '',
      positionMs: positionMs,
      durationMs: durationMs,
      isPlaying: isPlaying,
      playbackSpeed: playbackSpeed,
    );
    _syncedSnapshot = snapshot;
    await _transport.broadcastCommand(snapshot.toCommandMap());
    if (!_disposed) notifyListeners();
  }

  Future<void> _broadcastPartyStateSync() async {
    if (!isHost) return;
    await _transport.sendPartyMessage({
      'type': 'PARTY_STATE_SYNC',
      'djModeEnabled': _participantManager.djModeEnabled,
      'participants':
          _participantManager.participants.map((p) => p.toMap()).toList(),
      'queue': _queueManager.allItems.map((q) => q.toMap()).toList(),
    });
  }

  Future<void> _executeControlCommandLocally({
    required SyncPlaybackCommandType type,
    int? seekPositionMs,
    double? speed,
  }) async {
    final p = _player;
    if (p == null) return;
    switch (type) {
      case SyncPlaybackCommandType.play:
      case SyncPlaybackCommandType.resume:
        if (!p.isPlaying) await p.togglePlayPause();
      case SyncPlaybackCommandType.pause:
        if (p.isPlaying) await p.togglePlayPause();
      case SyncPlaybackCommandType.next:
        await p.next();
      case SyncPlaybackCommandType.previous:
        await p.previous();
      case SyncPlaybackCommandType.seek:
        if (seekPositionMs != null) {
          await p.seekTo(Duration(milliseconds: seekPositionMs));
        }
      case SyncPlaybackCommandType.setSpeed:
        if (speed != null) {
          await p.setPlaybackSpeed(speed);
        }
      case SyncPlaybackCommandType.trackInfo:
      case SyncPlaybackCommandType.syncSnapshot:
      case SyncPlaybackCommandType.terminate:
        break;
    }
  }

  // ---------------------------------------------------------------------------
  // Native Events Dispatcher
  // ---------------------------------------------------------------------------

  void _onNativeSyncEvent(AudioSyncNativeEvent evt) {
    if (_disposed) return;
    final data = evt.data;
    switch (evt.event) {
      case 'hotspot_credentials':
        _hotspotShareInfo = HotspotShareInfo(
          ssid: data['ssid'] as String? ?? 'Mobile Hotspot',
          passphrase: data['passphrase'] as String? ?? '',
          ip: data['ip'] as String? ?? '',
          mode: data['mode'] as String? ?? 'hotspot',
        );
        notifyListeners();

      case 'peers_discovered':
        final rawList = (data['peers'] as List?) ?? const [];
        _discoveredPeers = rawList
            .whereType<Map>()
            .map((m) => SyncPeerDevice.fromMap(Map<String, dynamic>.from(m)))
            .toList(growable: false);
        if (_discoveredPeers.isNotEmpty &&
            (_lastError?.message.contains('Wi-Fi Direct is disabled') ?? false)) {
          _clearError();
        }
        notifyListeners();

      case 'incoming_join_request':
        final req = SyncConnectionRequest.fromMap(data, isHostInvite: false);
        final secResult = _securityManager.validateIncomingJoin(
          activeSessionId: _sessionId,
          sessionActive: isHost && isSessionActive,
          providedPinHash: data['pinHash'] as String?,
          providedQrToken: data['qrToken'] as String?,
        );
        if (!secResult.allowed) {
          _recordError(
            SyncErrorCode.permissionDenied,
            secResult.reason ?? 'Rejected unauthorized join attempt.',
          );
          unawaited(
            _transport.respondToRequest(requestId: req.requestId, accept: false),
          );
          notifyListeners();
          return;
        }
        if (!secResult.requiresManualApproval) {
          unawaited(respondToIncomingJoinRequest(req.requestId, accept: true));
          return;
        }
        _pendingRequests.removeWhere((r) => r.requestId == req.requestId);
        _pendingRequests.add(req);
        notifyListeners();

      case 'incoming_host_invite':
        final req = SyncConnectionRequest.fromMap(data, isHostInvite: true);
        _pendingRequests.removeWhere((r) => r.requestId == req.requestId);
        _pendingRequests.add(req);
        notifyListeners();

      case 'invite_response':
        final reqId = data['requestId'] as String?;
        final deviceId = data['deviceId'] as String?;
        if (deviceId != null) _invitedDeviceIds.remove(deviceId);
        if (reqId != null) {
          _pendingRequests.removeWhere((r) => r.requestId == reqId);
        }
        final accepted = data['accepted'] as bool? ?? false;
        if (!accepted) {
          _recordError(
            SyncErrorCode.connectionFailed,
            '${data['deviceName'] ?? 'Receiver'} rejected your invite.',
          );
        }
        notifyListeners();

      case 'connected_receivers_changed':
        final rawList = (data['receivers'] as List?) ?? const [];
        _connectedReceivers = rawList
            .whereType<Map>()
            .map(
              (m) => SyncPeerDevice.fromMap(
                Map<String, dynamic>.from(m),
                defaultState: SyncConnectionState.connected,
              ).copyWith(role: SyncRole.receiver),
            )
            .toList(growable: false);
        _participantManager.syncReceiversFromNative(_connectedReceivers);
        if (isHost) unawaited(_broadcastPartyStateSync());
        notifyListeners();

      case 'receiver_quality_report':
        final devId = data['deviceId'] as String? ?? '';
        if (devId.isNotEmpty) {
          final rtt = (data['rttMs'] as num?)?.toInt() ?? 0;
          final loss = (data['packetLossPercent'] as num?)?.toDouble() ?? 0.0;
          final jitter = (data['jitterBufferMs'] as num?)?.toInt() ?? 0;
          final drift = (data['driftMs'] as num?)?.toInt() ?? 0;
          final assess = _qualityMonitor.evaluate(
            deviceId: devId,
            rttMs: rtt,
            packetLossPercent: loss,
            jitterBufferMs: jitter,
            driftMs: drift,
          );
          _participantManager.updateQualityMetrics(
            devId,
            rttMs: rtt,
            packetLossPercent: loss,
            jitterBufferMs: jitter,
            driftMs: drift,
            qualityLevel: assess.qualityLevel,
            connectionStatus: assess.connectionStatus,
          );
          if (isHost && assess.shouldTriggerResync) {
            unawaited(_transport.triggerResync());
          }
          notifyListeners();
        }

      case 'party_message':
        _handlePartyMessage(data);

      case 'session_state':
        final nextStatus = SyncSessionStatus.fromWire(data['state'] as String?);
        final nextRole = SyncRole.fromWire(data['role'] as String?);
        final nextSessionId = data['sessionId'] as String?;
        _status = nextStatus;
        if (nextStatus == SyncSessionStatus.idle) {
          _resetSessionState(status: SyncSessionStatus.idle);
          return;
        }
        if (nextRole != SyncRole.none) _role = nextRole;
        if (nextSessionId != null && nextSessionId.isNotEmpty) {
          _sessionId = nextSessionId;
        }
        if (nextStatus == SyncSessionStatus.receiverSynced) {
          _connectingDeviceId = null;
          _stopAutoDiscoveryLoop();
          unawaited(_player?.stopLocalPlaybackForSyncReceiver());
        }
        notifyListeners();

      case 'receiver_sync_state':
        _connectingDeviceId = null;
        _syncedSnapshot = SyncPlaybackSnapshot.fromMap(data);
        _generation = _syncedSnapshot.generation;
        _diagnostics = SyncDiagnostics.fromMap(data);
        if (_role == SyncRole.receiver) {
          _status = SyncSessionStatus.receiverSynced;
        }
        notifyListeners();

      case 'sync_diagnostics':
        _diagnostics = SyncDiagnostics.fromMap(data);
        notifyListeners();

      case 'pcm_diagnostics_report':
        _pcmDiagnosticsRunning = false;
        _lastPcmDiagnosticReport = Map<String, dynamic>.from(data);
        notifyListeners();

      case 'sync_error':
        _connectingDeviceId = null;
        final code = SyncErrorCode.fromWire(data['code'] as String?);
        final msg = (data['message'] as String?) ?? 'Sync error occurred';
        _recordError(code, msg);
        if (code == SyncErrorCode.hostUnavailable &&
            _role == SyncRole.receiver) {
          _resetSessionState(status: SyncSessionStatus.terminated);
          return;
        }
        notifyListeners();
    }
  }

  void _handlePartyMessage(Map<String, dynamic> msg) {
    final type = msg['type'] as String? ?? '';
    switch (type) {
      case 'PARTY_STATE_SYNC':
        _participantManager.setDjModeEnabled(
          msg['djModeEnabled'] as bool? ?? false,
        );
        final rawParticipants = (msg['participants'] as List?) ?? const [];
        final list = rawParticipants
            .whereType<Map>()
            .map((m) => PartyParticipant.fromMap(Map<String, dynamic>.from(m)))
            .toList(growable: false);
        _participantManager.applySnapshotList(list);

        final rawQueue = (msg['queue'] as List?) ?? const [];
        final items = rawQueue
            .whereType<Map>()
            .map((m) => SharedQueueItem.fromMap(Map<String, dynamic>.from(m)))
            .toList(growable: false);
        _queueManager.applySnapshot(items);
        notifyListeners();

      case 'PARTY_QUEUE_REQUEST':
        if (!isHost) return;
        final rawItem = msg['item'];
        if (rawItem is Map) {
          final parsed = SharedQueueItem.fromMap(
            Map<String, dynamic>.from(rawItem),
          );
          final senderId = parsed.addedByDeviceId;
          final autoApprove =
              _participantManager.canUserApproveRequests(senderId);
          _queueManager.addSongRequest(
            song: Song(
              id: parsed.songId,
              userId: 'party',
              contentUri: '',
              filePath: '',
              title: parsed.title,
              artist: parsed.artist,
              album: parsed.album,
              folderPath: '',
              folderName: 'Nearby Party',
              durationSeconds: parsed.durationSeconds,
              addedAt: DateTime.now(),
            ),
            addedByDeviceId: senderId,
            addedByName: parsed.addedByName,
            autoApprove: autoApprove,
            forcedQueueItemId: parsed.queueItemId,
          );
          unawaited(_broadcastPartyStateSync());
          notifyListeners();
        }

      case 'PARTY_QUEUE_APPROVE':
        if (!isHost) return;
        final senderId = msg['senderDeviceId'] as String? ?? '';
        if (!_participantManager.canUserApproveRequests(senderId)) return;
        final qid = msg['queueItemId'] as String? ?? '';
        if (_queueManager.approveRequest(qid)) {
          unawaited(_broadcastPartyStateSync());
          notifyListeners();
        }

      case 'PARTY_QUEUE_REJECT':
        if (!isHost) return;
        final senderId = msg['senderDeviceId'] as String? ?? '';
        if (!_participantManager.canUserApproveRequests(senderId)) return;
        final qid = msg['queueItemId'] as String? ?? '';
        if (_queueManager.rejectOrRemoveItem(qid)) {
          unawaited(_broadcastPartyStateSync());
          notifyListeners();
        }

      case 'PARTY_QUEUE_VOTE':
        if (!isHost) return;
        final qid = msg['queueItemId'] as String? ?? '';
        final voterId = msg['senderDeviceId'] as String? ?? '';
        if (_queueManager.toggleVote(
          queueItemId: qid,
          voterDeviceId: voterId,
        )) {
          unawaited(_broadcastPartyStateSync());
          notifyListeners();
        }

      case 'PARTY_QUEUE_REORDER':
        if (!isHost) return;
        final senderId = msg['senderDeviceId'] as String? ?? '';
        if (!_participantManager.canUserReorderQueue(senderId)) return;
        final oldIdx = (msg['oldIndex'] as num?)?.toInt() ?? -1;
        final newIdx = (msg['newIndex'] as num?)?.toInt() ?? -1;
        if (_queueManager.reorderApproved(oldIdx, newIdx)) {
          unawaited(_broadcastPartyStateSync());
          notifyListeners();
        }

      case 'PARTY_DJ_CONTROL':
        if (!isHost) return;
        final senderId = msg['senderDeviceId'] as String? ?? '';
        if (!_participantManager.canUserControlPlayback(senderId)) return;
        final cmdType = SyncPlaybackCommandType.fromWire(
          msg['commandType'] as String?,
        );
        unawaited(
          _executeControlCommandLocally(
            type: cmdType,
            seekPositionMs: (msg['seekPositionMs'] as num?)?.toInt(),
            speed: (msg['speed'] as num?)?.toDouble(),
          ),
        );

      case 'PARTY_REACTION':
        final evt = PartyReactionEvent.fromMap(msg);
        _appendReaction(evt);
        if (isHost) {
          // Relay reaction from one receiver to all other participants
          unawaited(_transport.sendPartyMessage(msg));
        }
        notifyListeners();

      case 'PARTY_SPEAKER_ASSIGN':
        final targetId = msg['targetDeviceId'] as String? ?? '';
        if (targetId == _localDeviceId || targetId.isEmpty) {
          final mode = SpeakerChannelMode.fromCode(
            (msg['channelMode'] as num?)?.toInt(),
          );
          _localSpeakerChannel = mode;
          unawaited(_transport.setSpeakerChannelMode(mode.nativeCode));
          notifyListeners();
        }

      case 'HOST_TRANSFER':
        final newHostId = msg['newHostDeviceId'] as String? ?? '';
        if (newHostId == _localDeviceId && _role == SyncRole.receiver) {
          // Promote cleanly to Host while preserving participants, queue & session!
          final rawQ = (msg['queue'] as List?) ?? const [];
          _queueManager.applySnapshot(
            rawQ
                .whereType<Map>()
                .map((m) => SharedQueueItem.fromMap(Map<String, dynamic>.from(m)))
                .toList(growable: false),
          );
          final rawP = (msg['participants'] as List?) ?? const [];
          _participantManager.applySnapshotList(
            rawP
                .whereType<Map>()
                .map((m) => PartyParticipant.fromMap(Map<String, dynamic>.from(m)))
                .toList(growable: false),
          );
          _participantManager.setDjModeEnabled(
            msg['djModeEnabled'] as bool? ?? false,
          );
          _role = SyncRole.host;
          _status = SyncSessionStatus.hostActive;
          unawaited(
            _transport.startHostSession(
              sessionId: _sessionId,
              deviceName: _localDeviceName,
            ),
          );
          notifyListeners();
        }
    }
  }

  void _appendReaction(PartyReactionEvent evt) {
    if (_recentReactions.any((r) => r.reactionId == evt.reactionId)) return;
    _recentReactions.add(evt);
    if (_recentReactions.length > 24) {
      _recentReactions.removeRange(0, _recentReactions.length - 24);
    }
  }

  void _recordError(SyncErrorCode code, String message) {
    _lastError = SyncError(
      code: code,
      message: message,
      timestamp: DateTime.now(),
    );
  }

  void _clearError() {
    _lastError = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopAutoDiscoveryLoop();
    if (_lifecycleObserverAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleObserverAttached = false;
    }
    _player?.attachSyncObserver(null);
    _eventSub?.cancel();
    _transport.dispose();
    super.dispose();
  }
}
