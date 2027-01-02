import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/http/api_error.dart';
import '../../../people/data/users_api.dart';

const _nativeLanguages = <(String, String)>[
  ('en', 'English'),
  ('fr', 'French'),
  ('ar', 'Arabic'),
  ('es', 'Spanish'),
];

const _maxAvatarBytes = 5 * 1024 * 1024; // 5 MB

/// M3 Expressive Edit Profile screen (`/profile/edit`) with avatar upload
/// and unsaved-changes guard.
final class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

final class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _displayNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _imagePicker = ImagePicker();

  String _nativeLanguage = 'en';
  String _initialUsername = '';
  bool _hydrated = false;
  bool _dirty = false;
  bool _saving = false;
  bool _uploadingAvatar = false;
  bool _checkingUsername = false;
  Uint8List? _pendingAvatarBytes;
  String? _displayNameError;
  String? _usernameHint;

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  void _hydrateFrom(UserProfile profile) {
    if (_hydrated) return;
    _hydrated = true;
    _displayNameCtrl.text = profile.displayName;
    _usernameCtrl.text = profile.username;
    _initialUsername = profile.username;
    _bioCtrl.text = profile.bio ?? '';
    _countryCtrl.text = profile.countryCode ?? '';
    _nativeLanguage = profile.nativeLanguage.isNotEmpty
        ? profile.nativeLanguage
        : 'en';
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_uploadingAvatar || _saving) return;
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

      setState(() {
        _pendingAvatarBytes = bytes;
        _uploadingAvatar = true;
      });
      await ref.read(myProfileProvider.notifier).uploadAvatar(
            bytes: bytes,
            contentType: mime,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _pendingAvatarBytes = null);
      final failure = describeHttpFailure(error, "Couldn't upload photo.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _checkUsernameAvailability() async {
    final candidate = _usernameCtrl.text.trim();
    if (candidate.isEmpty || candidate == _initialUsername) {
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

  Future<void> _save() async {
    if (_saving || _uploadingAvatar) return;
    final displayName = _displayNameCtrl.text.trim();
    if (displayName.isEmpty) {
      setState(() => _displayNameError = 'Display name is required.');
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() {
      _saving = true;
      _displayNameError = null;
    });
    try {
      await ref.read(myProfileProvider.notifier).saveProfile(
            displayName: displayName,
            username: _usernameCtrl.text.trim(),
            bio: _bioCtrl.text.trim(),
            nativeLanguage: _nativeLanguage,
            countryCode: _countryCtrl.text.trim().isEmpty
                ? null
                : _countryCtrl.text.trim(),
          );
      if (!mounted) return;
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/profile');
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't save profile.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const SingleChildScrollView(
          child: Text('Your unsaved profile edits will be lost.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _dirty = false);
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/profile');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(myProfileProvider);
    final canSave = !_saving && !_uploadingAvatar && profileAsync.hasValue;
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _dirty) unawaited(_confirmDiscard());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit profile'),
          actions: [
            TextButton(
              onPressed: canSave ? _save : null,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
        body: profileAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) {
            final failure =
                describeHttpFailure(error, "Couldn't load your profile.");
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 64),
                Text(failure.message, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.tonal(
                    onPressed: () => unawaited(
                      ref.read(myProfileProvider.notifier).refresh(),
                    ),
                    child: const Text('Try again'),
                  ),
                ),
              ],
            );
          },
          data: (profile) {
            _hydrateFrom(profile);
            final hasRemoteAvatar =
                profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty;
            final ImageProvider<Object>? avatarImage = _pendingAvatarBytes != null
                ? MemoryImage(_pendingAvatarBytes!)
                : (hasRemoteAvatar ? CachedNetworkImageProvider(profile.avatarUrl!) : null);
            final initial =
                profile.label.isNotEmpty ? profile.label[0].toUpperCase() : '?';

            return ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 32),
              children: [
                Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      CircleAvatar(
                        radius: 44,
                        backgroundColor: scheme.primaryContainer,
                        foregroundImage: avatarImage,
                        onForegroundImageError:
                            avatarImage != null ? (_, __) {} : null,
                        child: _uploadingAvatar
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                initial,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(color: scheme.onPrimaryContainer),
                              ),
                      ),
                      PositionedDirectional(
                        end: -4,
                        bottom: -4,
                        child: IconButton.filledTonal(
                          tooltip: 'Change photo',
                          onPressed: _uploadingAvatar || _saving
                              ? null
                              : () => unawaited(_pickAndUploadAvatar()),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _displayNameCtrl,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {
                    _dirty = true;
                    _displayNameError = null;
                  }),
                  decoration: InputDecoration(
                    labelText: 'Display name',
                    errorText: _displayNameError,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _usernameCtrl,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.none,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {
                    _dirty = true;
                    _usernameHint = null;
                  }),
                  onEditingComplete: () =>
                      unawaited(_checkUsernameAvailability()),
                  decoration: InputDecoration(
                    labelText: 'Username',
                    prefixText: '@',
                    helperText: _checkingUsername
                        ? 'Checking availability…'
                        : _usernameHint,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _bioCtrl,
                  enabled: !_saving,
                  minLines: 3,
                  maxLines: 5,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() => _dirty = true),
                  decoration: const InputDecoration(labelText: 'Bio'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _countryCtrl,
                  enabled: !_saving,
                  maxLength: 2,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
                  ],
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(() => _dirty = true),
                  decoration: const InputDecoration(
                    labelText: 'Country code (e.g. MA, FR, US)',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Native language',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (code, label) in _nativeLanguages)
                      ChoiceChip(
                        label: Text(label),
                        selected: _nativeLanguage == code,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() {
                                  _nativeLanguage = code;
                                  _dirty = true;
                                }),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _saving || _uploadingAvatar ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save changes'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
