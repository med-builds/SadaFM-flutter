import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../data/achievements_api.dart';

enum _AchievementFilter { all, earned, wordClues, consistency }

/// M3 Expressive Achievements & Progress screen (`/profile/achievements`).
final class AchievementsScreen extends ConsumerStatefulWidget {
  const AchievementsScreen({super.key});

  @override
  ConsumerState<AchievementsScreen> createState() => _AchievementsScreenState();
}

final class _AchievementsScreenState extends ConsumerState<AchievementsScreen> {
  _AchievementFilter _filter = _AchievementFilter.all;

  @override
  Widget build(BuildContext context) {
    final progressAsync = ref.watch(achievementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Your progress')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(achievementsProvider.notifier).refresh(),
        child: progressAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) {
            final failure =
                describeHttpFailure(error, "Couldn't load your progress.");
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 64),
                Text(failure.message, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.tonal(
                    onPressed: () => unawaited(
                      ref.read(achievementsProvider.notifier).refresh(),
                    ),
                    child: const Text('Try again'),
                  ),
                ),
              ],
            );
          },
          data: (progress) {
            final summary = progress.summary;
            final sorted = [...progress.badges]..sort((a, b) {
                final u = (b.unlocked ? 1 : 0) - (a.unlocked ? 1 : 0);
                if (u != 0) return u;
                return b.progressPercent.compareTo(a.progressPercent);
              });
            final filtered = switch (_filter) {
              _AchievementFilter.all => sorted,
              _AchievementFilter.earned =>
                sorted.where((b) => b.unlocked).toList(),
              _AchievementFilter.wordClues =>
                sorted.where((b) => b.category == 'word_clues').toList(),
              _AchievementFilter.consistency =>
                sorted.where((b) => b.category == 'consistency').toList(),
            };

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 28),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _StatPill(
                      label: 'Badges',
                      value: '${summary.unlockedCount}/${summary.totalCount}',
                    ),
                    _StatPill(
                      label: 'Day streak',
                      value: '${summary.currentDayStreak}d',
                    ),
                    _StatPill(
                      label: 'Points',
                      value: '${progress.totalPoints}',
                    ),
                    _StatPill(
                      label: 'Words solved',
                      value: '${summary.wordSolvesCount}',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SegmentedButton<_AchievementFilter>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: _AchievementFilter.all,
                      label: Text('All', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: _AchievementFilter.earned,
                      label: Text('Earned', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: _AchievementFilter.wordClues,
                      label: Text('Words', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: _AchievementFilter.consistency,
                      label: Text('Room', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (selection) {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = selection.first);
                  },
                ),
                const SizedBox(height: 16),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Text(
                      'No badges in this category yet.',
                      textAlign: TextAlign.center,
                      style: text.bodyLarge,
                    ),
                  )
                else
                  for (final badge in filtered) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  badge.unlocked
                                      ? Icons.emoji_events
                                      : Icons.emoji_events_outlined,
                                  color: badge.unlocked
                                      ? sada.positive
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    badge.title,
                                    style: text.titleMedium,
                                  ),
                                ),
                                if (badge.unlocked)
                                  Icon(
                                    Icons.check_circle,
                                    size: 20,
                                    color: sada.positive,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              badge.description,
                              style: text.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: (badge.progressPercent / 100).clamp(0, 1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              badge.progressLabel.isNotEmpty
                                  ? badge.progressLabel
                                  : '${badge.current}/${badge.target}',
                              style: text.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

final class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: text.titleLarge),
            Text(
              label,
              style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
