import 'package:flutter/material.dart';

/// Exact Ocean & Coral Material 3 color schemes from `src/styles/_theme.scss`.
abstract final class SadaColorSchemes {
  static const light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF006A70),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFB9EFF0),
    onPrimaryContainer: Color(0xFF00363A),
    primaryFixed: Color(0xFFB9EFF0),
    primaryFixedDim: Color(0xFF78D5DA),
    onPrimaryFixed: Color(0xFF00363A),
    onPrimaryFixedVariant: Color(0xFF004F55),
    secondary: Color(0xFFA14C38),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFFFDBD1),
    onSecondaryContainer: Color(0xFF612719),
    secondaryFixed: Color(0xFFFFDBD1),
    secondaryFixedDim: Color(0xFFFFB4A3),
    onSecondaryFixed: Color(0xFF612719),
    onSecondaryFixedVariant: Color(0xFF76382A),
    tertiary: Color(0xFF65558F),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFE8DDFF),
    onTertiaryContainer: Color(0xFF34255C),
    tertiaryFixed: Color(0xFFE8DDFF),
    tertiaryFixedDim: Color(0xFFCDBDFA),
    onTertiaryFixed: Color(0xFF34255C),
    onTertiaryFixedVariant: Color(0xFF4D3D74),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFF5FAFA),
    onSurface: Color(0xFF192324),
    surfaceDim: Color(0xFFDDE7E7),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFEFF5F5),
    surfaceContainer: Color(0xFFE7F0F0),
    surfaceContainerHigh: Color(0xFFDEE8E9),
    surfaceContainerHighest: Color(0xFFD5E1E2),
    onSurfaceVariant: Color(0xFF465A5C),
    outline: Color(0xFF758688),
    outlineVariant: Color(0xFFBCCBCC),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF293637),
    onInverseSurface: Color(0xFFECF3F3),
    inversePrimary: Color(0xFF78D5DA),
    surfaceTint: Color(0xFF006A70),
  );

  static const dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF78D5DA),
    onPrimary: Color(0xFF00363A),
    primaryContainer: Color(0xFF004F55),
    onPrimaryContainer: Color(0xFFB9EFF0),
    primaryFixed: Color(0xFFB9EFF0),
    primaryFixedDim: Color(0xFF78D5DA),
    onPrimaryFixed: Color(0xFF00363A),
    onPrimaryFixedVariant: Color(0xFF004F55),
    secondary: Color(0xFFFFB4A3),
    onSecondary: Color(0xFF5B2117),
    secondaryContainer: Color(0xFF76382A),
    onSecondaryContainer: Color(0xFFFFDBD1),
    secondaryFixed: Color(0xFFFFDBD1),
    secondaryFixedDim: Color(0xFFFFB4A3),
    onSecondaryFixed: Color(0xFF612719),
    onSecondaryFixedVariant: Color(0xFF76382A),
    tertiary: Color(0xFFCDBDFA),
    onTertiary: Color(0xFF34255C),
    tertiaryContainer: Color(0xFF4D3D74),
    onTertiaryContainer: Color(0xFFE8DDFF),
    tertiaryFixed: Color(0xFFE8DDFF),
    tertiaryFixedDim: Color(0xFFCDBDFA),
    onTertiaryFixed: Color(0xFF34255C),
    onTertiaryFixedVariant: Color(0xFF4D3D74),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF101819),
    onSurface: Color(0xFFE1EBEA),
    surfaceDim: Color(0xFF101819),
    surfaceBright: Color(0xFF3A4546),
    surfaceContainerLowest: Color(0xFF0B1314),
    surfaceContainerLow: Color(0xFF162122),
    surfaceContainer: Color(0xFF202C2D),
    surfaceContainerHigh: Color(0xFF293637),
    surfaceContainerHighest: Color(0xFF344243),
    onSurfaceVariant: Color(0xFFBACBCD),
    outline: Color(0xFF8B9D9F),
    outlineVariant: Color(0xFF405254),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE1EBEA),
    onInverseSurface: Color(0xFF263233),
    inversePrimary: Color(0xFF006A70),
    surfaceTint: Color(0xFF78D5DA),
  );
}

@immutable
final class ActivityPalette {
  const ActivityPalette({
    required this.accent,
    required this.onAccent,
    required this.container,
    required this.onContainer,
  });

  final Color accent;
  final Color onAccent;
  final Color container;
  final Color onContainer;

  static ActivityPalette lerp(ActivityPalette a, ActivityPalette b, double t) {
    return ActivityPalette(
      accent: Color.lerp(a.accent, b.accent, t)!,
      onAccent: Color.lerp(a.onAccent, b.onAccent, t)!,
      container: Color.lerp(a.container, b.container, t)!,
      onContainer: Color.lerp(a.onContainer, b.onContainer, t)!,
    );
  }
}

/// Non-M3 semantic tokens from `src/styles/_tokens.scss` and `_activity-colors.scss`.
@immutable
final class SadaSemanticColors extends ThemeExtension<SadaSemanticColors> {
  const SadaSemanticColors({
    required this.positive,
    required this.onPositive,
    required this.positiveContainer,
    required this.onPositiveContainer,
    required this.twoTruths,
    required this.storyChain,
    required this.poll,
    required this.brandShiftOcean,
    required this.brandShiftCoral,
    required this.brandShiftLavender,
    required this.roomsLiveOrange,
    required this.roomsLiveOrangeContainer,
    required this.roomsDailyBlue,
    required this.roomsDailyBlueContainer,
  });

  final Color positive;
  final Color onPositive;
  final Color positiveContainer;
  final Color onPositiveContainer;

  /// Activity-only roles (Hot Seat -> secondary, Quiz -> tertiary, Word Clue -> primary).
  final ActivityPalette twoTruths;
  final ActivityPalette storyChain;
  final ActivityPalette poll;

  /// Decorative hue-shift endpoints (never use as text or status colors).
  final Color brandShiftOcean;
  final Color brandShiftCoral;
  final Color brandShiftLavender;

  /// Rooms banner accents.
  final Color roomsLiveOrange;
  final Color roomsLiveOrangeContainer;
  final Color roomsDailyBlue;
  final Color roomsDailyBlueContainer;

  static const light = SadaSemanticColors(
    positive: Color(0xFF176B43),
    onPositive: Color(0xFFFFFFFF),
    positiveContainer: Color(0xFFD5F3E2),
    onPositiveContainer: Color(0xFF124A31),
    twoTruths: ActivityPalette(
      accent: Color(0xFF934264),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFFFDAE8),
      onContainer: Color(0xFF42192D),
    ),
    storyChain: ActivityPalette(
      accent: Color(0xFF485BA3),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFDEE4FF),
      onContainer: Color(0xFF17285F),
    ),
    poll: ActivityPalette(
      accent: Color(0xFF795400),
      onAccent: Color(0xFFFFFFFF),
      container: Color(0xFFFFE1A5),
      onContainer: Color(0xFF3A2A00),
    ),
    brandShiftOcean: Color(0xFF7AD9F1),
    brandShiftCoral: Color(0xFFF6A5B1),
    brandShiftLavender: Color(0xFFB4B9FA),
    roomsLiveOrange: Color(0xFFA64C13),
    roomsLiveOrangeContainer: Color(0xFFFFD5B3),
    roomsDailyBlue: Color(0xFF2568A1),
    roomsDailyBlueContainer: Color(0xFFCEE7FF),
  );

  static const dark = SadaSemanticColors(
    positive: Color(0xFF75D99F),
    onPositive: Color(0xFF073A24),
    positiveContainer: Color(0xFF163D2D),
    onPositiveContainer: Color(0xFFBCEBCA),
    twoTruths: ActivityPalette(
      accent: Color(0xFFF8B3D0),
      onAccent: Color(0xFF51223A),
      container: Color(0xFF68304A),
      onContainer: Color(0xFFFFDAE8),
    ),
    storyChain: ActivityPalette(
      accent: Color(0xFFBAC6FF),
      onAccent: Color(0xFF222F65),
      container: Color(0xFF344682),
      onContainer: Color(0xFFDEE4FF),
    ),
    poll: ActivityPalette(
      accent: Color(0xFFFBC566),
      onAccent: Color(0xFF432C00),
      container: Color(0xFF5B4000),
      onContainer: Color(0xFFFFE1A5),
    ),
    brandShiftOcean: Color(0xFF7AD9F1),
    brandShiftCoral: Color(0xFFF6A5B1),
    brandShiftLavender: Color(0xFFB4B9FA),
    roomsLiveOrange: Color(0xFFFFB784),
    roomsLiveOrangeContainer: Color(0xFF62351E),
    roomsDailyBlue: Color(0xFF92CCF8),
    roomsDailyBlueContainer: Color(0xFF173A56),
  );

  @override
  SadaSemanticColors copyWith({
    Color? positive,
    Color? onPositive,
    Color? positiveContainer,
    Color? onPositiveContainer,
    ActivityPalette? twoTruths,
    ActivityPalette? storyChain,
    ActivityPalette? poll,
    Color? brandShiftOcean,
    Color? brandShiftCoral,
    Color? brandShiftLavender,
    Color? roomsLiveOrange,
    Color? roomsLiveOrangeContainer,
    Color? roomsDailyBlue,
    Color? roomsDailyBlueContainer,
  }) {
    return SadaSemanticColors(
      positive: positive ?? this.positive,
      onPositive: onPositive ?? this.onPositive,
      positiveContainer: positiveContainer ?? this.positiveContainer,
      onPositiveContainer: onPositiveContainer ?? this.onPositiveContainer,
      twoTruths: twoTruths ?? this.twoTruths,
      storyChain: storyChain ?? this.storyChain,
      poll: poll ?? this.poll,
      brandShiftOcean: brandShiftOcean ?? this.brandShiftOcean,
      brandShiftCoral: brandShiftCoral ?? this.brandShiftCoral,
      brandShiftLavender: brandShiftLavender ?? this.brandShiftLavender,
      roomsLiveOrange: roomsLiveOrange ?? this.roomsLiveOrange,
      roomsLiveOrangeContainer:
          roomsLiveOrangeContainer ?? this.roomsLiveOrangeContainer,
      roomsDailyBlue: roomsDailyBlue ?? this.roomsDailyBlue,
      roomsDailyBlueContainer:
          roomsDailyBlueContainer ?? this.roomsDailyBlueContainer,
    );
  }

  @override
  SadaSemanticColors lerp(SadaSemanticColors? other, double t) {
    if (other is! SadaSemanticColors) return this;
    return SadaSemanticColors(
      positive: Color.lerp(positive, other.positive, t)!,
      onPositive: Color.lerp(onPositive, other.onPositive, t)!,
      positiveContainer:
          Color.lerp(positiveContainer, other.positiveContainer, t)!,
      onPositiveContainer:
          Color.lerp(onPositiveContainer, other.onPositiveContainer, t)!,
      twoTruths: ActivityPalette.lerp(twoTruths, other.twoTruths, t),
      storyChain: ActivityPalette.lerp(storyChain, other.storyChain, t),
      poll: ActivityPalette.lerp(poll, other.poll, t),
      brandShiftOcean: Color.lerp(brandShiftOcean, other.brandShiftOcean, t)!,
      brandShiftCoral: Color.lerp(brandShiftCoral, other.brandShiftCoral, t)!,
      brandShiftLavender:
          Color.lerp(brandShiftLavender, other.brandShiftLavender, t)!,
      roomsLiveOrange: Color.lerp(roomsLiveOrange, other.roomsLiveOrange, t)!,
      roomsLiveOrangeContainer: Color.lerp(
          roomsLiveOrangeContainer, other.roomsLiveOrangeContainer, t)!,
      roomsDailyBlue: Color.lerp(roomsDailyBlue, other.roomsDailyBlue, t)!,
      roomsDailyBlueContainer: Color.lerp(
          roomsDailyBlueContainer, other.roomsDailyBlueContainer, t)!,
    );
  }
}

extension SadaThemeContext on BuildContext {
  SadaSemanticColors get sadaColors =>
      Theme.of(this).extension<SadaSemanticColors>()!;
}
