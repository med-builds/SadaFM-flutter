import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/session_coordinator.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/http/api_error.dart';
import '../../../notifications/data/push_notifications_service.dart';
import '../../../people/data/users_api.dart';
import '../../data/preferences_api.dart';

/// Categorized M3 Expressive Settings index (`/profile/account`), matching
/// `profile-account-page.ts` (`appearance`, `notifications`, `voice`, `privacy`, `activities`, `account`).
final class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 28),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
            child: Text(
              l10n.settingsSectionExperience,
              style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: Text(l10n.settingsAppearanceTitle),
                  subtitle: Text(l10n.settingsAppearanceSubtitle),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/appearance'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.settingsNotificationsTitle),
                  subtitle: Text(l10n.settingsNotificationsSubtitle),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/notifications'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.mic_none),
                  title: Text(l10n.settingsVoiceTitle),
                  subtitle: Text(l10n.settingsVoiceSubtitle),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/voice'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.sports_esports_outlined),
                  title: Text(l10n.settingsActivitiesTitle),
                  subtitle: Text(l10n.settingsActivitiesSubtitle),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/activities'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
            child: Text(
              l10n.settingsSectionAccount,
              style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.shield_outlined),
                  title: const Text('Privacy & safety'),
                  subtitle: const Text('Messages, room invites and blocked people'),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/privacy'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('Account'),
                  subtitle: const Text('Sign out and account deletion'),
                  trailing: const Icon(Icons.navigate_next),
                  onTap: () => context.go('/profile/account/account'),
                ),
              ],
            ),
          ),
        ],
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
    final errorColor = Theme.of(context).colorScheme.error;
    final text = Theme.of(context).textTheme;

    if (widget.section == 'account') {
      return Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 28),
          children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    enabled: !_busy,
                    leading: const Icon(Icons.logout),
                    title: const Text('Sign out'),
                    onTap: _signOut,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    enabled: !_busy,
                    leading: Icon(Icons.delete_forever_outlined, color: errorColor),
                    title: Text(
                      'Delete account',
                      style: TextStyle(color: errorColor),
                    ),
                    onTap: _confirmDeleteAccount,
                  ),
                ],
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
                            context.go('/profile/connections?list=blocks'),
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
