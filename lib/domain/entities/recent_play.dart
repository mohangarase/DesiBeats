class RecentPlay {
  const RecentPlay({
    required this.songId,
    required this.playedAt,
  });

  final String songId;
  final DateTime playedAt;

  Map<String, dynamic> toMap() => {
        'songId': songId,
        'playedAt': playedAt.millisecondsSinceEpoch,
      };

  factory RecentPlay.fromMap(Map<String, dynamic> map) => RecentPlay(
        songId: map['songId'] as String? ?? '',
        playedAt: map['playedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (map['playedAt'] as num).toInt(),
              )
            : DateTime.now(),
      );
}
