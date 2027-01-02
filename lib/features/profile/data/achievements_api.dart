import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/dpop_auth_service.dart';
import '../../../core/http/dpop_interceptor.dart';

final class EngagementBadge {
  const EngagementBadge({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.categoryLabel,
    required this.unlocked,
    required this.current,
    required this.target,
    required this.progressPercent,
    required this.progressLabel,
  });

  factory EngagementBadge.fromJson(Map<String, Object?> json) => EngagementBadge(
        id: (json['id'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        category: (json['category'] as String?) ?? 'consistency',
        categoryLabel: (json['categoryLabel'] as String?) ?? '',
        unlocked: json['unlocked'] == true,
        current: (json['current'] as num?)?.toInt() ?? 0,
        target: (json['target'] as num?)?.toInt() ?? 1,
        progressPercent: (json['progressPercent'] as num?)?.toDouble() ?? 0,
        progressLabel: (json['progressLabel'] as String?) ?? '',
      );

  final String id;
  final String title;
  final String description;
  final String category;
  final String categoryLabel;
  final bool unlocked;
  final int current;
  final int target;
  final double progressPercent;
  final String progressLabel;
}

final class EngagementProgressSummary {
  const EngagementProgressSummary({
    this.unlockedCount = 0,
    this.totalCount = 0,
    this.wordSolvesCount = 0,
    this.quizCorrectCount = 0,
    this.activeDaysCount = 0,
    this.currentDayStreak = 0,
  });

  factory EngagementProgressSummary.fromJson(Map<String, Object?> json) =>
      EngagementProgressSummary(
        unlockedCount: (json['unlockedCount'] as num?)?.toInt() ?? 0,
        totalCount: (json['totalCount'] as num?)?.toInt() ?? 0,
        wordSolvesCount: (json['wordSolvesCount'] as num?)?.toInt() ?? 0,
        quizCorrectCount: (json['quizCorrectCount'] as num?)?.toInt() ?? 0,
        activeDaysCount: (json['activeDaysCount'] as num?)?.toInt() ?? 0,
        currentDayStreak: (json['currentDayStreak'] as num?)?.toInt() ?? 0,
      );

  final int unlockedCount;
  final int totalCount;
  final int wordSolvesCount;
  final int quizCorrectCount;
  final int activeDaysCount;
  final int currentDayStreak;
}

final class EngagementProgress {
  const EngagementProgress({
    this.totalPoints = 0,
    this.longestDayStreak = 0,
    this.summary = const EngagementProgressSummary(),
    this.badges = const [],
  });

  factory EngagementProgress.fromJson(Map<String, Object?> json) {
    final summaryRaw = json['summary'];
    final badgesRaw = json['badges'];
    return EngagementProgress(
      totalPoints: (json['totalPoints'] as num?)?.toInt() ?? 0,
      longestDayStreak: (json['longestDayStreak'] as num?)?.toInt() ?? 0,
      summary: summaryRaw is Map
          ? EngagementProgressSummary.fromJson(summaryRaw.cast<String, Object?>())
          : const EngagementProgressSummary(),
      badges: badgesRaw is List
          ? badgesRaw
              .whereType<Map>()
              .map((e) => EngagementBadge.fromJson(e.cast<String, Object?>()))
              .toList()
          : const [],
    );
  }

  final int totalPoints;
  final int longestDayStreak;
  final EngagementProgressSummary summary;
  final List<EngagementBadge> badges;
}

/// 1:1 port of `src/app/shared/data-access/engagement-gamification-api.ts`.
final class AchievementsApi {
  AchievementsApi({required Dio dio}) : _dio = dio;

  static const _path = '/v1/engagement-gamification/me';
  final Dio _dio;

  Future<EngagementProgress> getMyProgress({CancelToken? cancelToken}) async {
    final res = await _dio.get<Map<String, Object?>>(
      _path,
      cancelToken: cancelToken,
    );
    return EngagementProgress.fromJson(res.data ?? const {});
  }
}

final achievementsApiProvider = Provider<AchievementsApi>((ref) {
  return AchievementsApi(dio: ref.watch(dioProvider));
});

final achievementsProvider =
    AsyncNotifierProvider<AchievementsController, EngagementProgress>(
  AchievementsController.new,
);

final class AchievementsController extends AsyncNotifier<EngagementProgress> {
  @override
  Future<EngagementProgress> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) {
      return const EngagementProgress();
    }
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('achievements_disposed'));
    return ref
        .watch(achievementsApiProvider)
        .getMyProgress(cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(achievementsApiProvider).getMyProgress(),
    );
  }
}
