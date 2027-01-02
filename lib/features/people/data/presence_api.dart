import 'package:sadafm_mobile/core/network/api_client.dart';

class PresenceApi {
  const PresenceApi(this.http);
  final ApiClient http;
  Future<ApiResponse> presence(String userId) =>
      http.request('GET', ['voice-rooms', 'presence', userId]);

  Future<String?> confirmedRoom(String userId) async {
    final data = (await presence(userId)).data;
    if (data is! Map<String, dynamic> ||
        data['userId'] != userId ||
        data['live'] is! bool) {
      throw const FormatException('Invalid presence response');
    }
    final roomId = data['roomId'];
    return data['live'] == true && roomId is String && roomId.isNotEmpty
        ? roomId
        : null;
  }

  Future<ApiResponse> batchPresence(List<String> userIds) {
    if (userIds.isEmpty || userIds.length > 500) {
      throw ArgumentError('Presence lookup requires 1–500 user IDs.');
    }
    // Read-only batch lookup: opt in to transient retry. The shared client
    // currently only retries GET, so this takes effect if/when it permits
    // opted-in read-only POSTs (same for the chats peers batch).
    return http.request(
      'POST',
      ['voice-rooms', 'presence', 'batch'],
      body: {'userIds': userIds},
      retryTransient: true,
    );
  }
}
