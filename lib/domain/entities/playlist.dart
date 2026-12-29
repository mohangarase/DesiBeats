class Playlist {
  const Playlist({
    required this.id,
    required this.userId,
    required this.name,
    required this.songIds,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.coverImageUrl,
  });

  final String id;
  final String userId;
  final String name;
  final String description;
  final List<String> songIds;
  final String? coverImageUrl;
  final DateTime createdAt;
  final DateTime updatedAt;

  Playlist copyWith({
    String? id,
    String? userId,
    String? name,
    String? description,
    List<String>? songIds,
    String? coverImageUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Playlist(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      description: description ?? this.description,
      songIds: songIds ?? this.songIds,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'name': name,
        'description': description,
        'songIds': songIds,
        'coverImageUrl': coverImageUrl,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory Playlist.fromMap(Map<String, dynamic> map, {String? docId}) =>
      Playlist(
        id: docId ?? (map['id'] as String? ?? ''),
        userId: map['userId'] as String? ?? '',
        name: map['name'] as String? ?? 'Untitled Playlist',
        description: map['description'] as String? ?? '',
        songIds: List<String>.from(map['songIds'] ?? const <String>[]),
        coverImageUrl: map['coverImageUrl'] as String?,
        createdAt: map['createdAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (map['createdAt'] as num).toInt(),
              )
            : DateTime.now(),
        updatedAt: map['updatedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (map['updatedAt'] as num).toInt(),
              )
            : DateTime.now(),
      );
}
