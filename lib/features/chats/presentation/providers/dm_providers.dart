import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/features/chats/data/dm_api.dart';
import 'package:sadafm_mobile/features/chats/data/dm_local_cache.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

final dmApiProvider = Provider((ref) => DmApi(ref.watch(userClientProvider)));
final dmUnreadProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.watch(dmApiProvider).unread(),
  retry: (_, _) => null,
);

typedef DmInboxQuery = ({DmInboxTab tab, String? cursor});
typedef DmInboxPage = ({
  DmPage<DmConversation> page,
  Map<String, DmPeer> peers,
});

/// Last saved first page for a tab, rendered stale while the live page
/// loads or fails. Null when nothing is cached for this account.
final dmInboxCacheProvider = Provider.autoDispose
    .family<DmInboxCacheEntry?, DmInboxTab>((ref, tab) {
      final account = ref.watch(
        sessionProvider.select((value) => value.asData?.value),
      );
      if (account == null) return null;
      return readDmInboxCache(ref.watch(localStoreProvider), account, tab);
    });

final dmInboxProvider = FutureProvider.autoDispose
    .family<DmInboxPage, DmInboxQuery>((ref, query) async {
      final api = ref.watch(dmApiProvider);
      final account = ref.watch(
        sessionProvider.select((value) => value.asData?.value),
      );
      final store = ref.watch(localStoreProvider);
      try {
        final page = await api.inbox(query.tab, query.cursor);
        // Resolve one deduplicated batch for each visible page; no per-row calls.
        final peers = await api.peers(page.items.map((item) => item.peerId));
        if (query.cursor == null && account != null) {
          unawaited(writeDmInboxCache(store, account, query.tab, page, peers));
        }
        return (page: page, peers: peers);
      } on ApiFailure catch (error) {
        // Access denied: the saved list must not outlive the session.
        if (account != null && (error.status == 401 || error.status == 403)) {
          unawaited(deleteDmInboxCache(store, account));
        }
        rethrow;
      }
    }, retry: (_, _) => null);

final dmDraftsProvider = NotifierProvider<DmDrafts, Map<String, DmDraft>>(
  DmDrafts.new,
);

class DmDrafts extends Notifier<Map<String, DmDraft>> {
  String? _account;

  @override
  Map<String, DmDraft> build() {
    // Account-scoped: switching accounts rebuilds from that account's saved
    // drafts only, never the previous member's composer text.
    _account = ref.watch(
      sessionProvider.select((value) => value.asData?.value),
    );
    final account = _account;
    if (account == null) return {};
    return readDmDrafts(ref.watch(localStoreProvider), account);
  }

  void _persist() {
    final account = _account;
    if (account == null) return;
    unawaited(writeDmDrafts(ref.read(localStoreProvider), account, state));
  }

  void set(String id, DmDraft draft) {
    state = {...state, id: draft};
    _persist();
  }

  void clear(String id) {
    state = {...state}..remove(id);
    _persist();
  }
}

final dmThreadProvider = Provider.autoDispose.family<DmThread, String>((
  ref,
  id,
) {
  final api = ref.watch(dmApiProvider);
  final thread = DmThread(
    api,
    id,
    roomApi: RoomApi(ref.watch(roomClientProvider)),
    onInboxChanged: () {
      if (!ref.mounted) return;
      ref.invalidate(dmInboxProvider);
      ref.invalidate(dmUnreadProvider);
    },
  );
  ref.onDispose(thread.dispose);
  ref.listen<bool>(
    readReceiptSharingProvider,
    (_, sharing) => thread.setReceiptSharing(sharing),
    fireImmediately: true,
  );
  ref.listen(inboxEventsProvider, (_, next) {
    final signal = next.asData?.value;
    if (signal == null) return;
    if (signal.refresh) {
      thread.clearPeerReceipt();
      thread.scheduleSync();
    } else if (signal.dmEvent case final event?) {
      final data = jsonDecode(event.data) as Map<String, dynamic>;
      if (data['conversationId'] == id) {
        if (event.name == 'DM_TYPING') {
          thread.showTyping(
            DateTime.tryParse(
              data['expiresAt'] is String ? data['expiresAt'] as String : '',
            ),
          );
        } else if (event.name == 'DM_READ') {
          thread.receivePeerReceipt(
            actor: data['actorId'],
            messageId: data['lastReadMessageId'],
            viewerId: ref.read(memberProfileProvider).asData?.value?.id,
          );
        } else {
          thread.scheduleSync();
        }
      }
    }
  });
  unawaited(thread.load());
  return thread;
});

/// One route-scoped history owner. Server watermarks reconcile transient SSE
/// loss, mutations, duplicates and retained-change gaps without a second stream.
class DmThread extends ChangeNotifier {
  DmThread(this.api, this.id, {required this.onInboxChanged, this.roomApi});
  final RoomApi? roomApi;
  final DmApi api;
  final String id;
  final VoidCallback onInboxChanged;
  DmConversation? conversation;
  DmPeer? peer;
  List<DmMessage> messages = [];
  String? nextCursor;
  int? sequence;
  Object? error;
  bool loading = true, loadingOlder = false, busy = false, typing = false;
  bool _disposed = false, _syncing = false, _syncAgain = false;
  Timer? _syncTimer, _typingTimer;
  DateTime? _lastTyping;
  String? _readInFlight;
  String? _readAcknowledged;
  bool _shareReceipts = false;
  String? _peerReceipt;

  String? get peerSeenMessageId =>
      _shareReceipts && conversation?.active == true ? _peerReceipt : null;

  void setReceiptSharing(bool enabled) {
    if (_disposed || enabled == _shareReceipts) return;
    _shareReceipts = enabled;
    if (!enabled) clearPeerReceipt();
  }

  void clearPeerReceipt() {
    if (_peerReceipt == null) return;
    _peerReceipt = null;
    _notify();
  }

  void receivePeerReceipt({
    required Object? actor,
    required Object? messageId,
    required String? viewerId,
  }) {
    final chat = conversation;
    if (_disposed ||
        !_shareReceipts ||
        chat?.active != true ||
        actor != chat!.peerId ||
        viewerId == null ||
        messageId is! String) {
      return;
    }
    final index = messages.indexWhere((message) => message.id == messageId);
    if (index < 0 ||
        messages[index].senderId != viewerId ||
        messages[index].deleted) {
      return;
    }
    final previous = messages.indexWhere(
      (message) => message.id == _peerReceipt,
    );
    if (previous >= 0 && previous <= index) return;
    _peerReceipt = messageId;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool get _invalid => _disposed;

  // An access denial on any conversation read invalidates the entire private
  // view, including pagination and transient presence. A temporary outage
  // should instead preserve the last confirmed history for recovery.
  void _handleReadFailure(Object failure) {
    if (_invalid) return;
    error = failure;
    if (failure is! ApiFailure ||
        !const {401, 403, 404}.contains(failure.status)) {
      return;
    }
    final hadAccess = conversation != null;
    messages = [];
    conversation = null;
    peer = null;
    nextCursor = null;
    sequence = null;
    _peerReceipt = null;
    _readAcknowledged = null;
    _lastTyping = null;
    _typingTimer?.cancel();
    typing = false;
    if (hadAccess) onInboxChanged();
  }

  void _merge(Iterable<DmMessage> updates, [Set<String> hidden = const {}]) {
    // A late mutation response must not repopulate an inaccessible thread.
    if (conversation == null) return;
    final byId = {for (final message in messages) message.id: message};
    for (final message in updates) {
      if (message.conversationId == id) byId[message.id] = message;
    }
    for (final messageId in hidden) {
      byId.remove(messageId);
    }
    if (_peerReceipt != null && byId[_peerReceipt]?.deleted != false) {
      _peerReceipt = null;
    }
    messages = byId.values.toList()
      ..sort((a, b) {
        final time = b.createdAt.compareTo(a.createdAt);
        return time == 0 ? b.id.compareTo(a.id) : time;
      });
  }

  Future<void> load() async {
    if (_disposed) return;
    loading = true;
    error = null;
    _notify();
    try {
      final (summary, page) = await (
        api.conversation(id),
        api.messages(id),
      ).wait;
      final peers = await api.peers([summary.peerId]);
      if (_invalid) return;
      conversation = summary;
      if (!summary.active) _peerReceipt = null;
      peer = peers[summary.peerId];
      messages = [];
      _merge(page.items);
      nextCursor = page.nextCursor;
      sequence = page.sequence;
      _readAcknowledged = summary.lastReadMessageId;
    } catch (e) {
      _handleReadFailure(e);
    } finally {
      if (!_invalid) {
        loading = false;
        _notify();
        if (_syncAgain) {
          _syncAgain = false;
          scheduleSync();
        }
      }
    }
  }

  Future<void> older() async {
    final cursor = nextCursor;
    if (_invalid ||
        loading ||
        loadingOlder ||
        _syncing ||
        busy ||
        cursor == null) {
      return;
    }
    loadingOlder = true;
    _notify();
    try {
      final page = await api.messages(id, cursor: cursor);
      if (_invalid) return;
      _merge(page.items);
      nextCursor = page.nextCursor;
      error = null;
    } catch (e) {
      _handleReadFailure(e);
    } finally {
      if (!_invalid) {
        loadingOlder = false;
        _notify();
        if (_syncAgain) {
          _syncAgain = false;
          scheduleSync();
        }
      }
    }
  }

  void scheduleSync() {
    if (_invalid) return;
    if (loading || loadingOlder || busy || _syncing) {
      _syncAgain = true;
      return;
    }
    _syncTimer?.cancel();
    _syncTimer = Timer(
      const Duration(milliseconds: 150),
      () => unawaited(sync()),
    );
  }

  Future<void> sync() async {
    if (_invalid) return;
    if (loading || loadingOlder || busy || _syncing) {
      _syncAgain = true;
      return;
    }
    if (conversation == null || sequence == null) {
      await load();
      return;
    }
    _syncTimer?.cancel();
    _syncing = true;
    try {
      var after = sequence!;
      while (!_invalid) {
        final changes = await api.changes(id, after);
        if (_invalid) return;
        if (changes.resetRequired) {
          // Retention exceeded: use a fresh authoritative latest page, never
          // retain history the server can no longer reconcile.
          await load();
          return;
        }
        if (changes.sequence < after ||
            (changes.hasMore && changes.sequence == after)) {
          throw const FormatException('Invalid DM change cursor');
        }
        _merge(changes.updates, changes.hiddenIds);
        sequence = changes.sequence;
        if (!changes.hasMore) break;
        after = changes.sequence;
      }
      final summary = await api.conversation(id);
      if (_invalid) return;
      conversation = summary;
      if (!summary.active) _peerReceipt = null;
      error = null;
    } catch (e) {
      _handleReadFailure(e);
    } finally {
      if (!_invalid) {
        _syncing = false;
        _notify();
        if (_syncAgain) {
          _syncAgain = false;
          scheduleSync();
        }
      }
    }
  }

  Future<bool> mutate(
    Future<void> Function() action, {
    bool inbox = true,
  }) async {
    if (_invalid || busy || loading || conversation == null) return false;
    busy = true;
    error = null;
    _notify();
    try {
      await action();
      if (_invalid) return false;
      if (inbox) onInboxChanged();
      return true;
    } catch (e) {
      if (!_invalid) error = e;
      return false;
    } finally {
      if (!_invalid) {
        busy = false;
        _notify();
        scheduleSync();
      }
    }
  }

  Future<bool> send(DmDraft draft, {void Function(DmDraft)? onUploaded}) =>
      mutate(() async {
        if (!draft.canSend || draft.clientMsgId == null) {
          throw ArgumentError('Invalid message draft');
        }
        if (draft.inviteRoomId case final roomId?) {
          if (conversation?.active != true || roomApi == null) {
            throw const ApiFailure(403);
          }
          await roomApi!.inviteToChat(
            roomId,
            targetUserId: conversation!.peerId,
            conversationId: id,
            clientMessageId: draft.clientMsgId!,
          );
        } else {
          var prepared = draft;
          if (draft.kind == 'VOICE_NOTE' && draft.mediaObjectKey == null) {
            if (conversation?.active != true) throw const ApiFailure(403);
            prepared = await api.uploadVoice(id, draft);
            if (_invalid) return;
            // Persist the exact successful upload key before attempting POST. A
            // lost send response must never upload a different object on retry.
            onUploaded?.call(prepared);
          }
          if (_invalid) return;
          final message = await api.send(id, prepared);
          if (!_invalid) _merge([message]);
        }
      });

  Future<bool> decision(bool accept) =>
      mutate(() => api.requestDecision(id, accept: accept));
  Future<bool> edit(DmMessage message, String text) => mutate(() async {
    if (message.conversationId != id ||
        message.deleted ||
        (message.kind != 'TEXT' && !message.linkedCorrection)) {
      throw ArgumentError('Message cannot be edited');
    }
    final updated = await api.edit(
      message.id,
      text,
      correction: message.linkedCorrection,
    );
    if (updated.conversationId != id || updated.senderId != message.senderId) {
      throw const FormatException('Message edit belongs to another thread');
    }
    if (!_invalid) _merge([updated]);
  });
  Future<bool> remove(DmMessage message, bool everyone) => mutate(() async {
    await api.remove(message.id, everyone: everyone);
    if (!_invalid) _merge([], {message.id});
  });
  Future<bool> reaction(DmMessage message, String? emoji) =>
      mutate(() => api.react(id, message.id, emoji), inbox: false);
  Future<bool> report(DmMessage message, String reason) =>
      mutate(() => api.report(message.id, reason), inbox: false);

  /// Optimistic: the toggle reflects immediately and rolls back if the
  /// service rejects it, instead of waiting on a full sync.
  Future<bool> mute(DateTime? until) async {
    final previous = conversation;
    if (_invalid || busy || loading || previous == null) return false;
    conversation = previous.copyWith(muted: until != null);
    _notify();
    try {
      await api.mute(id, until);
    } catch (e) {
      if (!_invalid) {
        conversation = previous;
        error = e;
        _notify();
      }
      return false;
    }
    if (!_invalid) {
      onInboxChanged();
      scheduleSync();
    }
    return true;
  }

  Future<bool> archive(bool value) async {
    final previous = conversation;
    if (_invalid || busy || loading || previous == null) return false;
    conversation = previous.copyWith(archived: value);
    _notify();
    try {
      await api.archive(id, value);
    } catch (e) {
      if (!_invalid) {
        conversation = previous;
        error = e;
        _notify();
      }
      return false;
    }
    if (!_invalid) {
      onInboxChanged();
      scheduleSync();
    }
    return true;
  }

  Future<void> markRead(
    String messageId, {
    bool shareIfEligible = false,
  }) async {
    if (_invalid ||
        conversation == null ||
        _readInFlight != null ||
        _readAcknowledged == messageId ||
        conversation?.unreadCount == 0) {
      return;
    }
    _readInFlight = messageId;
    try {
      final newest = messages.firstOrNull;
      await api.read(
        id,
        messageId,
        shareReceipt:
            shareIfEligible &&
            _shareReceipts &&
            conversation?.active == true &&
            newest?.id == messageId &&
            newest?.senderId == conversation?.peerId &&
            newest?.deleted == false,
      );
      if (!_invalid && conversation != null) {
        _readAcknowledged = messageId;
        onInboxChanged();
      }
    } catch (_) {
      // An unconfirmed mark-read must not decrement the authoritative badge.
    } finally {
      _readInFlight = null;
    }
  }

  void sendTyping() {
    if (_invalid || conversation?.active != true || busy) return;
    final now = DateTime.now();
    if (_lastTyping != null &&
        now.difference(_lastTyping!) < const Duration(seconds: 4)) {
      return;
    }
    _lastTyping = now;
    unawaited(api.typing(id).catchError((Object _) {}));
  }

  void showTyping(DateTime? expires) {
    final remaining = expires?.difference(DateTime.now());
    if (_invalid ||
        conversation?.active != true ||
        remaining == null ||
        remaining.isNegative) {
      return;
    }
    _typingTimer?.cancel();
    typing = true;
    _notify();
    _typingTimer = Timer(remaining, () {
      typing = false;
      _notify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _syncTimer?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }
}
