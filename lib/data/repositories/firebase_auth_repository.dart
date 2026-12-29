import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({
    fb.FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  })  : _auth = auth ?? fb.FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final fb.FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  AppUser? _mapUser(fb.User? user) {
    if (user == null) return null;
    final displayName = (user.displayName ?? '').trim();
    return AppUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: displayName.isNotEmpty
          ? displayName
          : (user.email?.split('@').first ?? 'Listener'),
      createdAt: user.metadata.creationTime,
    );
  }

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.authStateChanges().map(_mapUser);

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = _mapUser(cred.user);
    if (user == null) {
      throw StateError('Authentication succeeded without a user record.');
    }
    return user;
  }

  @override
  Future<AppUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final fbUser = cred.user;
    if (fbUser == null) {
      throw StateError('Account creation failed.');
    }
    await fbUser.updateDisplayName(displayName.trim());
    final appUser = AppUser(
      uid: fbUser.uid,
      email: email.trim(),
      displayName: displayName.trim(),
      createdAt: DateTime.now(),
    );
    await _firestore
        .collection('users')
        .doc(fbUser.uid)
        .set(appUser.toMap(), SetOptions(merge: true));
    return appUser;
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<void> updateDisplayName(String displayName) async {
    final fbUser = _auth.currentUser;
    if (fbUser == null) return;
    final trimmed = displayName.trim();
    await fbUser.updateDisplayName(trimmed);
    await _firestore
        .collection('users')
        .doc(fbUser.uid)
        .set({'displayName': trimmed}, SetOptions(merge: true));
  }

  @override
  Future<void> deleteAccount() async {
    final fbUser = _auth.currentUser;
    if (fbUser == null) return;
    await _firestore.collection('users').doc(fbUser.uid).delete();
    await fbUser.delete();
  }
}
