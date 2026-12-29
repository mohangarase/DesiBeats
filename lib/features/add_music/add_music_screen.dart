import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/demo_tracks.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/duration_formatter.dart';
import '../../core/utils/validators.dart';
import '../../core/utils/youtube_url_parser.dart';
import '../../core/widgets/artwork_image.dart';
import '../../core/widgets/primary_pill_button.dart';
import '../../core/widgets/song_tile.dart';
import '../../core/widgets/track_options_sheet.dart';
import '../../data/services/youtube_metadata_service.dart';
import '../../state/library_provider.dart';
import '../../state/player_provider.dart';
import '../../state/settings_provider.dart';

class AddMusicScreen extends StatefulWidget {
  const AddMusicScreen({super.key});

  @override
  State<AddMusicScreen> createState() => _AddMusicScreenState();
}

class _AddMusicScreenState extends State<AddMusicScreen> {
  final _urlController = TextEditingController();
  final Set<String> _selectedPlaylistIds = {};

  FetchedYouTubeMetadata? _preview;
  bool _isFetching = false;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty')),
        );
      }
      return;
    }
    _urlController.text = text;
    await _fetchMetadata();
  }

  Future<void> _fetchMetadata() async {
    FocusScope.of(context).unfocus();
    final raw = _urlController.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _error = 'Paste a YouTube or YouTube Music link first.';
        _preview = null;
      });
      return;
    }

    setState(() {
      _isFetching = true;
      _error = null;
      _preview = null;
    });

    try {
      final apiKey = context.read<SettingsProvider>().effectiveYoutubeApiKey;
      final meta = await context.read<LibraryProvider>().fetchMetadata(
            raw,
            customApiKey: apiKey,
          );
      if (mounted) {
        setState(() => _preview = meta);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _isFetching = false);
      }
    }
  }

  Future<void> _saveTrack({bool playImmediately = false}) async {
    final meta = _preview;
    if (meta == null) return;

    final library = context.read<LibraryProvider>();
    if (library.isDuplicateVideoId(meta.videoId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Duplicate detected: this song is already in your library.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final saved = await library.addTrackFromMetadata(
        meta,
        playlistIds: _selectedPlaylistIds.toList(),
      );
      if (!mounted) return;
      final player = context.read<PlayerProvider>();
      if (playImmediately) {
        await player.playSong(saved, queue: [saved, ...library.songs]);
      }
      setState(() {
        _urlController.clear();
        _preview = null;
        _selectedPlaylistIds.clear();
        _error = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added "${saved.title}" to your library')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _createPlaylistInline() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Playlist'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            validator: Validators.playlistName,
            decoration: const InputDecoration(hintText: 'Chill Midnight Mix'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                Navigator.of(ctx).pop(controller.text.trim());
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (name != null && mounted) {
      final created = await context.read<LibraryProvider>().createPlaylist(
            name: name,
          );
      setState(() => _selectedPlaylistIds.add(created.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider>();
    final typedId = YouTubeUrlParser.extractVideoId(_urlController.text);
    final isDuplicateTyped =
        typedId != null && library.isDuplicateVideoId(typedId);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Text(
            'Add Music',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Paste any YouTube or YouTube Music URL to fetch track metadata and save it to your private audio library.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),

          // URL Input Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.backgroundDarkGrey,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.chipBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _urlController,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _fetchMetadata(),
                  decoration: InputDecoration(
                    labelText: 'YouTube Music URL',
                    hintText: 'https://music.youtube.com/watch?v=...',
                    prefixIcon: const Icon(Icons.link_rounded),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_urlController.text.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear',
                            onPressed: () {
                              _urlController.clear();
                              setState(() {
                                _preview = null;
                                _error = null;
                              });
                            },
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                        IconButton(
                          tooltip: 'Paste from clipboard',
                          onPressed: _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste_rounded, size: 19),
                        ),
                      ],
                    ),
                  ),
                ),
                if (isDuplicateTyped) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: AppColors.warning,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This track is already in your personal library.',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                PrimaryPillButton(
                  label: 'Fetch Song Metadata',
                  icon: Icons.auto_awesome_rounded,
                  isLoading: _isFetching,
                  fullWidth: true,
                  onPressed: _fetchMetadata,
                ),
                const SizedBox(height: 14),
                Text(
                  'Quick Demo Links',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: DemoTracks.presets.map((preset) {
                    return ActionChip(
                      avatar: const Icon(
                        Icons.music_note_rounded,
                        size: 15,
                        color: AppColors.accentSoft,
                      ),
                      label: Text(preset.label),
                      backgroundColor: AppColors.oxfordBlue,
                      side: const BorderSide(color: AppColors.chipBorder),
                      onPressed: () {
                        _urlController.text = preset.url;
                        _fetchMetadata();
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          // Preview Card when metadata fetched
          if (_preview != null) ...[
            const SizedBox(height: 18),
            _MetadataPreviewCard(
              meta: _preview!,
              isDuplicate: library.isDuplicateVideoId(_preview!.videoId),
              playlists: library.playlists,
              selectedPlaylistIds: _selectedPlaylistIds,
              isSaving: _isSaving,
              onTogglePlaylist: (id) {
                setState(() {
                  if (_selectedPlaylistIds.contains(id)) {
                    _selectedPlaylistIds.remove(id);
                  } else {
                    _selectedPlaylistIds.add(id);
                  }
                });
              },
              onCreatePlaylist: _createPlaylistInline,
              onSave: () => _saveTrack(playImmediately: false),
              onSaveAndPlay: () => _saveTrack(playImmediately: true),
            ),
          ],

          // Recently Added Tracks with quick delete
          if (library.songs.isNotEmpty) ...[
            const SizedBox(height: 26),
            Text(
              'Recently added tracks (${library.songs.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            ...library.songs.take(8).map(
              (song) => SongTile(
                song: song,
                isActive: player.currentSong?.id == song.id,
                isPlaying: player.isPlaying,
                onTap: () => player.playSong(song, queue: library.songs),
                onToggleFavourite: () async {
                  await library.toggleFavourite(song);
                  player.syncSongsFromLibrary(library.songs);
                },
                onMoreTap: () => showTrackOptionsSheet(context, song),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetadataPreviewCard extends StatelessWidget {
  const _MetadataPreviewCard({
    required this.meta,
    required this.isDuplicate,
    required this.playlists,
    required this.selectedPlaylistIds,
    required this.isSaving,
    required this.onTogglePlaylist,
    required this.onCreatePlaylist,
    required this.onSave,
    required this.onSaveAndPlay,
  });

  final FetchedYouTubeMetadata meta;
  final bool isDuplicate;
  final List playlists;
  final Set<String> selectedPlaylistIds;
  final bool isSaving;
  final ValueChanged<String> onTogglePlaylist;
  final VoidCallback onCreatePlaylist;
  final VoidCallback onSave;
  final VoidCallback onSaveAndPlay;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.oxfordBlue, AppColors.midnightNavy],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.steelBlue),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ArtworkImage(
                imageUrl: meta.thumbnailUrl,
                size: 76,
                borderRadius: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.accentSoft,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (meta.durationSeconds > 0)
                          _Badge(
                            label: DurationFormatter.format(
                              Duration(seconds: meta.durationSeconds),
                            ),
                          ),
                        _Badge(label: meta.sourceLabel),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Add to playlists (optional)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              TextButton.icon(
                onPressed: onCreatePlaylist,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New Playlist'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accentSoft,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (playlists.isEmpty)
            Text(
              'No playlists yet — create one or save directly to your library.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: playlists.map<Widget>((playlist) {
                final selected = selectedPlaylistIds.contains(playlist.id);
                return FilterChip(
                  selected: selected,
                  label: Text(playlist.name),
                  selectedColor: AppColors.steelAccent,
                  backgroundColor: AppColors.midnightNavy,
                  checkmarkColor: AppColors.textPrimary,
                  side: BorderSide(
                    color: selected
                        ? AppColors.accentBright
                        : AppColors.chipBorder,
                  ),
                  onSelected: (_) => onTogglePlaylist(playlist.id),
                );
              }).toList(),
            ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                  ),
                  onPressed: isDuplicate || isSaving ? null : onSave,
                  child: Text(
                    isDuplicate ? 'Already Saved' : 'Save Only',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PrimaryPillButton(
                  label: isDuplicate ? 'Duplicate' : 'Add & Play',
                  icon: Icons.play_arrow_rounded,
                  isLoading: isSaving,
                  onPressed: isDuplicate ? null : onSaveAndPlay,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.midnightNavy,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.chipBorder),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: AppColors.textSecondary,
          fontSize: 10.5,
        ),
      ),
    );
  }
}
