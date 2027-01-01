import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/profile_api.dart';
import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';

final profileLanguagesProvider = FutureProvider.autoDispose
    .family<LanguageMatrix, String>((ref, userId) async {
      final api = ProfileApi(ref.watch(userClientProvider));
      var id = userId;
      if (userId == 'me') {
        final profile = await ref.watch(memberProfileProvider.future);
        if (profile == null) throw StateError('Profile unavailable');
        if (profile.languageMatrix case final matrix?) return matrix;
        id = profile.id;
      }
      final response = await api.languages(id: userId);
      return LanguageMatrix.forUser(response.data, id);
    }, retry: (_, _) => null);
