import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/entities/song.dart';

class LocalAudioService {
  LocalAudioService({
    this._hasPermissionOverride,
    this._requestPermissionOverride,
    this._scanOverride,
  });

  static const MethodChannel _channel = MethodChannel(
    'com.velour.music/local_audio',
  );

  final Future<bool> Function()? _hasPermissionOverride;
  final Future<bool> Function()? _requestPermissionOverride;
  final Future<List<Song>> Function(String userId, int minDurationMs)?
      _scanOverride;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> hasPermission() async {
    if (_hasPermissionOverride != null) return _hasPermissionOverride();
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (_requestPermissionOverride != null) return _requestPermissionOverride();
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAppSettings() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }

  Future<List<Song>> scanDeviceSongs({
    required String userId,
    int minDurationMs = 5000,
  }) async {
    if (_scanOverride != null) {
      return _scanOverride(userId, minDurationMs);
    }
    if (!_isAndroid) return const [];

    final rawList = await _channel.invokeMethod<List<dynamic>>(
      'scanAudioFiles',
      {'minDurationMs': minDurationMs},
    );
    if (rawList == null) return const [];

    return rawList.map((entry) {
      final map = Map<String, dynamic>.from(entry as Map);
      final durationMs = (map['durationMs'] as num?)?.toInt() ?? 0;
      final dateAddedMs = (map['dateAddedMs'] as num?)?.toInt();
      return Song(
        id: map['id']?.toString() ?? '',
        userId: userId,
        contentUri: map['contentUri']?.toString() ?? '',
        filePath: map['filePath']?.toString() ?? '',
        title: map['title']?.toString() ?? 'Unknown Track',
        artist: map['artist']?.toString() ?? 'Unknown Artist',
        album: map['album']?.toString() ?? 'Local Music',
        folderPath: map['folderPath']?.toString() ?? 'internal_storage',
        folderName: map['folderName']?.toString() ?? 'Internal Storage',
        artworkPath: map['artworkPath'] as String?,
        durationSeconds: (durationMs / 1000).round(),
        addedAt: dateAddedMs != null && dateAddedMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(dateAddedMs)
            : DateTime.now(),
      );
    }).where((s) => s.id.isNotEmpty && s.playbackUri.isNotEmpty).toList();
  }
}
