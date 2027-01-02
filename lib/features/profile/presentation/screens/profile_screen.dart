import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../people/data/users_api.dart';

/// M3 Expressive Profile hub linking to Edit, Notebook, Achievements, Connections, and Account.
final class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(myProfileProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(myProfileProvider.notifier).refresh(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
          children: [
            if (profileAsync.value case final profile? when profile.id.isNotEmpty) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: scheme.primaryContainer,
                        foregroundColor: scheme.onPrimaryContainer,
                        foregroundImage: profile.avatarUrl != null &&
                                profile.avatarUrl!.startsWith('https://')
                            ? NetworkImage(profile.avatarUrl!)
                            : null,
                        onForegroundImageError: profile.avatarUrl != null &&
                                profile.avatarUrl!.startsWith('https://')
                            ? (_, __) {}
                            : null,
                        child: Text(
                          profile.label.substring(0, 1).toUpperCase(),
                          style: text.titleLarge,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profile.label,
                              style: text.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (profile.username.isNotEmpty)
                              Text(
                                '@${profile.username}',
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('Edit profile'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/edit'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.menu_book_outlined),
                    title: const Text('My notebook'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/notebook'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.emoji_events_outlined),
                    title: const Text('Your progress'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/achievements'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: const Text('Connections'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/connections'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('Account settings'),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.go('/profile/account'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(AppLocalizations.of(context).aboutTitle),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.push('/about'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.verified_user_outlined),
                    title: Text(AppLocalizations.of(context).privacyTitle),
                    trailing: const Icon(Icons.navigate_next),
                    onTap: () => context.push('/privacy'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
