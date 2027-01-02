import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../room/data/livekit_room_engine.dart';
import '../../data/rooms_api.dart';
import '../../models/voice_room_models.dart';

final class SelectedLanguageFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? languageCode) => state = languageCode;
}

final selectedLanguageFilterProvider =
    NotifierProvider<SelectedLanguageFilterNotifier, String?>(
  SelectedLanguageFilterNotifier.new,
);

final roomsControllerProvider =
    AsyncNotifierProvider<RoomsController, List<VoiceRoomDto>>(
  RoomsController.new,
);

final class RoomsController extends AsyncNotifier<List<VoiceRoomDto>> {
  @override
  Future<List<VoiceRoomDto>> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) return const [];
    final language = ref.watch(selectedLanguageFilterProvider);
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('rooms_provider_disposed'));

    return ref.watch(roomsApiProvider).listRooms(
          targetLanguage: language,
          cancelToken: cancelToken,
        );
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final language = ref.read(selectedLanguageFilterProvider);
      return ref.read(roomsApiProvider).listRooms(targetLanguage: language);
    });
  }

  /// Joins the room listen-first via REST + LiveKitRoomEngine.
  Future<void> joinRoom(VoiceRoomDto room) async {
    final session = await ref.read(roomsApiProvider).joinRoom(room.id);
    await ref.read(liveKitRoomEngineProvider.notifier).join(
          roomId: room.id,
          roomTitle: session.roomTitle ?? room.title,
          livekitUrl: session.mediaUrl,
          token: session.mediaToken,
        );
  }

  Future<String> createAndJoinRoom({
    required String title,
    required String targetLanguage,
    required String nativeLanguage,
    String? topic,
    int maxStageSeats = 8,
  }) async {
    final session = await ref.read(roomsApiProvider).createRoom(
          title: title,
          targetLanguage: targetLanguage,
          nativeLanguage: nativeLanguage,
          topic: topic,
          maxStageSeats: maxStageSeats,
        );
    await ref.read(liveKitRoomEngineProvider.notifier).join(
          roomId: session.roomId,
          roomTitle: session.roomTitle ?? title,
          livekitUrl: session.mediaUrl,
          token: session.mediaToken,
        );
    return session.roomId;
  }
}
