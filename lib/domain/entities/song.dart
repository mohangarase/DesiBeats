class Song {
  const Song({
    required this.id,
    required this.userId,
    required this.contentUri,
    required this.filePath,
    required this.title,
    required this.artist,
    required this.album,
    required this.folderPath,
    required this.folderName,
    required this.durationSeconds,
    required this.addedAt,
    this.artworkPath,
    this.isFavourite = false,
  });

  final String id;
  final String userId;
  final String contentUri;
  final String filePath;
  final String title;
  final String artist;
  final String album;
  final String folderPath;
  final String folderName;
  final String? artworkPath;
  final int durationSeconds;
  final DateTime addedAt;
  final bool isFavourite;

  Duration get duration => Duration(seconds: durationSeconds);

  /// Best URI for [just_audio] playback (`content://` on Android MediaStore, or `file://`).
  String get playbackUri {
    if (contentUri.isNotEmpty) return contentUri;
    if (filePath.isEmpty) return '';
    if (filePath.startsWith('file://')) return filePath;
    return Uri.file(filePath).toString();
  }

  Song copyWith({
    String? id,
    String? userId,
    String? contentUri,
    String? filePath,
    String? title,
    String? artist,
    String? album,
    String? folderPath,
    String? folderName,
    String? artworkPath,
    int? durationSeconds,
    DateTime? addedAt,
    bool? isFavourite,
  }) {
    return Song(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      contentUri: contentUri ?? this.contentUri,
      filePath: filePath ?? this.filePath,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      folderPath: folderPath ?? this.folderPath,
      folderName: folderName ?? this.folderName,
      artworkPath: artworkPath ?? this.artworkPath,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      addedAt: addedAt ?? this.addedAt,
      isFavourite: isFavourite ?? this.isFavourite,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'contentUri': contentUri,
        'filePath': filePath,
        'title': title,
        'artist': artist,
        'album': album,
        'folderPath': folderPath,
        'folderName': folderName,
        'artworkPath': artworkPath,
        'durationSeconds': durationSeconds,
        'addedAt': addedAt.millisecondsSinceEpoch,
        'isFavourite': isFavourite,
      };

  factory Song.fromMap(Map<String, dynamic> map, {String? docId}) => Song(
        id: docId ?? (map['id'] as String? ?? ''),
        userId: map['userId'] as String? ?? '',
        contentUri: map['contentUri'] as String? ?? '',
        filePath: map['filePath'] as String? ?? '',
        title: map['title'] as String? ?? 'Unknown Track',
        artist: map['artist'] as String? ?? 'Unknown Artist',
        album: map['album'] as String? ?? 'Local Music',
        folderPath: map['folderPath'] as String? ?? 'internal_storage',
        folderName: map['folderName'] as String? ?? 'Internal Storage',
        artworkPath: map['artworkPath'] as String?,
        durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
        addedAt: map['addedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (map['addedAt'] as num).toInt(),
              )
            : DateTime.now(),
        isFavourite: map['isFavourite'] as bool? ?? false,
      );
}
