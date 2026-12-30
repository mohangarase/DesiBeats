import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/entities/party_sync_models.dart';

/// Handles Private Session PIN/password hashing, QR session payload tokens,
/// expiration checks, and unauthorized join attempt validation.
class PartySecurityManager {
  SessionSecurityConfig _config = const SessionSecurityConfig();
  String _activeSessionToken = '';

  SessionSecurityConfig get config => _config;
  String get activeSessionToken => _activeSessionToken;

  static String hashPin(String rawPin, String sessionId) {
    final normalized = rawPin.trim();
    if (normalized.isEmpty) return '';
    final bytes = utf8.encode('desibeats:$sessionId:$normalized');
    return sha256.convert(bytes).toString();
  }

  void configureSession({
    required String sessionId,
    bool isPrivate = false,
    String? rawPin,
    bool requireHostApproval = true,
    Duration ttl = const Duration(hours: 4),
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final pinHash = (isPrivate && rawPin != null && rawPin.trim().isNotEmpty)
        ? hashPin(rawPin, sessionId)
        : '';
    _config = SessionSecurityConfig(
      isPrivate: isPrivate && pinHash.isNotEmpty,
      pinHash: pinHash,
      requireHostApproval: requireHostApproval,
      expiresAtEpochMs: nowMs + ttl.inMilliseconds,
    );
    _activeSessionToken = sha256
        .convert(utf8.encode('qr:$sessionId:$nowMs:${pinHash.isNotEmpty}'))
        .toString()
        .substring(0, 16);
  }

  void reset() {
    _config = const SessionSecurityConfig();
    _activeSessionToken = '';
  }

  SessionQrPayload generateQrPayload({
    required String sessionId,
    required String hostDeviceId,
    required String hostName,
    Duration validFor = const Duration(hours: 2),
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_activeSessionToken.isEmpty) {
      _activeSessionToken = sha256
          .convert(utf8.encode('qr:$sessionId:$nowMs'))
          .toString()
          .substring(0, 16);
    }
    final expMs = _config.expiresAtEpochMs != null
        ? (_config.expiresAtEpochMs! < nowMs + validFor.inMilliseconds
            ? _config.expiresAtEpochMs!
            : nowMs + validFor.inMilliseconds)
        : nowMs + validFor.inMilliseconds;

    return SessionQrPayload(
      sessionId: sessionId,
      hostDeviceId: hostDeviceId,
      hostName: hostName,
      isPrivate: _config.isPrivate,
      token: _activeSessionToken,
      issuedAtEpochMs: nowMs,
      expiresAtEpochMs: expMs,
    );
  }

  SecurityValidationResult validateIncomingJoin({
    required String activeSessionId,
    required bool sessionActive,
    String? providedPinHash,
    String? providedQrToken,
    DateTime? now,
  }) {
    if (!sessionActive || activeSessionId.isEmpty) {
      return const SecurityValidationResult(
        allowed: false,
        requiresManualApproval: false,
        reason: 'Session is unavailable or already ended.',
      );
    }
    final clock = now ?? DateTime.now();
    final exp = _config.expiresAtEpochMs;
    if (exp != null && clock.millisecondsSinceEpoch > exp) {
      return const SecurityValidationResult(
        allowed: false,
        requiresManualApproval: false,
        reason: 'Session has expired.',
      );
    }

    if (providedQrToken != null &&
        providedQrToken.isNotEmpty &&
        _activeSessionToken.isNotEmpty &&
        providedQrToken != _activeSessionToken) {
      return const SecurityValidationResult(
        allowed: false,
        requiresManualApproval: false,
        reason: 'Invalid or expired QR code token.',
      );
    }

    if (_config.isPrivate && _config.pinHash.isNotEmpty) {
      if (providedPinHash == null || providedPinHash != _config.pinHash) {
        return const SecurityValidationResult(
          allowed: false,
          requiresManualApproval: false,
          reason: 'Incorrect session PIN/password.',
        );
      }
    }

    return SecurityValidationResult(
      allowed: true,
      requiresManualApproval: _config.requireHostApproval,
    );
  }

  SecurityValidationResult validateScannedQr({
    required SessionQrPayload payload,
    DateTime? now,
  }) {
    if (payload.isExpiredAt(now ?? DateTime.now())) {
      return const SecurityValidationResult(
        allowed: false,
        requiresManualApproval: false,
        reason: 'QR code has expired.',
      );
    }
    if (payload.sessionId.isEmpty || payload.token.isEmpty) {
      return const SecurityValidationResult(
        allowed: false,
        requiresManualApproval: false,
        reason: 'Malformed QR session payload.',
      );
    }
    return SecurityValidationResult(
      allowed: true,
      requiresManualApproval: _config.requireHostApproval,
    );
  }
}

class SecurityValidationResult {
  const SecurityValidationResult({
    required this.allowed,
    required this.requiresManualApproval,
    this.reason,
  });

  final bool allowed;
  final bool requiresManualApproval;
  final String? reason;
}
