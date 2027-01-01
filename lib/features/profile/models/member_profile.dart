import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';
import 'package:sadafm_mobile/features/profile/models/daily_discovery.dart';
import 'package:sadafm_mobile/features/profile/models/profile_details.dart';

class MemberProfile {
  const MemberProfile(
    this.id,
    this.name,
    this.username,
    this.nativeLanguage,
    this.learning,
    this.bio,
    this.avatarUrl, {
    this.nativeLanguages = const [],
    this.countryCode,
    this.details = const ProfileDetails(),
    this.matchExplanation,
    this.createdAt,
    this.socialStats,
    this.dailyDiscovery,
    this.languageMatrix,
    this.profileRevision,
    this.supportsConditionalContracts = false,
  });
  factory MemberProfile.fromJson(Object? value) {
    final data = value as Map<String, dynamic>;
    final nativeLanguage = data['nativeLanguage'] as String;
    final nativeLanguages =
        (data['nativeLanguages'] as List?)?.cast<String>() ?? [nativeLanguage];
    final entries = data['learningLanguages'] as List;
    // Older/incomplete summaries may omit proficiency. Do not invent a level.
    final matrix =
        data['nativeLanguages'] is List &&
            entries.every((entry) => entry['proficiencyLevel'] is String)
        ? LanguageMatrix.forUser({
            'userId': data['id'],
            'nativeLanguages': nativeLanguages,
            'learningLanguages': entries,
          }, data['id'] as String)
        : null;
    final revision = data['profileRevision'];
    if (revision != null &&
        (revision is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(revision))) {
      throw const FormatException('Invalid profile revision');
    }
    return MemberProfile(
      data['id'] as String,
      data['displayName'] as String,
      data['username'] as String,
      nativeLanguage,
      [
        for (final entry in data['learningLanguages'] as List)
          entry['languageCode'] as String,
      ],
      data['bio'] as String? ?? '',
      data['avatarUrl'] as String?,
      nativeLanguages: nativeLanguages,
      languageMatrix: matrix,
      countryCode: data['countryCode'] is String
          ? (data['countryCode'] as String).trim().toUpperCase()
          : null,
      details: ProfileDetails.fromJson(data),
      matchExplanation: data['matchExplanation'] is Map<String, dynamic>
          ? MatchExplanation.fromJson(data['matchExplanation'])
          : null,
      createdAt: switch (data['createdAt']) {
        String value => DateTime.tryParse(value),
        _ => null,
      },
      socialStats: _memberSocialStats(data['socialStats']),
      dailyDiscovery: DailyDiscovery.tryParse(data['dailyDiscovery']),
      profileRevision: revision as String?,
      supportsConditionalContracts: revision != null,
    );
  }
  final String id, name, username, nativeLanguage, bio;
  final String? avatarUrl;
  final String? countryCode;
  final List<String> nativeLanguages;
  final List<String> learning;
  final ProfileDetails details;
  final MatchExplanation? matchExplanation;
  final DateTime? createdAt;
  final MemberSocialStats? socialStats;
  final DailyDiscovery? dailyDiscovery;
  final LanguageMatrix? languageMatrix;
  final String? profileRevision;
  final bool supportsConditionalContracts;

  MemberProfile withLanguageMatrix(LanguageMatrix matrix) => MemberProfile(
    id,
    name,
    username,
    nativeLanguage,
    matrix.learningLanguages.map((entry) => entry.languageCode).toList(),
    bio,
    avatarUrl,
    nativeLanguages: matrix.nativeLanguages,
    languageMatrix: matrix,
    countryCode: countryCode,
    details: details,
    matchExplanation: matchExplanation,
    createdAt: createdAt,
    socialStats: socialStats,
    dailyDiscovery: dailyDiscovery,
    supportsConditionalContracts: supportsConditionalContracts,
  );

  MemberProfile withOwnerSummary({
    MemberSocialStats? socialStats,
    DailyDiscovery? dailyDiscovery,
  }) => MemberProfile(
    id,
    name,
    username,
    nativeLanguage,
    learning,
    bio,
    avatarUrl,
    nativeLanguages: nativeLanguages,
    countryCode: countryCode,
    details: details,
    matchExplanation: matchExplanation,
    createdAt: createdAt,
    socialStats: socialStats ?? this.socialStats,
    dailyDiscovery: dailyDiscovery ?? this.dailyDiscovery,
    languageMatrix: languageMatrix,
    profileRevision: profileRevision,
    supportsConditionalContracts: supportsConditionalContracts,
  );

  MemberProfile withPreservedSummaryFrom(MemberProfile? previous) {
    if (previous == null ||
        previous.id != id ||
        (createdAt != null &&
            socialStats != null &&
            dailyDiscovery != null &&
            (supportsConditionalContracts ||
                !previous.supportsConditionalContracts))) {
      return this;
    }
    return MemberProfile(
      id,
      name,
      username,
      nativeLanguage,
      learning,
      bio,
      avatarUrl,
      nativeLanguages: nativeLanguages,
      countryCode: countryCode,
      details: details,
      matchExplanation: matchExplanation,
      createdAt: createdAt ?? previous.createdAt,
      socialStats: socialStats ?? previous.socialStats,
      dailyDiscovery: dailyDiscovery ?? previous.dailyDiscovery,
      languageMatrix: languageMatrix,
      profileRevision: profileRevision,
      supportsConditionalContracts:
          supportsConditionalContracts || previous.supportsConditionalContracts,
    );
  }
}

MemberSocialStats? _memberSocialStats(Object? value) {
  if (value is! Map<String, dynamic> ||
      value['followerCount'] is! int ||
      value['followingCount'] is! int ||
      (value['followerCount'] as int) < 0 ||
      (value['followingCount'] as int) < 0) {
    return null;
  }
  return MemberSocialStats.fromJson(value);
}

class MemberSocialStats {
  const MemberSocialStats({
    required this.followerCount,
    required this.followingCount,
  });

  factory MemberSocialStats.fromJson(Map<String, dynamic> data) =>
      MemberSocialStats(
        followerCount: data['followerCount'] as int,
        followingCount: data['followingCount'] as int,
      );

  static MemberSocialStats? tryParse(Object? value) =>
      _memberSocialStats(value);

  final int followerCount;
  final int followingCount;
}
