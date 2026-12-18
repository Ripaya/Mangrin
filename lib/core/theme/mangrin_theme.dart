import 'package:material_ui/material_ui.dart';

/// Generalized size, spacing, and shape specifications shared across components
/// for visual consistency and optical symmetry.
class MangrinSpecs {
  const MangrinSpecs._();

  static const double headerCurveRadius = 28.0;
  static const double compactHeaderCurveRadius = 24.0;
  static const double circleButtonSize = 44.0;
  static const double actionPillHeight = 54.0;
  static const double cardRadius = 24.0;
  static const double chipRadius = 18.0;
  static const double sheetRadius = 28.0;
  static const double horizontalPadding = 20.0;
  static const Duration fastAnim = Duration(milliseconds: 220);
  static const Duration normalAnim = Duration(milliseconds: 300);
}

/// Semantic brand color tokens so palette adjustments propagate from one place.
@immutable
class MangrinColors extends ThemeExtension<MangrinColors> {
  const MangrinColors({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.background,
    required this.onBackground,
    required this.surfaceElevated,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color background;
  final Color onBackground;
  final Color surfaceElevated;

  // Core Brand Palette Tokens
  static const Color brandPrimary = Color(0xFFE00001);
  static const Color brandSecondary = Color(0xFFBED050);
  static const Color brandTertiary = Color(0xFF98938B);
  static const Color brandLightBackground = Color(0xFFFFFFFF);
  static const Color brandDarkBackground = Color(0xFF000000);

  static const lightTokens = MangrinColors(
    primary: brandPrimary,
    secondary: brandSecondary,
    tertiary: brandTertiary,
    background: brandLightBackground,
    onBackground: brandDarkBackground,
    surfaceElevated: Color(0xFFF5F4F2),
  );

  static const darkTokens = MangrinColors(
    primary: brandPrimary,
    secondary: brandSecondary,
    tertiary: brandTertiary,
    background: brandDarkBackground,
    onBackground: brandLightBackground,
    surfaceElevated: Color(0xFF141413),
  );

  static MangrinColors of(BuildContext context) {
    return Theme.of(context).extension<MangrinColors>() ??
        (Theme.of(context).brightness == Brightness.dark
            ? darkTokens
            : lightTokens);
  }

  @override
  MangrinColors copyWith({
    Color? primary,
    Color? secondary,
    Color? tertiary,
    Color? background,
    Color? onBackground,
    Color? surfaceElevated,
  }) {
    return MangrinColors(
      primary: primary ?? this.primary,
      secondary: secondary ?? this.secondary,
      tertiary: tertiary ?? this.tertiary,
      background: background ?? this.background,
      onBackground: onBackground ?? this.onBackground,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    );
  }

  @override
  MangrinColors lerp(covariant ThemeExtension<MangrinColors>? other, double t) {
    if (other is! MangrinColors) return this;
    return MangrinColors(
      primary: Color.lerp(primary, other.primary, t) ?? primary,
      secondary: Color.lerp(secondary, other.secondary, t) ?? secondary,
      tertiary: Color.lerp(tertiary, other.tertiary, t) ?? tertiary,
      background: Color.lerp(background, other.background, t) ?? background,
      onBackground:
          Color.lerp(onBackground, other.onBackground, t) ?? onBackground,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
    );
  }
}

/// Sleek, curved, high-contrast theme definitions built on [MangrinColors].
class MangrinTheme {
  const MangrinTheme._();

  static const String fontFamily = 'Nunito';

  static ThemeData light() => _build(
        brightness: Brightness.light,
        tokens: MangrinColors.lightTokens,
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        tokens: MangrinColors.darkTokens,
      );

  static ThemeData _build({
    required Brightness brightness,
    required MangrinColors tokens,
  }) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.primary,
      onPrimary: Colors.white,
      secondary: tokens.secondary,
      onSecondary: tokens.onBackground,
      tertiary: tokens.tertiary,
      onTertiary: tokens.onBackground,
      error: tokens.primary,
      onError: Colors.white,
      surface: tokens.background,
      onSurface: tokens.onBackground,
      surfaceContainerHighest: tokens.surfaceElevated,
      onSurfaceVariant: tokens.tertiary,
      outline: tokens.tertiary.withValues(alpha: 0.35),
      outlineVariant: tokens.tertiary.withValues(alpha: 0.22),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.background,
      extensions: [tokens],
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceElevated,
        hintStyle: TextStyle(
          color: tokens.tertiary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
