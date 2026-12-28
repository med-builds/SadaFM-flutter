import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Only the existing stage avatar may supply the portrait. The URL stays
/// inside Flutter; native surfaces receive a small cropped bitmap, never a URL.
ImageProvider? roomActivityPortraitProvider(String? value, Uri? origin) {
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('asset:assets/avatars/') && !value.contains('..')) {
    return AssetImage(value.substring('asset:'.length));
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  final resolved = uri.hasScheme
      ? uri
      : uri.hasAuthority
      ? null
      : origin?.resolveUri(uri);
  if (resolved == null || resolved.scheme != 'https' || resolved.host.isEmpty) {
    return null;
  }
  return NetworkImage(resolved.toString());
}

/// Reuses Flutter's normal image cache, including a portrait already rendered
/// onstage. Crop before crossing the platform channel; no disk persistence.
Future<Uint8List?> loadRoomActivityPortrait(String value, Uri? origin) async {
  final provider = roomActivityPortraitProvider(value, origin);
  if (provider == null) return null;
  final stream = provider.resolve(ImageConfiguration.empty);
  final result = Completer<ImageInfo?>();
  final listener = ImageStreamListener(
    (image, _) {
      if (!result.isCompleted) {
        result.complete(image);
      } else {
        image.dispose();
      }
    },
    onError: (Object error, StackTrace? stack) {
      if (!result.isCompleted) result.complete(null);
    },
  );
  stream.addListener(listener);
  ImageInfo? info;
  try {
    info = await result.future.timeout(const Duration(seconds: 5));
    if (info == null) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final photo = info.image;
    final source =
        Offset.zero & Size(photo.width.toDouble(), photo.height.toDouble());
    final crop = Alignment.center.inscribe(
      applyBoxFit(BoxFit.cover, source.size, const Size.square(96)).source,
      source,
    );
    canvas.drawImageRect(
      photo,
      crop,
      const Rect.fromLTWH(0, 0, 96, 96),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    try {
      final thumb = await picture.toImage(96, 96);
      try {
        final bytes = await thumb.toByteData(format: ui.ImageByteFormat.png);
        return bytes?.buffer.asUint8List();
      } finally {
        thumb.dispose();
      }
    } finally {
      picture.dispose();
    }
  } catch (_) {
    return null;
  } finally {
    stream.removeListener(listener);
    info?.dispose();
  }
}
