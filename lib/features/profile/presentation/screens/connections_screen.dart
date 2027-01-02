import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../dm/data/dm_api.dart';
import '../../../people/data/users_api.dart';
import '../../../rooms/presentation/widgets/start_room_sheet.dart';

/// Web-styled Connections screen (`/profile/connections?list=followers|following|blocks`).
final class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({
    this.initialList = ConnectionListType.followers,
    super.key,
  });

  final ConnectionListType initialList;

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

final class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen> {
  final _searchCtrl = TextEditingController();
  late ConnectionListType _activeList;
  List<UserSummary> _users = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _activeList = widget.initialList;
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant ConnectionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialList != widget.initialList) {
      _activeList = widget.initialList;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final myId = ref.read(authSessionProvider).userId;
    if (myId == null || myId.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Sign in to view your connections.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref
          .read(usersApiProvider)
          .connections(userId: myId, list: _activeList);
      if (!mounted) return;
      setState(() {
        _users = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final failure =
          describeHttpFailure(error, "Couldn't load connections.");
      setState(() {
        _error = failure.message;
        _loading = false;
      });
    }
  }

  Future<void> _openMessage(UserSummary user) async {
    if (_busyIds.contains(user.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _busyIds.add(user.id));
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
      if (mounted) setState(() => _busyIds.remove(user.id));
    }
  }

  Future<void> _unblock(UserSummary user) async {
    if (_busyIds.contains(user.id)) return;
    HapticFeedback.mediumImpact();
    setState(() => _busyIds.add(user.id));
    try {
      await ref.read(usersApiProvider).unblock(user.id);
      await _load();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't unblock user.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyIds.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final query = _searchCtrl.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? _users
        : _users.where((u) {
            final haystack = '${u.label} ${u.username ?? ''}'.toLowerCase();
            return haystack.contains(query);
          }).toList();

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        scrolledUnderElevation: 0,
        // Uses native platform BackButton (iOS swipe-back / Android predictive back).
        title: Text(
          _activeList == ConnectionListType.blocks
              ? 'Blocked people'
              : 'Connections',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 10),
            child: Container(
              padding: const EdgeInsetsDirectional.all(4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  for (final entry in const [
                    (ConnectionListType.followers, 'Followers'),
                    (ConnectionListType.following, 'Following'),
                    (ConnectionListType.blocks, 'Blocked'),
                  ])
                    Expanded(
                      child: Material(
                        color: _activeList == entry.$1
                            ? scheme.primaryContainer
                            : Colors.transparent,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _activeList = entry.$1);
                            unawaited(_load());
                          },
                          child: Padding(
                            padding: const EdgeInsetsDirectional.symmetric(
                              vertical: 10,
                            ),
                            child: Text(
                              entry.$2,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.labelLarge?.copyWith(
                                color: _activeList == entry.$1
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                                fontWeight: _activeList == entry.$1
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
            child: TextField(
              controller: _searchCtrl,
              textCapitalization: TextCapitalization.none,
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
                contentPadding: const EdgeInsetsDirectional.symmetric(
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
                  borderSide: BorderSide(color: scheme.primary, width: 1.5),
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 48),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            Center(
                              child: FilledButton.tonal(
                                onPressed: () => unawaited(_load()),
                                child: const Text('Try again'),
                              ),
                            ),
                          ],
                        )
                      : visible.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(24),
                              children: const [
                                SizedBox(height: 48),
                                Text(
                                  'No accounts to show here.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            )
                          : ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                16,
                                4,
                                16,
                                112,
                              ),
                              itemCount: visible.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final user = visible[index];
                                final busy = _busyIds.contains(user.id);
                                final initial = user.label.isNotEmpty
                                    ? user.label.substring(0, 1).toUpperCase()
                                    : '?';
                                final langLabel =
                                    (user.nativeLanguage != null &&
                                            user.nativeLanguage!
                                                .trim()
                                                .isNotEmpty)
                                        ? languageDisplayName(
                                            user.nativeLanguage!,
                                          )
                                        : null;
                                return Material(
                                  color: scheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(20),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: _activeList ==
                                            ConnectionListType.blocks
                                        ? null
                                        : () =>
                                            context.push('/people/${user.id}'),
                                    child: Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                        14,
                                        12,
                                        12,
                                        12,
                                      ),
                                      child: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 24,
                                            backgroundColor:
                                                scheme.secondaryContainer,
                                            foregroundColor:
                                                scheme.onSecondaryContainer,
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
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  user.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      text.titleSmall?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                    color: scheme.onSurface,
                                                  ),
                                                ),
                                                if (user.username != null &&
                                                    user.username!.isNotEmpty)
                                                  Text(
                                                    '@${user.username}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: text.bodySmall
                                                        ?.copyWith(
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                if (langLabel != null)
                                                  Text(
                                                    langLabel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: text.labelMedium
                                                        ?.copyWith(
                                                      color: scheme.primary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          _activeList ==
                                                  ConnectionListType.blocks
                                              ? OutlinedButton(
                                                  onPressed: busy
                                                      ? null
                                                      : () => _unblock(user),
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    shape:
                                                        const StadiumBorder(),
                                                    minimumSize: const Size(0, 48),
                                                  ),
                                                  child: const Text('Unblock'),
                                                )
                                              : FilledButton.tonalIcon(
                                                  onPressed: busy
                                                      ? null
                                                      : () =>
                                                          _openMessage(user),
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: scheme
                                                        .surfaceContainerLowest,
                                                    foregroundColor:
                                                        scheme.onSurface,
                                                    shape:
                                                        const StadiumBorder(),
                                                    minimumSize: const Size(0, 48),
                                                    padding:
                                                        const EdgeInsetsDirectional
                                                            .symmetric(
                                                      horizontal: 14,
                                                    ),
                                                  ),
                                                  icon: const Icon(
                                                    Icons.chat_bubble_outline,
                                                    size: 16,
                                                  ),
                                                  label: const Text('Message'),
                                                ),
                                        ],
                                      ),
                                    ),
                                  ),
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
