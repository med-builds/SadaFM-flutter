import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../data/dm_api.dart';
import '../../models/dm_models.dart';

final class SelectedDmTabNotifier extends Notifier<DmTab> {
  @override
  DmTab build() => DmTab.primary;

  void select(DmTab tab) => state = tab;
}

final selectedDmTabProvider = NotifierProvider<SelectedDmTabNotifier, DmTab>(
  SelectedDmTabNotifier.new,
);

final dmInboxProvider =
    AsyncNotifierProvider<DmInboxController, List<DmConversation>>(
  DmInboxController.new,
);

final class DmInboxController extends AsyncNotifier<List<DmConversation>> {
  @override
  Future<List<DmConversation>> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) return const [];

    final tab = ref.watch(selectedDmTabProvider);
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('dm_inbox_disposed'));

    final page = await ref.watch(dmApiProvider).inboxPage(
          tab,
          cancelToken: cancelToken,
        );
    return page.items;
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final tab = ref.read(selectedDmTabProvider);
      final page = await ref.read(dmApiProvider).inboxPage(tab);
      return page.items;
    });
  }
}
