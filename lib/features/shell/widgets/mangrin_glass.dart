import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// Shared liquid-glass and glossy highlight helpers built strictly on
/// [MangrinColors] so both light and dark modes feel sculpted and luminous.
///
/// Performance contract:
/// - Pass `blurSigma > 0` for floating chrome, sheets, dialogs, and orbs.
/// - Keep `blurSigma == 0` for dense scrolling list/grid items so the app gets
///   glossy bevels and translucent depth with zero GPU blur overhead.
class MangrinGlassSurface extends StatelessWidget {
  const MangrinGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blurSigma = 14.0,
    this.tintColor,
    this.tintOpacity,
    this.glossIntensity = 1.0,
    this.rimWidth = 1.0,
    this.padding,
    this.shadows,
    this.clipBehavior = Clip.antiAlias,
    this.rimAccent,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final Color? tintColor;
  final double? tintOpacity;
  final double glossIntensity;
  final double rimWidth;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? shadows;
  final Clip clipBehavior;
  final Color? rimAccent;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseTint = tintColor ?? (isDark ? colors.surfaceElevated : colors.background);
    final alpha = tintOpacity ?? (isDark ? 0.68 : 0.78);
    final clampedGloss = glossIntensity.clamp(0.0, 2.0);

    final fillGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.alphaBlend(
          Colors.white.withValues(alpha: (isDark ? 0.11 : 0.42) * clampedGloss),
          baseTint.withValues(alpha: (alpha + 0.06).clamp(0.0, 0.98)),
        ),
        baseTint.withValues(alpha: alpha.clamp(0.0, 0.98)),
        Color.alphaBlend(
          (rimAccent ?? colors.tertiary)
              .withValues(alpha: (isDark ? 0.08 : 0.05) * clampedGloss),
          baseTint.withValues(alpha: (alpha + 0.04).clamp(0.0, 0.98)),
        ),
      ],
      stops: const [0.0, 0.52, 1.0],
    );

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: fillGradient,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (clampedGloss > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: MangrinGlossOverlay(
                  borderRadius: borderRadius,
                  intensity: clampedGloss * (isDark ? 0.55 : 0.85),
                ),
              ),
            ),
          if (padding != null) Padding(padding: padding!, child: child) else child,
          if (rimWidth > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: MangrinGlassRimPainter(
                    borderRadius: borderRadius,
                    isDark: isDark,
                    strokeWidth: rimWidth,
                    accentColor: rimAccent ?? colors.tertiary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (blurSigma > 0) {
      content = RepaintBoundary(
        child: ClipRRect(
          borderRadius: borderRadius,
          clipBehavior: clipBehavior,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: content,
          ),
        ),
      );
    } else {
      content = ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: clipBehavior,
        child: content,
      );
    }

    if (shadows != null && shadows!.isNotEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: shadows,
        ),
        child: content,
      );
    }
    return content;
  }
}

/// Non-blocking top-crescent + diagonal specular sheen painted purely with
/// gradients (zero `saveLayer`, safe to overlay on images and pills).
class MangrinGlossOverlay extends StatelessWidget {
  const MangrinGlossOverlay({
    super.key,
    this.borderRadius = BorderRadius.zero,
    this.intensity = 1.0,
    this.diagonalSheen = true,
  });

  final BorderRadius borderRadius;
  final double intensity;
  final bool diagonalSheen;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final k = intensity.clamp(0.0, 2.0);
    final topHighlight = (isDark ? 0.16 : 0.40) * k;
    final diagHighlight = (isDark ? 0.08 : 0.20) * k;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Subtle diagonal specular reflection catching ambient light
        if (diagonalSheen)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: const Alignment(-1.1, -1.0),
                end: const Alignment(0.65, 0.85),
                colors: [
                  Colors.white.withValues(alpha: diagHighlight),
                  Colors.white.withValues(alpha: diagHighlight * 0.22),
                  Colors.white.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.34, 0.62],
              ),
            ),
          ),
        // Crisp curved upper lip gleam
        Align(
          alignment: Alignment.topCenter,
          child: FractionallySizedBox(
            widthFactor: 1.0,
            heightFactor: 0.42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.only(
                  topLeft: borderRadius.topLeft,
                  topRight: borderRadius.topRight,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: topHighlight),
                    Colors.white.withValues(alpha: topHighlight * 0.18),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.36, 1.0],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Scroll-reactive specular sheen band that glides smoothly across hero cards
/// as the user swipes through a carousel.
class MangrinGlossSheen extends StatelessWidget {
  const MangrinGlossSheen({
    super.key,
    required this.progress,
    this.opacity = 1.0,
  });

  /// Normalized swipe offset in `[-1.0, 1.0]`.
  final double progress;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final safe = progress.isFinite ? progress.clamp(-1.0, 1.0) : 0.0;
    final shift = safe * 1.35;
    final peak = (0.14 * opacity).clamp(0.0, 0.28);
    if (peak <= 0.002) return const SizedBox.shrink();

    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-0.85 - shift, -1.0),
            end: Alignment(0.35 - shift, 1.0),
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: peak * 0.45),
              Colors.white.withValues(alpha: peak),
              Colors.white.withValues(alpha: peak * 0.30),
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.34, 0.50, 0.64, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Paints a 1px directional specular bevel rim: luminous along the top-left
/// light edge, fading gently on the sides, with a delicate tinted reflection
/// along the bottom-right bevel.
class MangrinGlassRimPainter extends CustomPainter {
  const MangrinGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    this.strokeWidth = 1.0,
    this.accentColor,
    this.intensity = 1.0,
  });

  final BorderRadius borderRadius;
  final bool isDark;
  final double strokeWidth;
  final Color? accentColor;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strokeWidth <= 0) return;
    final half = strokeWidth / 2;
    final rrect = borderRadius.toRRect(
      Rect.fromLTWH(half, half, size.width - strokeWidth, size.height - strokeWidth),
    );
    final k = intensity.clamp(0.0, 2.0);
    final tint = accentColor ?? Colors.white;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: (isDark ? 0.36 : 0.85) * k),
          Colors.white.withValues(alpha: (isDark ? 0.14 : 0.32) * k),
          tint.withValues(alpha: (isDark ? 0.18 : 0.22) * k),
          Colors.white.withValues(alpha: (isDark ? 0.20 : 0.45) * k),
        ],
        stops: const [0.0, 0.36, 0.72, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant MangrinGlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isDark != isDark ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.intensity != intensity;
}

/// Decorative glossy rim overlay intended for `Stack` children such as cover
/// cards, hero banners, and pills where an existing fill/image sits below.
class MangrinGlassRim extends StatelessWidget {
  const MangrinGlassRim({
    super.key,
    required this.borderRadius,
    this.strokeWidth = 1.0,
    this.accentColor,
    this.intensity = 1.0,
  });

  final BorderRadius borderRadius;
  final double strokeWidth;
  final Color? accentColor;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: CustomPaint(
        painter: MangrinGlassRimPainter(
          borderRadius: borderRadius,
          isDark: isDark,
          strokeWidth: strokeWidth,
          accentColor: accentColor,
          intensity: intensity,
        ),
      ),
    );
  }
}

/// Soft ambient specular gradient overlay applied inside colored solid CTAs
/// (`primary`, `secondary`) so buttons look like tactile lacquered capsules.
class MangrinCapsuleGloss extends StatelessWidget {
  const MangrinCapsuleGloss({
    super.key,
    required this.borderRadius,
    this.strength = 1.0,
  });

  final BorderRadius borderRadius;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final k = strength.clamp(0.0, 2.0);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Top specular crescent
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.30 * k),
                  Colors.white.withValues(alpha: 0.08 * k),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.14 * k),
                ],
                stops: const [0.0, 0.32, 0.56, 1.0],
              ),
            ),
          ),
          // Crisp 1px top-lit inner bevel
          CustomPaint(
            painter: MangrinGlassRimPainter(
              borderRadius: borderRadius,
              isDark: true,
              strokeWidth: 0.9,
              accentColor: Colors.white.withValues(alpha: 0.35),
              intensity: 0.85 * k,
            ),
          ),
        ],
      ),
    );
  }
}
