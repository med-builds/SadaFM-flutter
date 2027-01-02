import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/http/dpop_interceptor.dart';
import '../models/dm_models.dart';

/// 1:1 port of `src/app/features/dm/data-access/dm.api.ts`.
///
/// Uses a dedicated interceptor-free `Dio` for presigned object storage URLs
/// so Auth0/DPoP headers never leak off-origin.
final class DmApi {
  DmApi({required Dio apiDio, Dio? storageDio})
      : _dio = apiDio,
        _storageDio = storageDio ??
            Dio(
              BaseOptions(
                followRedirects: false,
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                sendTimeout: const Duration(seconds: 30),
              ),
            );

  final Dio _dio;
  final Dio _storageDio;

  String _conv(String id) => '/v1/dm/conversations/${Uri.encodeComponent(id)}';
  String _msg(String id) => '/v1/dm/messages/${Uri.encodeComponent(id)}';

  /// Opens or returns the direct conversation with [peerId] (`POST /v1/dm/conversations/{peerId}`).
  Future<DmConversation> openDirect(String peerId) async {
    final res = await _dio.post<Map<String, Object?>>(_conv(peerId));
    return DmConversation.fromJson(res.data!);
  }

  Future<int> unreadCount({CancelToken? cancelToken}) async {
    final res = await _dio.get<Map<String, Object?>>(
      '/v1/dm/unread-count',
      cancelToken: cancelToken,
    );
    return (res.data?['count'] as num?)?.toInt() ?? 0;
  }

  Future<DmPage<DmConversation>> inboxPage(
    DmTab tab, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '/v1/dm/conversations',
      queryParameters: {
        'tab': tab.wireValue,
        if (cursor != null) 'cursor': cursor,
      },
      cancelToken: cancelToken,
    );
    final data = res.data ?? const {};
    return DmPage(
      items: ((data['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => DmConversation.fromJson(e.cast<String, Object?>()))
          .toList(),
      hasMore: data['hasMore'] == true,
      nextCursor: data['nextCursor'] as String?,
      sequence: (data['sequence'] as num?)?.toInt(),
    );
  }

  Future<DmConversation> summary(
    String conversationId, {
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      _conv(conversationId),
      cancelToken: cancelToken,
    );
    return DmConversation.fromJson(res.data!);
  }

  Future<DmPage<DmMessage>> historyPage(
    String conversationId, {
    String? cursor,
    bool newer = false,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '${_conv(conversationId)}/messages',
      queryParameters: {
        if (cursor != null) 'cursor': cursor,
        if (newer) 'direction': 'NEWER',
      },
      cancelToken: cancelToken,
    );
    final data = res.data ?? const {};
    return DmPage(
      items: ((data['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => DmMessage.fromJson(e.cast<String, Object?>()))
          .toList(),
      hasMore: data['hasMore'] == true,
      nextCursor: data['nextCursor'] as String?,
      sequence: (data['sequence'] as num?)?.toInt(),
    );
  }

  /// Sequence-based delta sync (`GET /v1/dm/conversations/{id}/changes`).
  Future<DmThreadChanges> changes(
    String conversationId, {
    required int afterSequence,
    int size = 50,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '${_conv(conversationId)}/changes',
      queryParameters: {'afterSequence': afterSequence, 'size': size},
      cancelToken: cancelToken,
    );
    return DmThreadChanges.fromJson(res.data ?? const {});
  }

  Future<Map<String, Object?>> getMessageContext(
    String conversationId,
    String messageId, {
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      '${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}/context',
      cancelToken: cancelToken,
    );
    return res.data ?? const {};
  }

  Future<DmMessage> send(String conversationId, DmSend request) async {
    final res = await _dio.post<Map<String, Object?>>(
      '${_conv(conversationId)}/messages',
      data: request.toJson(),
    );
    return DmMessage.fromJson(res.data!);
  }

  Future<DmMessage> editMessage(
    String messageId, {
    required String body,
    String? correctedBody,
  }) async {
    final res = await _dio.patch<Map<String, Object?>>(
      _msg(messageId),
      data: {
        'body': body.trim(),
        if (correctedBody != null) 'correctedBody': correctedBody,
      },
    );
    return DmMessage.fromJson(res.data!);
  }

  Future<void> deleteMessage(
    String messageId, {
    required String scope,
  }) async {
    await _dio.delete<void>(
      _msg(messageId),
      queryParameters: {'scope': scope},
    );
  }

  Future<List<DmReaction>> react(
    String conversationId, {
    required String messageId,
    String? emoji,
  }) async {
    final url =
        '${_conv(conversationId)}/messages/${Uri.encodeComponent(messageId)}/reaction';
    final res = emoji != null
        ? await _dio.put<List<dynamic>>(url, data: {'emoji': emoji})
        : await _dio.delete<List<dynamic>>(url);
    final raw = res.data ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => DmReaction.fromJson(e.cast<String, Object?>()))
        .toList();
  }

  Future<void> sendTyping(String conversationId) async {
    await _dio.post<void>('${_conv(conversationId)}/typing');
  }

  Future<void> muteConversation(
    String conversationId, {
    String? mutedUntil,
  }) async {
    await _dio.patch<void>(
      '${_conv(conversationId)}/mute',
      data: {'mutedUntil': mutedUntil},
    );
  }

  Future<void> archiveConversation(
    String conversationId, {
    required bool archived,
  }) async {
    final url = '${_conv(conversationId)}/archive';
    if (archived) {
      await _dio.post<void>(url);
    } else {
      await _dio.delete<void>(url);
    }
  }

  Future<void> markRead(
    String conversationId, {
    required String lastReadMessageId,
    bool shareReceipt = false,
  }) async {
    await _dio.post<void>(
      '${_conv(conversationId)}/read',
      data: {
        'lastReadMessageId': lastReadMessageId,
        if (shareReceipt) 'shareReceipt': true,
      },
    );
  }

  Future<void> decideRequest(String conversationId, {required bool accept}) async {
    await _dio.post<void>(
      '${_conv(conversationId)}/${accept ? 'accept' : 'decline'}',
    );
  }

  Future<void> reportMessage(String messageId, DmReportReason reason) async {
    await _dio.post<void>(
      '${_msg(messageId)}/report',
      data: {'reason': reason.wireValue},
    );
  }

  Future<DmVoiceUploadGrant> requestVoiceUpload(
    String conversationId, {
    required String contentType,
    required int sizeBytes,
    required int durationMs,
  }) async {
    final res = await _dio.post<Map<String, Object?>>(
      '${_conv(conversationId)}/voice-notes/upload-url',
      data: {
        'contentType': contentType,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
      },
    );
    return DmVoiceUploadGrant.fromJson(res.data!);
  }

  Future<void> uploadVoiceBytes(
    DmVoiceUploadGrant grant,
    Uint8List bytes, {
    required String contentType,
  }) async {
    final safeUrl = _validateStorageUrl(grant.uploadUrl);
    await _storageDio.put<void>(
      safeUrl,
      data: Stream.fromIterable([bytes]),
      options: Options(
        headers: {
          'Content-Type': contentType,
          'Content-Length': bytes.length,
        },
        responseType: ResponseType.plain,
      ),
    );
  }

  Future<Uint8List> downloadVoiceBytes(String messageId) async {
    final grantRes = await _dio.get<Map<String, Object?>>(
      '${_msg(messageId)}/media-url',
    );
    final grant = DmVoicePlaybackGrant.fromJson(grantRes.data!);
    final safeUrl = _validateStorageUrl(grant.playbackUrl);
    final bytesRes = await _storageDio.get<List<int>>(
      safeUrl,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(bytesRes.data ?? const []);
  }

  String _validateStorageUrl(String raw) {
    final uri = Uri.parse(raw);
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasFragment) {
      throw ArgumentError('Invalid presigned voice storage URL');
    }
    return raw;
  }
}

final dmApiProvider = Provider<DmApi>((ref) {
  return DmApi(apiDio: ref.watch(dioProvider));
});
