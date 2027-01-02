import 'package:sadafm_mobile/features/connections/presentation/widgets/blocked_person_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';
import 'package:sadafm_mobile/l10n/country_labels.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/people/presentation/providers/member_directory.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';

class BlockedMembersScreen extends ConsumerStatefulWidget {
  const BlockedMembersScreen({super.key});
  @override
  ConsumerState<BlockedMembersScreen> createState() => _BlocksState();
}

class _BlocksState extends ConsumerState<BlockedMembersScreen> {
  final busy = <String>{};
  final _unblockedIds = <String>{};
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  Future<void> _setBlocked(String id, String name, bool blocked) async {
    if (!busy.add(id)) return;
    setState(() {
      if (blocked) {
        _unblockedIds.remove(id);
      } else {
        _unblockedIds.add(id);
      }
    });
    try {
      await ref.read(memberRelationshipActionsProvider).setBlocked(id, blocked);
      if (!mounted) return;
      ref.invalidate(blockedMembersProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            blocked
                ? context.l.blockedPersonSaved(name)
                : context.l.unblockedPersonSaved(name),
          ),
          action: SnackBarAction(
            label: context.l.undo,
            onPressed: () => _setBlocked(id, name, !blocked),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          if (blocked) {
            _unblockedIds.add(id);
          } else {
            _unblockedIds.remove(id);
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(requestMessage(context, e))));
      }
    } finally {
      if (mounted) {
        ref.invalidate(memberPageProvider);
        setState(() => busy.remove(id));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final imageOrigin = Uri.parse(ref.watch(configurationProvider).userOrigin);
    final state = ref.watch(blockedMembersProvider);
    final members = state.asData?.value;
    final query = _search.text.trim().toLowerCase();
    final filtered = members
        ?.where((member) => !_unblockedIds.contains(member.id))
        .where(
          (member) => [
            member.name,
            if (member.username case final username?) ...[
              username,
              '@$username',
            ],
            if (member.language case final language?)
              languageLabel(c, language),
            ?countryLabel(c, member.countryCode),
          ].any((value) => value.toLowerCase().contains(query)),
        )
        .toList();
    // Lazily built rows: a long block list must not build every tile upfront.
    final rowCount = filtered?.length ?? 0;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: SadaLayout.stacksForLargeText(c) ? 88 : null,
        title: Text(c.l.blockedPeople, maxLines: 2),
      ),
      body: SafeArea(
        child: PageBody.builder(
          topPadding: Space.sm,
          itemCount: 2 + rowCount,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: InputDecorationTheme(
                  filled: false,
                  constraints: const BoxConstraints(),
                  child: SearchBar(
                    controller: _search,
                    leading: const Icon(Icons.search),
                    hintText: c.l.searchBlockedPeople,
                    trailing: [
                      if (_search.text.isNotEmpty)
                        IconButton(
                          onPressed: _clearSearch,
                          tooltip: c.l.clearSearch,
                          icon: const Icon(Icons.clear),
                        ),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              );
            }
            if (index == 1) {
              if (state.isLoading && members == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: Space.xl),
                  child: Center(child: SadaLoadingIndicator(showLabel: true)),
                );
              }
              if (state.hasError && members == null) {
                return RequestFeedback(
                  state.error!,
                  () => ref.invalidate(blockedMembersProvider),
                );
              }
              if (members != null && members.isEmpty) {
                return EmptyContent(icon: Icons.block, text: c.l.noBlocks);
              }
              if (filtered != null && filtered.isEmpty) {
                return EmptyContent(
                  icon: Icons.person_search_outlined,
                  text: c.l.noPeopleFoundTryShorter,
                  action: TextButton(
                    onPressed: _clearSearch,
                    child: Text(c.l.clearSearch),
                  ),
                );
              }
              return const SizedBox.shrink();
            }
            final member = filtered![index - 2];
            return Padding(
              padding: EdgeInsets.only(top: index > 2 ? Space.xxs : 0),
              child: BlockedPersonTile(
                name: member.name,
                avatarUrl: member.avatarUrl,
                imageOrigin: imageOrigin,
                details: [
                  if (member.username case final username?) '@$username',
                  if (member.language case final language?)
                    languageLabel(c, language),
                  ?countryLabel(c, member.countryCode),
                ],
                busy: busy.contains(member.id),
                onUnblock: () => _setBlocked(member.id, member.name, false),
              ),
            );
          },
        ),
      ),
    );
  }
}
