import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoSheetRoute;
import 'package:sadafm_mobile/design_system/content_sheet.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/platform/device_timezone.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_edit_values.dart';
import 'package:sadafm_mobile/features/profile/models/profile_creation.dart';
import 'package:sadafm_mobile/features/profile/models/profile_details.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_details_editor.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_edit_controls.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_editor_form.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/avatar_upload_control.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/language_matrix_section.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/onboarding_country_picker.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

class ProfileEditorSheet extends ConsumerStatefulWidget {
  const ProfileEditorSheet({required this.member, super.key});

  final MemberProfile member;

  @override
  ConsumerState<ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends ConsumerState<ProfileEditorSheet>
    with RestorationMixin {
  static final _usernamePattern = RegExp(r'^[a-z0-9_.]{3,30}$');

  late ProfileEditValues _baseline = ProfileEditValues.fromMember(
    widget.member,
  );
  late final _baselineDraft = RestorableString(jsonEncode(_baseline.toJson()));
  late final _name = RestorableTextEditingController(text: widget.member.name);
  late final _bio = RestorableTextEditingController(text: widget.member.bio);
  late final _username = RestorableTextEditingController(
    text: widget.member.username,
  );
  late final _detailsDraft = RestorableString(
    jsonEncode(widget.member.details.toJson()),
  );
  late final _interests = widget.member.details.interests.toSet();
  late final _learningObjectives = widget.member.details.learningObjectives
      .toSet();
  late final _availability = widget.member.details.availability.toSet();
  late String _country = _baseline.countryCode;
  String? _timezone;
  String? _deviceTimezone;
  bool _timezoneLoading = true;
  bool _timezoneRequested = false;
  Timer? _usernameTimer;
  var _usernameRevision = 0;
  var _usernameStatus = ProfileUsernameStatus.unchanged;
  var _isSaving = false;
  Object? _error;

  @override
  String? get restorationId => 'profile_editor';

  @override
  void initState() {
    super.initState();
    _timezone = widget.member.details.timezone;
    if (_availability.isNotEmpty) {
      _loadDeviceTimezone();
    } else {
      _timezoneLoading = false;
    }
  }

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_baselineDraft, 'profile_baseline');
    registerForRestoration(_name, 'display_name');
    registerForRestoration(_bio, 'bio');
    registerForRestoration(_username, 'username');
    registerForRestoration(_detailsDraft, 'profile_details');
    _baseline = ProfileEditValues.fromJson(
      jsonDecode(_baselineDraft.value) as Map<String, dynamic>,
    );
    if (_baseline.id != widget.member.id) {
      // A restored route must never show or submit another account's draft.
      _baseline = ProfileEditValues.fromMember(widget.member);
      _baselineDraft.value = jsonEncode(_baseline.toJson());
      _name.value.text = _baseline.name;
      _bio.value.text = _baseline.bio;
      _username.value.text = _baseline.username;
      _detailsDraft.value = jsonEncode(_baseline.details.toJson());
      _country = _baseline.countryCode;
    }
    final details = ProfileDetails.fromJson(
      jsonDecode(_detailsDraft.value) as Map<String, dynamic>,
    );
    _interests
      ..clear()
      ..addAll(details.interests);
    _learningObjectives
      ..clear()
      ..addAll(details.learningObjectives);
    _availability
      ..clear()
      ..addAll(details.availability);
    _timezone = details.timezone;
    _ensureTimezoneLoaded(_availability.isNotEmpty);
    if (_usernameChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkUsername(_username.value.text);
      });
    }
  }

  bool get _usernameChanged =>
      _username.value.text.trim() != _baseline.username;

  ProfileDetails get _editedDetails => ProfileDetails(
    interests: _interests.toList(),
    learningObjectives: _learningObjectives.toList(),
    availability: _availability.toList(),
    timezone: _timezone ?? (_availability.isEmpty ? null : _deviceTimezone),
  );

  bool get _detailsChanged => !_editedDetails.matches(_baseline.details);

  bool get _countryChanged => _country != _baseline.countryCode;

  /// Draft fields only: avatar and language edits save immediately through
  /// their own controls, so they never make the sheet "unsaved".
  bool get _isDirty =>
      _name.value.text.trim() != _baseline.name.trim() ||
      _bio.value.text.trim() != _baseline.bio.trim() ||
      _usernameChanged ||
      _countryChanged ||
      _detailsChanged;

  bool get _canSave =>
      !_isSaving &&
      _error is! ProfileEditConflict &&
      _baseline.id == widget.member.id &&
      ProfileCreation.validName(_name.value.text) &&
      ProfileCreation.validBio(_bio.value.text) &&
      (!_usernameChanged ||
          _usernameStatus == ProfileUsernameStatus.available) &&
      (!_detailsChanged ||
          _availability.isEmpty ||
          _editedDetails.timezone != null);

  @override
  void dispose() {
    _usernameTimer?.cancel();
    _baselineDraft.dispose();
    _name.dispose();
    _bio.dispose();
    _username.dispose();
    _detailsDraft.dispose();
    super.dispose();
  }

  void _saveDetailsDraft() {
    _detailsDraft.value = jsonEncode(_editedDetails.toJson());
  }

  void _checkUsername(String value) {
    _usernameTimer?.cancel();
    final revision = ++_usernameRevision;
    final candidate = value.trim();
    final nextStatus = candidate == _baseline.username
        ? ProfileUsernameStatus.unchanged
        : _usernamePattern.hasMatch(candidate)
        ? ProfileUsernameStatus.checking
        : ProfileUsernameStatus.invalid;

    setState(() {
      _usernameStatus = nextStatus;
      if (_error is! ProfileEditConflict) _error = null;
    });
    if (nextStatus != ProfileUsernameStatus.checking) return;

    _usernameTimer = Timer(
      const Duration(milliseconds: 350),
      () => _loadUsernameAvailability(candidate, revision),
    );
  }

  Future<void> _loadDeviceTimezone() async {
    _timezoneRequested = true;
    if (mounted) setState(() => _timezoneLoading = true);
    final timezone = await currentIanaTimezone();
    if (!mounted) return;
    setState(() {
      _deviceTimezone = timezone;
      _timezoneLoading = false;
    });
  }

  void _toggleInterest(String code) {
    setState(() {
      if (_interests.contains(code)) {
        _interests.remove(code);
      } else if (_interests.length < 8) {
        _interests.add(code);
      }
      _saveDetailsDraft();
    });
  }

  void _toggleObjective(String code) {
    setState(() {
      if (_learningObjectives.contains(code)) {
        _learningObjectives.remove(code);
      } else if (_learningObjectives.length < 4) {
        _learningObjectives.add(code);
      }
      _saveDetailsDraft();
    });
  }

  void _applyAvailabilityPreset(List<AvailabilityEntry> entries) {
    setState(() {
      _availability
        ..clear()
        ..addAll(entries);
      _saveDetailsDraft();
    });
    _ensureTimezoneLoaded(entries.isNotEmpty);
  }

  void _toggleAvailability(AvailabilityEntry entry) {
    setState(() {
      if (!_availability.add(entry)) _availability.remove(entry);
      _saveDetailsDraft();
    });
    _ensureTimezoneLoaded(_availability.isNotEmpty);
  }

  void _ensureTimezoneLoaded(bool needed) {
    if (needed && !_timezoneRequested) _loadDeviceTimezone();
  }

  void _useDeviceTimezone() {
    setState(() {
      _timezone = _deviceTimezone;
      _saveDetailsDraft();
    });
  }

  Future<void> _loadUsernameAvailability(String candidate, int revision) async {
    var status = ProfileUsernameStatus.failed;
    try {
      final available = await ref
          .read(memberProfileProvider.notifier)
          .isUsernameAvailable(candidate);
      status = available
          ? ProfileUsernameStatus.available
          : ProfileUsernameStatus.taken;
    } catch (_) {
      // Keep profile editing available while clearly requiring a successful check.
    }

    if (!mounted ||
        revision != _usernameRevision ||
        _username.value.text.trim() != candidate) {
      return;
    }
    setState(() => _usernameStatus = status);
  }

  Future<void> _save() async {
    if (!_canSave) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      await ref
          .read(memberProfileProvider.notifier)
          .edit(
            _name.value.text.trim(),
            _bio.value.text.trim(),
            username: _usernameChanged ? _username.value.text.trim() : null,
            details: _detailsChanged ? _editedDetails : null,
            countryCode: _countryChanged ? _country : null,
            baseline: _baseline,
          );
      if (!mounted) return;
      // Capture before popping so the confirmation survives the sheet.
      final messenger = ScaffoldMessenger.of(context);
      final saved = context.l.profileChangesSaved;
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text(saved)));
    } catch (error) {
      if (mounted) {
        final message = switch (error) {
          ApiFailure(
            problemType: 'urn:SadaFM:user:problem:username-change-too-soon',
          ) =>
            context.l.usernameChangeTooSoon,
          ApiFailure(problemType: 'urn:SadaFM:user:problem:username-taken') =>
            context.l.usernameTaken,
          _ => null,
        };
        setState(() => _error = message ?? error);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _resolveConflict(
    ProfileEditConflict conflict, {
    required bool keepMine,
  }) {
    final draft = ProfileEditValues(
      _baseline.id,
      _name.value.text,
      _bio.value.text,
      _username.value.text,
      _editedDetails,
      countryCode: _country,
    );
    final changes = draft.changesFrom(_baseline);
    if (!keepMine) {
      changes.removeWhere((key, _) => conflict.fields.contains(key));
    }
    final rebased = ProfileEditValues.fromJson({
      ...conflict.latest.toJson(),
      ...changes,
    });
    setState(() {
      _baseline = conflict.latest;
      _baselineDraft.value = jsonEncode(_baseline.toJson());
      _name.value.text = rebased.name;
      _bio.value.text = rebased.bio;
      _username.value.text = rebased.username;
      _country = rebased.countryCode;
      _interests
        ..clear()
        ..addAll(rebased.details.interests);
      _learningObjectives
        ..clear()
        ..addAll(rebased.details.learningObjectives);
      _availability
        ..clear()
        ..addAll(rebased.details.availability);
      _timezone = rebased.details.timezone;
      _saveDetailsDraft();
      _error = null;
    });
    _ensureTimezoneLoaded(_availability.isNotEmpty);
    _checkUsername(_username.value.text);
  }

  Widget _conflictFeedback(
    BuildContext context,
    ProfileEditConflict conflict,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      _feedback(context, context.l.profileChangedElsewhere),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: Space.xs,
        children: [
          TextButton(
            onPressed: () => _resolveConflict(conflict, keepMine: false),
            child: Text(context.l.profileUseLatest),
          ),
          TextButton(
            onPressed: () => _resolveConflict(conflict, keepMine: true),
            child: Text(context.l.profileKeepChanges),
          ),
        ],
      ),
    ],
  );

  Future<void> _requestClose() async {
    if (_isSaving) return;
    if (_isDirty) {
      final discard = await confirmAction(
        context,
        context.l.unsavedChangesTitle,
        description: context.l.unsavedChangesBody,
        action: context.l.discard,
        cancelLabel: context.l.keepEditing,
        isDestructive: true,
      );
      if (!discard || !mounted) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final appleSheet = ModalRoute.of(context) is CupertinoSheetRoute;
    return PopScope(
      canPop: !_isSaving && !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isSaving) _requestClose();
      },
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: appleSheet
                ? double.infinity
                : MediaQuery.sizeOf(context).height * .88,
          ),
          child: Column(
            mainAxisSize: appleSheet ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (appleSheet)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    Space.md,
                    Space.sm,
                    Space.sm,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.l.editProfile,
                            style: context.text.sheetTitle,
                          ),
                        ),
                      ),
                      CupertinoButton(
                        minimumSize: const Size.square(48),
                        onPressed: _isSaving ? null : _requestClose,
                        child: Text(context.l.cancel),
                      ),
                    ],
                  ),
                ),
              Flexible(
                fit: appleSheet ? FlexFit.tight : FlexFit.loose,
                child: SingleChildScrollView(
                  controller: sadaSheetScrollController(context),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    Space.md,
                    0,
                    Space.md,
                    Space.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.sm,
                    children: [
                      if (!appleSheet)
                        Row(
                          spacing: Space.sm,
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  context.l.editProfile,
                                  style: context.text.sheetTitle,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: MaterialLocalizations.of(context)
                                  .closeButtonTooltip,
                              onPressed: _isSaving ? null : _requestClose,
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      _EditorIdentity(
                        member: widget.member,
                        countryCode: _country.isEmpty ? null : _country,
                        enabled: !_isSaving,
                        onCountryChanged: (code) =>
                            setState(() => _country = code ?? ''),
                      ),
                      const SizedBox(height: Space.sm),
                      ProfileEditorForm(
                        nameController: _name.value,
                        bioController: _bio.value,
                        usernameController: _username.value,
                        usernameStatus: _usernameStatus,
                        isSaving: _isSaving,
                        detailsEditor: ProfileDetailsEditor(
                          interests: _interests,
                          learningObjectives: _learningObjectives,
                          availability: _availability,
                          timezone: _timezone,
                          deviceTimezone: _deviceTimezone,
                          timezoneLoading: _timezoneLoading,
                          isSaving: _isSaving,
                          onToggleInterest: _toggleInterest,
                          onToggleObjective: _toggleObjective,
                          onApplyPreset: _applyAvailabilityPreset,
                          onToggleAvailability: _toggleAvailability,
                          onUseDeviceTimezone: _useDeviceTimezone,
                          onRetryTimezone: _loadDeviceTimezone,
                        ),
                        onUsernameChanged: _checkUsername,
                        onNameChanged: (_) => setState(() {}),
                        onBioChanged: (_) => setState(() {}),
                        onRetryUsernameCheck: () =>
                            _checkUsername(_username.value.text),
                      ),
                      const SizedBox(height: Space.sm),
                      // Same editable matrix as My profile; language edits
                      // save immediately, outside the draft Save bar.
                      LanguageMatrixSection(
                        key: ValueKey('editor-languages-${widget.member.id}'),
                        userId: 'me',
                        editable: true,
                      ),
                    ],
                  ),
                ),
              ),
              ProfileEditSaveBar(
                onSave: _canSave ? _save : null,
                saving: _isSaving,
                message: switch (_error) {
                  final ProfileEditConflict conflict => _conflictFeedback(
                    context,
                    conflict,
                  ),
                  final String text => _feedback(context, text),
                  final Object error => _feedback(
                    context,
                    requestMessage(context, error, isForm: true),
                  ),
                  null => null,
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _feedback(BuildContext context, String message) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: context.text.bodySmall?.copyWith(color: context.colors.error),
    ),
  );
}

/// Avatar (immediate upload, same control as My profile) and country
/// (draft field, saved with the sheet's Save bar).
class _EditorIdentity extends ConsumerWidget {
  const _EditorIdentity({
    required this.member,
    required this.countryCode,
    required this.enabled,
    required this.onCountryChanged,
  });

  final MemberProfile member;
  final String? countryCode;
  final bool enabled;
  final ValueChanged<String?> onCountryChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch so a finished avatar upload repaints here, not only behind
    // the sheet on My profile.
    final live = ref.watch(memberProfileProvider).asData?.value;
    final current = live != null && live.id == member.id ? live : member;
    final imageOrigin = Uri.tryParse(
      ref.watch(configurationProvider).userOrigin,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.sm,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AvatarUploadControl(
            enabled: enabled,
            upload: (bytes, type) => ref
                .read(memberProfileProvider.notifier)
                .uploadAvatar(bytes, type),
            ownerAvatar: PersonAvatar(
              current.name,
              radius: 36,
              imageOrigin: imageOrigin,
              imageUrl: current.avatarUrl,
            ),
          ),
        ),
        OnboardingCountryPicker(
          countryCode: countryCode,
          enabled: enabled,
          onChanged: onCountryChanged,
        ),
      ],
    );
  }
}
