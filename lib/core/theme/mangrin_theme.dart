import 'package:material_ui/material_ui.dart';

/// Design tokens & ThemeData for Mangrin's "Editorial Ink & Paper" aesthetic.
class MangrinTheme {
  const MangrinTheme._();

  // Light palette — Warm Paper
  static const Color lightBackground = Color(0xFFFAF9F6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceSubtle = Color(0xFFF1EFEA);
  static const Color lightInk = Color(0xFF141413);
  static const Color lightInkMuted = Color(0xFF66645E);
  static const Color lightBorder = Color(0xFFE4E1DA);
  static const Color lightAccent = Color(0xFFD9482B);
  static const Color lightSuccess = Color(0xFF2B7A54);

  // Dark palette — Obsidian Ink
  static const Color darkBackground = Color(0xFF101010);
  static const Color darkSurface = Color(0xFF181817);
  static const Color darkSurfaceSubtle = Color(0xFF232321);
  static const Color darkInk = Color(0xFFF3F1EC);
  static const Color darkInkMuted = Color(0xFF9E9B93);
  static const Color darkBorder = Color(0xFF2B2A27);
  static const Color darkAccent = Color(0xFFE86144);
  static const Color darkSuccess = Color(0xFF4BA87A);

  static ThemeData light() => _buildTheme(
        brightness: Brightness.light,
        background: lightBackground,
        surface: lightSurface,
        surfaceSubtle: lightSurfaceSubtle,
        ink: lightInk,
        inkMuted: lightInkMuted,
        border: lightBorder,
        accent: lightAccent,
        success: lightSuccess,
      );

  static ThemeData dark() => _buildTheme(
        brightness: Brightness.dark,
        background: darkBackground,
        surface: darkSurface,
        surfaceSubtle: darkSurfaceSubtle,
        ink: darkInk,
        inkMuted: darkInkMuted,
        border: darkBorder,
        accent: darkAccent,
        success: darkSuccess,
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color background,
    required Color surface,
    required Color surfaceSubtle,
    required Color ink,
    required Color inkMuted,
    required Color border,
    required Color accent,
    required Color success,
  }) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: Colors.white,
      secondary: ink,
      onSecondary: surface,
      tertiary: success,
      onTertiary: Colors.white,
      error: const Color(0xFFC62828),
      onError: Colors.white,
      surface: surface,
      onSurface: ink,
      surfaceContainerHighest: surfaceSubtle,
      onSurfaceVariant: inkMuted,
      outline: border,
      outlineVariant: border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: inkMuted, fontSize: 14),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: ink, width: 1.2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        elevation: 0,
        height: 66,
        indicatorColor: accent.withValues(alpha: 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? accent : inkMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? accent : inkMuted,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: surface, fontSize: 13.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
