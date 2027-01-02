import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../dm/data/dm_api.dart';
import '../../../rooms/presentation/widgets/start_room_sheet.dart';
import '../../data/users_api.dart';

/// Web-styled People screen (`/people`) matching SadaFM's 3-segment pill tabs,
/// pill search field, filter button, and Message pill action rows.
final class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

final class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  final _searchCtrl = TextEditingController();
  final Set<String> _busyUserIds = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openMessage(UserSummary user) async {
    if (_busyUserIds.contains(user.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _busyUserIds.add(user.id));
    try {
      final conv = await ref.read(dmApiProvider).openDirect(user.id);
      if (!mounted) return;
      context.push('/chats/${conv.id}');
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't open chat.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyUserIds.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final matchmaking = ref.watch(peopleMatchmakingModeProvider);
    final peopleAsync = ref.watch(peopleDiscoveryProvider);
    final query = _searchCtrl.text.trim().toLowerCase();

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(peopleDiscoveryProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              // Heading
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    AppLocalizations.of(context).navPeople,
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),

              // 3-segment pill track: For you | Explore | Connections
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsetsDirectional.all(4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        _PeopleSegmentTab(
                          label: 'For you',
                          selected: matchmaking,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            ref
                                .read(peopleMatchmakingModeProvider.notifier)
                                .setMatchmaking(true);
                          },
                        ),
                        _PeopleSegmentTab(
                          label: 'Explore',
                          selected: !matchmaking,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            ref
                                .read(peopleMatchmakingModeProvider.notifier)
                                .setMatchmaking(false);
                          },
                        ),
                        _PeopleSegmentTab(
                          label: 'Connections',
                          selected: false,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            context.go('/profile/connections');
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Search pill + filter circle button
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 14),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Search people',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _searchCtrl.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {});
                                    },
                                  ),
                            filled: true,
                            fillColor: scheme.surfaceContainerLow,
                            contentPadding:
                                const EdgeInsetsDirectional.symmetric(
                              vertical: 12,
                              horizontal: 16,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide(
                                color: scheme.primary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton(
                        tooltip: 'Filter people',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          ref
                              .read(peopleMatchmakingModeProvider.notifier)
                              .setMatchmaking(!matchmaking);
                        },
                        style: IconButton.styleFrom(
                          backgroundColor: scheme.surfaceContainerLow,
                          foregroundColor: scheme.onSurface,
                          minimumSize: const Size(48, 48),
                          maximumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.tune, size: 22),
                      ),
                    ],
                  ),
                ),
              ),

              peopleAsync.when(
                loading: () => const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) {
                  final failure =
                      describeHttpFailure(error, "Couldn't load people.");
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(16, 40, 16, 24),
                      child: Column(
                        children: [
                          Text(
                            failure.message,
                            textAlign: TextAlign.center,
                            style: text.bodyLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.tonal(
                            onPressed: () => unawaited(
                              ref
                                  .read(peopleDiscoveryProvider.notifier)
                                  .refresh(),
                            ),
                            child: Text(
                              AppLocalizations.of(context).actionTryAgain,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                data: (users) {
                  final visible = query.isEmpty
                      ? users
                      : users.where((u) {
                          final hay =
                              '${u.label} ${u.username ?? ''} ${u.nativeLanguage ?? ''}'
                                  .toLowerCase();
                          return hay.contains(query);
                        }).toList();

                  if (visible.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          28,
                          16,
                          110,
                        ),
                        child: Text(
                          'No language partners found right now.',
                          style: text.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }
                  return SliverPadding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 112),
                    sliver: SliverList.separated(
                      itemCount: visible.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final user = visible[index];
                        final busy = _busyUserIds.contains(user.id);
                        return _PersonRowCard(
                          user: user,
                          busy: busy,
                          onTap: () => context.go('/people/${user.id}'),
                          onMessage: () => _openMessage(user),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _PeopleSegmentTab extends StatelessWidget {
  const _PeopleSegmentTab({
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
    return Expanded(
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelLarge?.copyWith(
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _PersonRowCard extends StatelessWidget {
  const _PersonRowCard({
    required this.user,
    required this.busy,
    required this.onTap,
    required this.onMessage,
  });

  final UserSummary user;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final initial =
        user.label.isNotEmpty ? user.label.substring(0, 1).toUpperCase() : '?';
    final langLabel = (user.nativeLanguage != null &&
            user.nativeLanguage!.trim().isNotEmpty)
        ? languageDisplayName(user.nativeLanguage!)
        : null;

    return Semantics(
      button: true,
      label: user.label,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                  child: Text(
                    initial,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        user.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (user.username != null && user.username!.isNotEmpty)
                        Text(
                          '@${user.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (langLabel != null)
                        Text(
                          langLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onMessage,
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerLowest,
                    foregroundColor: scheme.onSurface,
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 14,
                    ),
                  ),
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chat_bubble_outline, size: 16),
                  label: const Text('Message'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
