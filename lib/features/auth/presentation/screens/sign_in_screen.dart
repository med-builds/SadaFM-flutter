import 'package:auth0_flutter/auth0_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/session_coordinator.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../profile/data/preferences_api.dart';

/// M3 Expressive Auth0 PKCE + DPoP sign-in screen (`/sign-in`) with EN/FR/AR switcher
/// and links to public About and Privacy Policy screens.
final class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

final class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _signingIn = false;

  Future<void> _handleSignIn() async {
    if (_signingIn) return;
    HapticFeedback.mediumImpact();
    setState(() => _signingIn = true);
    final locale = Localizations.localeOf(context).languageCode;
    try {
      await ref.read(sessionCoordinatorProvider).signIn(uiLocale: locale);
    } catch (error) {
      if ((error is WebAuthenticationException &&
              error.isUserCancelledException) ||
          (error is PlatformException && error.code == 'USER_CANCELLED'))
        return;
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final failure = describeHttpFailure(error, l10n.signInError);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final activeLocale = ref.watch(appLocaleProvider);
    final selectedCode = activeLocale?.languageCode ?? 'en';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 48,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'en', label: Text('EN')),
                          ButtonSegment(value: 'fr', label: Text('FR')),
                          ButtonSegment(value: 'ar', label: Text('عربي')),
                        ],
                        selected: {
                          {'en', 'fr', 'ar'}.contains(selectedCode)
                              ? selectedCode
                              : 'en',
                        },
                        onSelectionChanged: (selection) {
                          HapticFeedback.selectionClick();
                          ref
                              .read(localLocaleOverrideProvider.notifier)
                              .setLocale(Locale(selection.first));
                        },
                      ),
                    ),
                    Column(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Icon(
                            Icons.graphic_eq,
                            size: 40,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          l10n.appTitle,
                          style: theme.textTheme.displaySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.signInTagline,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _signingIn ? null : _handleSignIn,
                          icon: _signingIn
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.login),
                          label: Text(
                            _signingIn ? l10n.signInBusy : l10n.signInCta,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton(
                              onPressed: () => context.push('/about'),
                              child: Text(l10n.aboutTitle),
                            ),
                            Text(
                              '·',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            TextButton(
                              onPressed: () => context.push('/privacy'),
                              child: Text(l10n.privacyTitle),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
