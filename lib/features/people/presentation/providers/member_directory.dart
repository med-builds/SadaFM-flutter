import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/connections/data/connections_api.dart';
import 'package:sadafm_mobile/features/people/data/people_api.dart';
import 'package:sadafm_mobile/features/people/data/presence_api.dart';
import 'package:sadafm_mobile/features/people/models/member_page.dart';

final memberPageProvider = FutureProvider.autoDispose
    .family<MemberPage, MemberQuery>((ref, q) async {
      final client = ref.watch(userClientProvider), api = PeopleApi(client);
      List rows;
      MemberQuery? next;
      if (q.list == 'following' || q.list == 'followers') {
        final id = ref.watch(memberProfileProvider).requireValue!.id;
        final page =
            (await ConnectionsApi(client).connections(
                  id,
                  following: q.list == 'following',
                  page: q.page,
                  size: 20,
                )).data
                as Map<String, dynamic>;
        rows = page['content'] as List;
        if ((q.page * 20) + rows.length < (page['total'] as int) &&
            rows.isNotEmpty) {
          next = (
            term: q.term,
            list: q.list,
            spokenLanguage: q.spokenLanguage,
            learningLanguage: q.learningLanguage,
            afterTime: null,
            afterId: null,
            page: q.page + 1,
          );
        }
      } else if (q.term.isNotEmpty && q.term.characters.length < 2) {
        return MemberPage(const [], null);
      } else if (q.term.isNotEmpty) {
        // Typed search uses /users/search like web; language filters and
        // cursor paging belong to Explore browse only, so they are not sent.
        rows = (await api.search(q.term)).data as List;
      } else if (q.list == 'explore') {
        final page =
            (await api.explore(
                  spokenLanguage: q.spokenLanguage,
                  learningLanguage: q.learningLanguage,
                  afterTime: q.afterTime,
                  afterId: q.afterId,
                )).data
                as Map<String, dynamic>;
        rows = page['content'] as List;
        if (page['hasNext'] == true) {
          next = (
            term: q.term,
            list: q.list,
            spokenLanguage: q.spokenLanguage,
            learningLanguage: q.learningLanguage,
            afterTime: page['nextAfterCreatedAt'] as String,
            afterId: page['nextAfterId'] as String,
            page: 0,
          );
        }
      } else {
        final page =
            (await api.matches(
                  nativeLanguage: q.learningLanguage,
                  learningLanguage: q.spokenLanguage,
                  afterTime: q.afterTime,
                  afterId: q.afterId,
                )).data
                as Map<String, dynamic>;
        rows = page['content'] as List;
        if (page['hasNext'] == true) {
          next = (
            term: '',
            list: q.list,
            spokenLanguage: q.spokenLanguage,
            learningLanguage: q.learningLanguage,
            afterTime: page['nextAfterCreatedAt'] as String,
            afterId: page['nextAfterId'] as String,
            page: 0,
          );
        }
      }
      final members = rows
          .cast<Map<String, dynamic>>()
          .map(MemberSummary.fromJson)
          .toList();
      return MemberPage(members, next);
    }, retry: (_, _) => null);

// Identity is useful even when the live service is slow. One independent
// visibility-filtered batch per loaded page, never one lookup per row.
final memberPagePresenceProvider = FutureProvider.autoDispose
    .family<Map<String, String>, MemberQuery>((ref, query) async {
      final api = PresenceApi(ref.watch(roomClientProvider));
      final page = await ref.watch(memberPageProvider(query).future);
      final ids = page.members.map((member) => member.id).toSet();
      if (!ref.mounted || ids.isEmpty) return const {};
      final response = await api.batchPresence(ids.toList());
      final rows = response.data;
      if (rows is! List) {
        throw const FormatException('Invalid presence response');
      }
      return {
        for (final row in rows)
          if (row is Map &&
              ids.contains(row['userId']) &&
              row['live'] == true &&
              row['roomId'] is String &&
              (row['roomId'] as String).isNotEmpty)
            row['userId'] as String: row['roomId'] as String,
      };
    }, retry: (_, _) => null);
