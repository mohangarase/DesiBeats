import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/qr_matrix.dart';
import '../../domain/entities/audio_sync_models.dart';
import '../../domain/entities/party_sync_models.dart';
import '../../dsp/models/dsp_models.dart';
import '../../state/audio_sync_provider.dart';
import '../../state/dsp_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../player/widgets/funny_visuals_view.dart';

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
  bool _requireApproval = false;
  bool _showQrAndAdvanced = false;
  bool _isRefreshingDevices = false;
  bool _showPartyFunnyVisuals = false;
  FunnyVisualScene _partyFunnyScene = FunnyVisualScene.randomMix;
  DspProvider? _attachedDsp;
  final ValueNotifier<DspTelemetrySnapshot> _fallbackTelemetry =
      ValueNotifier<DspTelemetrySnapshot>(const DspTelemetrySnapshot());

  DspProvider? _tryReadDspProvider() {
    try {
      return Provider.of<DspProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  void _togglePartyFunnyVisuals(bool enabled) {
    if (_showPartyFunnyVisuals == enabled) return;
    if (enabled) {
      final dsp = _tryReadDspProvider();
      if (dsp != null && _attachedDsp != dsp) {
        _attachedDsp?.detachTelemetryConsumer();
        dsp.attachTelemetryConsumer();
        _attachedDsp = dsp;
      }
    } else {
      _attachedDsp?.detachTelemetryConsumer();
      _attachedDsp = null;
    }
    setState(() => _showPartyFunnyVisuals = enabled);
  }

  Future<void> _refreshNearbyDevices(AudioSyncProvider sync) async {
    if (_isRefreshingDevices) return;
    setState(() => _isRefreshingDevices = true);
    try {
      await Future.wait([
        sync.discoverNearbyDevices(),
        Future<void>.delayed(const Duration(milliseconds: 900)),
      ]);
    } finally {
      if (mounted) {
        setState(() => _isRefreshingDevices = false);
      }
    }
  }

  @override
  void dispose() {
    _attachedDsp?.detachTelemetryConsumer();
    _attachedDsp = null;
    _fallbackTelemetry.dispose();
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
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextButton.icon(
                  key: const ValueKey('party_end_session_btn'),
                  onPressed: sync.endSession,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    backgroundColor: AppColors.error.withValues(alpha: 0.24),
                    side: BorderSide(
                      color: AppColors.error.withValues(alpha: 0.8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  icon: const Icon(
                    Icons.power_settings_new_rounded,
                    size: 18,
                    color: AppColors.error,
                  ),
                  label: Text(
                    sync.isHost ? 'End' : 'Leave',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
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
    final nearbyDevices = sync.connectableNearbyDevices;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _PartyCard(
          title: sync.isSessionActive
              ? (sync.isHost ? 'Hosting Live Audio' : 'Receiver Audio Sync')
              : '1-Tap Audio Sync',
          subtitle: sync.isHost
              ? 'Session ${sync.sessionId} • Play any song on this phone, receivers will auto-sync (${sync.connectedReceivers.length} connected)'
              : sync.status == SyncSessionStatus.receiverSynced
                  ? 'Connected to Host! Audio will play automatically here'
                  : sync.status == SyncSessionStatus.awaitingApproval
                      ? 'Request sent! Waiting for Host to accept...'
                      : sync.status == SyncSessionStatus.connecting
                          ? 'Connecting to Host...'
                          : sync.status == SyncSessionStatus.discovering
                              ? 'Scanning Hotspot Gateway & Wi-Fi Direct Hosts...'
                              : 'Phone 1: turn ON Hotspot & tap Start Host • Phone 2: connect Wi-Fi & tap Connect.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!sync.isSessionActive) ...[
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const ValueKey('party_start_host_btn'),
                        onPressed: () => sync.startHostSession(
                          isPrivate: _isPrivateSession,
                          pin: _pinController.text,
                          requireHostApproval: _requireApproval,
                        ),
                        icon: const Icon(Icons.wifi_tethering_rounded),
                        label: const Text('Start Host'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('party_search_hosts_btn'),
                        onPressed: () => sync.startSearchingHosts(),
                        icon: const Icon(Icons.wifi_find_rounded),
                        label: const Text('Connect'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _showQrAndAdvanced = !_showQrAndAdvanced),
                  icon: Icon(
                    _showQrAndAdvanced
                        ? Icons.expand_less_rounded
                        : Icons.tune_rounded,
                    size: 16,
                  ),
                  label: Text(
                    _showQrAndAdvanced
                        ? 'Hide Private PIN & QR Options'
                        : 'Private PIN / QR Join Options',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (_showQrAndAdvanced) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _isPrivateSession,
                    onChanged: (v) => setState(() {
                      _isPrivateSession = v;
                      if (v) _requireApproval = false;
                    }),
                    activeThumbColor: AppColors.accentSoft,
                    activeTrackColor: AppColors.steelAccent,
                    title: const Text('Private Session (PIN Protected)'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _requireApproval,
                    onChanged: (v) => setState(() => _requireApproval = v),
                    activeThumbColor: AppColors.accentSoft,
                    activeTrackColor: AppColors.steelAccent,
                    title: const Text('Ask Host before joining'),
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
                ],
              ] else ...[
                if (sync.isReceiver && sync.syncedSnapshot.trackTitle.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.oxfordBlue,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          sync.syncedSnapshot.isPlaying
                              ? Icons.graphic_eq_rounded
                              : Icons.pause_circle_outline_rounded,
                          color: AppColors.accentBright,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sync.syncedSnapshot.trackTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (sync.syncedSnapshot.trackArtist.isNotEmpty)
                                Text(
                                  sync.syncedSnapshot.trackArtist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.oxfordBlue.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.steelBlue.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.timer_outlined,
                              size: 16,
                              color: AppColors.accentBright,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Beat Alignment: ${sync.syncOffsetMs >= 0 ? '+${sync.syncOffsetMs}' : '${sync.syncOffsetMs}'} ms',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: Size.zero,
                              ),
                              onPressed: () =>
                                  sync.setSyncOffsetMs(sync.syncOffsetMs - 20),
                              child: const Text('-20ms'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: Size.zero,
                              ),
                              onPressed: () => sync.setSyncOffsetMs(0),
                              child: const Text('0'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                minimumSize: Size.zero,
                              ),
                              onPressed: () =>
                                  sync.setSyncOffsetMs(sync.syncOffsetMs + 20),
                              child: const Text('+20ms'),
                            ),
                          ],
                        ),
                        Slider(
                          key: const ValueKey('party_sync_offset_slider'),
                          min: -120,
                          max: 400,
                          divisions: 52,
                          value: sync.syncOffsetMs.toDouble(),
                          onChanged: (v) => sync.setSyncOffsetMs(v.round()),
                        ),
                        const Text(
                          'Receiver aage chal raha ho to +ms badhaye; peeche ho to -ms karein',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FilterChip(
                        key: const ValueKey('party_funny_visuals_toggle'),
                        avatar: const Icon(
                          Icons.sentiment_very_satisfied_rounded,
                          size: 16,
                          color: AppColors.accentBright,
                        ),
                        selected: _showPartyFunnyVisuals,
                        onSelected: _togglePartyFunnyVisuals,
                        label: Text(
                          _showPartyFunnyVisuals
                              ? 'Hide Funny Party Dancers'
                              : 'Show Funny Party Dancers',
                        ),
                      ),
                      if (_showPartyFunnyVisuals) ...[
                        const SizedBox(height: 10),
                        Center(
                          child: FunnyVisualsView(
                            key: const ValueKey('party_funny_visuals_stage'),
                            telemetryListenable: (_attachedDsp ??
                                        _tryReadDspProvider())
                                    ?.telemetryNotifier ??
                                _fallbackTelemetry,
                            scene: _partyFunnyScene,
                            onSceneChanged: (scene) =>
                                setState(() => _partyFunnyScene = scene),
                            isPlaying: sync.isReceiver
                                ? sync.syncedSnapshot.isPlaying
                                : context.read<PlayerProvider>().isPlaying,
                            size: 256,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (sync.isHost && sync.hotspotShareInfo != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.oxfordBlue,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.wifi_tethering_rounded,
                              size: 18,
                              color: AppColors.accentBright,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                sync.hotspotShareInfo!.mode == 'local_only_hotspot'
                                    ? 'In-App Hotspot Active'
                                    : 'Mobile Hotspot Sync Active',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Wi-Fi Name (SSID): ${sync.hotspotShareInfo!.ssid}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (sync.hotspotShareInfo!.passphrase.isNotEmpty)
                          Text(
                            'Password: ${sync.hotspotShareInfo!.passphrase}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accentBright,
                            ),
                          ),
                        if (sync.hotspotShareInfo!.ip.isNotEmpty)
                          Text(
                            'Host IP: ${sync.hotspotShareInfo!.ip} • Connect Receiver Wi-Fi to this Hotspot, then tap Connect.',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (sync.isHost && qrPayload != null && qrMatrix != null) ...[
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: CustomPaint(
                        size: const Size(150, 150),
                        painter: _QrPainter(qrMatrix),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: qrPayload.toUriString()),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy Invite Link'),
                    ),
                  ),
                ],
                if (sync.status == SyncSessionStatus.discovering ||
                    sync.status == SyncSessionStatus.connecting ||
                    sync.status == SyncSessionStatus.awaitingApproval ||
                    sync.status == SyncSessionStatus.reconnecting)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!sync.isHost &&
            sync.status != SyncSessionStatus.receiverSynced &&
            (nearbyDevices.isNotEmpty ||
                sync.status == SyncSessionStatus.discovering ||
                sync.status == SyncSessionStatus.connecting ||
                sync.status == SyncSessionStatus.awaitingApproval))
          _PartyCard(
            title: 'Nearby Devices (${nearbyDevices.length})',
            subtitle: _isRefreshingDevices
                ? 'Refreshing nearby devices...'
                : nearbyDevices.isEmpty
                    ? 'Searching nearby phones via Wi-Fi Direct... keep Host screen open'
                    : 'Tap Connect on Host phone name to start audio sync',
            trailing: IconButton(
              key: const ValueKey('party_refresh_devices_btn'),
              onPressed: _isRefreshingDevices
                  ? null
                  : () => _refreshNearbyDevices(sync),
              icon: _isRefreshingDevices
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isRefreshingDevices)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: LinearProgressIndicator(minHeight: 2.5),
                  ),
                if (nearbyDevices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Scanning Hotspot Gateway & Wi-Fi Direct... Make sure Receiver is connected to Host Hotspot.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                  )
                else
                  ...nearbyDevices.map((peer) {
                      final isHostBadge = peer.role == SyncRole.host;
                      final isConnectingThisPeer = !sync.isHost &&
                          sync.connectingDeviceId == peer.deviceId &&
                          (sync.status == SyncSessionStatus.connecting ||
                              sync.status == SyncSessionStatus.awaitingApproval);
                      final isWaitingApproval =
                          sync.status == SyncSessionStatus.awaitingApproval;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          isHostBadge
                              ? Icons.cell_tower_rounded
                              : Icons.smartphone_rounded,
                          color: isHostBadge
                              ? AppColors.accentBright
                              : AppColors.accentSoft,
                        ),
                        title: Text(peer.deviceName),
                        subtitle: Text(
                          isConnectingThisPeer
                              ? (isWaitingApproval
                                  ? 'Waiting for Host approval...'
                                  : 'Connecting over Wi-Fi / Hotspot...')
                              : (isHostBadge
                                  ? 'Host Ready • ${peer.sessionId ?? "Tap Connect"}'
                                  : 'Nearby Wi-Fi Direct Device'),
                        ),
                        trailing: ElevatedButton(
                          onPressed: isConnectingThisPeer
                              ? null
                              : () => sync.isHost
                                  ? sync.sendConnectionRequest(peer.deviceId)
                                  : sync.requestToJoinHost(
                                      peer,
                                      pin: _pinController.text,
                                    ),
                          child: isConnectingThisPeer
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      isWaitingApproval
                                          ? 'Waiting...'
                                          : 'Connecting...',
                                    ),
                                  ],
                                )
                              : Text(sync.isHost ? 'Invite' : 'Connect'),
                        ),
                      );
                    }),
              ],
            ),
          ),
        if (sync.pendingRequests.isNotEmpty) ...[
          const SizedBox(height: 12),
          _PartyCard(
            title: 'Connection Requests (${sync.pendingRequests.length})',
            subtitle: 'Allow or decline devices trying to sync with your audio',
            child: Column(
              children: sync.pendingRequests.map((req) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.oxfordBlue.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.accentBright.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.steelBlue.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.devices_rounded,
                              color: AppColors.accentBright,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  req.deviceName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  req.isHostInvite
                                      ? 'Host invited you to listen together'
                                      : 'Wants to join live audio sync',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => req.isHostInvite
                                  ? sync.respondToHostInvite(req.requestId, accept: false)
                                  : sync.respondToIncomingJoinRequest(req.requestId, accept: false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.error,
                                side: BorderSide(
                                  color: AppColors.error.withValues(alpha: 0.75),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              label: const Text(
                                'Reject',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () => req.isHostInvite
                                  ? sync.respondToHostInvite(req.requestId, accept: true)
                                  : sync.respondToIncomingJoinRequest(req.requestId, accept: true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.success,
                                foregroundColor: AppColors.midnightNavy,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: const Text(
                                'Accept',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        if (!sync.isHost && _showQrAndAdvanced) ...[
          const SizedBox(height: 12),
          _PartyCard(
            title: 'Join by QR Link',
            subtitle: 'Paste a DesiBeats invite link',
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
        ],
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
          title: 'Speaker Beat Alignment (${sync.syncOffsetMs >= 0 ? '+${sync.syncOffsetMs}' : '${sync.syncOffsetMs}'} ms)',
          subtitle: 'Delay Receiver (+ms) if ahead of Host, or delay Host (-ms) if behind',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Slider(
                min: -120,
                max: 400,
                divisions: 52,
                value: sync.syncOffsetMs.toDouble(),
                onChanged: (v) => sync.setSyncOffsetMs(v.round()),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => sync.setSyncOffsetMs(0),
                    child: const Text('Reset 0 ms'),
                  ),
                ],
              ),
            ],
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
        const SizedBox(height: 10),
        _PartyCard(
          title: '3-Point PCM Distortion Diagnostics',
          subtitle: sync.pcmDiagnosticsRunning
              ? 'Recording Stage 1/2/3 WAVs + AAudio/UDP telemetry (8s)...'
              : 'Records Host pre-ADPCM, Recv post-ADPCM & Recv pre-AAudio WAVs',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const ValueKey('party_diag_btn'),
                      onPressed: sync.isSessionActive
                          ? (sync.pcmDiagnosticsRunning
                              ? sync.stopPcmDiagnostics
                              : () => sync.startPcmDiagnostics())
                          : null,
                      icon: Icon(
                        sync.pcmDiagnosticsRunning
                            ? Icons.stop_rounded
                            : Icons.analytics_rounded,
                      ),
                      label: Text(
                        sync.pcmDiagnosticsRunning
                            ? 'Stop & Report'
                            : 'Capture 8s PCM',
                      ),
                    ),
                  ),
                ],
              ),
              if (sync.lastPcmDiagnosticReport != null) ...[
                const SizedBox(height: 10),
                Text(
                  _formatDiagSummary(sync.lastPcmDiagnosticReport!),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _formatDiagSummary(Map<String, dynamic> r) {
    return 'SR=${r['sampleRate']}Hz • Burst=${r['framesPerBurst']} • Buf=${r['bufferSizeFrames']}\n'
        'AAudio XRuns=${r['xruns']} • DeadlineMiss=${r['deadlineMisses']} • '
        'Cb=${r['avgCallbackUs']}us (max ${r['maxCallbackUs']}us)\n'
        'RecvRing=${r['recvRingMinMs']}..${r['recvRingMaxMs']}ms • Underruns=${r['recvUnderruns']} • HostTapDrops=${r['hostTapDrops']}\n'
        'UDP rx=${r['udpPacketsReceived']} • Gaps=${r['udpSequenceGaps']} (max ${r['udpMaxGap']}) • '
        'OOO=${r['udpOutOfOrder']} • Dup=${r['udpDuplicates']} • PLC=${r['plcConcealedCount']}\n'
        'S1 Disc/Zero=${r['stage1Discontinuities']}/${r['stage1ZeroDrops']} • '
        'S2 Disc/Zero=${r['stage2Discontinuities']}/${r['stage2ZeroDrops']} • '
        'S3 Disc/Zero=${r['stage3Discontinuities']}/${r['stage3ZeroDrops']}';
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
