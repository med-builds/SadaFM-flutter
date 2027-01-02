import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/http/api_error.dart';
import '../../../dm/data/dm_api.dart';
import '../../data/users_api.dart';

/// M3 Expressive public member profile screen (`/people/:id`).
final class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen({required this.userId, super.key});

  final String userId;

  @override
  ConsumerState<PublicProfileScreen> createState() =>
      _PublicProfileScreenState();
}

final class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  UserProfile? _profile;
  bool _loading = true;
  String? _error;
  bool _busyFollow = false;
  bool _busyMessage = false;
  bool _busyBlock = false;
  bool _followedByMe = false;
  int _followerCount = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant PublicProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await ref.read(usersApiProvider).getUser(widget.userId);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _followedByMe = profile.socialStats?.followedByMe ?? false;
        _followerCount = profile.socialStats?.followerCount ?? 0;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final failure =
          describeHttpFailure(error, "This profile isn't available right now.");
      setState(() {
        _error = failure.message;
        _loading = false;
      });
    }
  }

  Future<void> _toggleFollow() async {
    if (_busyFollow) return;
    HapticFeedback.lightImpact();
    setState(() => _busyFollow = true);
    final next = !_followedByMe;
    try {
      final api = ref.read(usersApiProvider);
      if (next) {
        await api.follow(widget.userId);
      } else {
        await api.unfollow(widget.userId);
      }
      if (!mounted) return;
      setState(() {
        _followedByMe = next;
        _followerCount = (_followerCount + (next ? 1 : -1)).clamp(0, 1 << 30);
      });
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't update follow.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyFollow = false);
    }
  }

  Future<void> _openDirectMessage() async {
    if (_busyMessage) return;
    HapticFeedback.lightImpact();
    setState(() => _busyMessage = true);
    try {
      final conversation =
          await ref.read(dmApiProvider).openDirect(widget.userId);
      if (mounted) context.push('/chats/${conversation.id}');
    } catch (error) {
      if (!mounted) return;
      final failure =
          describeHttpFailure(error, "Couldn't open direct message.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyMessage = false);
    }
  }

  Future<void> _confirmBlock() async {
    if (_busyBlock) return;
    final label = _profile?.label ?? 'this user';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Block $label?'),
        content: const SingleChildScrollView(
          child: Text(
            'They will no longer be able to message you or invite you to voice rooms.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busyBlock = true);
    try {
      await ref.read(usersApiProvider).block(widget.userId);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Blocked $label.')));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/people');
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't block user.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busyBlock = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = ref.watch(authSessionProvider.select((s) => s.userId));
    final messagingEnabled =
        ref.watch(appConfigProvider.select((c) => c.messagingEnabled));
    final isSelf = currentUserId != null && currentUserId == widget.userId;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final avatarUrl = _profile?.avatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.startsWith('https://');

    return Scaffold(
      appBar: AppBar(
        title: Text(_profile?.label ?? 'Profile'),
        actions: [
          if (!isSelf && _profile != null)
            IconButton(
              tooltip: 'More actions',
              icon: const Icon(Icons.more_vert),
              onPressed: () {
                HapticFeedback.selectionClick();
                unawaited(
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (sheetCtx) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: Icon(
                              Icons.block,
                              color: scheme.error,
                            ),
                            title: Text(
                              'Block user',
                              style: TextStyle(color: scheme.error),
                            ),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_confirmBlock());
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null || _profile == null
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 64),
                      Text(
                        _error ?? "Couldn't load profile.",
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: FilledButton.tonal(
                          onPressed: () => unawaited(_load()),
                          child: const Text('Try again'),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 28),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 30,
                                    backgroundColor: scheme.primaryContainer,
                                    foregroundColor: scheme.onPrimaryContainer,
                                    foregroundImage: hasAvatar
                                        ? CachedNetworkImageProvider(avatarUrl)
                                        : null,
                                    onForegroundImageError:
                                        hasAvatar ? (_, __) {} : null,
                                    child: Text(
                                      _profile!.label.substring(0, 1).toUpperCase(),
                                      style: text.headlineSmall,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _profile!.label,
                                          style: text.titleLarge,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (_profile!.username.isNotEmpty)
                                          Text(
                                            '@${_profile!.username}',
                                            style: text.bodyMedium?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (_profile!.bio != null &&
                                  _profile!.bio!.trim().isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text(_profile!.bio!, style: text.bodyLarge),
                              ],
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (_profile!.countryCode != null &&
                                      _profile!.countryCode!.trim().isNotEmpty)
                                    Chip(
                                      label: Text(
                                        _profile!.countryCode!.toUpperCase(),
                                      ),
                                    ),
                                  Chip(
                                    label: Text(
                                      'Native: ${_profile!.nativeLanguage.toUpperCase()}',
                                    ),
                                  ),
                                  for (final lang in _profile!.learningLanguages)
                                    Chip(
                                      label: Text(
                                        'Learning: ${lang.languageCode.toUpperCase()}',
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 16,
                                runSpacing: 8,
                                children: [
                                  Text(
                                    '$_followerCount followers',
                                    style: text.labelLarge,
                                  ),
                                  Text(
                                    '${_profile!.socialStats?.followingCount ?? 0} following',
                                    style: text.labelLarge,
                                  ),
                                ],
                              ),
                              if (!isSelf) ...[
                                const SizedBox(height: 20),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    if (_followedByMe)
                                      OutlinedButton(
                                        onPressed:
                                            _busyFollow ? null : _toggleFollow,
                                        child: const Text('Following'),
                                      )
                                    else
                                      FilledButton(
                                        onPressed:
                                            _busyFollow ? null : _toggleFollow,
                                        child: const Text('Follow'),
                                      ),
                                    if (messagingEnabled)
                                      FilledButton.tonalIcon(
                                        onPressed: _busyMessage
                                            ? null
                                            : _openDirectMessage,
                                        icon: const Icon(
                                          Icons.chat_bubble_outline,
                                        ),
                                        label: const Text('Message'),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
