import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../l10n/app_localizations.dart';

/// Public About screen (`/about`) matching `about-page.html`.
final class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.aboutTitle)),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 32),
        children: [
          Card.filled(
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.graphic_eq,
                    size: 36,
                    color: scheme.onPrimaryContainer,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.aboutHeroTitle,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.aboutHeroSubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: () =>
                            context.go(isAuthenticated ? '/rooms' : '/sign-in'),
                        child: Text(l10n.aboutBrowseCta),
                      ),
                      OutlinedButton(
                        onPressed: () => context.push('/privacy'),
                        child: Text(l10n.privacyTitle),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _InfoCard(
            icon: Icons.forum_outlined,
            title: l10n.aboutWhatIsTitle,
            body: l10n.aboutWhatIsBody,
          ),
          const SizedBox(height: 12),
          _InfoCard(
            icon: Icons.videocam_off_outlined,
            title: l10n.aboutAudioOnlyTitle,
            body: l10n.aboutAudioOnlyBody,
          ),
          const SizedBox(height: 20),
          Text(l10n.aboutHowItWorksTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Card.outlined(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.explore_outlined),
                  title: Text(l10n.aboutStepBrowseTitle),
                  subtitle: Text(l10n.aboutStepBrowseBody),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.headphones_outlined),
                  title: Text(l10n.aboutStepListenTitle),
                  subtitle: Text(l10n.aboutStepListenBody),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.mic_none_outlined),
                  title: Text(l10n.aboutStepSpeakTitle),
                  subtitle: Text(l10n.aboutStepSpeakBody),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(l10n.aboutFaqTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Card.outlined(
            child: Column(
              children: [
                ExpansionTile(
                  title: Text(l10n.aboutFaqFreeQ),
                  childrenPadding:
                      const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(l10n.aboutFaqFreeA),
                    ),
                  ],
                ),
                const Divider(height: 1),
                ExpansionTile(
                  title: Text(l10n.aboutFaqCameraQ),
                  childrenPadding:
                      const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(l10n.aboutFaqCameraA),
                    ),
                  ],
                ),
                const Divider(height: 1),
                ExpansionTile(
                  title: Text(l10n.aboutFaqLevelQ),
                  childrenPadding:
                      const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(l10n.aboutFaqLevelA),
                    ),
                  ],
                ),
                const Divider(height: 1),
                ExpansionTile(
                  title: Text(l10n.aboutFaqAccountQ),
                  childrenPadding:
                      const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(l10n.aboutFaqAccountA),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.filled(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
