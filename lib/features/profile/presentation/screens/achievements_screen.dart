import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../data/achievements_api.dart';

enum _AchievementFilter { all, earned, wordClues, consistency }

/// Web-styled Achievements & Progress screen (`/profile/achievements`)
/// with radial progress ring, 2x2 metrics, pill tabs, and 3-column badge grid.
final class AchievementsScreen extends ConsumerStatefulWidget {
  const AchievementsScreen({super.key});

  @override
  ConsumerState<AchievementsScreen> createState() => _AchievementsScreenState();
}

final class _AchievementsScreenState extends ConsumerState<AchievementsScreen> {
  _AchievementFilter _filter = _AchievementFilter.all;
  List<EngagementBadge>? _cachedBadgesSource;
  List<EngagementBadge> _cachedSortedBadges = const [];

  List<EngagementBadge> _getSortedBadges(List<EngagementBadge> badges) {
    if (identical(_cachedBadgesSource, badges)) {
      return _cachedSortedBadges;
    }
    final sorted = [...badges]..sort((a, b) {
        final u = (b.unlocked ? 1 : 0) - (a.unlocked ? 1 : 0);
        if (u != 0) return u;
        return b.progressPercent.compareTo(a.progressPercent);
      });
    _cachedBadgesSource = badges;
    _cachedSortedBadges = sorted;
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final progressAsync = ref.watch(achievementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        scrolledUnderElevation: 0,
        title: Text(
          'Your progress',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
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
            final ratio = summary.totalCount > 0
                ? (summary.unlockedCount / summary.totalCount).clamp(0.0, 1.0)
                : 0.0;
            final sorted = _getSortedBadges(progress.badges);
            final filtered = switch (_filter) {
              _AchievementFilter.all => sorted,
              _AchievementFilter.earned =>
                sorted.where((b) => b.unlocked).toList(),
              _AchievementFilter.wordClues =>
                sorted.where((b) => b.category == 'word_clues').toList(),
              _AchievementFilter.consistency =>
                sorted.where((b) => b.category == 'consistency').toList(),
            };

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Achievements',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                "You've unlocked ${summary.unlockedCount} of ${summary.totalCount} achievements",
                                style: text.bodyLarge?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 72,
                              height: 72,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CircularProgressIndicator(
                                    value: ratio,
                                    strokeWidth: 6,
                                    backgroundColor: scheme.surfaceContainerHigh,
                                    valueColor: AlwaysStoppedAnimation(
                                      scheme.primary,
                                    ),
                                    strokeCap: StrokeCap.round,
                                  ),
                                  Center(
                                    child: Text(
                                      '${summary.unlockedCount}/${summary.totalCount}',
                                      style: text.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Practice so far',
                              style: text.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            Text(
                              'All time',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // 2x2 metrics grid
                        Row(
                          children: [
                            Expanded(
                              child: _MetricBlock(
                                label: 'Words solved',
                                value: '${summary.wordSolvesCount}',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _MetricBlock(
                                label: 'Points',
                                value: '${progress.totalPoints}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _MetricBlock(
                                label: 'Day streak',
                                value: '${summary.currentDayStreak}',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _MetricBlock(
                                label: 'Unlocked',
                                value: '${summary.unlockedCount}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        // Pill segmented tabs
                        Container(
                          padding: const EdgeInsetsDirectional.all(4),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final entry in const [
                                (_AchievementFilter.all, 'All'),
                                (_AchievementFilter.earned, 'Earned'),
                                (_AchievementFilter.wordClues, 'Words'),
                                (_AchievementFilter.consistency, 'Room'),
                              ])
                                _ProgressFilterPill(
                                  label: entry.$2,
                                  selected: _filter == entry.$1,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _filter = entry.$1);
                                  },
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
                if (filtered.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Text(
                        'No badges in this category yet.',
                        textAlign: TextAlign.center,
                        style: text.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 112),
                    sliver: SliverGrid.builder(
                      itemCount: filtered.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.68,
                      ),
                      itemBuilder: (context, index) {
                        final badge = filtered[index];
                        final palette = _badgePalette(index, scheme, sada);
                        final isWord = badge.category == 'word_clues';
                        return _BadgeGridCard(
                          badge: badge,
                          bgColor: badge.unlocked
                              ? palette.$1
                              : scheme.surfaceContainerHigh,
                          fgColor: badge.unlocked
                              ? palette.$2
                              : scheme.onSurfaceVariant,
                          isLeafShape: isWord,
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  (Color, Color) _badgePalette(
    int index,
    ColorScheme scheme,
    SadaSemanticColors sada,
  ) {
    return switch (index % 4) {
      0 => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      1 => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      2 => (sada.poll.container, sada.poll.onContainer),
      _ => (scheme.primaryContainer, scheme.onPrimaryContainer),
    };
  }
}

final class _MetricBlock extends StatelessWidget {
  const _MetricBlock({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: text.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

final class _ProgressFilterPill extends StatelessWidget {
  const _ProgressFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 14,
            vertical: 8,
          ),
          child: Text(
            label,
            style: text.labelLarge?.copyWith(
              color: selected
                  ? scheme.onPrimaryContainer
                  : scheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

final class _BadgeGridCard extends StatelessWidget {
  const _BadgeGridCard({
    required this.badge,
    required this.bgColor,
    required this.fgColor,
    required this.isLeafShape,
  });

  final EngagementBadge badge;
  final Color bgColor;
  final Color fgColor;
  final bool isLeafShape;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final text = Theme.of(context).textTheme;
    final ratio = (badge.progressPercent / 100).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 8, 10),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: isLeafShape
                  ? const BorderRadius.only(
                      topLeft: Radius.circular(6),
                      bottomRight: Radius.circular(6),
                      topRight: Radius.circular(28),
                      bottomLeft: Radius.circular(28),
                    )
                  : BorderRadius.circular(999),
            ),
            child: Icon(
              isLeafShape
                  ? Icons.spellcheck
                  : (badge.unlocked
                      ? Icons.emoji_events
                      : Icons.emoji_events_outlined),
              size: 26,
              color: fgColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            badge.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Text(
              badge.description,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (badge.unlocked)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle, size: 15, color: sada.positive),
                const SizedBox(width: 4),
                Text(
                  'Earned',
                  style: text.labelSmall?.copyWith(
                    color: sada.positive,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )
          else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 4,
                backgroundColor: scheme.surfaceContainerHigh,
                valueColor: AlwaysStoppedAnimation(scheme.primary),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              badge.progressLabel.isNotEmpty
                  ? badge.progressLabel
                  : '${badge.current}/${badge.target}',
              style: text.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
