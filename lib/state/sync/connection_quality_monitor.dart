import '../../domain/entities/party_sync_models.dart';

/// Evaluates per-receiver network health (RTT latency, packet loss %, jitter
/// buffer depth, and drift) and decides when automatic resynchronization is due.
class ConnectionQualityMonitor {
  final Map<String, DateTime> _lastResyncTriggeredAt = {};

  QualityAssessment evaluate({
    required String deviceId,
    required int rttMs,
    required double packetLossPercent,
    required int jitterBufferMs,
    required int driftMs,
  }) {
    final absDrift = driftMs.abs();
    ConnectionQualityLevel level;
    ParticipantConnectionStatus connStatus;

    if (packetLossPercent >= 12.0 || rttMs >= 180 || absDrift >= 140) {
      level = ConnectionQualityLevel.critical;
      connStatus = ParticipantConnectionStatus.unstable;
    } else if (packetLossPercent >= 4.0 ||
        rttMs >= 90 ||
        absDrift >= 50 ||
        jitterBufferMs < 15) {
      level = ConnectionQualityLevel.unstable;
      connStatus = ParticipantConnectionStatus.unstable;
    } else if (rttMs <= 25 && packetLossPercent < 1.0 && absDrift <= 15) {
      level = ConnectionQualityLevel.excellent;
      connStatus = ParticipantConnectionStatus.connected;
    } else {
      level = ConnectionQualityLevel.good;
      connStatus = ParticipantConnectionStatus.connected;
    }

    var triggerResync = false;
    if (absDrift >= 110 || level == ConnectionQualityLevel.critical) {
      final now = DateTime.now();
      final last = _lastResyncTriggeredAt[deviceId];
      // Cooldown avoids resync oscillation storms
      if (last == null || now.difference(last).inMilliseconds >= 2500) {
        _lastResyncTriggeredAt[deviceId] = now;
        triggerResync = true;
      }
    }

    return QualityAssessment(
      qualityLevel: level,
      connectionStatus: connStatus,
      shouldTriggerResync: triggerResync,
    );
  }

  void clear() {
    _lastResyncTriggeredAt.clear();
  }
}

class QualityAssessment {
  const QualityAssessment({
    required this.qualityLevel,
    required this.connectionStatus,
    required this.shouldTriggerResync,
  });

  final ConnectionQualityLevel qualityLevel;
  final ParticipantConnectionStatus connectionStatus;
  final bool shouldTriggerResync;
}
