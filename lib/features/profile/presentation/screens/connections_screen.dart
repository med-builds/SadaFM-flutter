import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../people/data/users_api.dart';

/// M3 Expressive Connections screen (`/profile/connections?list=followers|following|blocks`).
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

  Future<void> _toggleFollow(UserSummary user) async {
    if (_busyIds.contains(user.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _busyIds.add(user.id));
    try {
      final api = ref.read(usersApiProvider);
      if (user.following) {
        await api.unfollow(user.id);
      } else {
        await api.follow(user.id);
      }
      await _load();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't update follow.");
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
    final query = _searchCtrl.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? _users
        : _users.where((u) {
            final haystack = '${u.label} ${u.username ?? ''}'.toLowerCase();
            return haystack.contains(query);
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _activeList == ConnectionListType.blocks
              ? 'Blocked people'
              : 'Connections',
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 10),
            child: SegmentedButton<ConnectionListType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ConnectionListType.followers,
                  label: Text('Followers', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ButtonSegment(
                  value: ConnectionListType.following,
                  label: Text('Following', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ButtonSegment(
                  value: ConnectionListType.blocks,
                  label: Text('Blocked', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              selected: {_activeList},
              onSelectionChanged: (sel) {
                HapticFeedback.selectionClick();
                setState(() => _activeList = sel.first);
                unawaited(_load());
              },
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              textCapitalization: TextCapitalization.none,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Filter by name or @username',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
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
                              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
                              itemCount: visible.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final user = visible[index];
                                final busy = _busyIds.contains(user.id);
                                return Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    minVerticalPadding: 12,
                                    onTap: _activeList ==
                                            ConnectionListType.blocks
                                        ? null
                                        : () =>
                                            context.push('/people/${user.id}'),
                                    title: Text(
                                      user.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: user.username != null &&
                                            user.username!.isNotEmpty
                                        ? Text('@${user.username}')
                                        : null,
                                    trailing: _activeList ==
                                            ConnectionListType.blocks
                                        ? OutlinedButton(
                                            onPressed: busy
                                                ? null
                                                : () => _unblock(user),
                                            child: const Text('Unblock'),
                                          )
                                        : user.following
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
