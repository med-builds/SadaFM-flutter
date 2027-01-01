enum DailyDiscoveryCardKind { conversation, culture, expression, activity }

/// A supported presentation and room-creation action from the profile API.
class DailyDiscoveryCard {
  const DailyDiscoveryCard._({
    required this.kind,
    required this.category,
    required this.language,
    required this.textLanguage,
    required this.title,
    required this.creationTitle,
    this.description,
    this.descriptionLanguage,
  });

  final DailyDiscoveryCardKind kind;
  final String category;
  final String language;
  final String textLanguage;
  final String title;
  final String creationTitle;
  final String? description;
  final String? descriptionLanguage;

  static DailyDiscoveryCard? _tryParse(Object? value, String language) {
    if (value is! Map<String, dynamic>) return null;
    final textLanguage = value['language'];
    // The catalogue deliberately falls back to English content while keeping
    // the requested practice language in the server's creation action.
    if (textLanguage != language && textLanguage != 'en') return null;

    final kind = switch (value['type']) {
      'CONVERSATION_STARTER' => DailyDiscoveryCardKind.conversation,
      'CULTURAL_DISCOVERY' => DailyDiscoveryCardKind.culture,
      'EXPRESSION' => DailyDiscoveryCardKind.expression,
      'ACTIVITY' => DailyDiscoveryCardKind.activity,
      _ => null,
    };
    final title = _nonBlank(value['title']);
    final action = value['action'];
    if (kind == null ||
        title == null ||
        action is! Map<String, dynamic> ||
        action['type'] != 'CREATE_ROOM') {
      return null;
    }

    final payload = action['payload'];
    if (payload is! Map<String, dynamic> || payload['language'] != language) {
      return null;
    }
    final creationTitle = _nonBlank(payload['title']);
    if (creationTitle == null || creationTitle.length > 80) return null;

    return DailyDiscoveryCard._(
      kind: kind,
      category: _nonBlank(value['category']) ?? '',
      language: language,
      textLanguage: textLanguage as String,
      title: title,
      creationTitle: creationTitle,
      description: _nonBlank(value['description']),
      descriptionLanguage: _nonBlank(value['descriptionLanguage']),
    );
  }

  static String? _nonBlank(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}

class DailyDiscovery {
  const DailyDiscovery._(this.localDate, this.cards);

  final String localDate;
  final Map<String, List<DailyDiscoveryCard>> cards;

  static DailyDiscovery? tryParse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['localDate'] is! String ||
        value['byLanguage'] is! Map<String, dynamic>) {
      return null;
    }
    final cards = <String, List<DailyDiscoveryCard>>{};
    final slot = switch (value['dailyKind']) {
      'language' => 'expression',
      'activity' => 'activity',
      _ => 'conversation',
    };
    for (final entry in (value['byLanguage'] as Map<String, dynamic>).entries) {
      final collection = entry.value;
      if (collection is! Map<String, dynamic>) continue;
      final options = [
        for (final key in {slot, 'conversation', 'expression', 'activity'})
          ?DailyDiscoveryCard._tryParse(collection[key], entry.key),
      ];
      if (options.isNotEmpty) cards[entry.key] = List.unmodifiable(options);
    }
    if (cards.isEmpty) return null;
    return DailyDiscovery._(
      value['localDate'] as String,
      Map.unmodifiable(cards),
    );
  }

  DailyDiscoveryCard? forLanguage(
    String language,
    DateTime now, {
    int rotation = 0,
  }) {
    final options = cards[language];
    if (localDate != now.toIso8601String().split('T').first ||
        options == null ||
        options.isEmpty ||
        rotation < 0 ||
        rotation >= options.length) {
      return null;
    }
    return options[rotation];
  }
}
