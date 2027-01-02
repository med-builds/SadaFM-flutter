import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Small bounded on-device cache for non-authoritative data (last appearance,
/// saved chat inbox, DM drafts).
///
/// There is no shared_preferences/path_provider dependency in this app, and
/// the native key-value channels are purpose-built (push consent, DM pins),
/// so this uses the platform cache directory via [Directory.systemTemp]:
/// the app cache dir on Android and the tmp dir on iOS. The OS may evict it
/// under storage pressure, so every reader must treat a miss as normal and
/// the server remains the source of truth. Entries are size- and
/// count-bounded, oldest first, and every operation is best-effort: a cache
/// failure must never break the feature using it.
abstract interface class LocalStore {
  String? readSync(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Directory for binary cache files (avatars), or null when unavailable.
  Directory? get directory;
}

final localStoreProvider = Provider<LocalStore>((_) => FileLocalStore());

class FileLocalStore implements LocalStore {
  FileLocalStore([Directory? root])
    : _root = root ?? Directory('${Directory.systemTemp.path}/sadafm_cache_v1');

  static const maxEntryBytes = 512 * 1024;
  static const maxEntries = 64;
  static const maxTotalBytes = 8 * 1024 * 1024;

  final Directory _root;

  @override
  Directory get directory => _root;

  File _file(String key) =>
      File('${_root.path}/${key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');

  @override
  String? readSync(String key) {
    try {
      final file = _file(key);
      if (!file.existsSync() || file.lengthSync() > maxEntryBytes) {
        return null;
      }
      return file.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    if (value.length > maxEntryBytes) return;
    try {
      await _root.create(recursive: true);
      final target = _file(key);
      final temp = File('${target.path}.tmp');
      await temp.writeAsString(value, flush: true);
      await temp.rename(target.path);
      await _prune(keep: target.path);
    } catch (_) {
      // Best-effort cache; see class doc.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      final file = _file(key);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best-effort cache; see class doc.
    }
  }

  Future<void> _prune({required String keep}) async {
    final entries = <(File, int, DateTime)>[];
    var total = 0;
    await for (final entity in _root.list()) {
      if (entity is! File || entity.path.endsWith('.tmp')) continue;
      final stat = await entity.stat();
      entries.add((entity, stat.size, stat.modified));
      total += stat.size;
    }
    entries.sort((a, b) => a.$3.compareTo(b.$3));
    var count = entries.length;
    for (final (file, size, _) in entries) {
      if (count <= maxEntries && total <= maxTotalBytes) break;
      if (file.path == keep) continue;
      try {
        await file.delete();
        count--;
        total -= size;
      } catch (_) {
        // Another prune may have removed it first.
      }
    }
  }
}

/// In-memory store for tests and previews.
class MemoryLocalStore implements LocalStore {
  MemoryLocalStore([Map<String, String>? seed]) : values = {...?seed};

  final Map<String, String> values;

  @override
  String? readSync(String key) => values[key];

  @override
  Future<void> write(String key, String value) async {
    if (value.length <= FileLocalStore.maxEntryBytes) values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Directory? get directory => null;
}
