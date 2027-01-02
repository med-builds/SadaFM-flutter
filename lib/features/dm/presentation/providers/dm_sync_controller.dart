import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/realtime/notification_stream_client.dart';
import '../../data/dm_api.dart';
import '../../models/dm_models.dart';

final class DmSyncState {
  const DmSyncState({
    this.activeConversationId,
    this.conversation,
    this.messagesById = const {},
    this.lastSequence = 0,
    this.totalUnread = 0,
    this.nextOlderCursor,
    this.hasMoreOlder = false,
    this.loadingOlder = false,
    this.syncing = false,
    this.error,
  });

  final String? activeConversationId;
  final DmConversation? conversation;
  final Map<String, DmMessage> messagesById;
  final int lastSequence;
  final int totalUnread;
  final String? nextOlderCursor;
  final bool hasMoreOlder;
  final bool loadingOlder;
  final bool syncing;
  final String? error;

  bool get isPendingRequest => conversation?.state == DmState.pendingRequest;
  bool get isIncomingRequest =>
      isPendingRequest && (conversation?.incomingRequest ?? false);
  bool get canSendVoiceNote => conversation?.state == DmState.active;

  DmSyncState copyWith({
    String? activeConversationId,
    DmConversation? conversation,
    Map<String, DmMessage>? messagesById,
    int? lastSequence,
    int? totalUnread,
    String? nextOlderCursor,
    bool? hasMoreOlder,
    bool? loadingOlder,
    bool? syncing,
    String? error,
    bool clearError = false,
  }) {
    return DmSyncState(
      activeConversationId: activeConversationId ?? this.activeConversationId,
      conversation: conversation ?? this.conversation,
      messagesById: messagesById ?? this.messagesById,
      lastSequence: lastSequence ?? this.lastSequence,
      totalUnread: totalUnread ?? this.totalUnread,
      nextOlderCursor: nextOlderCursor ?? this.nextOlderCursor,
      hasMoreOlder: hasMoreOlder ?? this.hasMoreOlder,
      loadingOlder: loadingOlder ?? this.loadingOlder,
      syncing: syncing ?? this.syncing,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Manages sequence-based thread delta sync, older cursor pagination,
/// `PENDING_REQUEST` decisions, SSE invalidations, read receipts, and logout reset.
final class DmSyncController extends Notifier<DmSyncState> {
  StreamSubscription<SadaStreamEvent>? _sub;

  DmApi get _api => ref.read(dmApiProvider);

  @override
  DmSyncState build() {
    final streamClient = ref.watch(notificationStreamClientProvider);
    _sub = streamClient.events.listen(_handleStreamEvent);
    ref.onDispose(() => unawaited(_sub?.cancel()));
    return const DmSyncState();
  }

  Future<void> openThread(String conversationId) async {
    state = DmSyncState(
      activeConversationId: conversationId,
      totalUnread: state.totalUnread,
      syncing: true,
    );
    await _loadInitialHistory(conversationId);
  }

  /// Clears active thread tracking when leaving `ConversationScreen` so background
  /// delta-sync stops polling a closed thread while preserving unread count.
  void clearActiveThread(String conversationId) {
    if (state.activeConversationId != conversationId) return;
    state = DmSyncState(totalUnread: state.totalUnread);
  }

  Future<void> loadOlderMessages() async {
    final activeId = state.activeConversationId;
    final cursor = state.nextOlderCursor;
    if (activeId == null ||
        cursor == null ||
        !state.hasMoreOlder ||
        state.loadingOlder) {
      return;
    }

    state = state.copyWith(loadingOlder: true);
    try {
      final page = await _api.historyPage(activeId, cursor: cursor);
      if (!ref.mounted || state.activeConversationId != activeId) return;
      final merged = Map<String, DmMessage>.from(state.messagesById);
      for (final msg in page.items) {
        merged[msg.id] = msg;
      }
      state = state.copyWith(
        messagesById: merged,
        nextOlderCursor: page.nextCursor,
        hasMoreOlder: page.hasMore,
        loadingOlder: false,
      );
    } catch (_) {
      if (ref.mounted && state.activeConversationId == activeId) {
        state = state.copyWith(loadingOlder: false);
      }
    }
  }

  Future<void> decideRequest({required bool accept}) async {
    final activeId = state.activeConversationId;
    if (activeId == null) return;
    await _api.decideRequest(activeId, accept: accept);
    final refreshed = await _api.summary(activeId);
    if (ref.mounted && state.activeConversationId == activeId) {
      state = state.copyWith(conversation: refreshed);
    }
  }

  /// Called on foreground resume (`AppLifecycleCoordinator`) or SSE reconnect.
  Future<void> syncActiveThreadAndUnread() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    try {
      final unread = await _api.unreadCount();
      if (!ref.mounted) return;
      state = state.copyWith(totalUnread: unread);

      final activeId = state.activeConversationId;
      if (activeId == null) return;

      var seq = state.lastSequence;
      var hasMore = true;
      while (hasMore && ref.mounted && state.activeConversationId == activeId) {
        final delta = await _api.changes(activeId, afterSequence: seq);
        if (!ref.mounted || state.activeConversationId != activeId) return;
        if (delta.resetRequired) {
          await _loadInitialHistory(activeId);
          return;
        }
        final updated = Map<String, DmMessage>.from(state.messagesById);
        for (final msg in delta.updates) {
          updated[msg.id] = msg;
        }
        seq = delta.nextSequence;
        hasMore = delta.hasMore;
        state = state.copyWith(messagesById: updated, lastSequence: seq);
      }
      unawaited(_markLatestReadIfNeeded(activeId));
    } catch (error) {
      // Background sync errors shouldn't crash resume or overwrite visible history.
      debugPrint('dm_sync_controller.dart: $error');
    }
  }

  /// Clears all DM state on logout or account switch to prevent cross-account leaks.
  void reset() {
    state = const DmSyncState();
  }

  Future<void> _loadInitialHistory(String conversationId) async {
    try {
      final results = await Future.wait([
        _api.summary(conversationId),
        _api.historyPage(conversationId),
      ]);
      if (!ref.mounted || state.activeConversationId != conversationId) return;

      final summary = results[0] as DmConversation;
      final page = results[1] as DmPage<DmMessage>;
      final byId = {for (final m in page.items) m.id: m};
      state = state.copyWith(
        activeConversationId: conversationId,
        conversation: summary,
        messagesById: byId,
        lastSequence: page.sequence ?? 0,
        nextOlderCursor: page.nextCursor,
        hasMoreOlder: page.hasMore,
        syncing: false,
        clearError: true,
      );
      unawaited(_markLatestReadIfNeeded(conversationId));
    } catch (error) {
      if (!ref.mounted || state.activeConversationId != conversationId) return;
      final failure =
          describeHttpFailure(error, "Couldn't load this conversation.");
      state = state.copyWith(syncing: false, error: failure.message);
    }
  }

  Future<void> _markLatestReadIfNeeded(String conversationId) async {
    if (state.messagesById.isEmpty) return;
    final newest = state.messagesById.values.reduce(
      (a, b) => a.createdAt.compareTo(b.createdAt) >= 0 ? a : b,
    );
    try {
      await _api.markRead(conversationId, lastReadMessageId: newest.id);
    } catch (error) {
      // Best-effort read receipt update.
      debugPrint('dm_sync_controller.dart: $error');
    }
  }

  void _handleStreamEvent(SadaStreamEvent event) {
    if (!ref.mounted || event is! SseDmEvent) return;
    final convId = event.payload['conversationId'] as String?;
    if (convId != null && convId == state.activeConversationId) {
      unawaited(syncActiveThreadAndUnread());
    } else {
      unawaited(_refreshUnreadOnly());
    }
  }

  Future<void> _refreshUnreadOnly() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    try {
      final unread = await _api.unreadCount();
      if (ref.mounted) state = state.copyWith(totalUnread: unread);
    } catch (e) {
      debugPrint('DM unread refresh failed: $e');
    }
  }
}

final dmSyncControllerProvider =
    NotifierProvider<DmSyncController, DmSyncState>(DmSyncController.new);
