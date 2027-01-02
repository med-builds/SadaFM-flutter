import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/dm_models.dart';
import '../providers/dm_inbox_controller.dart';

/// M3 Expressive Direct Messages inbox (`PRIMARY` | `REQUESTS` | `ARCHIVED`).
final class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(selectedDmTabProvider);
    final inboxAsync = ref.watch(dmInboxProvider);

    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).navChats)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
            child: SegmentedButton<DmTab>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: DmTab.primary,
                  label: Text('Primary', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ButtonSegment(
                  value: DmTab.requests,
                  label: Text('Requests', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ButtonSegment(
                  value: DmTab.archived,
                  label: Text('Archived', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              selected: {tab},
              onSelectionChanged: (selection) {
                HapticFeedback.selectionClick();
                ref.read(selectedDmTabProvider.notifier).select(selection.first);
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(dmInboxProvider.notifier).refresh(),
              child: inboxAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) {
                  final failure =
                      describeHttpFailure(error, "Couldn't load chats.");
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 64),
                      Text(
                        failure.message,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: FilledButton.tonal(
                          onPressed: () => unawaited(
                            ref.read(dmInboxProvider.notifier).refresh(),
                          ),
                          child: Text(AppLocalizations.of(context).actionTryAgain),
                        ),
                      ),
                    ],
                  );
                },
                data: (conversations) {
                  if (conversations.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 64),
                        Text(
                          switch (tab) {
                            DmTab.primary => 'No conversations yet.',
                            DmTab.requests => 'No message requests.',
                            DmTab.archived => 'No archived chats.',
                          },
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 24),
                    itemCount: conversations.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final conv = conversations[index];
                      return _ConversationTile(
                        conversation: conv,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          context.go('/chats/${conv.id}');
                        },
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

final class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.onTap,
  });

  final DmConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final preview = switch (conversation.lastMessageKind) {
      DmKind.voiceNote => 'Voice note',
      DmKind.gif => 'GIF',
      DmKind.roomInvite => 'Live room invite',
      _ => conversation.lastMessagePreview ?? 'Tap to open conversation',
    };

    return Semantics(
      button: true,
      label:
          'Conversation with ${conversation.peerId}, $preview, ${conversation.unreadCount} unread',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          minVerticalPadding: 12,
          leading: CircleAvatar(
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Text(
              conversation.peerId.isNotEmpty
                  ? conversation.peerId.substring(0, 1).toUpperCase()
                  : '?',
            ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  conversation.peerId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (conversation.muted)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Icon(
                    Icons.notifications_off_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          subtitle: Text(
            preview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          trailing: conversation.unreadCount > 0
              ? Badge(
                  backgroundColor: scheme.primary,
                  textColor: scheme.onPrimary,
                  label: Text('${conversation.unreadCount}'),
                )
              : null,
        ),
      ),
    );
  }
}
