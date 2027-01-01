import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_context_header.dart';

void main() {
  test('topic does not duplicate the room title or a placeholder', () {
    expect(
      distinctRoomTopic('  English practice ', title: 'english practice'),
      isNull,
    );
    expect(
      distinctRoomTopic('Travel tips', title: 'English practice'),
      'Travel tips',
    );
  });
}
