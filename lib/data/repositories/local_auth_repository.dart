import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/config/app_config.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../services/local_storage_service.dart';

/// Isolated per-user local auth repository used when Firebase config files
/// are not yet attached to the build. Passwords are SHA-256 salted locally.
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository(this._storage) {
    _ensureDefaultAccount();
    _restoreSession();
  }

  final LocalStorageService _storage;
  final StreamController<AppUser?> _controller =
      StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  static const String _accountsKey = 'nocturne_local_accounts_v1';
  static const String _sessionUidKey = 'nocturne_local_session_uid_v1';

  static String uidForEmail(String email) {
    final normalized = email.trim().toLowerCase();
    return 'local_${sha256.convert(utf8.encode(normalized)).toString().substring(0, 16)}';
  }

  void _ensureDefaultAccount() {
    final normalized = AppConfig.defaultEmail.trim().toLowerCase();
    final accounts = _loadAccounts();
    if (accounts.containsKey(normalized)) return;

    final uid = uidForEmail(normalized);
    final user = AppUser(
      uid: uid,
      email: normalized,
      displayName: AppConfig.defaultDisplayName,
      createdAt: DateTime.now(),
    );
    accounts[normalized] = {
      ...user.toMap(),
      'passwordHash': _hashPassword(AppConfig.defaultPassword, normalized),
    };
    _saveAccounts(accounts);
  }

  void _restoreSession() {
    final uid = _storage.getString(_sessionUidKey);
    if (uid == null) return;
    final accounts = _loadAccounts();
    final match = accounts.values.where((a) => a['uid'] == uid).firstOrNull;
    if (match != null) {
      _currentUser = AppUser.fromMap(match);
    }
  }

  Map<String, Map<String, dynamic>> _loadAccounts() {
    final raw = _storage.getString(_accountsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (key, value) => MapEntry(key, Map<String, dynamic>.from(value as Map)),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveAccounts(Map<String, Map<String, dynamic>> accounts) =>
      _storage.setString(_accountsKey, jsonEncode(accounts));

  String _hashPassword(String password, String email) =>
      sha256.convert(utf8.encode('nocturne:$email:$password')).toString();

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
    final normalized = email.trim().toLowerCase();
    final accounts = _loadAccounts();
    final record = accounts[normalized];
    if (record == null) {
      throw const LocalAuthException('No account found for this email.');
    }
    if (record['passwordHash'] != _hashPassword(password, normalized)) {
      throw const LocalAuthException('Incorrect password. Please try again.');
    }
    final user = AppUser.fromMap(record);
    _currentUser = user;
    await _storage.setString(_sessionUidKey, user.uid);
    _controller.add(user);
    return user;
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final normalized = email.trim().toLowerCase();
    final accounts = _loadAccounts();
    if (accounts.containsKey(normalized)) {
      throw const LocalAuthException(
        'An account already exists with this email.',
      );
    }
    final uid = uidForEmail(normalized);
    final user = AppUser(
      uid: uid,
      email: normalized,
      displayName: displayName.trim(),
      createdAt: DateTime.now(),
    );
    accounts[normalized] = {
      ...user.toMap(),
      'passwordHash': _hashPassword(password, normalized),
    };
    await _saveAccounts(accounts);
    _currentUser = user;
    await _storage.setString(_sessionUidKey, user.uid);
    _controller.add(user);
    return user;
  }

  @override
  Future<void> signOut() async {
    _currentUser = null;
    await _storage.remove(_sessionUidKey);
    _controller.add(null);
  }

  @override
  Future<void> updateDisplayName(String displayName) async {
    final current = _currentUser;
    if (current == null) return;
    final accounts = _loadAccounts();
    final key = current.email.toLowerCase();
    final existing = accounts[key];
    if (existing != null) {
      existing['displayName'] = displayName.trim();
      await _saveAccounts(accounts);
    }
    _currentUser = AppUser(
      uid: current.uid,
      email: current.email,
      displayName: displayName.trim(),
      createdAt: current.createdAt,
    );
    _controller.add(_currentUser);
  }
}

class LocalAuthException implements Exception {
  const LocalAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}
