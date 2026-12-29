class AppSettings {
  const AppSettings({
    this.autoplayQueue = true,
    this.gaplessTransition = true,
    this.normalizeAudioLevel = false,
    this.dataSaverThumbnails = false,
    this.customYoutubeApiKey = '',
  });

  final bool autoplayQueue;
  final bool gaplessTransition;
  final bool normalizeAudioLevel;
  final bool dataSaverThumbnails;
  final String customYoutubeApiKey;

  AppSettings copyWith({
    bool? autoplayQueue,
    bool? gaplessTransition,
    bool? normalizeAudioLevel,
    bool? dataSaverThumbnails,
    String? customYoutubeApiKey,
  }) {
    return AppSettings(
      autoplayQueue: autoplayQueue ?? this.autoplayQueue,
      gaplessTransition: gaplessTransition ?? this.gaplessTransition,
      normalizeAudioLevel: normalizeAudioLevel ?? this.normalizeAudioLevel,
      dataSaverThumbnails: dataSaverThumbnails ?? this.dataSaverThumbnails,
      customYoutubeApiKey: customYoutubeApiKey ?? this.customYoutubeApiKey,
    );
  }

  Map<String, dynamic> toMap() => {
        'autoplayQueue': autoplayQueue,
        'gaplessTransition': gaplessTransition,
        'normalizeAudioLevel': normalizeAudioLevel,
        'dataSaverThumbnails': dataSaverThumbnails,
        'customYoutubeApiKey': customYoutubeApiKey,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) => AppSettings(
        autoplayQueue: map['autoplayQueue'] as bool? ?? true,
        gaplessTransition: map['gaplessTransition'] as bool? ?? true,
        normalizeAudioLevel: map['normalizeAudioLevel'] as bool? ?? false,
        dataSaverThumbnails: map['dataSaverThumbnails'] as bool? ?? false,
        customYoutubeApiKey: map['customYoutubeApiKey'] as String? ?? '',
      );
}
