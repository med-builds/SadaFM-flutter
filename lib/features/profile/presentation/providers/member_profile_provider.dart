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
  bool _initialized = false;
  ProfileApi? _socialRefreshApi, _dailyRefreshApi;
  Future<void>? _socialRefreshTask;
  bool _socialRefreshAgain = false;
  (String, int)? _discoveryStamp;

  static (String, int) _localDiscoveryStamp() {
    final now = DateTime.now();
    return (
      now.toIso8601String().split('T').first,
      now.timeZoneOffset.inMinutes,
    );
  }

  @override
  Future<MemberProfile?> build() async {
    _api = ProfileApi(ref.watch(userClientProvider));
    _initialized = true;
    _discoveryStamp = null;
    return _load();
  }

  Future<MemberProfile?> _load([ProfileApi? api]) async {
    final source = api ?? _api;
    final stamp = _localDiscoveryStamp();
    try {
      final profile = MemberProfile.fromJson((await source.me()).data);
      if (_isCurrent(source)) _discoveryStamp = stamp;
      return profile;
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

  /// Refresh only the two owner counters. Never invalidate the whole profile
  /// (and consequently onboarding or an open editor) for a follow event.
  Future<void> refreshSocialStats() {
    if (!_initialized || !_isCurrent(_api) || state.asData?.value == null) {
      return Future.value();
    }
    final api = _api;
    if (identical(_socialRefreshApi, api) && _socialRefreshTask != null) {
      _socialRefreshAgain = true;
      return _socialRefreshTask!;
    }
    _socialRefreshApi = api;
    _socialRefreshAgain = false;
    return _socialRefreshTask = _readSocialStats(api);
  }

  Future<void> _readSocialStats(ProfileApi api) async {
    try {
      do {
        _socialRefreshAgain = false;
        final id = state.asData?.value?.id;
        if (id == null || !_isCurrent(api)) return;
        try {
          final response = await api.social(id);
          if (!_isCurrent(api)) return;
          // A newer relationship event may have arrived during this read.
          // The trailing request will publish the newest observed counts.
          final stats = MemberSocialStats.tryParse(response.data);
          final current = state.asData?.value;
          if (!_socialRefreshAgain &&
              stats != null &&
              current?.id == id &&
              (current!.socialStats?.followerCount != stats.followerCount ||
                  current.socialStats?.followingCount !=
                      stats.followingCount)) {
            state = AsyncData(current.withOwnerSummary(socialStats: stats));
          }
        } catch (_) {
          // Optional counters: preserve the last confirmed values on failure.
        }
      } while (_isCurrent(api) && _socialRefreshAgain);
    } finally {
      if (identical(_socialRefreshApi, api)) {
        _socialRefreshApi = null;
        _socialRefreshTask = null;
        _socialRefreshAgain = false;
      }
    }
  }

  /// Daily content is part of /me. Request it again only on a new local day,
  /// timezone change, or a language update; apply just the optional summary.
  Future<void> refreshDailyDiscovery() async {
    if (!_initialized || !_isCurrent(_api)) return;
    final api = _api, stamp = _localDiscoveryStamp();
    final before = state.asData?.value;
    if (before == null ||
        _discoveryStamp == stamp ||
        identical(_dailyRefreshApi, api)) {
      return;
    }
    _dailyRefreshApi = api;
    try {
      final result = MemberProfile.fromJson((await api.me()).data);
      if (!_isCurrent(api) || result.id != before.id) return;
      final current = state.asData?.value;
      // Do not publish a catalogue computed from a previous language/profile.
      if (current?.id != before.id ||
          !identical(current!.details, before.details) ||
          !identical(current.languageMatrix, before.languageMatrix)) {
        return;
      }
      _discoveryStamp = stamp;
      if (result.dailyDiscovery != null) {
        state = AsyncData(
          current.withOwnerSummary(dailyDiscovery: result.dailyDiscovery),
        );
      }
    } catch (_) {
      // Keep a working profile and local conversation-starter fallback.
    } finally {
      if (identical(_dailyRefreshApi, api)) _dailyRefreshApi = null;
    }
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
    _discoveryStamp = _localDiscoveryStamp();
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
    String? countryCode,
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
      countryCode: countryCode ?? base.countryCode,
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
    Set<String> conflictsBetween(
      Map<String, dynamic> before,
      Map<String, dynamic> now,
    ) {
      final conflicts = {
        for (final entry in intended.entries)
          if (!ProfileEditValues.equalField(
                before[entry.key],
                now[entry.key],
              ) &&
              !ProfileEditValues.equalField(entry.value, now[entry.key]))
            entry.key,
      };
      if (conflicts.contains('availability') ||
          conflicts.contains('timezone')) {
        conflicts.addAll(['availability', 'timezone']);
      }
      return conflicts;
    }

    var observed = latest;
    var live = ProfileEditValues.fromMember(observed);
    var conflicts = conflictsBetween(base.fields, live.fields);
    state = AsyncData(observed.withPreservedSummaryFrom(current));
    if (conflicts.isNotEmpty) throw ProfileEditConflict(live, conflicts);

    for (var attempt = 0; ; attempt++) {
      final now = live.fields;
      final changes = {
        for (final entry in intended.entries)
          if (!ProfileEditValues.equalField(entry.value, now[entry.key]))
            entry.key: entry.value,
      };
      if (changes.isEmpty) return;
      try {
        final response = await api.patch(
          changes,
          expectedRevision: observed.profileRevision,
        );
        _requireCurrent(api);
        state = AsyncData(_updatedProfile(response.data));
        return;
      } catch (error, stack) {
        _requireCurrent(api);
        MemberProfile? saved;
        try {
          saved = await _load(api);
          _requireCurrent(api);
        } catch (_) {
          Error.throwWithStackTrace(error, stack);
        }
        if (saved == null || saved.id != base.id) {
          Error.throwWithStackTrace(error, stack);
        }
        final actual = ProfileEditValues.fromMember(saved);
        state = AsyncData(saved.withPreservedSummaryFrom(observed));
        if (intended.entries.every(
          (entry) => ProfileEditValues.equalField(
            entry.value,
            actual.fields[entry.key],
          ),
        )) {
          return;
        }
        if (error is ApiFailure &&
            error.status == 409 &&
            error.problemType == 'urn:SadaFM:user:problem:profile-changed') {
          conflicts = conflictsBetween(now, actual.fields);
          if (conflicts.isNotEmpty) {
            throw ProfileEditConflict(actual, conflicts);
          }
          // The server explicitly rejected the write, so one disjoint edit can
          // safely be retried against the newly observed revision.
          if (attempt == 0 && saved.profileRevision != null) {
            observed = saved;
            live = actual;
            continue;
          }
          throw ProfileEditConflict(actual, changes.keys.toSet());
        }
        Error.throwWithStackTrace(error, stack);
      }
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
            ? await api.removeLearning(
                code,
                conditional: profile.supportsConditionalContracts,
                expectedLevel: baselineLevel,
              )
            : await api.addLearning(
                code,
                proficiencyLevel: desiredLevel,
                conditional: profile.supportsConditionalContracts,
                expectedLevel: baselineLevel,
              );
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
        if (error is ApiFailure &&
            error.status == 409 &&
            error.problemType == 'urn:SadaFM:user:problem:language-changed') {
          throw const LanguageChangeConflict();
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
    _discoveryStamp = null;
    state = AsyncData(profile.withLanguageMatrix(matrix));
  }
}

class LanguageChangeConflict implements Exception {
  const LanguageChangeConflict();
}
