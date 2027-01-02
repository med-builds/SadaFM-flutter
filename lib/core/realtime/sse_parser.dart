/// Mirrors `parseSseFrames()` in `notification-stream.service.ts`.
final class RawSseFrame {
  const RawSseFrame({
    required this.id,
    required this.event,
    required this.data,
  });

  final String? id;
  final String? event;
  final String data;
}

final class ParsedSseBatch {
  const ParsedSseBatch({
    required this.events,
    required this.remainder,
    required this.heartbeat,
  });

  final List<RawSseFrame> events;
  final String remainder;
  final bool heartbeat;
}

/// Parses complete SSE frames while preserving split CRLF boundaries across chunks.
ParsedSseBatch parseSseFrames(String buffer, {bool isFinal = false}) {
  final hasTrailingCr = !isFinal && buffer.endsWith('\r');
  final work = (hasTrailingCr ? buffer.substring(0, buffer.length - 1) : buffer)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');

  final events = <RawSseFrame>[];
  var heartbeat = false;
  var start = 0;

  while (true) {
    final boundary = work.indexOf('\n\n', start);
    if (boundary == -1) break;

    final block = work.substring(start, boundary);
    start = boundary + 2;
    if (block.trim().isEmpty) continue;

    String? id;
    String? event;
    final dataLines = <String>[];

    for (final line in block.split('\n')) {
      if (line.startsWith(':')) {
        final comment = line.substring(1).trim();
        if (comment == 'connected' || comment == 'ping') {
          heartbeat = true;
        }
        continue;
      }

      final colon = line.indexOf(':');
      final field = colon == -1 ? line : line.substring(0, colon);
      var value = colon == -1 ? '' : line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);

      switch (field) {
        case 'id' when !value.contains('\u0000'):
          id = value;
        case 'event':
          event = value;
        case 'data':
          dataLines.add(value);
      }
    }

    if (dataLines.isNotEmpty) {
      events.add(
        RawSseFrame(id: id, event: event, data: dataLines.join('\n')),
      );
    }
  }

  final tail = work.substring(start);
  final remainder = hasTrailingCr ? '$tail\r' : tail;
  return ParsedSseBatch(
    events: events,
    remainder: remainder,
    heartbeat: heartbeat,
  );
}
