import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../people/data/users_api.dart';
import '../../../rooms/presentation/widgets/start_room_sheet.dart';
import '../../data/achievements_api.dart';

/// Web-styled My profile screen matching the attached SadaFM screenshots.
final class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(myProfileProvider);
    final progressAsync = ref.watch(achievementsProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final profile = profileAsync.value;
    final earnedBadges = (progressAsync.value?.badges ?? const [])
        .where((b) => b.unlocked)
        .take(3)
        .toList();

    final primaryLearning =
        profile != null && profile.learningLanguages.isNotEmpty
            ? profile.learningLanguages.first
            : null;
    final nativeCode = profile?.nativeLanguage ?? 'en';
    final nativeLabel = languageDisplayName(nativeCode);
    final learningLabel = primaryLearning != null
        ? languageDisplayName(primaryLearning.languageCode)
        : null;
    final followers = profile?.socialStats?.followerCount ?? 0;
    final following = profile?.socialStats?.followingCount ?? 0;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              ref.read(myProfileProvider.notifier).refresh(),
              ref.read(achievementsProvider.notifier).refresh(),
            ]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 116),
            children: [
              // Top bar: "My profile" + Notebook pill + settings gear
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'My profile',
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () => context.go('/profile/notebook'),
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 18,
                      ),
                    ),
                    child: const Text('Notebook'),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => context.go('/profile/account'),
                    tooltip: 'Settings',
                    icon: Icon(Icons.settings, color: scheme.primary),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Hero identity row
              if (profile != null && profile.id.isNotEmpty) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 40,
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      foregroundImage: profile.avatarUrl != null &&
                              profile.avatarUrl!.startsWith('https://')
                          ? CachedNetworkImageProvider(profile.avatarUrl!)
                          : null,
                      onForegroundImageError: profile.avatarUrl != null &&
                              profile.avatarUrl!.startsWith('https://')
                          ? (error, stackTrace) {
                              debugPrint('Profile avatar error: $error');
                            }
                          : null,
                      child: Text(
                        profile.label.substring(0, 1).toUpperCase(),
                        style: text.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.label,
                            style: text.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (profile.username.isNotEmpty)
                                '@${profile.username}',
                              if (profile.countryCode != null &&
                                  profile.countryCode!.isNotEmpty)
                                profile.countryCode!.toUpperCase(),
                            ].join(' · '),
                            style: text.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _LangChip(
                                label: nativeLabel,
                                bg: scheme.primaryContainer,
                                fg: scheme.onPrimaryContainer,
                              ),
                              if (learningLabel != null) ...[
                                Icon(
                                  Icons.swap_horiz,
                                  size: 16,
                                  color: scheme.onSurfaceVariant,
                                ),
                                _LangChip(
                                  label: learningLabel,
                                  bg: scheme.tertiaryContainer,
                                  fg: scheme.onTertiaryContainer,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Followers / Following row
                Row(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () =>
                          context.go('/profile/connections?list=followers'),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$followers ',
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                              TextSpan(
                                text: 'followers',
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () =>
                          context.go('/profile/connections?list=following'),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$following ',
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                              TextSpan(
                                text: 'following',
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Action buttons row
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => context.go('/profile/edit'),
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primaryContainer,
                          foregroundColor: scheme.onPrimaryContainer,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.edit, size: 18),
                        label: const Text('Edit profile'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton.icon(
                      onPressed: () => context.push('/people/${profile.id}'),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.primary,
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                      label: const Text('Preview profile'),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Languages section
                Text(
                  'Languages',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _LanguageSummaryCard(
                          codeLabel: nativeCode.toUpperCase(),
                          eyebrow: 'I speak',
                          languageName: nativeLabel,
                          levelLabel: 'Native',
                          bg: scheme.primaryContainer,
                          fg: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _LanguageSummaryCard(
                          codeLabel: primaryLearning?.languageCode
                                  .toUpperCase() ??
                              '+',
                          eyebrow: "I'm learning",
                          languageName: learningLabel ?? 'Add language',
                          levelLabel:
                              primaryLearning?.proficiencyLevel ?? 'Set level',
                          bg: scheme.tertiaryContainer,
                          fg: scheme.onTertiaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Complete profile nudge card
                Container(
                  padding: const EdgeInsetsDirectional.all(18),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.auto_awesome,
                              size: 20,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Help people get to know you',
                                  style: text.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Add availability to make it easier to start a conversation.',
                                  style: text.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => context.go('/profile/edit'),
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 22,
                          ),
                        ),
                        child: const Text('Complete profile'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // About me section
                if (profile.bio != null && profile.bio!.trim().isNotEmpty) ...[
                  Text(
                    'About me',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    profile.bio!.trim(),
                    style: text.bodyLarge?.copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(height: 24),
                ],
              ],

              // Achievements preview section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Achievements',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.go('/profile/achievements'),
                    child: const Text('View all'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (earnedBadges.isNotEmpty)
                Row(
                  children: [
                    for (var i = 0; i < earnedBadges.length; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: i < earnedBadges.length - 1 ? 8 : 0,
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: i == 0
                                      ? scheme.secondaryContainer
                                      : (i == 1
                                          ? scheme.tertiaryContainer
                                          : scheme.primaryContainer),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.emoji_events,
                                  size: 28,
                                  color: i == 0
                                      ? scheme.onSecondaryContainer
                                      : (i == 1
                                          ? scheme.onTertiaryContainer
                                          : scheme.onPrimaryContainer),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                earnedBadges[i].title,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                )
              else
                Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: Icon(
                      Icons.emoji_events_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text('View your progress'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/achievements'),
                  ),
                ),

              const SizedBox(height: 20),
              // Subtle About & Privacy links
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => context.push('/about'),
                    child: Text(AppLocalizations.of(context).aboutTitle),
                  ),
                  Text('·', style: TextStyle(color: scheme.onSurfaceVariant)),
                  TextButton(
                    onPressed: () => context.push('/privacy'),
                    child: Text(AppLocalizations.of(context).privacyTitle),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _LangChip extends StatelessWidget {
  const _LangChip({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: text.labelMedium?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

final class _LanguageSummaryCard extends StatelessWidget {
  const _LanguageSummaryCard({
    required this.codeLabel,
    required this.eyebrow,
    required this.languageName,
    required this.levelLabel,
    required this.bg,
    required this.fg,
  });

  final String codeLabel;
  final String eyebrow;
  final String languageName;
  final String levelLabel;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsetsDirectional.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                codeLabel.length > 2 ? codeLabel.substring(0, 2) : codeLabel,
                style: text.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  eyebrow,
                  style: text.labelSmall?.copyWith(
                    color: fg.withValues(alpha: 0.85),
                  ),
                ),
                Text(
                  languageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  levelLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
