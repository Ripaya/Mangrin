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
  static const Duration quickAnim = Duration(milliseconds: 110);
  static const Duration fastAnim = Duration(milliseconds: 220);
  static const Duration normalAnim = Duration(milliseconds: 300);
  static const Duration slowAnim = Duration(milliseconds: 420);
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

  /// High-contrast foreground rendered on top of [primary] pills/buttons.
  Color get onPrimary => Colors.white;

  /// High-contrast dark ink rendered on top of [secondary] (`#BED050`) fills
  /// in both light and dark modes (WCAG AA compliant vs white `#FFFFFF`).
  Color get onSecondary => const Color(0xFF141508);

  /// Elevated control/chip fill sitting inside cards (`surfaceElevated`) so
  /// unselected pills, dropdowns, and controls remain unmistakably distinct.
  Color get surfaceControl =>
      background.computeLuminance() > 0.5
          ? const Color(0xFFEAE7E1)
          : const Color(0xFF262521);

  /// Subtle hairline border separating controls, chips, and sheets cleanly.
  Color get borderSubtle =>
      background.computeLuminance() > 0.5
          ? const Color(0xFFCEC9C0)
          : const Color(0xFF3E3B35);

  /// Soft tonal tint & high-contrast ink for primary-accent badges/buttons.
  Color get primaryTint =>
      background.computeLuminance() > 0.5
          ? const Color(0xFFFCE6E6)
          : const Color(0xFF3D1313);

  Color get primaryInk =>
      background.computeLuminance() > 0.5
          ? const Color(0xFFB00001)
          : const Color(0xFFFF7E7E);

  /// Soft tonal tint for secondary-accent badges/chips.
  Color get secondaryTint =>
      background.computeLuminance() > 0.5
          ? const Color(0xFFECF2C6)
          : const Color(0xFF2E3512);

  /// Accessible foreground rendered on top of [tertiary] headers/surfaces.
  /// Crossover where `#141413` and `#FFFFFF` have equal WCAG contrast is `~0.195`.
  Color get onTertiary =>
      tertiary.computeLuminance() > 0.195
          ? const Color(0xFF141413)
          : Colors.white;

  /// True when using the default warm-stone [brandTertiary] palette.
  bool get isDefaultTertiary =>
      tertiary.toARGB32() == brandTertiary.toARGB32();

  /// High-contrast editorial header surface used by mastheads and detail bars.
  Color get headerSurface => isDefaultTertiary
      ? (background.computeLuminance() > 0.5
          ? const Color(0xFFECEAE4)
          : const Color(0xFF161614))
      : tertiary;

  /// Matching foreground color for text and icons sitting on [headerSurface].
  Color get headerForeground => isDefaultTertiary ? onBackground : onTertiary;

  /// High-contrast chartreuse tone for icons/text sitting on canvas or cards.
  Color get secondaryInk =>
      background.computeLuminance() > 0.5
          ? const Color(0xFF3F4904)
          : const Color(0xFFDCEB74);

  /// Muted readable secondary text with guaranteed AA+ legibility on canvas
  /// and cards (`>= 7.5:1` in both light and dark modes).
  Color get mutedInk =>
      background.computeLuminance() > 0.5
          ? const Color(0xFF524E47)
          : const Color(0xFFC4BFB7);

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

  static ThemeData light({Color? tertiaryOverride, bool translucentScaffold = false}) => _build(
        brightness: Brightness.light,
        tokens: tertiaryOverride == null
            ? MangrinColors.lightTokens
            : MangrinColors.lightTokens.copyWith(tertiary: tertiaryOverride),
        translucentScaffold: translucentScaffold,
      );

  static ThemeData dark({Color? tertiaryOverride, bool translucentScaffold = false}) => _build(
        brightness: Brightness.dark,
        tokens: tertiaryOverride == null
            ? MangrinColors.darkTokens
            : MangrinColors.darkTokens.copyWith(tertiary: tertiaryOverride),
        translucentScaffold: translucentScaffold,
      );

  static ThemeData _build({
    required Brightness brightness,
    required MangrinColors tokens,
    bool translucentScaffold = false,
  }) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.primary,
      onPrimary: tokens.onPrimary,
      secondary: tokens.secondary,
      onSecondary: tokens.onSecondary,
      tertiary: tokens.tertiary,
      onTertiary: tokens.onTertiary,
      error: const Color(0xFFC62828),
      onError: Colors.white,
      surface: tokens.background,
      onSurface: tokens.onBackground,
      surfaceContainerHighest: tokens.surfaceElevated,
      onSurfaceVariant: tokens.mutedInk,
      outline: tokens.tertiary.withValues(alpha: 0.35),
      outlineVariant: tokens.tertiary.withValues(alpha: 0.22),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor:
          translucentScaffold ? Colors.transparent : tokens.background,
      extensions: [tokens],
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceControl,
        hintStyle: TextStyle(
          color: tokens.mutedInk,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
        labelStyle: TextStyle(
          color: tokens.mutedInk,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: tokens.primary, width: 1.5),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFFC62828), width: 1.1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFFC62828), width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        backgroundColor: tokens.surfaceControl,
        selectedColor: tokens.primary,
        disabledColor: tokens.surfaceElevated,
        checkmarkColor: Colors.white,
        side: BorderSide.none,
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return tokens.mutedInk.withValues(alpha: 0.6);
            }
            if (states.contains(WidgetState.selected)) return Colors.white;
            return tokens.onBackground;
          }),
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
        iconTheme: IconThemeData(color: tokens.onBackground, size: 16),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.mutedInk.withValues(alpha: 0.5);
          }
          if (states.contains(WidgetState.selected)) return Colors.white;
          return tokens.onBackground.withValues(alpha: 0.85);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.surfaceControl;
          }
          if (states.contains(WidgetState.selected)) return tokens.primary;
          return tokens.surfaceControl;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return tokens.borderSubtle;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return tokens.primary;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: tokens.mutedInk, width: 1.6),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return tokens.primary;
          return tokens.mutedInk;
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: tokens.surfaceControl,
          disabledForegroundColor: tokens.mutedInk,
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.onBackground,
          side: BorderSide(color: tokens.borderSubtle, width: 1.1),
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tokens.primaryInk,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: brightness == Brightness.dark
            ? const Color(0xFF1A1917)
            : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: tokens.onBackground,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: tokens.mutedInk,
          height: 1.4,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: brightness == Brightness.dark
            ? const Color(0xFF121210)
            : Colors.white,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: brightness == Brightness.dark
            ? const Color(0xFF121210)
            : Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(MangrinSpecs.sheetRadius),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: brightness == Brightness.dark
            ? const Color(0xFF1D1C19)
            : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: tokens.onBackground,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.borderSubtle.withValues(alpha: 0.65),
        thickness: 0.8,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: tokens.onBackground,
        textColor: tokens.onBackground,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14.5,
          fontWeight: FontWeight.w800,
          color: tokens.onBackground,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.0,
          fontWeight: FontWeight.w600,
          color: tokens.mutedInk,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: tokens.primary,
        linearTrackColor: tokens.surfaceControl,
      ),
    );
  }
}
