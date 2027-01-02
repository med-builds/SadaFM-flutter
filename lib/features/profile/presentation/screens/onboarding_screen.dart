import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/auth/session_coordinator.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../people/data/users_api.dart';

const _supportedLanguages = <(String, String)>[
  ('en', 'English'),
  ('fr', 'Français'),
  ('ar', 'العربية'),
  ('es', 'Español'),
  ('de', 'Deutsch'),
  ('it', 'Italiano'),
  ('pt', 'Português'),
];

const _maxLearningLanguages = 5;
const _maxAvatarBytes = 5 * 1024 * 1024; // 5 MB

/// 3-step M3 Expressive onboarding flow (`/onboarding`) shown only when
/// `GET /v1/users/me` returns `urn:SadaFM:user:problem:user-not-found`.
final class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

final class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _displayNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _imagePicker = ImagePicker();

  int _step = 0; // 0: About you, 1: Your languages, 2: Make it yours
  ProfileGender? _gender;
  String _nativeLanguage = 'en';
  final Set<String> _learningLanguages = {};

  Uint8List? _avatarBytes;
  String _avatarContentType = 'image/jpeg';

  bool _saving = false;
  bool _checkingUsername = false;
  String? _nameError;
  String? _genderError;
  String? _countryError;
  String? _usernameHint;

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > _maxAvatarBytes) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please pick an image under 5 MB.')),
        );
        return;
      }
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      if (!mounted) return;
      setState(() {
        _avatarBytes = bytes;
        _avatarContentType = mime;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't pick that image.")),
      );
    }
  }

  Future<void> _checkUsername() async {
    final candidate = _usernameCtrl.text.trim();
    if (candidate.isEmpty) {
      setState(() => _usernameHint = null);
      return;
    }
    setState(() => _checkingUsername = true);
    try {
      final available =
          await ref.read(usersApiProvider).isUsernameAvailable(candidate);
      if (!mounted) return;
      setState(() {
        _usernameHint =
            available ? 'Username is available.' : 'Username is already taken.';
      });
    } catch (_) {
      if (mounted) setState(() => _usernameHint = null);
    } finally {
      if (mounted) setState(() => _checkingUsername = false);
    }
  }

  void _nextStep() {
    if (_step == 0) {
      final name = _displayNameCtrl.text.trim();
      final country = _countryCtrl.text.trim().toUpperCase();
      final nameErr = name.isEmpty ? 'Display name is required.' : null;
      final genderErr = _gender == null ? 'Please choose an option.' : null;
      final countryErr = country.isNotEmpty &&
              !RegExp(r'^[A-Z]{2}$').hasMatch(country)
          ? 'Use a 2-letter country code (e.g. MA).'
          : null;
      if (nameErr != null || genderErr != null || countryErr != null) {
        setState(() {
          _nameError = nameErr;
          _genderError = genderErr;
          _countryError = countryErr;
        });
        return;
      }
      setState(() {
        _nameError = null;
        _genderError = null;
        _countryError = null;
        _step = 1;
      });
      return;
    }
    if (_step == 1) {
      setState(() => _step = 2);
      return;
    }
    unawaited(_submit());
  }

  Future<void> _submit() async {
    if (_saving || _gender == null) return;
    HapticFeedback.mediumImpact();
    setState(() => _saving = true);
    try {
      final result =
          await ref.read(myProfileProvider.notifier).createInitialProfile(
                displayName: _displayNameCtrl.text.trim(),
                nativeLanguage: _nativeLanguage,
                gender: _gender!,
                username: _usernameCtrl.text.trim(),
                bio: _bioCtrl.text.trim(),
                countryCode: _countryCtrl.text.trim(),
                learningLanguages: _learningLanguages
                    .map((code) => LearningLanguageEntry(languageCode: code))
                    .toList(),
                avatarBytes: _avatarBytes,
                avatarContentType: _avatarContentType,
              );
      if (result.avatarUploadFailed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Profile created! Your photo could not be uploaded — you can add it later in Edit profile.',
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(
        error,
        "Couldn't finish setting up your profile.",
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final stepTitle = switch (_step) {
      0 => l10n.onboardingStepAbout,
      1 => l10n.onboardingStepLanguages,
      _ => l10n.onboardingStepPersonalize,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.onboardingTitle),
        actions: [
          TextButton(
            onPressed: _saving
                ? null
                : () =>
                    unawaited(ref.read(sessionCoordinatorProvider).signOut()),
            child: Text(l10n.onboardingSignOut),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: (_step + 1) / 3,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${_step + 1}/3 · $stepTitle',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.onboardingSubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 24),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: switch (_step) {
                    0 => _buildAboutStep(theme, scheme),
                    1 => _buildLanguagesStep(theme, scheme),
                    _ => _buildPersonalizeStep(theme, scheme),
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 16),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    OutlinedButton(
                      onPressed: _saving ? null : () => setState(() => _step--),
                      child: Text(l10n.onboardingBack),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _nextStep,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _step < 2
                                  ? l10n.onboardingNext
                                  : l10n.onboardingFinish,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAboutStep(ThemeData theme, ColorScheme scheme) {
    return Column(
      key: const ValueKey('onboarding_step_0'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 44,
                backgroundColor: scheme.primaryContainer,
                foregroundImage:
                    _avatarBytes != null ? MemoryImage(_avatarBytes!) : null,
                child: Icon(
                  Icons.person_outline,
                  size: 40,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              PositionedDirectional(
                end: -4,
                bottom: -4,
                child: IconButton.filledTonal(
                  tooltip: 'Add photo',
                  onPressed: _saving ? null : () => unawaited(_pickAvatar()),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _displayNameCtrl,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: 50,
          decoration: InputDecoration(
            labelText: 'Display name',
            errorText: _nameError,
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        const SizedBox(height: 16),
        Text('Gender', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<ProfileGender>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: const [
            ButtonSegment(value: ProfileGender.male, label: Text('Male')),
            ButtonSegment(value: ProfileGender.female, label: Text('Female')),
          ],
          selected: {if (_gender != null) _gender!},
          onSelectionChanged: (selection) {
            HapticFeedback.selectionClick();
            setState(() {
              _gender = selection.isEmpty ? null : selection.first;
              _genderError = null;
            });
          },
        ),
        if (_genderError != null) ...[
          const SizedBox(height: 6),
          Text(
            _genderError!,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _countryCtrl,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          maxLength: 2,
          decoration: InputDecoration(
            labelText: 'Country code (optional)',
            hintText: 'MA, FR, US…',
            errorText: _countryError,
          ),
          onChanged: (_) {
            if (_countryError != null) setState(() => _countryError = null);
          },
        ),
      ],
    );
  }

  Widget _buildLanguagesStep(ThemeData theme, ColorScheme scheme) {
    return Column(
      key: const ValueKey('onboarding_step_1'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Native language', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (code, label) in _supportedLanguages)
              ChoiceChip(
                label: Text(label),
                selected: _nativeLanguage == code,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _nativeLanguage = code;
                    _learningLanguages.remove(code);
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'Languages you are practising (optional, max $_maxLearningLanguages)',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (code, label) in _supportedLanguages)
              if (code != _nativeLanguage)
                FilterChip(
                  label: Text(label),
                  selected: _learningLanguages.contains(code),
                  onSelected: (selected) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (selected) {
                        if (_learningLanguages.length < _maxLearningLanguages) {
                          _learningLanguages.add(code);
                        }
                      } else {
                        _learningLanguages.remove(code);
                      }
                    });
                  },
                ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${_learningLanguages.length}/$_maxLearningLanguages selected',
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildPersonalizeStep(ThemeData theme, ColorScheme scheme) {
    return Column(
      key: const ValueKey('onboarding_step_2'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _usernameCtrl,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Username (optional)',
            prefixText: '@',
            helperText: _usernameHint,
            suffixIcon: IconButton(
              tooltip: 'Check availability',
              onPressed:
                  _checkingUsername ? null : () => unawaited(_checkUsername()),
              icon: _checkingUsername
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_circle_outline),
            ),
          ),
          onChanged: (_) {
            if (_usernameHint != null) setState(() => _usernameHint = null);
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _bioCtrl,
          minLines: 3,
          maxLines: 5,
          maxLength: 240,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Short bio (optional)',
            hintText: 'What languages or topics do you enjoy talking about?',
          ),
        ),
      ],
    );
  }
}
