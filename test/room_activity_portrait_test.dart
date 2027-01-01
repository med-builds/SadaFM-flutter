import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_activity_portrait.dart';

void main() {
  test(
    'stage portrait uses HTTPS and same relative origin, never demo assets',
    () {
      final origin = Uri.parse('https://example.com/');
      expect(
        roomActivityPortraitProvider('/avatars/a.jpg', origin),
        const NetworkImage('https://example.com/avatars/a.jpg'),
      );
      expect(
        roomActivityPortraitProvider('asset:assets/avatars/amina.jpg', origin),
        isNull,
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

  testWidgets('cached backend stage photo becomes a bounded square thumbnail', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final origin = Uri.parse('https://example.com/');
      const path = '/avatars/stage-photo.jpg';
      const provider = NetworkImage(
        'https://example.com/avatars/stage-photo.jpg',
      );
      final fixture = await rootBundle.load('assets/brand/portrait-one.jpg');
      final fixtureCodec = await ui.instantiateImageCodec(
        fixture.buffer.asUint8List(
          fixture.offsetInBytes,
          fixture.lengthInBytes,
        ),
      );
      final source = await fixtureCodec.getNextFrame();
      fixtureCodec.dispose();
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: source.image)),
        ),
      );
      final bytes = await loadRoomActivityPortrait(path, origin);
      cache.evict(provider);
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
