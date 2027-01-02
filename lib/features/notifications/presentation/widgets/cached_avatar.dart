import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';

/// Avatar with a bounded on-disk cache (no cached_network_image dependency
/// in this app). Files live under the local store's cache directory, capped
/// by count, total size and age; a changed avatar URL is a new entry and an
/// unchanged URL refreshes after [SadaAvatarCachePolicy.maxAge]. Falls back to the design-system
/// initials avatar while loading or on any failure.
class CachedAvatar extends StatefulWidget {
  const CachedAvatar(
    this.name, {
    super.key,
    this.radius = 22,
    this.imageUrl,
    this.imageOrigin,
  });

  final String name;
  final double radius;
  final String? imageUrl;
  final Uri? imageOrigin;

  @override
  State<CachedAvatar> createState() => _CachedAvatarState();
}

/// Process-wide byte cache so list rebuilds do not re-read disk.
final _memory = <String, Uint8List>{};

class _CachedAvatarState extends State<CachedAvatar> {
  Uint8List? _bytes;
  Uri? _uri;
  var _decodeFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CachedAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.imageOrigin != widget.imageOrigin) {
      _bytes = null;
      _decodeFailed = false;
      _load();
    }
  }

  Future<void> _load() async {
    final uri = SadaAvatarCachePolicy.resolve(
      widget.imageUrl,
      widget.imageOrigin,
    );
    _uri = uri;
    if (uri == null) return;
    final name = SadaAvatarCachePolicy.cacheKey(uri);
    final memory = _memory[name];
    if (memory != null) {
      _bytes = memory;
      return;
    }
    final file = File('${FileLocalStore().directory.path}/avatars/$name');
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.notFound &&
          DateTime.now().difference(stat.modified) <
              SadaAvatarCachePolicy.maxAge &&
          stat.size > 0 &&
          stat.size <= SadaAvatarCachePolicy.maxEntryBytes) {
        final bytes = await file.readAsBytes();
        if (mounted && _uri == uri) {
          setState(() => _bytes = bytes);
          _remember(name, bytes);
        }
        return;
      }
    } catch (_) {
      // Fall through to the network copy.
    }
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 ||
          response.bodyBytes.isEmpty ||
          response.bodyBytes.length > SadaAvatarCachePolicy.maxEntryBytes) {
        return;
      }
      _remember(name, response.bodyBytes);
      if (mounted && _uri == uri) {
        setState(() => _bytes = response.bodyBytes);
      }
      unawaited(_store(file, response.bodyBytes));
    } catch (_) {
      // Initials remain; avatars are decorative next to the name.
    }
  }

  void _remember(String name, Uint8List bytes) {
    if (_memory.length >= SadaAvatarCachePolicy.maxEntries) {
      _memory.remove(_memory.keys.first);
    }
    _memory[name] = bytes;
  }

  Future<void> _store(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      final entries = <(File, int, DateTime)>[];
      var total = 0;
      await for (final entity in file.parent.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        entries.add((entity, stat.size, stat.modified));
        total += stat.size;
      }
      entries.sort((a, b) => a.$3.compareTo(b.$3));
      var count = entries.length;
      for (final (candidate, size, _) in entries) {
        if (count <= SadaAvatarCachePolicy.maxEntries &&
            total <= SadaAvatarCachePolicy.maxTotalBytes) {
          break;
        }
        if (candidate.path == file.path) continue;
        await candidate.delete();
        count--;
        total -= size;
      }
    } catch (_) {
      // Best-effort cache.
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final uri = _uri;
    if (bytes == null || uri == null || _decodeFailed) {
      return PersonAvatar(
        widget.name,
        radius: widget.radius,
        imageUrl: _decodeFailed ? null : widget.imageUrl,
        imageOrigin: widget.imageOrigin,
      );
    }
    // Preset avatars are SVG; MemoryImage cannot decode them and would
    // leave a blank circle with no initial.
    if (SadaAvatarCachePolicy.isSvg(uri)) {
      return ExcludeSemantics(
        child: ClipOval(
          child: SvgPicture.memory(
            bytes,
            width: widget.radius * 2,
            height: widget.radius * 2,
            fit: BoxFit.cover,
            placeholderBuilder: (context) =>
                PersonAvatar(widget.name, radius: widget.radius),
            errorBuilder: (context, error, stackTrace) =>
                PersonAvatar(widget.name, radius: widget.radius),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: widget.radius,
        backgroundImage: MemoryImage(bytes),
        onBackgroundImageError: (error, stackTrace) {
          if (mounted) setState(() => _decodeFailed = true);
        },
      ),
    );
  }
}
