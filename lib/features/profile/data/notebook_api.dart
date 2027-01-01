import 'dart:math';

import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/core/text/visible_text.dart';

const notebookWordLimit = 120;
const notebookContextLimit = 300;
const notebookNoteLimit = 500;

bool validNotebookText(String value, int limit, {bool optional = false}) =>
    value.length <= limit &&
    (optional && value.isEmpty || hasVisibleText(value));

void _validateNotebookFields(String word, String clue, String note) {
  if (!validNotebookText(word, notebookWordLimit) ||
      !validNotebookText(clue, notebookContextLimit, optional: true) ||
      !validNotebookText(note, notebookNoteLimit, optional: true)) {
    throw ArgumentError('Invalid notebook text');
  }
}

class NotebookEntry {
  const NotebookEntry({
    required this.id,
    required this.word,
    required this.clue,
    required this.savedAt,
    this.categoryLabel,
    this.personalNote,
    this.languageCode,
    this.reviewedAt,
  });

  factory NotebookEntry.fromJson(Map<String, dynamic> json) => NotebookEntry(
    id: json['id'] as String,
    word: json['word'] as String,
    clue: json['clue'] as String,
    savedAt: json['savedAt'] as int,
    categoryLabel: json['categoryLabel'] as String?,
    personalNote: json['personalNote'] as String?,
    languageCode: json['languageCode'] as String?,
    reviewedAt: json['reviewedAt'] as int?,
  );

  final String id, word, clue;
  final String? categoryLabel, personalNote, languageCode;
  final int savedAt;
  final int? reviewedAt;

  Map<String, Object?> toJson() => {
    'word': word,
    'clue': clue,
    'savedAt': savedAt,
    'categoryLabel': ?categoryLabel,
    'personalNote': ?personalNote,
    'languageCode': ?languageCode,
    'reviewedAt': ?reviewedAt,
  };
}

class NotebookApi {
  NotebookApi(this._http);

  final ApiClient _http;
  final _pendingSaves = <String, Future<NotebookEntry>>{};
  static const _path = ['users', 'me', 'notebook'];

  Future<List<NotebookEntry>> list() async {
    final response = await _http.request('GET', _path);
    final entries = (response.data as List).map(_parse).toList(growable: false);
    if (entries.map((entry) => entry.id).toSet().length != entries.length) {
      throw const FormatException('Duplicate notebook entry ID');
    }
    return entries;
  }

  Future<NotebookEntry> upsert(NotebookEntry entry) async {
    final result = await _put(entry);
    if (result.id != entry.id) {
      throw const FormatException('Notebook edit response ID mismatch');
    }
    return result;
  }

  /// Merge only fields edited by this sheet, preserving a newer review and
  /// metadata from another client. The server has no conditional edit route.
  Future<NotebookEntry> edit(
    NotebookEntry original, {
    required String word,
    required String clue,
    required String note,
  }) async {
    _validateNotebookFields(word, clue, note);
    final latest = (await list())
        .where((entry) => entry.id == original.id)
        .firstOrNull;
    if (latest == null) throw const NotebookEditConflict();
    String merge(String before, String desired, String current) {
      if (desired == before || desired == current) return current;
      if (before != current) throw const NotebookEditConflict();
      return desired;
    }

    final updatedWord = merge(original.word, word, latest.word);
    final updatedClue = merge(original.clue, clue, latest.clue);
    final updatedNote = merge(
      original.personalNote ?? '',
      note,
      latest.personalNote ?? '',
    );
    if (updatedWord == latest.word &&
        updatedClue == latest.clue &&
        updatedNote == (latest.personalNote ?? '')) {
      return latest;
    }
    return upsert(
      NotebookEntry(
        id: latest.id,
        word: updatedWord,
        clue: updatedClue,
        personalNote: updatedNote,
        savedAt: latest.savedAt,
        reviewedAt: latest.reviewedAt,
        categoryLabel: latest.categoryLabel,
        languageCode: latest.languageCode,
      ),
    );
  }

  Future<NotebookEntry> _put(NotebookEntry entry) async {
    _validateNotebookFields(entry.word, entry.clue, entry.personalNote ?? '');
    if (!RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(entry.id) ||
        !validNotebookText(entry.categoryLabel ?? '', 60, optional: true) ||
        !_validLanguage(entry.languageCode)) {
      throw ArgumentError('Invalid notebook metadata');
    }
    final response = await _http.request('PUT', [
      ..._path,
      entry.id,
    ], body: entry.toJson());
    return _parse(response.data);
  }

  Future<NotebookEntry> review(String id, {int? previousReviewedAt}) async {
    try {
      final response = await _http.request('POST', [..._path, id, 'review']);
      final entry = _parse(response.data);
      if (entry.id != id || entry.reviewedAt == null) {
        throw const FormatException('Notebook review response mismatch');
      }
      return entry;
    } catch (error, stack) {
      if (transientReadRetryDelay(0, error) != null) {
        try {
          final entry = (await list())
              .where((item) => item.id == id)
              .firstOrNull;
          if (entry?.reviewedAt case final reviewedAt?
              when previousReviewedAt == null ||
                  reviewedAt > previousReviewedAt) {
            return entry!;
          }
        } catch (_) {
          // The original failure still determines the outcome.
        }
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> remove(String id) async {
    try {
      await _http.request('DELETE', [..._path, id]);
    } catch (error, stack) {
      if (transientReadRetryDelay(0, error) != null) {
        try {
          if (!(await list()).any((entry) => entry.id == id)) return;
        } catch (_) {
          // Do not claim deletion unless the service confirms absence.
        }
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// Coalesce concurrent saves of the same reveal on this authenticated client.
  /// The existing service does not provide an atomic create-if-absent route.
  Future<NotebookEntry> saveWordClue(
    String word,
    String clue,
    String? languageCode,
  ) {
    final cleanWord = word.trim();
    final cleanClue = clue.trim();
    _validateNotebookFields(cleanWord, cleanClue, '');
    if (!_validLanguage(languageCode)) {
      throw ArgumentError('Invalid notebook language');
    }
    final key = _wordKey(cleanWord);
    return _pendingSaves.putIfAbsent(key, () async {
      try {
        return await _saveNewWord(cleanWord, cleanClue, languageCode);
      } finally {
        _pendingSaves.remove(key);
      }
    });
  }

  static bool _validLanguage(String? value) =>
      value == null ||
      (value.length <= 40 &&
          RegExp(
            r'^(?:[a-z]{2,3}(?:-[a-z0-9]{2,8}){0,3})?$',
            caseSensitive: false,
          ).hasMatch(value));

  static String _wordKey(String value) => comparableSingleLineText(value);

  Future<NotebookEntry?> _findWord(String word) async => (await list())
      .where((entry) => _wordKey(entry.word) == _wordKey(word))
      .firstOrNull;

  Future<NotebookEntry> _saveNewWord(
    String word,
    String clue,
    String? languageCode,
  ) async {
    final existing = await _findWord(word);
    if (existing != null) return existing;
    final now = DateTime.now().millisecondsSinceEpoch;
    final random = Random.secure();
    final id =
        'word-${now.toRadixString(36)}-${random.nextInt(1 << 30).toRadixString(36)}';
    try {
      final result = await _put(
        NotebookEntry(
          id: id,
          word: word,
          clue: clue.trim(),
          languageCode: languageCode,
          categoryLabel: 'Word Clue',
          savedAt: now,
        ),
      );
      // The service may normalize Unicode and return an existing ID when
      // another client has saved the same word. Trust its returned entry.
      return result;
    } catch (error, stack) {
      // A lost response may have committed. Read before offering another save.
      if (transientReadRetryDelay(0, error) != null) {
        try {
          final saved = await _findWord(word);
          if (saved != null) return saved;
        } catch (_) {
          // Keep the original error if reconciliation is unavailable.
        }
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  static NotebookEntry _parse(Object? data) {
    final entry = NotebookEntry.fromJson(data as Map<String, dynamic>);
    bool validDate(int value) => value >= 0 && value <= 8640000000000000;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(entry.id) ||
        !hasVisibleText(entry.word) ||
        !validDate(entry.savedAt) ||
        (entry.reviewedAt != null && !validDate(entry.reviewedAt!))) {
      throw const FormatException('Invalid notebook entry');
    }
    return entry;
  }
}

class NotebookEditConflict implements Exception {
  const NotebookEditConflict();
}
