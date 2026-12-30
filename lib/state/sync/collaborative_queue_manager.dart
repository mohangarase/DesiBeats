import 'package:uuid/uuid.dart';

import '../../domain/entities/party_sync_models.dart';
import '../../domain/entities/song.dart';

/// Manages the Collaborative Party Queue, single-vote-per-participant voting,
/// automatic vote ranking, duplicate prevention, Host approvals/overrides, and
/// advancing to the highest-ranked approved track when the current track ends.
class CollaborativeQueueManager {
  CollaborativeQueueManager({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;
  final List<SharedQueueItem> _items = [];
  bool _preventDuplicates = true;
  bool _autoSortByVotes = true;
  int _orderCounter = 0;

  bool get preventDuplicates => _preventDuplicates;
  bool get autoSortByVotes => _autoSortByVotes;

  List<SharedQueueItem> get allItems => List.unmodifiable(_items);
  List<SharedQueueItem> get approvedQueue =>
      List.unmodifiable(_items.where((e) => e.isApproved));
  List<SharedQueueItem> get pendingRequests =>
      List.unmodifiable(_items.where((e) => !e.isApproved));

  void setPreventDuplicates(bool enabled) {
    _preventDuplicates = enabled;
  }

  void setAutoSortByVotes(bool enabled) {
    _autoSortByVotes = enabled;
    if (enabled) _sortQueue();
  }

  void reset() {
    _items.clear();
    _orderCounter = 0;
  }

  SharedQueueAddResult addSongRequest({
    required Song song,
    required String addedByDeviceId,
    required String addedByName,
    required bool autoApprove,
    String? forcedQueueItemId,
  }) {
    if (_preventDuplicates &&
        _items.any((item) => item.songId == song.id)) {
      return const SharedQueueAddResult(
        added: false,
        reason: 'This song is already in the shared queue.',
      );
    }

    final item = SharedQueueItem(
      queueItemId: forcedQueueItemId ?? _uuid.v4(),
      songId: song.id,
      title: song.title,
      artist: song.artist,
      album: song.album,
      durationSeconds: song.durationSeconds,
      addedByDeviceId: addedByDeviceId,
      addedByName: addedByName,
      isApproved: autoApprove,
      voterIds: [addedByDeviceId], // Proposer casts initial vote automatically
      manualOrder: ++_orderCounter,
      createdAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
    _items.add(item);
    _sortQueue();
    return SharedQueueAddResult(added: true, item: item);
  }

  bool approveRequest(String queueItemId) {
    final idx = _items.indexWhere((e) => e.queueItemId == queueItemId);
    if (idx < 0) return false;
    _items[idx] = _items[idx].copyWith(isApproved: true);
    _sortQueue();
    return true;
  }

  bool rejectOrRemoveItem(String queueItemId) {
    final before = _items.length;
    _items.removeWhere((e) => e.queueItemId == queueItemId);
    return _items.length != before;
  }

  /// Records a single upvote/toggle per participant per queue item.
  /// Prevents multiple votes from the same participant on the same item.
  bool toggleVote({
    required String queueItemId,
    required String voterDeviceId,
    bool allowUnvote = false,
  }) {
    final idx = _items.indexWhere((e) => e.queueItemId == queueItemId);
    if (idx < 0) return false;
    final current = _items[idx];
    final voters = List<String>.from(current.voterIds);
    if (voters.contains(voterDeviceId)) {
      if (!allowUnvote) return false; // Prevent duplicate vote
      voters.remove(voterDeviceId);
    } else {
      voters.add(voterDeviceId);
    }
    _items[idx] = current.copyWith(voterIds: voters);
    _sortQueue();
    return true;
  }

  /// Host override: pins/promotes a specific track to the top ahead of votes.
  bool hostOverridePin(String queueItemId, {bool pinned = true}) {
    final idx = _items.indexWhere((e) => e.queueItemId == queueItemId);
    if (idx < 0) return false;
    if (pinned) {
      // Clear previous host pins so overridden song wins unambiguously
      for (var i = 0; i < _items.length; i++) {
        if (_items[i].isHostPinned) {
          _items[i] = _items[i].copyWith(isHostPinned: false);
        }
      }
    }
    _items[idx] = _items[idx].copyWith(isHostPinned: pinned, isApproved: true);
    _sortQueue();
    return true;
  }

  bool reorderApproved(int oldApprovedIndex, int newApprovedIndex) {
    final approved = approvedQueue;
    if (oldApprovedIndex < 0 ||
        oldApprovedIndex >= approved.length ||
        newApprovedIndex < 0 ||
        newApprovedIndex >= approved.length) {
      return false;
    }
    final mutable = List<SharedQueueItem>.from(approved);
    final moved = mutable.removeAt(oldApprovedIndex);
    mutable.insert(newApprovedIndex, moved);
    for (var i = 0; i < mutable.length; i++) {
      final globalIdx =
          _items.indexWhere((e) => e.queueItemId == mutable[i].queueItemId);
      if (globalIdx >= 0) {
        _items[globalIdx] = _items[globalIdx].copyWith(
          manualOrder: i,
          isHostPinned: false,
        );
      }
    }
    _autoSortByVotes = false;
    _sortQueue();
    return true;
  }

  /// Pops and returns the next approved song to auto-play when current finishes.
  SharedQueueItem? popNextApproved() {
    final approved = approvedQueue;
    if (approved.isEmpty) return null;
    final nextItem = approved.first;
    _items.removeWhere((e) => e.queueItemId == nextItem.queueItemId);
    return nextItem;
  }

  void applySnapshot(List<SharedQueueItem> items) {
    _items
      ..clear()
      ..addAll(items);
    _sortQueue();
  }

  void _sortQueue() {
    _items.sort((a, b) {
      if (a.isApproved != b.isApproved) return a.isApproved ? -1 : 1;
      if (a.isHostPinned != b.isHostPinned) return a.isHostPinned ? -1 : 1;
      if (_autoSortByVotes && a.voteCount != b.voteCount) {
        return b.voteCount.compareTo(a.voteCount);
      }
      final orderCmp = a.manualOrder.compareTo(b.manualOrder);
      if (orderCmp != 0) return orderCmp;
      return a.createdAtEpochMs.compareTo(b.createdAtEpochMs);
    });
  }
}

class SharedQueueAddResult {
  const SharedQueueAddResult({
    required this.added,
    this.item,
    this.reason,
  });

  final bool added;
  final SharedQueueItem? item;
  final String? reason;
}
