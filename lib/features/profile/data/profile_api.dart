import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/profile/models/profile_details.dart';
import 'package:sadafm_mobile/features/profile/models/profile_creation.dart';

class ProfileApi {
  const ProfileApi(this.http);
  final ApiClient http;
  Map<String, String> get _discoveryQuery => {
    'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes
        .clamp(-840, 840)
        .toString(),
  };
  Future<ApiResponse> me() => http.request(
    'GET',
    ['users', 'me'],
    query: _discoveryQuery,
    retryTransient: true,
  );
  Future<ApiResponse> deleteMe() => http.request('DELETE', ['users', 'me']);
  Future<ApiResponse> create(ProfileCreation draft) => http.request(
    'POST',
    ['users', 'me'],
    query: _discoveryQuery,
    body: draft.toJson(),
  );

  Future<ApiResponse> edit(
    String name,
    String bio, {
    String? username,
    ProfileDetails? details,
  }) => patch({
    'displayName': name,
    'bio': bio,
    'username': ?username,
    if (details != null) ...details.toJson(),
  });

  Future<ApiResponse> patch(
    Map<String, dynamic> fields, {
    String? expectedRevision,
  }) => http.request(
    'PATCH',
    ['users', 'me'],
    query: _discoveryQuery,
    body: {...fields, 'expectedRevision': ?expectedRevision},
  );

  Future<ApiResponse> uploadAvatar(List<int> bytes, String contentType) =>
      http.request(
        'PUT',
        ['users', 'me', 'avatar'],
        bodyBytes: bytes,
        contentType: contentType,
      );
  Future<ApiResponse> addLearning(
    String code, {
    String proficiencyLevel = 'BEGINNER',
    bool conditional = false,
    String? expectedLevel,
  }) => http.request(
    'POST',
    ['users', 'me', 'languages'],
    body: {
      'languageCode': code,
      'languageType': 'LEARNING',
      'proficiencyLevel': proficiencyLevel,
      if (conditional)
        'expectedRole': expectedLevel == null ? 'ABSENT' : 'LEARNING',
      if (conditional) 'expectedLevel': ?expectedLevel,
    },
  );
  Future<ApiResponse> removeLearning(
    String code, {
    bool conditional = false,
    String? expectedLevel,
  }) => http.request(
    'DELETE',
    ['users', 'me', 'languages', code],
    query: conditional
        ? {
            'expectedRole': expectedLevel == null ? 'ABSENT' : 'LEARNING',
            'expectedLevel': ?expectedLevel,
          }
        : null,
  );
  Future<ApiResponse> profile(String id) =>
      http.request('GET', ['users', id], query: {'expand': 'socialStats'});
  Future<ApiResponse> usernameAvailable(String username) {
    if (!RegExp(r'^[a-z0-9_.]{3,30}$').hasMatch(username)) {
      throw ArgumentError('Invalid username');
    }
    return http.request(
      'GET',
      ['users', 'username-available'],
      query: {'username': username},
    );
  }

  Future<bool> isUsernameAvailable(String username) async {
    final response = await usernameAvailable(username);
    final data = response.data;
    if (data is! Map<String, dynamic> ||
        data['username'] != username ||
        data['available'] is! bool) {
      throw const FormatException('Invalid username availability response');
    }
    return data['available'] as bool;
  }

  Future<ApiResponse> languages({String id = 'me'}) =>
      http.request('GET', ['users', id, 'languages']);
  Future<ApiResponse> social(String id) =>
      http.request('GET', ['users', id, 'social']);
}
