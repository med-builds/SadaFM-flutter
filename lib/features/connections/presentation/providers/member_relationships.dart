import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/connections/data/connections_api.dart';
import 'package:sadafm_mobile/features/people/data/presence_api.dart';
import 'package:sadafm_mobile/features/profile/data/profile_api.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';

typedef MemberRelationship = ({bool following, bool followsMe});

final memberRelationshipChangesProvider =
    NotifierProvider<
      MemberRelationshipChanges,
      Map<String, MemberRelationship>
    >(MemberRelationshipChanges.new);

class MemberRelationshipChanges
    extends Notifier<Map<String, MemberRelationship>> {
  @override
  Map<String, MemberRelationship> build() {
    ref.watch(sessionProvider.select((session) => session.asData?.value));
    return const {};
  }

  void confirm(String id, MemberRelationship relation) {
    if (state[id] == relation) return;
    state = {...state, id: relation};
  }

  void forget(String id) {
    if (!state.containsKey(id)) return;
    state = {...state}..remove(id);
  }

  void clear() => state = const {};
}

final memberRelationshipProvider = FutureProvider.autoDispose
    .family<MemberRelationship, String>((ref, id) async {
      final api = ProfileApi(ref.watch(userClientProvider));
      final updated = ref.watch(
        memberRelationshipChangesProvider.select((map) => map[id]),
      );
      if (updated != null) return updated;
      final response = await api.social(id);
      final data = response.data;
      if (data is! Map<String, dynamic> ||
          data['followedByMe'] is! bool ||
          data['followsMe'] is! bool) {
        throw const FormatException('Invalid relationship response');
      }
      return (
        following: data['followedByMe'] as bool,
        followsMe: data['followsMe'] as bool,
      );
    }, retry: (_, _) => null);

final memberRelationshipActionsProvider = Provider((ref) {
  final client = ref.watch(userClientProvider);
  return MemberRelationshipActions(
    ConnectionsApi(client),
    (id) {
      if (!ref.mounted) return;
      try {
        if (!identical(ref.read(userClientProvider), client)) return;
      } catch (_) {
        return;
      }
      ref.read(memberRelationshipChangesProvider.notifier).forget(id);
      ref.invalidate(memberRelationshipProvider(id));
    },
    () =>
        ref.mounted &&
        identical(ref.read(userClientProvider), client) &&
        ref
                .read(memberProfileProvider)
                .asData
                ?.value
                ?.supportsConditionalContracts ==
            true,
  );
});

class MemberRelationshipActions {
  const MemberRelationshipActions(
    this._api, [
    this._reconcile,
    this._supportsConditionalContracts,
  ]);

  final ConnectionsApi _api;
  final void Function(String)? _reconcile;
  final bool Function()? _supportsConditionalContracts;

  Future<void> setFollowing(String memberId, bool following) async {
    try {
      await _api.follow(memberId, following);
    } catch (error, stack) {
      if (transientReadRetryDelay(0, error) == null) rethrow;
      var confirmed = false;
      try {
        final response = await ProfileApi(_api.http).social(memberId);
        final data = response.data;
        confirmed =
            data is Map<String, dynamic> && data['followedByMe'] == following;
      } catch (_) {
        // A failed read is not evidence that the follow was committed.
      }
      _reconcile?.call(memberId);
      if (!confirmed) Error.throwWithStackTrace(error, stack);
      return;
    }
    _reconcile?.call(memberId);
  }

  Future<void> setBlocked(String memberId, bool blocked) async {
    try {
      await _api.block(memberId, blocked);
    } catch (error, stack) {
      if (transientReadRetryDelay(0, error) == null) rethrow;
      var confirmed = false;
      try {
        if (_supportsConditionalContracts?.call() == true) {
          final response = await _api.blockStatus(memberId);
          final data = response.data;
          confirmed =
              data is Map<String, dynamic> &&
              data['blockedByMe'] is bool &&
              data['blockedByMe'] == blocked;
        } else if (blocked) {
          final response = await _api.blocks();
          final data = response.data;
          confirmed =
              data is List &&
              data.any(
                (item) =>
                    item is Map<String, dynamic> && item['id'] == memberId,
              );
        }
      } catch (_) {
        // The original error remains authoritative if the read is unavailable.
      }
      // Only a point lookup can prove absence; the legacy list is capped.
      _reconcile?.call(memberId);
      if (!confirmed) Error.throwWithStackTrace(error, stack);
      return;
    }
    _reconcile?.call(memberId);
  }

  Future<bool> liveNotificationsMuted(String memberId) async {
    final response = await _api.liveNotifications(memberId);
    final data = response.data;
    if (data is! Map<String, dynamic> || data['muted'] is! bool) {
      throw const FormatException('Invalid live notification preference');
    }
    return data['muted'] as bool;
  }

  Future<void> setLiveNotificationsMuted(
    String memberId, {
    required bool muted,
  }) async {
    await _api.updateLiveNotifications(memberId, muted: muted);
  }
}

final publicMemberProvider = FutureProvider.autoDispose.family((
  ref,
  String id,
) async {
  final response = await ProfileApi(ref.watch(userClientProvider)).profile(id);
  final data = response.data as Map<String, dynamic>,
      stats = data['socialStats'] as Map<String, dynamic>;
  final member = MemberProfile.fromJson(data);
  if (member.id != id) {
    throw const FormatException('Public profile does not match the request');
  }
  return (
    member: member,
    following: stats['followedByMe'] as bool,
    followers: stats['followerCount'] as int,
    followsMe: stats['followsMe'] == true,
  );
}, retry: (_, _) => null);

// A slow or unavailable presence lookup must never block public identity.
final publicMemberLiveRoomProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, id) async {
      return PresenceApi(ref.watch(roomClientProvider)).confirmedRoom(id);
    }, retry: (_, _) => null);

final blockedMembersProvider = FutureProvider.autoDispose((ref) async {
  final response = await ConnectionsApi(ref.watch(userClientProvider)).blocks();
  return [
    for (final m in response.data as List)
      (
        id: m['id'] as String,
        name: m['displayName'] as String,
        username: m['username'] as String?,
        language: m['nativeLanguage'] as String?,
        countryCode: m['countryCode'] as String?,
        avatarUrl: m['avatarUrl'] as String?,
      ),
  ];
}, retry: (_, _) => null);
