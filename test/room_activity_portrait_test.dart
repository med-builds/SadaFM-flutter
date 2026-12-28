import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_activity_portrait.dart';

void main() {
  test(
    'stage portrait uses HTTPS, same relative origin and demo avatar only',
    () {
      final origin = Uri.parse('https://example.com/');
      expect(
        roomActivityPortraitProvider('/avatars/a.jpg', origin),
        const NetworkImage('https://example.com/avatars/a.jpg'),
      );
      expect(
        roomActivityPortraitProvider('asset:assets/avatars/amina.jpg', origin),
        const AssetImage('assets/avatars/amina.jpg'),
      );
      for (final value in [
        'http://example.com/a.jpg',
        '//other.example/a.jpg',
        'file:///etc/passwd',
        'asset:assets/avatars/../private.jpg',
        'asset:other.png',
        'https://secret@example.com/a.jpg',
      ]) {
        expect(roomActivityPortraitProvider(value, origin), isNull);
      }
    },
  );

  testWidgets('real bundled stage photo becomes a bounded square thumbnail', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final bytes = await loadRoomActivityPortrait(
        'asset:assets/avatars/amina.jpg',
        null,
      );
      expect(bytes, isNotNull);
      expect(bytes!.length, lessThanOrEqualTo(40 * 1024));
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 96);
      expect(frame.image.height, 96);
      frame.image.dispose();
      codec.dispose();
    });
  });
}
