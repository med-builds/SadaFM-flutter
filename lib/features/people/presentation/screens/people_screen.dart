import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/users_api.dart';

/// M3 Expressive language-partner discovery screen (`/people`).
final class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

final class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  final Set<String> _busyUserIds = {};

  Future<void> _toggleFollow(UserSummary user) async {
    if (_busyUserIds.contains(user.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _busyUserIds.add(user.id));
    try {
      final api = ref.read(usersApiProvider);
      if (user.following) {
        await api.unfollow(user.id);
      } else {
        await api.follow(user.id);
      }
      await ref.read(peopleDiscoveryProvider.notifier).refresh();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't update follow.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyUserIds.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final matchmaking = ref.watch(peopleMatchmakingModeProvider);
    final peopleAsync = ref.watch(peopleDiscoveryProvider);

    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).navPeople)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('Matches', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ButtonSegment(
                  value: false,
                  label: Text('Explore', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              selected: {matchmaking},
              onSelectionChanged: (sel) {
                HapticFeedback.selectionClick();
                ref
                    .read(peopleMatchmakingModeProvider.notifier)
                    .setMatchmaking(sel.first);
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () =>
                  ref.read(peopleDiscoveryProvider.notifier).refresh(),
              child: peopleAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) {
                  final failure =
                      describeHttpFailure(error, "Couldn't load people.");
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
                            ref.read(peopleDiscoveryProvider.notifier).refresh(),
                          ),
                          child: Text(AppLocalizations.of(context).actionTryAgain),
                        ),
                      ),
                    ],
                  );
                },
                data: (users) {
                  if (users.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: const [
                        SizedBox(height: 64),
                        Text(
                          'No language partners found right now.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
                    itemCount: users.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final user = users[index];
                      final busy = _busyUserIds.contains(user.id);
                      return Semantics(
                        button: true,
                        label: '${user.label}, ${user.following ? 'following' : 'not following'}',
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            minVerticalPadding: 12,
                            onTap: () => context.go('/people/${user.id}'),
                            title: Text(
                              user.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: user.bio == null || user.bio!.isEmpty
                                ? null
                                : Text(
                                    user.bio!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            trailing: user.following
                                ? OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () => _toggleFollow(user),
                                    child: const Text('Following'),
                                  )
                                : FilledButton.tonal(
                                    onPressed: busy
                                        ? null
                                        : () => _toggleFollow(user),
                                    child: const Text('Follow'),
                                  ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
