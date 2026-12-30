import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/qr_matrix.dart';
import '../../domain/entities/audio_sync_models.dart';
import '../../domain/entities/party_sync_models.dart';
import '../../state/audio_sync_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';

class NearbyPartyScreen extends StatefulWidget {
  const NearbyPartyScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const NearbyPartyScreen(),
      ),
    );
  }

  @override
  State<NearbyPartyScreen> createState() => _NearbyPartyScreenState();
}

class _NearbyPartyScreenState extends State<NearbyPartyScreen> {
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _qrInputController = TextEditingController();
  bool _isPrivateSession = false;

  @override
  void dispose() {
    _pinController.dispose();
    _qrInputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<AudioSyncProvider>();
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.midnightNavy,
        appBar: AppBar(
          title: const Text('Nearby Music Party'),
          actions: [
            if (sync.isSessionActive)
              TextButton.icon(
                key: const ValueKey('party_end_session_btn'),
                onPressed: sync.endSession,
                icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                label: Text(sync.isHost ? 'End' : 'Leave'),
              ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Session & QR'),
              Tab(text: 'Queue & Vote'),
              Tab(text: 'Group & DJ'),
              Tab(text: 'Audio & Vibe'),
            ],
          ),
        ),
        body: Container(
          decoration: const BoxDecoration(gradient: AppColors.nowPlayingGradient),
          child: Column(
            children: [
              if (sync.lastError != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    sync.lastError!.message,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildSessionTab(context, sync),
                    _buildQueueTab(context, sync, library),
                    _buildParticipantsTab(context, sync),
                    _buildAudioAndVibeTab(context, sync, player),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSessionTab(BuildContext context, AudioSyncProvider sync) {
    final qrPayload = sync.isHost ? sync.generateSessionQr() : null;
    final qrMatrix = qrPayload != null ? QrMatrix.encode(qrPayload.toUriString()) : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _PartyCard(
          title: 'Session Status',
          subtitle: sync.isSessionActive
              ? '${sync.isHost ? "HOST" : "RECEIVER"} • ID: ${sync.sessionId}'
              : 'Not connected to any nearby party',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!sync.isSessionActive) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isPrivateSession,
                  onChanged: (v) => setState(() => _isPrivateSession = v),
                  activeThumbColor: AppColors.accentSoft,
                  activeTrackColor: AppColors.steelAccent,
                  title: const Text('Private Session (PIN Protected)'),
                ),
                if (_isPrivateSession)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: _pinController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Session PIN / Password',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const ValueKey('party_start_host_btn'),
                        onPressed: () => sync.startHostSession(
                          isPrivate: _isPrivateSession,
                          pin: _pinController.text,
                        ),
                        icon: const Icon(Icons.wifi_tethering_rounded),
                        label: const Text('Start Host Party'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('party_search_hosts_btn'),
                        onPressed: () => sync.startSearchingHosts(),
                        icon: const Icon(Icons.radar_rounded),
                        label: const Text('Find Hosts'),
                      ),
                    ),
                  ],
                ),
              ] else if (qrPayload != null && qrMatrix != null) ...[
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: CustomPaint(
                      size: const Size(164, 164),
                      painter: _QrPainter(qrMatrix),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: qrPayload.toUriString()),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy QR Invite Link'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!sync.isHost)
          _PartyCard(
            title: 'Join by QR Code / Invite Token',
            subtitle: 'Paste or scan a DesiBeats session QR link',
            child: Column(
              children: [
                TextField(
                  controller: _qrInputController,
                  decoration: const InputDecoration(
                    labelText: 'desibeats://sync?...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _pinController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'PIN (if private session)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const ValueKey('party_join_qr_btn'),
                    onPressed: () => sync.joinSessionFromQr(
                      rawQr: _qrInputController.text,
                      pin: _pinController.text,
                    ),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Join Session via QR'),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (sync.pendingRequests.isNotEmpty)
          _PartyCard(
            title: 'Pending Connection Requests',
            subtitle: '${sync.pendingRequests.length} waiting',
            child: Column(
              children: sync.pendingRequests.map((req) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(req.deviceName),
                  subtitle: Text(
                    req.isHostInvite ? 'Host Invite' : 'Join Request',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.check_circle, color: Colors.greenAccent),
                        onPressed: () => req.isHostInvite
                            ? sync.respondToHostInvite(req.requestId, accept: true)
                            : sync.respondToIncomingJoinRequest(req.requestId, accept: true),
                      ),
                      IconButton(
                        icon: const Icon(Icons.cancel, color: AppColors.error),
                        onPressed: () => req.isHostInvite
                            ? sync.respondToHostInvite(req.requestId, accept: false)
                            : sync.respondToIncomingJoinRequest(req.requestId, accept: false),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        if (sync.discoveredPeers.isNotEmpty)
          _PartyCard(
            title: 'Nearby DesiBeats Devices',
            subtitle: '${sync.discoveredPeers.length} found via Wi-Fi Direct',
            trailing: IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: sync.discoverNearbyDevices,
            ),
            child: Column(
              children: sync.discoveredPeers.map((peer) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    peer.role == SyncRole.host
                        ? Icons.cell_tower_rounded
                        : Icons.smartphone_rounded,
                  ),
                  title: Text(peer.deviceName),
                  subtitle: Text(peer.sessionId ?? 'Available'),
                  trailing: ElevatedButton(
                    onPressed: () => sync.isHost
                        ? sync.sendConnectionRequest(peer.deviceId)
                        : sync.requestToJoinHost(peer, pin: _pinController.text),
                    child: Text(sync.isHost ? 'Invite' : 'Join'),
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildQueueTab(
    BuildContext context,
    AudioSyncProvider sync,
    LibraryProvider library,
  ) {
    final approved = sync.sharedQueueApproved;
    final pending = sync.sharedQueuePending;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _PartyCard(
          title: 'Collaborative Queue & Voting',
          subtitle: '${approved.length} approved • ${pending.length} requests',
          trailing: Switch(
            value: sync.preventDuplicateQueueSongs,
            onChanged: sync.setPreventDuplicateQueueSongs,
            activeThumbColor: AppColors.accentSoft,
            activeTrackColor: AppColors.steelAccent,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Duplicate songs blocked when switch is ON.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 10),
              if (library.songs.isNotEmpty)
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: library.songs.length.clamp(0, 10),
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final s = library.songs[idx];
                      return ActionChip(
                        avatar: const Icon(Icons.playlist_add_rounded, size: 15),
                        label: Text(s.title, overflow: TextOverflow.ellipsis),
                        onPressed: () => sync.requestAddSongToQueue(s),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        if (pending.isNotEmpty) ...[
          const SizedBox(height: 10),
          _PartyCard(
            title: 'Song Requests Awaiting Approval',
            child: Column(
              children: pending.map((item) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.title),
                  subtitle: Text('${item.artist} • Added by ${item.addedByName}'),
                  trailing: sync.isHost
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.check_rounded),
                              onPressed: () => sync.approveQueueItem(item.queueItemId),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => sync.rejectQueueItem(item.queueItemId),
                            ),
                          ],
                        )
                      : null,
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 10),
        _PartyCard(
          title: 'Ranked Up Next',
          child: approved.isEmpty
              ? const Text(
                  'No collaborative songs queued yet.',
                  style: TextStyle(color: AppColors.textSecondary),
                )
              : Column(
                  children: approved.map((item) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.title),
                      subtitle: Text(
                        '${item.artist} • Added by ${item.addedByName}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton.icon(
                            onPressed: () => sync.voteForQueueItem(item.queueItemId),
                            icon: Icon(
                              item.hasVoted(sync.localDeviceId)
                                  ? Icons.thumb_up_alt_rounded
                                  : Icons.thumb_up_off_alt_rounded,
                              size: 16,
                            ),
                            label: Text('${item.voteCount}'),
                          ),
                          if (sync.isHost)
                            IconButton(
                              tooltip: 'Host Override Pin Top',
                              icon: Icon(
                                item.isHostPinned
                                    ? Icons.push_pin_rounded
                                    : Icons.push_pin_outlined,
                                size: 18,
                              ),
                              onPressed: () =>
                                  sync.hostOverridePinQueueItem(item.queueItemId),
                            ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildParticipantsTab(BuildContext context, AudioSyncProvider sync) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (sync.isHost)
          _PartyCard(
            title: 'DJ Mode & Host Controls',
            subtitle: sync.djModeEnabled
                ? 'Authorized guests can assist playback/queue'
                : 'Host exclusive control',
            trailing: Switch(
              value: sync.djModeEnabled,
              onChanged: sync.setDjModeEnabled,
              activeThumbColor: AppColors.accentSoft,
              activeTrackColor: AppColors.steelAccent,
            ),
            child: const SizedBox.shrink(),
          ),
        const SizedBox(height: 10),
        _PartyCard(
          title: 'Connected Participants (${sync.participants.length})',
          child: sync.participants.isEmpty
              ? const Text(
                  'No active participants yet.',
                  style: TextStyle(color: AppColors.textSecondary),
                )
              : Column(
                  children: sync.participants.map((p) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        p.isHost
                            ? Icons.workspace_premium_rounded
                            : Icons.headphones_rounded,
                        color: p.isHost
                            ? AppColors.accentBright
                            : AppColors.accentSoft,
                      ),
                      title: Text(
                        '${p.displayName}${p.isHost ? " (Host)" : ""}',
                      ),
                      subtitle: Text(
                        '${p.connectionStatus.label} • ${p.qualityLevel.label} '
                        '(${p.rttMs}ms, ${p.packetLossPercent.toStringAsFixed(1)}% loss)',
                      ),
                      trailing: (sync.isHost && !p.isHost)
                          ? PopupMenuButton<String>(
                              onSelected: (action) {
                                switch (action) {
                                  case 'dj':
                                    sync.setParticipantDjPermission(
                                      p.deviceId,
                                      authorized: !p.isDjAuthorized,
                                      permissions: const DjPermissions(
                                        canRequestSongs: true,
                                        canControlPlayback: true,
                                        canReorderQueue: true,
                                      ),
                                    );
                                  case 'transfer':
                                    sync.transferHost(p.deviceId);
                                  case 'remove':
                                    sync.removeReceiver(p.deviceId);
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'dj',
                                  child: Text(
                                    p.isDjAuthorized
                                        ? 'Revoke DJ Permission'
                                        : 'Grant DJ Permission',
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'transfer',
                                  child: Text('Transfer Host'),
                                ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove Participant'),
                                ),
                              ],
                            )
                          : null,
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildAudioAndVibeTab(
    BuildContext context,
    AudioSyncProvider sync,
    PlayerProvider player,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _PartyCard(
          title: 'Individual Device Volume',
          subtitle: 'Adjusts only this device without affecting others',
          child: Slider(
            value: sync.localReceiverVolume,
            onChanged: sync.setLocalReceiverVolume,
          ),
        ),
        const SizedBox(height: 10),
        _PartyCard(
          title: 'Multi-Speaker Channel Separation',
          subtitle: 'Optional Left / Right speaker assignment',
          trailing: Switch(
            value: sync.multiSpeakerAdvancedEnabled,
            onChanged: sync.setMultiSpeakerAdvancedEnabled,
            activeThumbColor: AppColors.accentSoft,
            activeTrackColor: AppColors.steelAccent,
          ),
          child: sync.multiSpeakerAdvancedEnabled
              ? SegmentedButton<SpeakerChannelMode>(
                  segments: SpeakerChannelMode.values
                      .map((m) => ButtonSegment(value: m, label: Text(m.label)))
                      .toList(),
                  selected: {sync.localSpeakerChannel},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty) {
                      sync.assignParticipantSpeakerChannel(
                        sync.localDeviceId,
                        sel.first,
                      );
                    }
                  },
                )
              : const Text(
                  'Standard synced stereo output active.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
        ),
        const SizedBox(height: 10),
        _PartyCard(
          title: 'Live Party Reactions',
          subtitle: 'Send reactions without interrupting playback',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: PartyReactionType.values.map((r) {
                  return ElevatedButton(
                    onPressed: sync.isSessionActive
                        ? () => sync.sendReaction(r)
                        : null,
                    child: Text('${r.emoji} ${r.label}'),
                  );
                }).toList(),
              ),
              if (sync.recentReactions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: sync.recentReactions.reversed.take(6).map((evt) {
                    return Chip(
                      label: Text('${evt.type.emoji} ${evt.senderName}'),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PartyCard extends StatelessWidget {
  const _PartyCard({
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.backgroundDarkGrey,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.steelBlue.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.matrix);

  final QrMatrix matrix;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / matrix.size;
    final darkPaint = Paint()..color = Colors.black;
    for (var r = 0; r < matrix.size; r++) {
      for (var c = 0; c < matrix.size; c++) {
        if (matrix.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.3, cell + 0.3),
            darkPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.matrix != matrix;
}
