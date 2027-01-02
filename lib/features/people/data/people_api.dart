import 'package:sadafm_mobile/core/network/api_client.dart';

const peopleSearchLimit = 50;

class PeopleApi {
  const PeopleApi(this.http);
  final ApiClient http;
  Future<ApiResponse> matches({
    String? nativeLanguage,
    String? learningLanguage,
    String? afterTime,
    String? afterId,
  }) {
    _validateCursor(afterTime, afterId);
    return http.request(
      'GET',
      ['users', 'matchmaking'],
      retryTransient: true,
      query: {
        'size': '20',
        'nativeLang': ?nativeLanguage,
        'learningLang': ?learningLanguage,
        'afterCreatedAt': ?afterTime,
        'afterId': ?afterId,
      },
    );
  }

  Future<ApiResponse> explore({
    String? query,
    String? spokenLanguage,
    String? learningLanguage,
    String? afterTime,
    String? afterId,
  }) {
    _validateCursor(afterTime, afterId);
    if (query != null && query.length > peopleSearchLimit) {
      throw ArgumentError('Invalid search');
    }
    return http.request(
      'GET',
      ['users', 'explore'],
      retryTransient: true,
      query: {
        'size': '20',
        'q': ?query,
        'spokenLang': ?spokenLanguage,
        'learningLang': ?learningLanguage,
        'afterCreatedAt': ?afterTime,
        'afterId': ?afterId,
      },
    );
  }

  /// Typed search, as on web: GET /users/search?q=&size=30 returning a
  /// plain list. Explore is browse-only (language filters, cursor paging).
  Future<ApiResponse> search(String query, {int size = 30}) {
    if (query.trim().isEmpty ||
        query.length > peopleSearchLimit ||
        size < 1 ||
        size > 50) {
      throw ArgumentError('Invalid search');
    }
    return http.request(
      'GET',
      ['users', 'search'],
      retryTransient: true,
      query: {'q': query, 'size': '$size'},
    );
  }

  void _validateCursor(String? time, String? id) {
    if ((time == null) != (id == null)) {
      throw ArgumentError('Both cursor values are required');
    }
  }
}
