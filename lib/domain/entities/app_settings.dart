class AppSettings {
  const AppSettings({
    this.autoplayQueue = true,
    this.gaplessTransition = true,
    this.normalizeAudioLevel = false,
    this.filterShortClips = true,
    this.crossfadeDurationSeconds = 0,
    this.autoResumePlayback = true,
  });

  final bool autoplayQueue;
  final bool gaplessTransition;
  final bool normalizeAudioLevel;
  final bool filterShortClips;
  final int crossfadeDurationSeconds;
  final bool autoResumePlayback;

  AppSettings copyWith({
    bool? autoplayQueue,
    bool? gaplessTransition,
    bool? normalizeAudioLevel,
    bool? filterShortClips,
    int? crossfadeDurationSeconds,
    bool? autoResumePlayback,
  }) {
    return AppSettings(
      autoplayQueue: autoplayQueue ?? this.autoplayQueue,
      gaplessTransition: gaplessTransition ?? this.gaplessTransition,
      normalizeAudioLevel: normalizeAudioLevel ?? this.normalizeAudioLevel,
      filterShortClips: filterShortClips ?? this.filterShortClips,
      crossfadeDurationSeconds:
          crossfadeDurationSeconds ?? this.crossfadeDurationSeconds,
      autoResumePlayback: autoResumePlayback ?? this.autoResumePlayback,
    );
  }

  Map<String, dynamic> toMap() => {
        'autoplayQueue': autoplayQueue,
        'gaplessTransition': gaplessTransition,
        'normalizeAudioLevel': normalizeAudioLevel,
        'filterShortClips': filterShortClips,
        'crossfadeDurationSeconds': crossfadeDurationSeconds,
        'autoResumePlayback': autoResumePlayback,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) => AppSettings(
        autoplayQueue: map['autoplayQueue'] as bool? ?? true,
        gaplessTransition: map['gaplessTransition'] as bool? ?? true,
        normalizeAudioLevel: map['normalizeAudioLevel'] as bool? ?? false,
        filterShortClips: map['filterShortClips'] as bool? ?? true,
        crossfadeDurationSeconds:
            ((map['crossfadeDurationSeconds'] as num?)?.toInt() ?? 0)
                .clamp(0, 12),
        autoResumePlayback: map['autoResumePlayback'] as bool? ?? true,
      );
}
