import 'dart:convert';

import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';

/// Account-scoped, timestamped copy of the first inbox page per tab plus its
/// peers, so the Chats tab can render the last known list immediately (and
/// keep it during an outage) while the authoritative page refreshes. It is
/// deleted when the server denies access (401/403) so a signed-out or
/// revoked account never leaves its conversations on the device.
class DmInboxCacheEntry {
  const DmInboxCacheEntry(this.savedAt, this.page, this.peers);

  final DateTime savedAt;
  final DmPage<DmConversation> page;
  final Map<String, DmPeer> peers;
}

String _inboxKey(String account, DmInboxTab tab) =>
    'dm_inbox_v1_${account}_${tab.name}';

DmInboxCacheEntry? readDmInboxCache(
  LocalStore store,
  String account,
  DmInboxTab tab,
) {
  try {
    final raw = store.readSync(_inboxKey(account, tab));
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return null;
    final savedAt = DateTime.tryParse(data['savedAt'] as String? ?? '');
    final items = data['items'];
    final peers = data['peers'];
    if (savedAt == null || items is! List || peers is! Map) return null;
    return DmInboxCacheEntry(
      savedAt,
      DmPage(
        items
            .cast<Map<String, dynamic>>()
            .map(DmConversation.fromJson)
            .toList(),
        data['nextCursor'] as String?,
      ),
      {
        for (final entry in peers.entries)
          if (entry.value is Map<String, dynamic>)
            entry.key as String: DmPeer.fromJson(
              entry.value as Map<String, dynamic>,
            ),
      },
    );
  } catch (_) {
    return null;
  }
}

Future<void> writeDmInboxCache(
  LocalStore store,
  String account,
  DmInboxTab tab,
  DmPage<DmConversation> page,
  Map<String, DmPeer> peers, {
  DateTime? now,
}) => store.write(
  _inboxKey(account, tab),
  jsonEncode({
    'savedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'nextCursor': page.nextCursor,
    'items': [for (final item in page.items) item.toJson()],
    'peers': {
      for (final entry in peers.entries) entry.key: entry.value.toJson(),
    },
  }),
);

Future<void> deleteDmInboxCache(LocalStore store, String account) async {
  for (final tab in DmInboxTab.values) {
    await store.delete(_inboxKey(account, tab));
  }
}

String _draftsKey(String account) => 'dm_drafts_v1_$account';

const _maxStoredDrafts = 50;

Map<String, DmDraft> readDmDrafts(LocalStore store, String account) {
  try {
    final raw = store.readSync(_draftsKey(account));
    if (raw == null) return const {};
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return const {};
    return {
      for (final entry in data.entries.take(_maxStoredDrafts))
        entry.key: ?DmDraft.fromStoredJson(entry.value),
    };
  } catch (_) {
    return const {};
  }
}

Future<void> writeDmDrafts(
  LocalStore store,
  String account,
  Map<String, DmDraft> drafts,
) {
  final stored = <String, dynamic>{};
  for (final entry in drafts.entries) {
    if (stored.length >= _maxStoredDrafts) break;
    final json = entry.value.toStoredJson();
    if (json != null) stored[entry.key] = json;
  }
  return stored.isEmpty
      ? store.delete(_draftsKey(account))
      : store.write(_draftsKey(account), jsonEncode(stored));
}
