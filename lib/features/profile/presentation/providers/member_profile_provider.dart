import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/profile_api.dart';
import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_details.dart';
import 'package:sadafm_mobile/features/profile/models/profile_creation.dart';
import 'package:sadafm_mobile/features/profile/models/profile_edit_values.dart';

final memberProfileProvider =
    AsyncNotifierProvider.autoDispose<MemberProfileController, MemberProfile?>(
      MemberProfileController.new,
      retry: (_, _) => null,
    );

class MemberProfileController extends AsyncNotifier<MemberProfile?> {
  late ProfileApi _api;
  ProfileApi? _unconfirmedCreate;
  ProfileApi? _languageWrite;

  @override
  Future<MemberProfile?> build() async {
    _api = ProfileApi(ref.watch(userClientProvider));
    return _load();
  }

  Future<MemberProfile?> _load([ProfileApi? api]) async {
    try {
      return MemberProfile.fromJson((await (api ?? _api).me()).data);
    } on ApiFailure catch (error) {
      if (error.status == 404 &&
          error.problemType == 'urn:SadaFM:user:problem:user-not-found') {
        return null;
      }
      rethrow;
    }
  }

  // A provider can rebuild with a different authenticated client while a
  // request is in flight. Never reconcile or publish against the new account.
  bool _isCurrent(ProfileApi api) {
    if (!ref.mounted || !identical(_api, api)) return false;
    try {
      return identical(ref.read(userClientProvider), api.http);
    } catch (_) {
      return false;
    }
  }

  void _requireCurrent(ProfileApi api) {
    if (!_isCurrent(api)) throw StateError('Account changed');
  }

  MemberProfile _updatedProfile(Object? response) {
    final previous = state.asData?.value;
    final updated = MemberProfile.fromJson(response);
    if (previous != null && previous.id != updated.id) {
      throw const FormatException(
        'Profile response belongs to another account',
      );
    }
    return updated.withPreservedSummaryFrom(previous);
  }

  /// Returns whether an optional avatar was saved. Profile success does not
  /// depend on a second profile read or an independent avatar request.
  Future<bool> create(
    ProfileCreation draft, {
    ({List<int> bytes, String contentType})? avatar,
  }) async {
    final api = _api;
    if (!_isCurrent(api)) return false;
    if (!ProfileCreation.validName(draft.name) ||
        !ProfileCreation.validBio(draft.bio ?? '')) {
      throw ArgumentError('Invalid profile text');
    }
    MemberProfile? found;
    if (identical(_unconfirmedCreate, api)) {
      // An inconclusive follow-up read must not lead to a second POST.
      found = await _load(api);
      if (!_isCurrent(api)) return false;
      _unconfirmedCreate = null;
    }
    var reconciled = found != null;
    MemberProfile created;
    if (found != null) {
      created = found;
    } else {
      try {
        created = MemberProfile.fromJson((await api.create(draft)).data);
      } catch (error, stack) {
        // POST may have committed even when its response was lost.
        if (!_isCurrent(api)) return false;
        _unconfirmedCreate = api;
        try {
          found = await _load(api);
          if (!_isCurrent(api)) return false;
          _unconfirmedCreate = null;
        } catch (_) {
          // Keep the original submission error if this read also fails.
        }
        if (found == null) Error.throwWithStackTrace(error, stack);
        created = found;
        reconciled = true;
      }
    }
    if (!_isCurrent(api)) return false;

    var avatarSaved = avatar == null;
    // Do not overwrite an avatar already committed by another client.
    if (avatar != null && (!reconciled || created.avatarUrl == null)) {
      final previous = created.avatarUrl;
      try {
        final updated = MemberProfile.fromJson(
          (await api.uploadAvatar(avatar.bytes, avatar.contentType)).data,
        );
        if (updated.id != created.id || updated.avatarUrl == null) {
          throw const FormatException('Invalid avatar response');
        }
        created = updated.withPreservedSummaryFrom(created);
        avatarSaved = true;
      } catch (_) {
        if (_isCurrent(api)) {
          try {
            final saved = await _load(api);
            if (_isCurrent(api) &&
                saved?.id == created.id &&
                saved!.avatarUrl != null &&
                saved.avatarUrl != previous) {
              created = saved.withPreservedSummaryFrom(created);
              avatarSaved = true;
            }
          } catch (_) {
            // The account is valid; photo can be retried from Profile.
          }
        }
      }
    }
    if (!_isCurrent(api)) return false;
    state = AsyncData(created);
    if (created.socialStats == null) {
      unawaited(_enrichCreatedSummary(api, created.id));
    }
    return avatarSaved;
  }

  Future<void> _enrichCreatedSummary(ProfileApi api, String profileId) async {
    try {
      final saved = await _load(api);
      if (!_isCurrent(api) || saved?.id != profileId) {
        return;
      }
      final current = state.asData?.value;
      if (current?.id != profileId || current?.socialStats != null) return;
      state = AsyncData(current!.withPreservedSummaryFrom(saved));
    } catch (_) {
      // Summary is optional. Never return a saved account to onboarding.
    }
  }

  Future<void> edit(
    String name,
    String bio, {
    String? username,
    ProfileDetails? details,
    ProfileEditValues? baseline,
  }) async {
    final api = _api;
    _requireCurrent(api);
    final current = state.asData?.value;
    if (current == null) throw StateError('Profile unavailable');
    final base = baseline ?? ProfileEditValues.fromMember(current);
    if (base.id != current.id) throw StateError('Account changed');
    final desired = ProfileEditValues(
      base.id,
      name,
      bio,
      username ?? base.username,
      details ?? base.details,
    );
    final intended = desired.changesFrom(base);
    if (intended.isEmpty) return;
    if ((intended.containsKey('displayName') &&
            !ProfileCreation.validName(name)) ||
        (intended.containsKey('bio') && !ProfileCreation.validBio(bio))) {
      throw ArgumentError('Invalid profile text');
    }

    final latest = await _load(api);
    _requireCurrent(api);
    if (latest == null || latest.id != base.id) {
      throw StateError('Profile unavailable or account changed');
    }
    final live = ProfileEditValues.fromMember(latest);
    final before = base.fields, now = live.fields;
    final conflicts = {
      for (final entry in intended.entries)
        if (!ProfileEditValues.equalField(before[entry.key], now[entry.key]) &&
            !ProfileEditValues.equalField(entry.value, now[entry.key]))
          entry.key,
    };
    if (conflicts.contains('availability') || conflicts.contains('timezone')) {
      conflicts.addAll(['availability', 'timezone']);
    }
    state = AsyncData(latest.withPreservedSummaryFrom(current));
    if (conflicts.isNotEmpty) throw ProfileEditConflict(live, conflicts);

    final changes = {
      for (final entry in intended.entries)
        if (!ProfileEditValues.equalField(entry.value, now[entry.key]))
          entry.key: entry.value,
    };
    if (changes.isEmpty) return;
    try {
      final response = await api.patch(changes);
      _requireCurrent(api);
      state = AsyncData(_updatedProfile(response.data));
    } catch (error) {
      _requireCurrent(api);
      try {
        final saved = await _load(api);
        _requireCurrent(api);
        if (saved != null && saved.id == base.id) {
          final actual = ProfileEditValues.fromMember(saved).fields;
          state = AsyncData(saved.withPreservedSummaryFrom(latest));
          if (changes.entries.every(
            (entry) =>
                ProfileEditValues.equalField(entry.value, actual[entry.key]),
          )) {
            return;
          }
        }
      } catch (_) {
        // Preserve the mutation error if the verification read also fails.
      }
      rethrow;
    }
  }

  Future<bool> isUsernameAvailable(String username) async {
    final api = _api;
    _requireCurrent(api);
    final available = await api.isUsernameAvailable(username);
    _requireCurrent(api);
    return available;
  }

  Future<void> deleteAccount() async {
    final api = _api;
    _requireCurrent(api);
    try {
      await api.deleteMe();
    } catch (error) {
      _requireCurrent(api);
      try {
        final saved = await _load(api);
        _requireCurrent(api);
        if (saved == null) {
          state = const AsyncData(null);
          return;
        }
      } catch (_) {
        // Preserve the delete error if the verification read also fails.
      }
      rethrow;
    }
    _requireCurrent(api);
    state = const AsyncData(null);
  }

  Future<void> uploadAvatar(List<int> image, String contentType) async {
    final api = _api;
    _requireCurrent(api);
    final before = state.asData?.value?.avatarUrl;
    try {
      final response = await api.uploadAvatar(image, contentType);
      _requireCurrent(api);
      state = AsyncData(_updatedProfile(response.data));
    } catch (error) {
      _requireCurrent(api);
      try {
        final saved = await _load(api);
        _requireCurrent(api);
        if (saved != null &&
            saved.avatarUrl != null &&
            saved.avatarUrl != before) {
          state = AsyncData(saved);
          return;
        }
      } catch (_) {
        // Preserve the upload error when reconciliation also fails.
      }
      rethrow;
    }
  }

  Future<void> addLearning(
    String code, {
    String proficiencyLevel = 'BEGINNER',
    String? expectedLevel,
  }) => _changeLearning(code, proficiencyLevel, expectedLevel: expectedLevel);

  Future<void> removeLearning(String code, {String? expectedLevel}) =>
      _changeLearning(code, null, expectedLevel: expectedLevel);

  Future<void> _changeLearning(
    String code,
    String? desiredLevel, {
    String? expectedLevel,
  }) async {
    final api = _api;
    _requireCurrent(api);
    final profile = state.asData?.value;
    if (profile == null) throw StateError('Profile unavailable');
    if (identical(_languageWrite, api)) {
      throw StateError('Another language change is pending');
    }
    _languageWrite = api;
    try {
      final baselineLevel = expectedLevel;
      // POST can convert a native language, and DELETE can remove a secondary
      // native language. Check the fresh role before either operation.
      final current = await _languageMatrix(api, profile.id);
      await _publishLanguages(api, profile.id, current);
      _requireCurrent(api);
      bool confirmed(LanguageMatrix matrix) =>
          !matrix.nativeLanguages.contains(code) &&
          matrix.levelOf(code) == desiredLevel;
      if (confirmed(current)) return;
      if (current.nativeLanguages.contains(code) ||
          current.levelOf(code) != baselineLevel ||
          (desiredLevel != null &&
              current.levelOf(code) == null &&
              !current.canAddLearning)) {
        throw const LanguageChangeConflict();
      }
      try {
        final response = desiredLevel == null
            ? await api.removeLearning(code)
            : await api.addLearning(code, proficiencyLevel: desiredLevel);
        _requireCurrent(api);
        final saved = LanguageMatrix.forUser(response.data, profile.id);
        await _publishLanguages(api, profile.id, saved);
        if (confirmed(saved)) return;
        throw const FormatException('Language change not confirmed');
      } catch (error) {
        _requireCurrent(api);
        try {
          final saved = await _languageMatrix(api, profile.id);
          await _publishLanguages(api, profile.id, saved);
          if (confirmed(saved)) return;
        } catch (_) {
          // Keep the original error if the verification read also fails.
        }
        rethrow;
      }
    } finally {
      if (identical(_languageWrite, api)) _languageWrite = null;
    }
  }

  Future<LanguageMatrix> _languageMatrix(ProfileApi api, String id) async {
    _requireCurrent(api);
    final response = await api.languages();
    _requireCurrent(api);
    return LanguageMatrix.forUser(response.data, id);
  }

  Future<void> _publishLanguages(
    ProfileApi api,
    String id,
    LanguageMatrix matrix,
  ) async {
    _requireCurrent(api);
    var profile = state.asData?.value;
    if (profile?.id != id) throw StateError('Account changed');
    // The matrix does not identify which native language is primary.
    // If the old primary disappeared, only a complete profile can resolve it.
    if (!matrix.nativeLanguages.contains(profile!.nativeLanguage)) {
      final latest = await _load(api);
      _requireCurrent(api);
      if (latest?.id != id ||
          !matrix.nativeLanguages.contains(latest!.nativeLanguage)) {
        throw StateError('Profile changed');
      }
      profile = latest.withPreservedSummaryFrom(state.asData?.value);
    }
    state = AsyncData(profile.withLanguageMatrix(matrix));
  }
}

class LanguageChangeConflict implements Exception {
  const LanguageChangeConflict();
}
