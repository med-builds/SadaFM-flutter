class LearningLanguageEntry {
  const LearningLanguageEntry(this.languageCode, this.proficiencyLevel);

  factory LearningLanguageEntry.fromJson(Map<String, dynamic> data) =>
      LearningLanguageEntry(
        data['languageCode'] as String,
        data['proficiencyLevel'] as String,
      );

  final String languageCode;
  final String proficiencyLevel;
}

class LanguageMatrix {
  const LanguageMatrix({
    required this.nativeLanguages,
    required this.learningLanguages,
  });

  factory LanguageMatrix.fromJson(Map<String, dynamic> data) => LanguageMatrix(
    nativeLanguages: (data['nativeLanguages'] as List).cast<String>(),
    learningLanguages: (data['learningLanguages'] as List)
        .cast<Map<String, dynamic>>()
        .map(LearningLanguageEntry.fromJson)
        .toList(),
  );

  static const maxLearning = 2;

  bool get canAddLearning => learningLanguages.length < maxLearning;

  String? levelOf(String code) => learningLanguages
      .where((entry) => entry.languageCode == code)
      .firstOrNull
      ?.proficiencyLevel;

  factory LanguageMatrix.forUser(Object? value, String id) {
    if (value is! Map<String, dynamic> || value['userId'] != id) {
      throw const FormatException(
        'Language response belongs to another account',
      );
    }
    final matrix = LanguageMatrix.fromJson(value);
    final codes = <String>{...matrix.nativeLanguages};
    if (codes.length != matrix.nativeLanguages.length ||
        matrix.learningLanguages.any(
          (entry) =>
              !codes.add(entry.languageCode) ||
              !const [
                'BEGINNER',
                'INTERMEDIATE',
                'ADVANCED',
                'FLUENT',
              ].contains(entry.proficiencyLevel),
        )) {
      throw const FormatException('Invalid language matrix');
    }
    return matrix;
  }

  final List<String> nativeLanguages;
  final List<LearningLanguageEntry> learningLanguages;
}
