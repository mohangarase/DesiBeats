import 'dart:convert';

enum ParticipantConnectionStatus {
  connected('Connected'),
  reconnecting('Reconnecting'),
  unstable('Unstable'),
  disconnected('Disconnected');

  const ParticipantConnectionStatus(this.label);

  final String label;
}

enum SpeakerChannelMode {
  stereo(0, 'Stereo'),
  leftOnly(1, 'Left Speaker'),
  rightOnly(2, 'Right Speaker');

  const SpeakerChannelMode(this.nativeCode, this.label);

  final int nativeCode;
  final String label;

  static SpeakerChannelMode fromCode(int? code) {
    return SpeakerChannelMode.values.firstWhere(
      (m) => m.nativeCode == code,
      orElse: () => SpeakerChannelMode.stereo,
    );
  }
}

enum ConnectionQualityLevel {
  excellent('Excellent'),
  good('Good'),
  unstable('Unstable'),
  critical('Critical');

  const ConnectionQualityLevel(this.label);

  final String label;
}

class DjPermissions {
  const DjPermissions({
    this.canRequestSongs = true,
    this.canReorderQueue = false,
    this.canControlPlayback = false,
    this.canApproveRequests = false,
  });

  final bool canRequestSongs;
  final bool canReorderQueue;
  final bool canControlPlayback;
  final bool canApproveRequests;

  DjPermissions copyWith({
    bool? canRequestSongs,
    bool? canReorderQueue,
    bool? canControlPlayback,
    bool? canApproveRequests,
  }) {
    return DjPermissions(
      canRequestSongs: canRequestSongs ?? this.canRequestSongs,
      canReorderQueue: canReorderQueue ?? this.canReorderQueue,
      canControlPlayback: canControlPlayback ?? this.canControlPlayback,
      canApproveRequests: canApproveRequests ?? this.canApproveRequests,
    );
  }

  Map<String, dynamic> toMap() => {
        'canRequestSongs': canRequestSongs,
        'canReorderQueue': canReorderQueue,
        'canControlPlayback': canControlPlayback,
        'canApproveRequests': canApproveRequests,
      };

  factory DjPermissions.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const DjPermissions();
    return DjPermissions(
      canRequestSongs: map['canRequestSongs'] as bool? ?? true,
      canReorderQueue: map['canReorderQueue'] as bool? ?? false,
      canControlPlayback: map['canControlPlayback'] as bool? ?? false,
      canApproveRequests: map['canApproveRequests'] as bool? ?? false,
    );
  }
}

class PartyParticipant {
  const PartyParticipant({
    required this.deviceId,
    required this.displayName,
    this.isHost = false,
    this.connectionStatus = ParticipantConnectionStatus.connected,
    this.isDjAuthorized = false,
    this.djPermissions = const DjPermissions(),
    this.speakerChannel = SpeakerChannelMode.stereo,
    this.rttMs = 0,
    this.packetLossPercent = 0.0,
    this.jitterBufferMs = 0,
    this.driftMs = 0,
    this.qualityLevel = ConnectionQualityLevel.good,
    this.lastSeenEpochMs = 0,
  });

  final String deviceId;
  final String displayName;
  final bool isHost;
  final ParticipantConnectionStatus connectionStatus;
  final bool isDjAuthorized;
  final DjPermissions djPermissions;
  final SpeakerChannelMode speakerChannel;
  final int rttMs;
  final double packetLossPercent;
  final int jitterBufferMs;
  final int driftMs;
  final ConnectionQualityLevel qualityLevel;
  final int lastSeenEpochMs;

  PartyParticipant copyWith({
    String? deviceId,
    String? displayName,
    bool? isHost,
    ParticipantConnectionStatus? connectionStatus,
    bool? isDjAuthorized,
    DjPermissions? djPermissions,
    SpeakerChannelMode? speakerChannel,
    int? rttMs,
    double? packetLossPercent,
    int? jitterBufferMs,
    int? driftMs,
    ConnectionQualityLevel? qualityLevel,
    int? lastSeenEpochMs,
  }) {
    return PartyParticipant(
      deviceId: deviceId ?? this.deviceId,
      displayName: displayName ?? this.displayName,
      isHost: isHost ?? this.isHost,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      isDjAuthorized: isDjAuthorized ?? this.isDjAuthorized,
      djPermissions: djPermissions ?? this.djPermissions,
      speakerChannel: speakerChannel ?? this.speakerChannel,
      rttMs: rttMs ?? this.rttMs,
      packetLossPercent: packetLossPercent ?? this.packetLossPercent,
      jitterBufferMs: jitterBufferMs ?? this.jitterBufferMs,
      driftMs: driftMs ?? this.driftMs,
      qualityLevel: qualityLevel ?? this.qualityLevel,
      lastSeenEpochMs: lastSeenEpochMs ?? this.lastSeenEpochMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'deviceId': deviceId,
        'displayName': displayName,
        'isHost': isHost,
        'connectionStatus': connectionStatus.name,
        'isDjAuthorized': isDjAuthorized,
        'djPermissions': djPermissions.toMap(),
        'speakerChannel': speakerChannel.nativeCode,
        'rttMs': rttMs,
        'packetLossPercent': packetLossPercent,
        'jitterBufferMs': jitterBufferMs,
        'driftMs': driftMs,
        'qualityLevel': qualityLevel.name,
        'lastSeenEpochMs': lastSeenEpochMs,
      };

  factory PartyParticipant.fromMap(Map<String, dynamic> map) {
    final statusName = map['connectionStatus'] as String?;
    final qualityName = map['qualityLevel'] as String?;
    return PartyParticipant(
      deviceId: (map['deviceId'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Participant',
      isHost: map['isHost'] as bool? ?? false,
      connectionStatus: ParticipantConnectionStatus.values.firstWhere(
        (e) => e.name == statusName,
        orElse: () => ParticipantConnectionStatus.connected,
      ),
      isDjAuthorized: map['isDjAuthorized'] as bool? ?? false,
      djPermissions: DjPermissions.fromMap(
        map['djPermissions'] is Map
            ? Map<String, dynamic>.from(map['djPermissions'] as Map)
            : null,
      ),
      speakerChannel: SpeakerChannelMode.fromCode(
        (map['speakerChannel'] as num?)?.toInt(),
      ),
      rttMs: (map['rttMs'] as num?)?.toInt() ?? 0,
      packetLossPercent: (map['packetLossPercent'] as num?)?.toDouble() ?? 0.0,
      jitterBufferMs: (map['jitterBufferMs'] as num?)?.toInt() ?? 0,
      driftMs: (map['driftMs'] as num?)?.toInt() ?? 0,
      qualityLevel: ConnectionQualityLevel.values.firstWhere(
        (e) => e.name == qualityName,
        orElse: () => ConnectionQualityLevel.good,
      ),
      lastSeenEpochMs: (map['lastSeenEpochMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class SharedQueueItem {
  const SharedQueueItem({
    required this.queueItemId,
    required this.songId,
    required this.title,
    required this.artist,
    this.album = '',
    this.durationSeconds = 0,
    required this.addedByDeviceId,
    required this.addedByName,
    this.isApproved = false,
    this.voterIds = const [],
    this.isHostPinned = false,
    this.manualOrder = 0,
    required this.createdAtEpochMs,
  });

  final String queueItemId;
  final String songId;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String addedByDeviceId;
  final String addedByName;
  final bool isApproved;
  final List<String> voterIds;
  final bool isHostPinned;
  final int manualOrder;
  final int createdAtEpochMs;

  int get voteCount => voterIds.length;
  bool hasVoted(String deviceId) => voterIds.contains(deviceId);

  SharedQueueItem copyWith({
    String? queueItemId,
    String? songId,
    String? title,
    String? artist,
    String? album,
    int? durationSeconds,
    String? addedByDeviceId,
    String? addedByName,
    bool? isApproved,
    List<String>? voterIds,
    bool? isHostPinned,
    int? manualOrder,
    int? createdAtEpochMs,
  }) {
    return SharedQueueItem(
      queueItemId: queueItemId ?? this.queueItemId,
      songId: songId ?? this.songId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      addedByDeviceId: addedByDeviceId ?? this.addedByDeviceId,
      addedByName: addedByName ?? this.addedByName,
      isApproved: isApproved ?? this.isApproved,
      voterIds: voterIds ?? this.voterIds,
      isHostPinned: isHostPinned ?? this.isHostPinned,
      manualOrder: manualOrder ?? this.manualOrder,
      createdAtEpochMs: createdAtEpochMs ?? this.createdAtEpochMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'queueItemId': queueItemId,
        'songId': songId,
        'title': title,
        'artist': artist,
        'album': album,
        'durationSeconds': durationSeconds,
        'addedByDeviceId': addedByDeviceId,
        'addedByName': addedByName,
        'isApproved': isApproved,
        'voterIds': voterIds,
        'isHostPinned': isHostPinned,
        'manualOrder': manualOrder,
        'createdAtEpochMs': createdAtEpochMs,
      };

  factory SharedQueueItem.fromMap(Map<String, dynamic> map) {
    return SharedQueueItem(
      queueItemId: (map['queueItemId'] as String?) ?? '',
      songId: (map['songId'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      artist: (map['artist'] as String?) ?? '',
      album: (map['album'] as String?) ?? '',
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      addedByDeviceId: (map['addedByDeviceId'] as String?) ?? '',
      addedByName: (map['addedByName'] as String?) ?? 'Guest',
      isApproved: map['isApproved'] as bool? ?? false,
      voterIds: ((map['voterIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      isHostPinned: map['isHostPinned'] as bool? ?? false,
      manualOrder: (map['manualOrder'] as num?)?.toInt() ?? 0,
      createdAtEpochMs: (map['createdAtEpochMs'] as num?)?.toInt() ?? 0,
    );
  }
}

enum PartyReactionType {
  like('👍', 'Like'),
  love('❤️', 'Love'),
  fire('🔥', 'Fire');

  const PartyReactionType(this.emoji, this.label);

  final String emoji;
  final String label;

  static PartyReactionType fromName(String? name) {
    return PartyReactionType.values.firstWhere(
      (r) => r.name == name,
      orElse: () => PartyReactionType.like,
    );
  }
}

class PartyReactionEvent {
  const PartyReactionEvent({
    required this.reactionId,
    required this.type,
    required this.senderDeviceId,
    required this.senderName,
    required this.timestampEpochMs,
  });

  final String reactionId;
  final PartyReactionType type;
  final String senderDeviceId;
  final String senderName;
  final int timestampEpochMs;

  Map<String, dynamic> toMap() => {
        'reactionId': reactionId,
        'reactionType': type.name,
        'senderDeviceId': senderDeviceId,
        'senderName': senderName,
        'timestampEpochMs': timestampEpochMs,
      };

  factory PartyReactionEvent.fromMap(Map<String, dynamic> map) {
    return PartyReactionEvent(
      reactionId: (map['reactionId'] as String?) ?? '',
      type: PartyReactionType.fromName(map['reactionType'] as String?),
      senderDeviceId: (map['senderDeviceId'] as String?) ?? '',
      senderName: (map['senderName'] as String?) ?? 'Listener',
      timestampEpochMs: (map['timestampEpochMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class SessionSecurityConfig {
  const SessionSecurityConfig({
    this.isPrivate = false,
    this.pinHash = '',
    this.requireHostApproval = true,
    this.expiresAtEpochMs,
  });

  final bool isPrivate;
  final String pinHash;
  final bool requireHostApproval;
  final int? expiresAtEpochMs;

  SessionSecurityConfig copyWith({
    bool? isPrivate,
    String? pinHash,
    bool? requireHostApproval,
    int? expiresAtEpochMs,
  }) {
    return SessionSecurityConfig(
      isPrivate: isPrivate ?? this.isPrivate,
      pinHash: pinHash ?? this.pinHash,
      requireHostApproval: requireHostApproval ?? this.requireHostApproval,
      expiresAtEpochMs: expiresAtEpochMs ?? this.expiresAtEpochMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'isPrivate': isPrivate,
        'requireHostApproval': requireHostApproval,
        'expiresAtEpochMs': expiresAtEpochMs,
      };
}

class SessionQrPayload {
  const SessionQrPayload({
    required this.sessionId,
    required this.hostDeviceId,
    required this.hostName,
    required this.isPrivate,
    required this.token,
    required this.issuedAtEpochMs,
    required this.expiresAtEpochMs,
  });

  final String sessionId;
  final String hostDeviceId;
  final String hostName;
  final bool isPrivate;
  final String token;
  final int issuedAtEpochMs;
  final int expiresAtEpochMs;

  bool isExpiredAt(DateTime now) => now.millisecondsSinceEpoch > expiresAtEpochMs;

  String toUriString() {
    final encoded = Uri(
      scheme: 'desibeats',
      host: 'sync',
      queryParameters: {
        's': sessionId,
        'h': hostDeviceId,
        'n': hostName,
        'p': isPrivate ? '1' : '0',
        't': token,
        'iat': issuedAtEpochMs.toString(),
        'exp': expiresAtEpochMs.toString(),
      },
    );
    return encoded.toString();
  }

  String toCompactJson() => jsonEncode({
        's': sessionId,
        'h': hostDeviceId,
        'n': hostName,
        'p': isPrivate,
        't': token,
        'iat': issuedAtEpochMs,
        'exp': expiresAtEpochMs,
      });

  static SessionQrPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      if (trimmed.startsWith('desibeats://')) {
        final uri = Uri.parse(trimmed);
        if (uri.host != 'sync') return null;
        final q = uri.queryParameters;
        final sid = q['s'] ?? '';
        final hostId = q['h'] ?? '';
        final tok = q['t'] ?? '';
        if (sid.isEmpty || tok.isEmpty) return null;
        return SessionQrPayload(
          sessionId: sid,
          hostDeviceId: hostId,
          hostName: q['n'] ?? 'Host',
          isPrivate: q['p'] == '1',
          token: tok,
          issuedAtEpochMs: int.tryParse(q['iat'] ?? '') ?? 0,
          expiresAtEpochMs: int.tryParse(q['exp'] ?? '') ?? 0,
        );
      }
      if (trimmed.startsWith('{')) {
        final map = jsonDecode(trimmed) as Map<String, dynamic>;
        final sid = (map['s'] as String?) ?? '';
        final tok = (map['t'] as String?) ?? '';
        if (sid.isEmpty || tok.isEmpty) return null;
        return SessionQrPayload(
          sessionId: sid,
          hostDeviceId: (map['h'] as String?) ?? '',
          hostName: (map['n'] as String?) ?? 'Host',
          isPrivate: map['p'] as bool? ?? false,
          token: tok,
          issuedAtEpochMs: (map['iat'] as num?)?.toInt() ?? 0,
          expiresAtEpochMs: (map['exp'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}
    return null;
  }
}
