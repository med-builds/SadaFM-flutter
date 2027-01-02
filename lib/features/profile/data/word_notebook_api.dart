import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/dpop_auth_service.dart';
import '../../../core/http/dpop_interceptor.dart';

final class NotebookWord {
  const NotebookWord({
    required this.id,
    required this.word,
    required this.clue,
    required this.savedAt,
    this.categoryLabel,
    this.personalNote,
    this.languageCode,
    this.reviewedAt,
  });

  factory NotebookWord.fromJson(Map<String, Object?> json) => NotebookWord(
        id: json['id'] as String,
        word: (json['word'] as String?) ?? '',
        clue: (json['clue'] as String?) ?? '',
        categoryLabel: json['categoryLabel'] as String?,
        personalNote: json['personalNote'] as String?,
        languageCode: json['languageCode'] as String?,
        savedAt: (json['savedAt'] as num?)?.toInt() ?? 0,
        reviewedAt: (json['reviewedAt'] as num?)?.toInt(),
      );

  final String id;
  final String word;
  final String clue;
  final String? categoryLabel;
  final String? personalNote;
  final String? languageCode;
  final int savedAt;
  final int? reviewedAt;
}

/// 1:1 port of `src/app/shared/data-access/word-notebook-api.ts`.
final class WordNotebookApi {
  WordNotebookApi({required Dio dio}) : _dio = dio;

  static const _base = '/v1/users/me/notebook';
  final Dio _dio;

  Future<List<NotebookWord>> list({CancelToken? cancelToken}) async {
    final res = await _dio.get<List<dynamic>>(_base, cancelToken: cancelToken);
    return (res.data ?? const [])
        .whereType<Map>()
        .map((e) => NotebookWord.fromJson(e.cast<String, Object?>()))
        .toList();
  }

  Future<NotebookWord> markReviewed(String entryId) async {
    final res = await _dio.post<Map<String, Object?>>(
      '$_base/${Uri.encodeComponent(entryId)}/review',
    );
    return NotebookWord.fromJson(res.data ?? const {});
  }

  Future<void> remove(String entryId) async {
    await _dio.delete<void>('$_base/${Uri.encodeComponent(entryId)}');
  }
}

final wordNotebookApiProvider = Provider<WordNotebookApi>((ref) {
  return WordNotebookApi(dio: ref.watch(dioProvider));
});

final notebookWordsProvider =
    AsyncNotifierProvider<NotebookController, List<NotebookWord>>(
  NotebookController.new,
);

final class NotebookController extends AsyncNotifier<List<NotebookWord>> {
  @override
  Future<List<NotebookWord>> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) return const [];
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('notebook_disposed'));
    return ref.watch(wordNotebookApiProvider).list(cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(wordNotebookApiProvider).list(),
    );
  }

  Future<void> markReviewed(String id) async {
    await ref.read(wordNotebookApiProvider).markReviewed(id);
    await refresh();
  }

  Future<void> remove(String id) async {
    await ref.read(wordNotebookApiProvider).remove(id);
    await refresh();
  }
}
