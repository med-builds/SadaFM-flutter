import 'package:flutter/material.dart';
import '../../../../l10n/app_localizations.dart';

/// Public Privacy Policy screen (`/privacy`) matching `privacy-page.html`.
final class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.privacyTitle)),
      body: ListView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 32),
        children: [
          Card.filled(
            color: scheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 20,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.privacyEffectiveDate,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.privacyHeroTitle,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.privacyHeroBody,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card.outlined(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.mic_off_outlined),
                  title: Text(l10n.privacyPillarNoRecordingsTitle),
                  subtitle: Text(l10n.privacyPillarNoRecordingsBody),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.tune_outlined),
                  title: Text(l10n.privacyPillarControlTitle),
                  subtitle: Text(l10n.privacyPillarControlBody),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(l10n.privacyPillarNoSellingTitle),
                  subtitle: Text(l10n.privacyPillarNoSellingBody),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(l10n.privacyPillarDeleteTitle),
                  subtitle: Text(l10n.privacyPillarDeleteBody),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _PolicySection(
            number: '01',
            title: l10n.privacySectionSafeTitle,
            body: l10n.privacySectionSafeBody,
          ),
          const SizedBox(height: 14),
          _PolicySection(
            number: '02',
            title: l10n.privacySectionCollectTitle,
            body: l10n.privacySectionCollectBody,
          ),
          const SizedBox(height: 14),
          _PolicySection(
            number: '03',
            title: l10n.privacySectionRightsTitle,
            body: l10n.privacySectionRightsBody,
          ),
          const SizedBox(height: 20),
          Card.filled(
            color: scheme.surfaceContainerLow,
            child: ListTile(
              leading: Icon(Icons.mail_outline, color: scheme.primary),
              title: Text(l10n.privacyContactLabel),
              subtitle: const Text('privacy@sadafm.com • Casablanca, Morocco'),
            ),
          ),
        ],
      ),
    );
  }
}

final class _PolicySection extends StatelessWidget {
  const _PolicySection({
    required this.number,
    required this.title,
    required this.body,
  });

  final String number;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$number · $title',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          body,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
