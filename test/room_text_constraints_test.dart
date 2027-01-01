import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';

void main() {
  test('actual room limits count UTF-16 and reject invisible text', () {
    expect(validRoomDetails('😀' * 40, '😀' * 127 + 'a'), isTrue);
    expect(validRoomDetails('😀' * 41, ''), isFalse);
    expect(validRoomDetails('Practice', '😀' * 128), isFalse);
    expect(validRoomDetails('\u200B\u3164', ''), isFalse);
    expect(validRoomDetails('Practice', '\u2800\u200D'), isFalse);
    expect(validRoomDetails('مرحبا 👋', '  '), isTrue);
    expect(validRoomText('😀' * 250, roomCommentLimit), isTrue);
    expect(validRoomText('😀' * 251, roomCommentLimit), isFalse);
    expect(validRoomText('🇲🇦', roomCommentLimit), isTrue);
  });

  test(
    'invalid room creation never reserves audio or calls the service',
    () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('', 500);
      });
      addTearDown(client.close);
      final voice = LiveVoice(
        RoomApi(
          ApiClient(
            origin: Uri.https('rooms.test'),
            accessToken: () async => 'token',
            client: client,
          ),
        ),
      );
      addTearDown(voice.dispose);
      await expectLater(
        voice.create(
          title: '\u3164',
          topic: '',
          targetLanguage: 'en',
          nativeLanguage: 'ar',
          maxStageSeats: 8,
        ),
        throwsArgumentError,
      );
      expect(voice.busy, isFalse);
      expect(voice.roomId, isNull);
      expect(requests, 0);
    },
  );
}
