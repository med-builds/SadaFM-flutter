import 'package:flutter/foundation.dart';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/dpop_auth_service.dart';
import '../../../core/http/dpop_interceptor.dart';

enum ProfileGender {
  male('MALE', 'Male'),
  female('FEMALE', 'Female');

  const ProfileGender(this.code, this.label);
  final String code;
  final String label;
}

enum ConnectionListType {
  followers('followers'),
  following('following'),
  blocks('blocks');

  const ConnectionListType(this.wireValue);
  final String wireValue;

  static ConnectionListType fromWire(String? raw) => switch (raw) {
        'following' => ConnectionListType.following,
        'blocks' => ConnectionListType.blocks,
        _ => ConnectionListType.followers,
      };
}

final class LearningLanguageEntry {
  const LearningLanguageEntry({
    required this.languageCode,
    this.proficiencyLevel,
  });

  factory LearningLanguageEntry.fromJson(Map<String, Object?> json) =>
      LearningLanguageEntry(
        languageCode: (json['languageCode'] as String?) ?? '',
        proficiencyLevel: json['proficiencyLevel'] as String?,
      );

  final String languageCode;
  final String? proficiencyLevel;

  Map<String, Object?> toJson() => {
        'languageCode': languageCode,
        if (proficiencyLevel != null) 'proficiencyLevel': proficiencyLevel,
      };
}

final class SocialStats {
  const SocialStats({
    this.followerCount = 0,
    this.followingCount = 0,
    this.followedByMe = false,
    this.followsMe = false,
  });

  factory SocialStats.fromJson(Map<String, Object?> json) => SocialStats(
        followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
        followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
        followedByMe: json['followedByMe'] == true,
        followsMe: json['followsMe'] == true,
      );

  final int followerCount;
  final int followingCount;
  final bool followedByMe;
  final bool followsMe;
}

final class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    this.bio,
    this.avatarUrl,
    this.countryCode,
    this.nativeLanguage = 'en',
    this.learningLanguages = const [],
    this.nativeLanguages = const [],
    this.socialStats,
  });

  factory UserProfile.fromJson(Map<String, Object?> json) {
    final statsRaw = json['socialStats'];
    final learningRaw = json['learningLanguages'];
    final nativeRaw = json['nativeLanguages'];
    return UserProfile(
      id: (json['id'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      displayName: (json['displayName'] as String?) ?? '',
      bio: json['bio'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      countryCode: json['countryCode'] as String?,
      nativeLanguage: (json['nativeLanguage'] as String?) ?? 'en',
      learningLanguages: learningRaw is List
          ? learningRaw
              .whereType<Map>()
              .map((e) => LearningLanguageEntry.fromJson(e.cast<String, Object?>()))
              .toList()
          : const [],
      nativeLanguages: nativeRaw is List
          ? nativeRaw.whereType<String>().toList()
          : const [],
      socialStats: statsRaw is Map
          ? SocialStats.fromJson(statsRaw.cast<String, Object?>())
          : null,
    );
  }

  final String id;
  final String username;
  final String displayName;
  final String? bio;
  final String? avatarUrl;
  final String? countryCode;
  final String nativeLanguage;
  final List<LearningLanguageEntry> learningLanguages;
  final List<String> nativeLanguages;
  final SocialStats? socialStats;

  String get label => displayName.trim().isNotEmpty
      ? displayName.trim()
      : (username.isNotEmpty ? username : 'Member');
}

final class UserSummary {
  const UserSummary({
    required this.id,
    this.username,
    this.displayName,
    this.bio,
    this.countryCode,
    this.nativeLanguage,
    this.following = false,
    this.followsMe = false,
  });

  factory UserSummary.fromJson(Map<String, Object?> json) => UserSummary(
        id: (json['id'] as String?) ?? '',
        username: json['username'] as String?,
        displayName: json['displayName'] as String?,
        bio: json['bio'] as String?,
        countryCode: json['countryCode'] as String?,
        nativeLanguage: json['nativeLanguage'] as String?,
        following: json['followedByMe'] == true || json['following'] == true,
        followsMe: json['followsMe'] == true,
      );

  final String id;
  final String? username;
  final String? displayName;
  final String? bio;
  final String? countryCode;
  final String? nativeLanguage;
  final bool following;
  final bool followsMe;

  String get label => (displayName?.trim().isNotEmpty == true)
      ? displayName!.trim()
      : (username ?? 'Member');
}

/// 1:1 port of `src/app/core/auth/users-api.ts`.
final class UsersApi {
  UsersApi({required Dio dio}) : _dio = dio;

  static const _base = '/v1/users';
  final Dio _dio;

  Future<UserProfile> getMe({CancelToken? cancelToken}) async {
    final res = await _dio.get<Map<String, Object?>>(
      '$_base/me',
      queryParameters: {
        'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      },
      cancelToken: cancelToken,
    );
    return UserProfile.fromJson(res.data ?? const {});
  }

  Future<UserProfile> getUser(
    String userId, {
    bool expandSocialStats = true,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '$_base/${Uri.encodeComponent(userId)}',
      queryParameters: expandSocialStats ? const {'expand': 'socialStats'} : null,
      cancelToken: cancelToken,
    );
    return UserProfile.fromJson(res.data ?? const {});
  }

  Future<UserProfile> createMe({
    required String displayName,
    required String nativeLanguage,
    required ProfileGender gender,
    String? username,
    String? bio,
    String? countryCode,
    List<LearningLanguageEntry> learningLanguages = const [],
  }) async {
    final payload = <String, Object?>{
      'displayName': displayName.trim(),
      'nativeLanguage': nativeLanguage,
      'gender': gender.code,
      if (username != null && username.trim().isNotEmpty)
        'username': username.trim(),
      if (bio != null && bio.trim().isNotEmpty) 'bio': bio.trim(),
      if (countryCode != null && countryCode.trim().isNotEmpty)
        'countryCode': countryCode.trim().toUpperCase(),
      if (learningLanguages.isNotEmpty)
        'learningLanguages':
            learningLanguages.map((e) => e.toJson()).toList(),
    };
    final res = await _dio.post<Map<String, Object?>>(
      '$_base/me',
      data: payload,
      queryParameters: {
        'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      },
    );
    return UserProfile.fromJson(res.data ?? const {});
  }

  Future<UserProfile> updateMe({
    String? displayName,
    String? username,
    String? bio,
    String? nativeLanguage,
    String? countryCode,
  }) async {
    final payload = <String, Object?>{
      if (displayName != null) 'displayName': displayName.trim(),
      if (username != null) 'username': username.trim(),
      if (bio != null) 'bio': bio.trim(),
      if (nativeLanguage != null) 'nativeLanguage': nativeLanguage,
      if (countryCode != null) 'countryCode': countryCode.trim().toUpperCase(),
    };
    final res = await _dio.patch<Map<String, Object?>>(
      '$_base/me',
      data: payload,
      queryParameters: {
        'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      },
    );
    return UserProfile.fromJson(res.data ?? const {});
  }

  Future<UserProfile> uploadAvatar({
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final res = await _dio.put<Map<String, Object?>>(
      '$_base/me/avatar',
      data: bytes,
      options: Options(
        headers: {
          'Content-Type': contentType,
          'Content-Length': bytes.length,
        },
      ),
    );
    return UserProfile.fromJson(res.data ?? const {});
  }

  Future<bool> isUsernameAvailable(
    String username, {
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '$_base/username-available',
      queryParameters: {'username': username.trim()},
      cancelToken: cancelToken,
    );
    return res.data?['available'] == true;
  }

  Future<List<UserSummary>> explore({
    bool matchmaking = false,
    CancelToken? cancelToken,
  }) async {
    final path = matchmaking ? '$_base/matchmaking' : '$_base/explore';
    final res = await _dio.get<Object?>(path, cancelToken: cancelToken);
    return _parseSummaryList(res.data);
  }

  Future<List<UserSummary>> connections({
    required String userId,
    required ConnectionListType list,
    int page = 0,
    int size = 30,
    CancelToken? cancelToken,
  }) async {
    final path = list == ConnectionListType.blocks
        ? '$_base/me/blocks'
        : '$_base/${Uri.encodeComponent(userId)}/${list.wireValue}';
    final res = await _dio.get<Object?>(
      path,
      queryParameters: list == ConnectionListType.blocks
          ? null
          : {'page': page, 'size': size},
      cancelToken: cancelToken,
    );
    return _parseSummaryList(res.data);
  }

  Future<void> follow(String userId) async {
    await _dio.post<void>('$_base/${Uri.encodeComponent(userId)}/follow');
  }

  Future<void> unfollow(String userId) async {
    await _dio.delete<void>('$_base/${Uri.encodeComponent(userId)}/follow');
  }

  Future<void> block(String userId) async {
    await _dio.post<void>('$_base/${Uri.encodeComponent(userId)}/block');
  }

  Future<void> unblock(String userId) async {
    await _dio.delete<void>('$_base/${Uri.encodeComponent(userId)}/block');
  }

  /// App Store–required in-app account deletion (`DELETE /v1/users/me`).
  Future<void> deleteMyAccount() async {
    await _dio.delete<void>('$_base/me');
  }

  List<UserSummary> _parseSummaryList(Object? raw) {
    final list = raw is List
        ? raw
        : (raw is Map
            ? (raw['content'] as List? ?? raw['items'] as List? ?? const [])
            : const []);
    return list
        .whereType<Map>()
        .map((e) => UserSummary.fromJson(e.cast<String, Object?>()))
        .toList();
  }
}

final usersApiProvider = Provider<UsersApi>((ref) {
  return UsersApi(dio: ref.watch(dioProvider));
});

final myProfileProvider = AsyncNotifierProvider<MyProfileController, UserProfile>(
  MyProfileController.new,
);

final class MyProfileController extends AsyncNotifier<UserProfile> {
  @override
  Future<UserProfile> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) {
      return const UserProfile(id: '', username: '', displayName: '');
    }
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('my_profile_disposed'));
    return ref.watch(usersApiProvider).getMe(cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(() => ref.read(usersApiProvider).getMe());
  }

  Future<({UserProfile profile, bool avatarUploadFailed})>
      createInitialProfile({
    required String displayName,
    required String nativeLanguage,
    required ProfileGender gender,
    String? username,
    String? bio,
    String? countryCode,
    List<LearningLanguageEntry> learningLanguages = const [],
    Uint8List? avatarBytes,
    String avatarContentType = 'image/jpeg',
  }) async {
    UserProfile created;
    try {
      created = await ref.read(usersApiProvider).createMe(
            displayName: displayName,
            nativeLanguage: nativeLanguage,
            gender: gender,
            username: username,
            bio: bio,
            countryCode: countryCode,
            learningLanguages: learningLanguages,
          );
    } on DioException catch (e) {
      // Recover if another device/session completed onboarding first (409).
      if (e.response?.statusCode == 409) {
        final existing = await ref.read(usersApiProvider).getMe();
        if (ref.mounted) state = AsyncData(existing);
        return (profile: existing, avatarUploadFailed: false);
      }
      rethrow;
    }

    // Keep onboarding mounted until the optional avatar upload settles.
    // A photo failure must not turn an already-created profile into a failed signup.
    var avatarFailed = false;
    var finalProfile = created;
    if (avatarBytes != null && avatarBytes.isNotEmpty) {
      try {
        finalProfile = await ref.read(usersApiProvider).uploadAvatar(
              bytes: avatarBytes,
              contentType: avatarContentType,
            );
      } catch (_) {
        avatarFailed = true;
      }
    }

    if (ref.mounted) state = AsyncData(finalProfile);
    return (profile: finalProfile, avatarUploadFailed: avatarFailed);
  }

  Future<UserProfile> uploadAvatar({
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final updated = await ref.read(usersApiProvider).uploadAvatar(
          bytes: bytes,
          contentType: contentType,
        );
    if (ref.mounted) state = AsyncData(updated);
    return updated;
  }

  Future<UserProfile> saveProfile({
    String? displayName,
    String? username,
    String? bio,
    String? nativeLanguage,
    String? countryCode,
  }) async {
    final updated = await ref.read(usersApiProvider).updateMe(
          displayName: displayName,
          username: username,
          bio: bio,
          nativeLanguage: nativeLanguage,
          countryCode: countryCode,
        );
    if (ref.mounted) state = AsyncData(updated);
    return updated;
  }
}

final class PeopleMatchmakingModeNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void setMatchmaking(bool enabled) => state = enabled;
}

final peopleMatchmakingModeProvider =
    NotifierProvider<PeopleMatchmakingModeNotifier, bool>(
  PeopleMatchmakingModeNotifier.new,
);

final peopleDiscoveryProvider =
    AsyncNotifierProvider<PeopleDiscoveryController, List<UserSummary>>(
  PeopleDiscoveryController.new,
);

final class PeopleDiscoveryController extends AsyncNotifier<List<UserSummary>> {
  @override
  Future<List<UserSummary>> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) return const [];
    final matchmaking = ref.watch(peopleMatchmakingModeProvider);
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('people_disposed'));
    return ref
        .watch(usersApiProvider)
        .explore(matchmaking: matchmaking, cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(() {
      final matchmaking = ref.read(peopleMatchmakingModeProvider);
      return ref.read(usersApiProvider).explore(matchmaking: matchmaking);
    });
  }
}

/// Exact match for `identity.ts` missing-profile problem URI.
const kUserNotFoundProblemType = 'urn:SadaFM:user:problem:user-not-found';

bool isMissingProfileError(Object? error) {
  if (error is! DioException) return false;
  final data = error.response?.data;
  if (data is Map) {
    return data['type'] == kUserNotFoundProblemType;
  }
  return false;
}

/// True when the user is signed in with Auth0 but has not created a SadaFM profile yet.
final needsOnboardingProvider = Provider<bool>((ref) {
  final isAuthenticated =
      ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
  if (!isAuthenticated) return false;
  final profileAsync = ref.watch(myProfileProvider);
  return profileAsync.hasError && isMissingProfileError(profileAsync.error);
});

/// Cached per-peer profile lookup so DM lists and thread headers show real
/// display names and avatars instead of raw user UUIDs.
final peerProfileProvider =
    FutureProvider.family<UserProfile?, String>((ref, peerId) async {
  if (peerId.isEmpty) return null;
  final isAuthenticated =
      ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
  if (!isAuthenticated) return null;
  final cancelToken = CancelToken();
  ref.onDispose(() => cancelToken.cancel('peer_profile_disposed'));
  try {
    return await ref
        .watch(usersApiProvider)
        .getUser(peerId, expandSocialStats: false, cancelToken: cancelToken);
  } catch (e) {
    debugPrint('peerProfileProvider($peerId) failed: $e');
    return null;
  }
});
