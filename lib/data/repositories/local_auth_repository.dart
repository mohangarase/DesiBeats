import 'dart:async';

import '../../core/config/app_config.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../services/local_storage_service.dart';

/// Device-local listener profile repository (no login gate required).
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository(this._storage) {
    _loadOrCreateProfile();
  }

  final LocalStorageService _storage;
  final StreamController<AppUser?> _controller =
      StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  static const String _profileNameKey = 'nocturne_local_profile_name_v1';
  static const String _deviceUid = 'device_local_user';

  void _loadOrCreateProfile() {
    final savedName = _storage.getString(_profileNameKey)?.trim();
    _currentUser = AppUser(
      uid: _deviceUid,
      email: 'Offline Local Library',
      displayName: (savedName != null && savedName.isNotEmpty)
          ? savedName
          : AppConfig.defaultDisplayName,
      createdAt: DateTime.now(),
    );
  }

  @override
  AppUser? get currentUser => _currentUser;

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    _loadOrCreateProfile();
    _controller.add(_currentUser);
    return _currentUser!;
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    await updateDisplayName(displayName);
    return _currentUser!;
  }

  @override
  Future<void> signOut() async {
    // No login gate; keep local profile active.
  }

  @override
  Future<void> updateDisplayName(String displayName) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return;
    await _storage.setString(_profileNameKey, trimmed);
    final current = _currentUser;
    _currentUser = AppUser(
      uid: current?.uid ?? _deviceUid,
      email: current?.email ?? 'Offline Local Library',
      displayName: trimmed,
      createdAt: current?.createdAt ?? DateTime.now(),
    );
    _controller.add(_currentUser);
  }

  @override
  Future<void> deleteAccount() async {
    await _storage.remove(_profileNameKey);
    _loadOrCreateProfile();
    _controller.add(_currentUser);
  }
}

class LocalAuthException implements Exception {
  const LocalAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}
