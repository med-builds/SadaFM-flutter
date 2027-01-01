import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/notebook_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';

final notebookApiProvider = Provider.autoDispose((ref) {
  final client = ref.watch(userClientProvider);
  return NotebookApi(
    client,
    supportsConditionalWrites: () =>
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
