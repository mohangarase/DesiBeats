import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../domain/entities/song.dart';
import '../../dsp/models/dsp_models.dart';
import '../../state/audio_sync_provider.dart';
import '../../state/dsp_provider.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../../state/settings_provider.dart';
import '../equalizer/dsp_studio_screen.dart';
import '../sync/nearby_party_screen.dart';
import 'queue_sheet.dart';
import 'widgets/audio_visualizer_view.dart';
import 'widgets/funny_visuals_view.dart';
import 'widgets/sleep_timer_sheet.dart';

enum _NowPlayingStageMode {
  album('album'),
  visualizer('visualizer'),
  funny('funny');

  const _NowPlayingStageMode(this.wire);
  final String wire;

  static _NowPlayingStageMode fromWire(String wire) {
    return values.firstWhere(
      (m) => m.wire == wire,
      orElse: () => _NowPlayingStageMode.album,
    );
  }
}

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final slide = Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          );
          return SlideTransition(position: slide, child: child);
        },
      ),
    );
  }

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  double? _dragSeconds;
  _NowPlayingStageMode _stageMode = _NowPlayingStageMode.album;
  AudioVisualizerStyle _visualizerStyle = AudioVisualizerStyle.circularHalo;
  FunnyVisualScene _funnyScene = FunnyVisualScene.randomMix;
  bool _settingsInitialized = false;
  DspProvider? _attachedDsp;
  final ValueNotifier<DspTelemetrySnapshot> _fallbackTelemetry =
      ValueNotifier<DspTelemetrySnapshot>(const DspTelemetrySnapshot());

  SettingsProvider? _tryReadSettingsProvider() {
    try {
      return Provider.of<SettingsProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  DspProvider? _tryReadDspProvider() {
    try {
      return Provider.of<DspProvider>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  AudioSyncProvider? _tryWatchSyncProvider() {
    try {
      return Provider.of<AudioSyncProvider>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_settingsInitialized) return;
    _settingsInitialized = true;
    final settings = _tryReadSettingsProvider()?.settings;
    if (settings != null) {
      _stageMode = _NowPlayingStageMode.fromWire(settings.nowPlayingStageMode);
      _visualizerStyle = AudioVisualizerStyle.values.firstWhere(
        (s) => s.name == settings.nowPlayingVisualizerStyle,
        orElse: () => AudioVisualizerStyle.circularHalo,
      );
      _funnyScene = FunnyVisualScene.values.firstWhere(
        (s) => s.name == settings.funnyVisualScene,
        orElse: () => FunnyVisualScene.randomMix,
      );
      if (_stageMode != _NowPlayingStageMode.album) {
        _attachDspTelemetry();
      }
    }
  }

  void _attachDspTelemetry() {
    final dsp = _tryReadDspProvider();
    if (dsp != null && _attachedDsp != dsp) {
      _attachedDsp?.detachTelemetryConsumer();
      dsp.attachTelemetryConsumer();
      _attachedDsp = dsp;
    }
  }

  void _setStageMode(_NowPlayingStageMode mode) {
    if (_stageMode == mode) return;
    if (mode != _NowPlayingStageMode.album) {
      _attachDspTelemetry();
    } else {
      _attachedDsp?.detachTelemetryConsumer();
      _attachedDsp = null;
    }
    setState(() => _stageMode = mode);
    _tryReadSettingsProvider()?.setNowPlayingStageMode(mode.wire);
  }

  @override
  void dispose() {
    _attachedDsp?.detachTelemetryConsumer();
    _attachedDsp = null;
    _fallbackTelemetry.dispose();
    super.dispose();
  }

  void _showSongInfo(BuildContext context, Song song) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Track Info'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoRow('Title', song.title),
            _InfoRow('Artist', song.artist),
            _InfoRow('Album', song.album),
            _InfoRow('Folder', song.folderName),
            if (song.filePath.isNotEmpty) _InfoRow('Path', song.filePath),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final song = player.currentSong;

    if (song == null) {
      return Scaffold(
        backgroundColor: AppColors.backgroundBlack,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: const Center(child: Text('No track selected')),
      );
    }

    final liveSong = library.findSongById(song.id) ?? song;
    final totalSeconds =
        player.duration.inSeconds > 0 ? player.duration.inSeconds.toDouble() : 1.0;
    final currentSeconds = (_dragSeconds ??
            player.position.inSeconds.toDouble().clamp(0.0, totalSeconds))
        .clamp(0.0, totalSeconds);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: AppColors.nowPlayingGradient,
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Column(
              children: [
                // Top Header
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 32,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            'PLAYING FROM',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.accentSoft,
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w700,
                              fontSize: 10.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            player.activeSourceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => showTrackOptionsSheet(context, liveSong),
                      icon: const Icon(Icons.more_horiz_rounded),
                    ),
                  ],
                ),
                const Spacer(),
                // Switch between Album Art and Live DSP Audio Visualizer
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppColors.oxfordBlue.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.steelBlue.withValues(alpha: 0.55),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StageModeChip(
                          key: const ValueKey('now_playing_mode_album'),
                          icon: Icons.album_rounded,
                          label: 'Album Photo',
                          selected: _stageMode == _NowPlayingStageMode.album,
                          onTap: () =>
                              _setStageMode(_NowPlayingStageMode.album),
                        ),
                        const SizedBox(width: 4),
                        _StageModeChip(
                          key: const ValueKey('now_playing_mode_visualizer'),
                          icon: Icons.graphic_eq_rounded,
                          label: 'Visualizer',
                          selected:
                              _stageMode == _NowPlayingStageMode.visualizer,
                          onTap: () =>
                              _setStageMode(_NowPlayingStageMode.visualizer),
                        ),
                        const SizedBox(width: 4),
                        _StageModeChip(
                          key: const ValueKey('now_playing_mode_funny'),
                          icon: Icons.sentiment_very_satisfied_rounded,
                          label: 'Funny Visuals',
                          selected: _stageMode == _NowPlayingStageMode.funny,
                          onTap: () =>
                              _setStageMode(_NowPlayingStageMode.funny),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Large album artwork OR Real-time DSP Audio Visualizer
                LayoutBuilder(
                  builder: (_, constraints) {
                    final screenH = MediaQuery.sizeOf(context).height;
                    final artSize = math
                        .min(constraints.maxWidth, screenH * 0.37)
                        .clamp(190.0, 326.0);
                    final dspProvider = _attachedDsp ?? _tryReadDspProvider();
                    final telemetryListenable =
                        dspProvider?.telemetryNotifier ?? _fallbackTelemetry;
                    final syncProvider = _tryWatchSyncProvider();
                    final effectivePlaying = player.isPlaying ||
                        (syncProvider?.isReceiverPlaybackLocked == true &&
                            syncProvider?.syncedSnapshot.isPlaying == true);

                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: switch (_stageMode) {
                        _NowPlayingStageMode.funny => FunnyVisualsView(
                            key: const ValueKey('now_playing_funny_stage'),
                            telemetryListenable: telemetryListenable,
                            scene: _funnyScene,
                            onSceneChanged: (scene) {
                              setState(() => _funnyScene = scene);
                              _tryReadSettingsProvider()
                                  ?.setFunnyVisualScene(scene.name);
                            },
                            isPlaying: effectivePlaying,
                            size: artSize,
                          ),
                        _NowPlayingStageMode.visualizer => AudioVisualizerView(
                            key: const ValueKey('now_playing_visualizer_stage'),
                            telemetryListenable: telemetryListenable,
                            style: _visualizerStyle,
                            onStyleChanged: (style) {
                              setState(() => _visualizerStyle = style);
                              _tryReadSettingsProvider()
                                  ?.setNowPlayingVisualizerStyle(style.name);
                            },
                            isPlaying: effectivePlaying,
                            size: artSize,
                            artworkPath: liveSong.artworkPath,
                          ),
                        _NowPlayingStageMode.album => AnimatedScale(
                            key: const ValueKey('now_playing_album_stage'),
                            scale: player.isPlaying ? 1.0 : 0.93,
                            duration: const Duration(milliseconds: 350),
                            curve: Curves.easeOutCubic,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.midnightNavy.withValues(
                                      alpha: 0.85,
                                    ),
                                    blurRadius: 34,
                                    offset: const Offset(0, 18),
                                  ),
                                ],
                              ),
                              child: ArtworkImage(
                                imageUrl: liveSong.artworkPath,
                                size: artSize,
                                borderRadius: 18,
                              ),
                            ),
                          ),
                      },
                    );
                  },
                ),
                const SizedBox(height: 16),
                // Folder / Local Audio badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.oxfordBlue.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.chipBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.folder_outlined,
                        size: 14,
                        color: AppColors.accentBright,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Local Audio • ${liveSong.folderName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.accentSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (player.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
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
                      player.errorMessage!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                // Title + Artist + Favourite Heart
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            liveSong.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${liveSong.artist} • ${liveSong.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        await library.toggleFavourite(liveSong);
                        player.syncSongsFromLibrary(library.songs);
                      },
                      icon: Icon(
                        liveSong.isFavourite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 28,
                        color: liveSong.isFavourite
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Seek bar & timestamps
                Slider(
                  value: currentSeconds,
                  min: 0,
                  max: totalSeconds,
                  onChanged: (v) => setState(() => _dragSeconds = v),
                  onChangeEnd: (v) {
                    setState(() => _dragSeconds = null);
                    player.seekTo(Duration(seconds: v.round()));
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        DurationFormatter.format(
                          Duration(seconds: currentSeconds.round()),
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        DurationFormatter.format(player.duration),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Transport Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: player.toggleShuffle,
                      tooltip: 'Shuffle',
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: player.shuffleEnabled
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      onPressed: player.previous,
                      iconSize: 38,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    GestureDetector(
                      onTap: player.togglePlayPause,
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.textPrimary,
                        ),
                        child: Center(
                          child: player.isBuffering
                              ? const SizedBox(
                                  width: 26,
                                  height: 26,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.8,
                                    color: AppColors.midnightNavy,
                                  ),
                                )
                              : Icon(
                                  player.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 38,
                                  color: AppColors.midnightNavy,
                                ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: player.next,
                      iconSize: 38,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    IconButton(
                      onPressed: player.cycleRepeatMode,
                      tooltip: 'Repeat',
                      icon: Icon(
                        player.repeatMode == PlayerRepeatMode.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        color: player.repeatMode != PlayerRepeatMode.off
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Bottom Utility Bar (Playlist, Track Info, Queue)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          showPlaylistPickerSheet(context, liveSong),
                      tooltip: 'Add to playlist',
                      icon: const Icon(
                        Icons.playlist_add_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('open_dsp_studio_now_playing'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => DspStudioScreen.open(context),
                      tooltip: 'DesiBeats DSP Equalizer',
                      icon: Icon(
                        Icons.equalizer_rounded,
                        color: player.isCustomDspActive
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('open_nearby_party_now_playing'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => NearbyPartyScreen.open(context),
                      tooltip: 'Nearby Music Party',
                      icon: const Icon(
                        Icons.speaker_group_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('open_sleep_timer_now_playing'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showSleepTimerSheet(context),
                      tooltip: 'Smart Sleep Timer',
                      icon: Icon(
                        Icons.bedtime_rounded,
                        color: player.hasActiveSleepTimer
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showSongInfo(context, liveSong),
                      tooltip: 'Track details',
                      icon: const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showQueueSheet(context),
                      tooltip: 'Queue',
                      icon: const Icon(
                        Icons.queue_music_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StageModeChip extends StatelessWidget {
  const _StageModeChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppColors.steelAccent : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: selected
              ? Border.all(color: AppColors.accentBright.withValues(alpha: 0.65))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? AppColors.textPrimary : AppColors.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.accentSoft,
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
