class AppSettings {
  const AppSettings({
    this.autoplayQueue = true,
    this.gaplessTransition = true,
    this.normalizeAudioLevel = false,
    this.filterShortClips = true,
  });

  final bool autoplayQueue;
  final bool gaplessTransition;
  final bool normalizeAudioLevel;
  final bool filterShortClips;

  AppSettings copyWith({
    bool? autoplayQueue,
    bool? gaplessTransition,
    bool? normalizeAudioLevel,
    bool? filterShortClips,
  }) {
    return AppSettings(
      autoplayQueue: autoplayQueue ?? this.autoplayQueue,
      gaplessTransition: gaplessTransition ?? this.gaplessTransition,
      normalizeAudioLevel: normalizeAudioLevel ?? this.normalizeAudioLevel,
      filterShortClips: filterShortClips ?? this.filterShortClips,
    );
  }

  Map<String, dynamic> toMap() => {
        'autoplayQueue': autoplayQueue,
        'gaplessTransition': gaplessTransition,
        'normalizeAudioLevel': normalizeAudioLevel,
        'filterShortClips': filterShortClips,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) => AppSettings(
        autoplayQueue: map['autoplayQueue'] as bool? ?? true,
        gaplessTransition: map['gaplessTransition'] as bool? ?? true,
        normalizeAudioLevel: map['normalizeAudioLevel'] as bool? ?? false,
        filterShortClips: map['filterShortClips'] as bool? ?? true,
      );
}
