import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/session_coordinator.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../notifications/data/push_notifications_service.dart';
import '../../../people/data/users_api.dart';
import '../../data/preferences_api.dart';

/// Web-styled categorized Settings hub (`/profile/account`) with pastel
/// circular icon badges and individual rounded row cards.
final class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        scrolledUnderElevation: 0,
        // Uses native platform BackButton (iOS swipe-back / Android predictive back).
        title: Text(
          l10n.settingsTitle,
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 36),
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
              child: Text(
                l10n.settingsSectionExperience,
                style: text.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            _SettingsHubCard(
              icon: Icons.palette,
              iconBg: scheme.tertiaryContainer,
              iconFg: scheme.onTertiaryContainer,
              title: l10n.settingsAppearanceTitle,
              subtitle: l10n.settingsAppearanceSubtitle,
              onTap: () => context.go('/profile/account/appearance'),
            ),
            const SizedBox(height: 8),
            _SettingsHubCard(
              icon: Icons.notifications,
              iconBg: scheme.secondaryContainer,
              iconFg: scheme.onSecondaryContainer,
              title: l10n.settingsNotificationsTitle,
              subtitle: l10n.settingsNotificationsSubtitle,
              onTap: () => context.go('/profile/account/notifications'),
            ),
            const SizedBox(height: 8),
            _SettingsHubCard(
              icon: Icons.mic,
              iconBg: scheme.primaryContainer,
              iconFg: scheme.onPrimaryContainer,
              title: l10n.settingsVoiceTitle,
              subtitle: l10n.settingsVoiceSubtitle,
              onTap: () => context.go('/profile/account/voice'),
            ),
            const SizedBox(height: 8),
            _SettingsHubCard(
              icon: Icons.sports_esports,
              iconBg: scheme.tertiaryContainer,
              iconFg: scheme.onTertiaryContainer,
              title: l10n.settingsActivitiesTitle,
              subtitle: l10n.settingsActivitiesSubtitle,
              onTap: () => context.go('/profile/account/activities'),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
              child: Text(
                l10n.settingsSectionAccount,
                style: text.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            _SettingsHubCard(
              icon: Icons.shield,
              iconBg: scheme.primaryContainer,
              iconFg: scheme.onPrimaryContainer,
              title: 'Privacy & safety',
              subtitle: 'Messages, room invites and blocked people',
              onTap: () => context.go('/profile/account/privacy'),
            ),
            const SizedBox(height: 8),
            _SettingsHubCard(
              icon: Icons.person,
              iconBg: scheme.secondaryContainer,
              iconFg: scheme.onSecondaryContainer,
              title: 'Account',
              subtitle: 'Email, sign-out and deletion',
              onTap: () => context.go('/profile/account/account'),
            ),
          ],
        ),
      ),
    );
  }
}

final class _SettingsHubCard extends StatelessWidget {
  const _SettingsHubCard({
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 22, color: iconFg),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.navigate_next,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Detail screen for `/profile/account/:section`.
final class AccountSectionScreen extends ConsumerStatefulWidget {
  const AccountSectionScreen({required this.section, super.key});

  final String section;

  @override
  ConsumerState<AccountSectionScreen> createState() =>
      _AccountSectionScreenState();
}

final class _AccountSectionScreenState
    extends ConsumerState<AccountSectionScreen> {
  bool _busy = false;

  String get _title => switch (widget.section) {
        'appearance' => 'Appearance',
        'notifications' => 'Notifications',
        'voice' => 'Voice rooms',
        'privacy' => 'Privacy & safety',
        'activities' => 'Activities',
        _ => 'Account',
      };

  Future<void> _patch(Map<String, Object?> delta) async {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      await ref.read(userPreferencesProvider.notifier).patch(delta);
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't save setting.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      await ref.read(sessionCoordinatorProvider).signOut();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't sign out right now.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete account?'),
        content: const SingleChildScrollView(
          child: Text(
            'This permanently deletes your SadaFM profile, notebook, and messages. This action cannot be undone.',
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
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      await ref.read(usersApiProvider).deleteMyAccount();
      await ref.read(sessionCoordinatorProvider).signOut();
    } catch (error) {
      if (!mounted) return;
      final failure =
          describeHttpFailure(error, "Couldn't delete account right now.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enablePush() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ok = await ref
          .read(pushNotificationsServiceProvider)
          .requestPermissionAndRegister();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Push alerts enabled on this device.'
                : 'Push permission was not granted.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final failure =
          describeHttpFailure(error, "Couldn't enable push alerts.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefsAsync = ref.watch(userPreferencesProvider);
    final scheme = Theme.of(context).colorScheme;
    final errorColor = scheme.error;
    final text = Theme.of(context).textTheme;

    if (widget.section == 'account') {
      return Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          backgroundColor: scheme.surface,
          scrolledUnderElevation: 0,
          title: Text(
            _title,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        body: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 36),
          children: [
            Text(
              'Email, sign-out and deletion',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Text(
              'Sign-in details',
              style: text.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            // Sign-in card (aqua rounded-square icon badge)
            Material(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.mail_outline,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Email address',
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Managed by your sign-in provider',
                            style: text.titleSmall?.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Sign out card (lavender rounded-square icon badge)
            Material(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _busy ? null : _signOut,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.logout,
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Sign out',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.navigate_next,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            // Delete account card (native full-row destructive target)
            Material(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _busy ? null : _confirmDeleteAccount,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 14, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.delete_outline,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Delete account',
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: errorColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              "This action can't be undone.",
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.navigate_next,
                        color: errorColor,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: prefsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) {
          final failure =
              describeHttpFailure(error, "Couldn't load settings.");
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 64),
              Text(failure.message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Center(
                child: FilledButton.tonal(
                  onPressed: () => unawaited(
                    ref.read(userPreferencesProvider.notifier).refresh(),
                  ),
                  child: const Text('Try again'),
                ),
              ),
            ],
          );
        },
        data: (prefs) => ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 28),
          children: switch (widget.section) {
            'appearance' => [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Theme', style: text.titleMedium),
                        const SizedBox(height: 12),
                        SegmentedButton<AppThemePreference>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: AppThemePreference.system,
                              label: Text('System', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            ButtonSegment(
                              value: AppThemePreference.light,
                              label: Text('Light', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            ButtonSegment(
                              value: AppThemePreference.dark,
                              label: Text('Dark', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                          selected: {prefs.theme},
                          onSelectionChanged: _busy
                              ? null
                              : (sel) => unawaited(
                                    _patch({'theme': sel.first.wireValue}),
                                  ),
                        ),
                        const SizedBox(height: 20),
                        Text('Language', style: text.titleMedium),
                        const SizedBox(height: 12),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: 'en',
                              label: Text('English', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            ButtonSegment(
                              value: 'fr',
                              label: Text('Français', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            ButtonSegment(
                              value: 'ar',
                              label: Text('العربية', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                          selected: {
                            {'en', 'fr', 'ar'}.contains(prefs.uiLanguage)
                                ? prefs.uiLanguage
                                : 'en',
                          },
                          onSelectionChanged: _busy
                              ? null
                              : (sel) {
                                  final code = sel.first;
                                  ref
                                      .read(localLocaleOverrideProvider.notifier)
                                      .setLocale(Locale(code));
                                  unawaited(_patch({'uiLanguage': code}));
                                },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            'notifications' => [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.notifications_active_outlined),
                        title: const Text('Enable device push alerts'),
                        trailing: FilledButton.tonal(
                          onPressed: _busy ? null : _enablePush,
                          child: const Text('Enable'),
                        ),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('Hosts going live'),
                        value: prefs.hostWentLive,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'hostWentLive': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('Room direct invites'),
                        value: prefs.roomDirectInvite,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'roomDirectInvite': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('Mentions & replies'),
                        value: prefs.commentMentions,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'commentMentions': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('Private messages'),
                        value: prefs.privateMessages,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'privateMessages': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('Message requests'),
                        value: prefs.messageRequests,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'messageRequests': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('New followers'),
                        value: prefs.newFollower,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'newFollower': v},
                                })),
                      ),
                    ],
                  ),
                ),
              ],
            'voice' => [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Hand-raise sound'),
                        value: prefs.stageHandRaiseSound,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'stageHandRaiseSound': v},
                                })),
                      ),
                      SwitchListTile(
                        title: const Text('Hand-raise vibration'),
                        value: prefs.stageHandRaiseVibration,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'notifications': {'stageHandRaiseVibration': v},
                                })),
                      ),
                    ],
                  ),
                ),
              ],
            'privacy' => [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Who can invite you to rooms', style: text.titleSmall),
                        const SizedBox(height: 10),
                        SegmentedButton<RoomInvitePolicy>(
                          showSelectedIcon: false,
                          segments: [
                            for (final policy in RoomInvitePolicy.values)
                              ButtonSegment(
                                value: policy,
                                label: Text(
                                  policy.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          selected: {prefs.allowRoomInvites},
                          onSelectionChanged: _busy
                              ? null
                              : (sel) => unawaited(_patch({
                                    'privacy': {
                                      'allowRoomInvites': sel.first.wireValue,
                                    },
                                  })),
                        ),
                        const SizedBox(height: 18),
                        Text('Who can message you', style: text.titleSmall),
                        const SizedBox(height: 10),
                        SegmentedButton<MessagingContactPolicy>(
                          showSelectedIcon: false,
                          segments: [
                            for (final policy in MessagingContactPolicy.values)
                              ButtonSegment(
                                value: policy,
                                label: Text(
                                  policy.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          selected: {prefs.messagingContactPolicy},
                          onSelectionChanged: _busy
                              ? null
                              : (sel) => unawaited(_patch({
                                    'privacy': {
                                      'messagingContactPolicy':
                                          sel.first.wireValue,
                                    },
                                  })),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Show online status'),
                        value: prefs.showOnlineStatus,
                        onChanged: _busy
                            ? null
                            : (v) => unawaited(_patch({
                                  'privacy': {'showOnlineStatus': v},
                                })),
                      ),
                      if (prefs.showReadReceipts != null)
                        SwitchListTile(
                          title: const Text('Share read receipts'),
                          value: prefs.showReadReceipts!,
                          onChanged: _busy
                              ? null
                              : (v) => unawaited(_patch({
                                    'privacy': {'showReadReceipts': v},
                                  })),
                        ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.block_outlined),
                        title: const Text('Blocked people'),
                        trailing: const Icon(Icons.navigate_next),
                        onTap: () =>
                            context.push('/profile/connections?list=blocks'),
                      ),
                    ],
                  ),
                ),
              ],
            'activities' => [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    title: const Text('Personalized game suggestions'),
                    subtitle: const Text(
                      'Tailor quiz and activity packs to your room languages.',
                    ),
                    value: prefs.personalizationEnabled,
                    onChanged: _busy
                        ? null
                        : (v) => unawaited(_patch({
                              'engagement': {'personalizationEnabled': v},
                            })),
                  ),
                ),
              ],
            _ => const [],
          },
        ),
      ),
    );
  }
}
