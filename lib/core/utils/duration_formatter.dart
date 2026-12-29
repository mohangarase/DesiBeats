/// Formats playback durations (`mm:ss` / `hh:mm:ss`) and parses YouTube ISO-8601 durations.
class DurationFormatter {
  DurationFormatter._();

  static String format(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 864000);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  /// Parses YouTube Data API v3 ISO-8601 duration strings like `PT3M42S` or `PT1H02M05S`.
  static Duration parseIso8601(String? iso) {
    if (iso == null || iso.isEmpty) return Duration.zero;
    final regex = RegExp(
      r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$',
      caseSensitive: false,
    );
    final match = regex.firstMatch(iso.trim());
    if (match == null) return Duration.zero;

    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    return Duration(hours: hours, minutes: minutes, seconds: seconds);
  }
}
