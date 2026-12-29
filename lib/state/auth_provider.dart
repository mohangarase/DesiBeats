import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/foundation.dart';

import '../core/config/firebase_bootstrap.dart';
import '../data/repositories/local_auth_repository.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/auth_repository.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._repository) {
    _user = _repository.currentUser;
    _subscription = _repository.authStateChanges().listen((user) {
      _user = user;
      _initialized = true;
      notifyListeners();
    });
  }

  final AuthRepository _repository;
  StreamSubscription<AppUser?>? _subscription;

  AppUser? _user;
  bool _initialized = false;
  bool _isLoading = false;
  String? _errorMessage;

  AppUser? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get isInitialized => _initialized;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isCloudAuth => FirebaseBootstrap.isFirebaseAvailable;

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    _setLoading(true);
    try {
      _user = await _repository.signIn(email: email, password: password);
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = _friendlyAuthError(e);
      return false;
    } finally {
      _setLoading(false);
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    _setLoading(true);
    try {
      _user = await _repository.signUp(
        email: email,
        password: password,
        displayName: displayName,
      );
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = _friendlyAuthError(e);
      return false;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> updateDisplayName(String displayName) async {
    _setLoading(true);
    try {
      await _repository.updateDisplayName(displayName);
      _user = _repository.currentUser;
      _errorMessage = null;
    } catch (e) {
      _errorMessage = _friendlyAuthError(e);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> signOut() async {
    _setLoading(true);
    try {
      await _repository.signOut();
      _user = null;
      _errorMessage = null;
    } finally {
      _setLoading(false);
    }
  }

  Future<bool> deleteAccount() async {
    _setLoading(true);
    try {
      await _repository.deleteAccount();
      _user = null;
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = _friendlyAuthError(e);
      return false;
    } finally {
      _setLoading(false);
    }
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  String _friendlyAuthError(Object error) {
    if (error is LocalAuthException) return error.message;
    if (error is fb.FirebaseAuthException) {
      switch (error.code) {
        case 'user-not-found':
        case 'invalid-credential':
          return 'Invalid email or password.';
        case 'wrong-password':
          return 'Incorrect password.';
        case 'email-already-in-use':
          return 'An account already exists with this email.';
        case 'weak-password':
          return 'Choose a stronger password (at least 6 characters).';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'requires-recent-login':
          return 'Please sign out and sign back in before deleting your account.';
        case 'network-request-failed':
          return 'Network error. Check your connection and try again.';
        default:
          return error.message ?? 'Authentication failed.';
      }
    }
    return error.toString();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
