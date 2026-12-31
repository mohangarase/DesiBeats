class AppSettings {
  const AppSettings({
    this.autoplayQueue = true,
    this.gaplessTransition = true,
    this.normalizeAudioLevel = false,
    this.filterShortClips = true,
    this.crossfadeDurationSeconds = 0,
    this.autoResumePlayback = true,
    this.showVisualizerInNowPlaying = false,
    this.nowPlayingVisualizerStyle = 'circularHalo',
    this.nowPlayingStageMode = 'album',
    this.funnyVisualScene = 'randomMix',
  });

  final bool autoplayQueue;
  final bool gaplessTransition;
  final bool normalizeAudioLevel;
  final bool filterShortClips;
  final int crossfadeDurationSeconds;
  final bool autoResumePlayback;
  final bool showVisualizerInNowPlaying;
  final String nowPlayingVisualizerStyle;
  final String nowPlayingStageMode;
  final String funnyVisualScene;

  AppSettings copyWith({
    bool? autoplayQueue,
    bool? gaplessTransition,
    bool? normalizeAudioLevel,
    bool? filterShortClips,
    int? crossfadeDurationSeconds,
    bool? autoResumePlayback,
    bool? showVisualizerInNowPlaying,
    String? nowPlayingVisualizerStyle,
    String? nowPlayingStageMode,
    String? funnyVisualScene,
  }) {
    return AppSettings(
      autoplayQueue: autoplayQueue ?? this.autoplayQueue,
      gaplessTransition: gaplessTransition ?? this.gaplessTransition,
      normalizeAudioLevel: normalizeAudioLevel ?? this.normalizeAudioLevel,
      filterShortClips: filterShortClips ?? this.filterShortClips,
      crossfadeDurationSeconds:
          crossfadeDurationSeconds ?? this.crossfadeDurationSeconds,
      autoResumePlayback: autoResumePlayback ?? this.autoResumePlayback,
      showVisualizerInNowPlaying:
          showVisualizerInNowPlaying ?? this.showVisualizerInNowPlaying,
      nowPlayingVisualizerStyle:
          nowPlayingVisualizerStyle ?? this.nowPlayingVisualizerStyle,
      nowPlayingStageMode: nowPlayingStageMode ?? this.nowPlayingStageMode,
      funnyVisualScene: funnyVisualScene ?? this.funnyVisualScene,
    );
  }

  Map<String, dynamic> toMap() => {
        'autoplayQueue': autoplayQueue,
        'gaplessTransition': gaplessTransition,
        'normalizeAudioLevel': normalizeAudioLevel,
        'filterShortClips': filterShortClips,
        'crossfadeDurationSeconds': crossfadeDurationSeconds,
        'autoResumePlayback': autoResumePlayback,
        'showVisualizerInNowPlaying': showVisualizerInNowPlaying,
        'nowPlayingVisualizerStyle': nowPlayingVisualizerStyle,
        'nowPlayingStageMode': nowPlayingStageMode,
        'funnyVisualScene': funnyVisualScene,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    final legacyViz = map['showVisualizerInNowPlaying'] as bool? ?? false;
    final rawStage = map['nowPlayingStageMode'] as String?;
    final stageMode = rawStage == 'album' ||
            rawStage == 'visualizer' ||
            rawStage == 'funny'
        ? rawStage!
        : (legacyViz ? 'visualizer' : 'album');
    return AppSettings(
      autoplayQueue: map['autoplayQueue'] as bool? ?? true,
      gaplessTransition: map['gaplessTransition'] as bool? ?? true,
      normalizeAudioLevel: map['normalizeAudioLevel'] as bool? ?? false,
      filterShortClips: map['filterShortClips'] as bool? ?? true,
      crossfadeDurationSeconds:
          ((map['crossfadeDurationSeconds'] as num?)?.toInt() ?? 0).clamp(0, 12),
      autoResumePlayback: map['autoResumePlayback'] as bool? ?? true,
      showVisualizerInNowPlaying: stageMode == 'visualizer',
      nowPlayingVisualizerStyle:
          map['nowPlayingVisualizerStyle'] as String? ?? 'circularHalo',
      nowPlayingStageMode: stageMode,
      funnyVisualScene: map['funnyVisualScene'] as String? ?? 'randomMix',
    );
  }
}
