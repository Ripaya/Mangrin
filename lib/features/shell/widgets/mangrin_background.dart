import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import 'mangrin_image.dart';

/// App-wide 3-mode background layer rendered behind the root shell and
/// supporting screens:
/// 1. [AppBackgroundMode.staticColor] — clean solid background using the
///    user's chosen hex color on the app's tertiary surfaces.
/// 2. [AppBackgroundMode.vibrantGlow] — liquid glass panel aesthetic with
///    subtle glowing blobs derived from the user's chosen hex color.
/// 3. [AppBackgroundMode.banner] — user's custom image or signed-in AniList
///    account banner with a balanced readability scrim.
class MangrinBackground extends StatelessWidget {
  const MangrinBackground({
    super.key,
    required this.prefs,
    required this.child,
    this.anilistAuth,
  });

  final AppPreferencesRepository prefs;
  final AniListAuthService? anilistAuth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mode = prefs.backgroundMode;
    final accent = prefs.resolvedBackgroundColor;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: colors.background),
                if (mode == AppBackgroundMode.staticColor)
                  _AmbientGlassLightLayer(
                    primary: colors.primary,
                    secondary: colors.secondary,
                    tertiary: accent,
                    isDark: isDark,
                  )
                else if (mode == AppBackgroundMode.vibrantGlow)
                  _VibrantGlowLayer(
                    color: accent,
                    isDark: isDark,
                    baseColor: colors.background,
                  )
                else if (mode == AppBackgroundMode.banner)
                  _BannerBackgroundLayer(
                    customPath: prefs.customBackgroundImagePath,
                    anilistBannerUrl: anilistAuth?.isLoggedIn == true
                        ? anilistAuth?.bannerUrl
                        : null,
                    baseColor: colors.background,
                    isDark: isDark,
                  ),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _AmbientGlassLightLayer extends StatelessWidget {
  const _AmbientGlassLightLayer({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.isDark,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final pAlpha = isDark ? 0.12 : 0.075;
    final sAlpha = isDark ? 0.095 : 0.08;
    final tAlpha = isDark ? 0.10 : 0.07;

    // Multi-stop radial gradients create velvety Gaussian-like blooms with
    // zero offscreen ImageFiltered blur cost on the full-screen canvas.
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -140,
            right: -110,
            width: 420,
            height: 420,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primary.withValues(alpha: pAlpha),
                    primary.withValues(alpha: pAlpha * 0.45),
                    primary.withValues(alpha: pAlpha * 0.12),
                    primary.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.35, 0.70, 1.0],
                ),
              ),
            ),
          ),
          Positioned(
            top: 220,
            left: -150,
            width: 440,
            height: 440,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    secondary.withValues(alpha: sAlpha),
                    secondary.withValues(alpha: sAlpha * 0.45),
                    secondary.withValues(alpha: sAlpha * 0.12),
                    secondary.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.35, 0.70, 1.0],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -130,
            right: -70,
            width: 460,
            height: 400,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    tertiary.withValues(alpha: tAlpha),
                    tertiary.withValues(alpha: tAlpha * 0.45),
                    tertiary.withValues(alpha: tAlpha * 0.12),
                    tertiary.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.35, 0.70, 1.0],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VibrantGlowLayer extends StatelessWidget {
  const _VibrantGlowLayer({
    required this.color,
    required this.isDark,
    required this.baseColor,
  });

  final Color color;
  final bool isDark;
  final Color baseColor;

  @override
  Widget build(BuildContext context) {
    final alphaStrong = isDark ? 0.28 : 0.22;
    final alphaSoft = isDark ? 0.16 : 0.12;
    final hsl = HSLColor.fromColor(color);
    final companion = hsl
        .withHue((hsl.hue + 28) % 360)
        .withSaturation((hsl.saturation + 0.12).clamp(0.25, 0.9))
        .toColor();

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -110,
            left: -80,
            width: 340,
            height: 340,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    color.withValues(alpha: alphaStrong),
                    color.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 220,
            right: -120,
            width: 360,
            height: 360,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    companion.withValues(alpha: alphaStrong * 0.9),
                    companion.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -100,
            left: 20,
            width: 380,
            height: 320,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    color.withValues(alpha: alphaSoft),
                    color.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          ColoredBox(
            color: baseColor.withValues(alpha: isDark ? 0.34 : 0.42),
          ),
        ],
      ),
    );
  }
}

class _BannerBackgroundLayer extends StatelessWidget {
  const _BannerBackgroundLayer({
    required this.customPath,
    required this.anilistBannerUrl,
    required this.baseColor,
    required this.isDark,
  });

  final String? customPath;
  final String? anilistBannerUrl;
  final Color baseColor;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    Widget? image;
    final path = customPath?.trim() ?? '';
    if (path.isNotEmpty) {
      image = Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 360,
        errorBuilder: (_, _, _) =>
            anilistBannerUrl != null && anilistBannerUrl!.trim().isNotEmpty
                ? MangrinNetworkImage(
                    url: anilistBannerUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 360,
                    fallbackColor: baseColor,
                    fallbackIcon: Icons.wallpaper_rounded,
                  )
                : const SizedBox.shrink(),
      );
    } else if (anilistBannerUrl != null &&
        anilistBannerUrl!.trim().isNotEmpty) {
      image = MangrinNetworkImage(
        url: anilistBannerUrl,
        fit: BoxFit.cover,
        cacheWidth: 360,
        fallbackColor: baseColor,
        fallbackIcon: Icons.wallpaper_rounded,
      );
    }

    if (image == null) return const SizedBox.shrink();

    // Use ImageFiltered on a downscaled bitmap inside RepaintBoundary instead
    // of a full-screen BackdropFilter so scrolling never re-blurs the screen.
    return IgnorePointer(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.scale(
              scale: 1.08,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 10,
                  sigmaY: 10,
                  tileMode: TileMode.clamp,
                ),
                child: image,
              ),
            ),
            ColoredBox(
              color: baseColor.withValues(alpha: isDark ? 0.72 : 0.78),
            ),
          ],
        ),
      ),
    );
  }
}
