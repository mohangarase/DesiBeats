class Song {
  const Song({
    required this.id,
    required this.userId,
    required this.youtubeVideoId,
    required this.sourceUrl,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.durationSeconds,
    required this.addedAt,
    this.isFavourite = false,
  });

  /// Document ID (uses [youtubeVideoId] inside `users/{uid}/songs` for natural uniqueness).
  final String id;
  final String userId;
  final String youtubeVideoId;
  final String sourceUrl;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int durationSeconds;
  final DateTime addedAt;
  final bool isFavourite;

  Duration get duration => Duration(seconds: durationSeconds);

  Song copyWith({
    String? id,
    String? userId,
    String? youtubeVideoId,
    String? sourceUrl,
    String? title,
    String? artist,
    String? thumbnailUrl,
    int? durationSeconds,
    DateTime? addedAt,
    bool? isFavourite,
  }) {
    return Song(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      youtubeVideoId: youtubeVideoId ?? this.youtubeVideoId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      addedAt: addedAt ?? this.addedAt,
      isFavourite: isFavourite ?? this.isFavourite,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'youtubeVideoId': youtubeVideoId,
        'sourceUrl': sourceUrl,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'durationSeconds': durationSeconds,
        'addedAt': addedAt.millisecondsSinceEpoch,
        'isFavourite': isFavourite,
      };

  factory Song.fromMap(Map<String, dynamic> map, {String? docId}) => Song(
        id: docId ?? (map['id'] as String? ?? ''),
        userId: map['userId'] as String? ?? '',
        youtubeVideoId: map['youtubeVideoId'] as String? ?? '',
        sourceUrl: map['sourceUrl'] as String? ?? '',
        title: map['title'] as String? ?? 'Untitled Track',
        artist: map['artist'] as String? ?? 'Unknown Artist',
        thumbnailUrl: map['thumbnailUrl'] as String? ?? '',
        durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
        addedAt: map['addedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (map['addedAt'] as num).toInt(),
              )
            : DateTime.now(),
        isFavourite: map['isFavourite'] as bool? ?? false,
      );
}
