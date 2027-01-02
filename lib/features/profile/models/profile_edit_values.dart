import 'dart:convert';

import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_details.dart';

/// A persisted editor baseline, separate from live profile provider updates.
class ProfileEditValues {
  const ProfileEditValues(
    this.id,
    this.name,
    this.bio,
    this.username,
    this.details, {
    this.countryCode = '',
  });

  factory ProfileEditValues.fromMember(MemberProfile member) =>
      ProfileEditValues(
        member.id,
        member.name,
        member.bio,
        member.username,
        member.details,
        countryCode: member.countryCode?.trim().toUpperCase() ?? '',
      );
  factory ProfileEditValues.fromJson(Map<String, dynamic> data) =>
      ProfileEditValues(
        data['id'] as String,
        data['displayName'] as String,
        data['bio'] as String,
        data['username'] as String,
        ProfileDetails.fromJson(data),
        // Older restored drafts predate the country field.
        countryCode: (data['countryCode'] as String? ?? '')
            .trim()
            .toUpperCase(),
      );

  final String id, name, bio, username;

  /// ISO country code, or '' for no country (the web editor clears with '').
  final String countryCode;
  final ProfileDetails details;

  Map<String, dynamic> get fields => {
    'displayName': name.trim(),
    'bio': bio.trim(),
    'username': username.trim(),
    'countryCode': countryCode.trim().toUpperCase(),
    ...details.toJson(),
  };

  Map<String, dynamic> toJson() => {'id': id, ...fields};

  static bool equalField(Object? left, Object? right) {
    if (left is List && right is List) {
      // The service sorts lists; selection order is not an edit.
      final lhs = left.map(jsonEncode).toSet();
      final rhs = right.map(jsonEncode).toSet();
      return lhs.length == rhs.length && lhs.containsAll(rhs);
    }
    return left == right;
  }

  Map<String, dynamic> changesFrom(ProfileEditValues baseline) {
    if (id != baseline.id) throw StateError('Account changed');
    final previous = baseline.fields, current = fields;
    final changes = {
      for (final entry in current.entries)
        if (!equalField(entry.value, previous[entry.key]))
          entry.key: entry.value,
    };
    // Availability and its timezone are one logical setting.
    if (changes.containsKey('availability') ||
        changes.containsKey('timezone')) {
      changes['availability'] = current['availability'];
      changes['timezone'] = current['timezone'];
    }
    return changes;
  }
}

class ProfileEditConflict implements Exception {
  const ProfileEditConflict(this.latest, this.fields);
  final ProfileEditValues latest;
  final Set<String> fields;
  @override
  String toString() => 'Profile changed elsewhere';
}
