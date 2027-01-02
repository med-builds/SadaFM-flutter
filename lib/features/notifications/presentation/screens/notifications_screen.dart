import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/notifications_api.dart';

/// M3 Expressive Alerts inbox (`DESIGN.md`: neutral unread surface + type icon).
final class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inboxAsync = ref.watch(notificationsInboxProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).navAlerts)),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(notificationsInboxProvider.notifier).refresh(),
        child: inboxAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) {
            final failure =
                describeHttpFailure(error, "Couldn't load alerts.");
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
                      ref.read(notificationsInboxProvider.notifier).refresh(),
                    ),
                    child: Text(AppLocalizations.of(context).actionTryAgain),
                  ),
                ),
              ],
            );
          },
          data: (items) {
            if (items.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24),
                children: const [
                  SizedBox(height: 64),
                  Text('You are all caught up.', textAlign: TextAlign.center),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = items[index];
                return Semantics(
                  button: true,
                  label:
                      '${item.title ?? item.type}, ${item.read ? 'read' : 'unread'}',
                  child: Card(
                    color: item.read
                        ? scheme.surfaceContainerLow
                        : scheme.surfaceContainer,
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      minVerticalPadding: 12,
                      leading: Icon(_iconFor(item.type), color: scheme.primary),
                      title: Text(
                        item.title ?? item.actorName ?? 'Activity',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: item.body == null
                          ? null
                          : Text(
                              item.body!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: item.read
                          ? null
                          : Icon(Icons.circle, size: 10, color: scheme.primary),
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        if (!item.read) {
                          try {
                            await ref
                                .read(notificationsInboxProvider.notifier)
                                .markRead(item.id);
                          } catch (e) {
                            debugPrint('Mark notification read failed: $e');
                          }
                        }
                        if (!context.mounted) return;
                        _openTarget(context, item);
                      },
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  IconData _iconFor(String type) => switch (type) {
        'HOST_WENT_LIVE' || 'ROOM_DIRECT_INVITE' => Icons.graphic_eq,
        'COMMENT_MENTION' || 'COMMENT_REPLY' => Icons.chat_bubble_outline,
        'NEW_FOLLOWER' => Icons.person_add_alt_1_outlined,
        _ => Icons.notifications_none,
      };

  void _openTarget(BuildContext context, NotificationItem item) {
    final refId = item.referenceId;
    switch (item.type) {
      case 'HOST_WENT_LIVE' ||
            'ROOM_DIRECT_INVITE' ||
            'COMMENT_MENTION' ||
            'COMMENT_REPLY'
          when refId != null && refId.isNotEmpty:
        context.push('/room/$refId');
      case 'NEW_FOLLOWER' when item.actorId.isNotEmpty:
        context.go('/people/${item.actorId}');
      default:
        break;
    }
  }
}
