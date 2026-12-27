import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// Shared frosted glassmorphism primitives built strictly on [MangrinColors].
///
/// Performance & design contract:
/// - Pure matte frosted glass (no glossy plastic crescents or diagonal shines).
/// - Pass a modest static `blurSigma` (`8–12`) for floating chrome, sheets,
///   and dialogs. Never mutate `BackdropFilter` sigma per scroll frame and
///   never wrap full screens/scroll lists in `ImageFiltered`.
/// - When blur sigmas are `<= 0.05`, no `BackdropFilter` / `ImageFiltered`
///   layer is allocated so dense resting lists stay locked at high FPS.
class MangrinGlassSurface extends StatelessWidget {
  const MangrinGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blurSigma = 10.0,
    this.motionBlurX = 0.0,
    this.motionBlurY = 0.0,
    this.tintColor,
    this.tintOpacity,
    this.rimWidth = 0.0,
    this.padding,
    this.shadows,
    this.clipBehavior = Clip.antiAlias,
    this.rimAccent,
    this.frostStrength = 1.0,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final double motionBlurX;
  final double motionBlurY;
  final Color? tintColor;
  final double? tintOpacity;
  final double rimWidth;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? shadows;
  final Clip clipBehavior;
  final Color? rimAccent;
  final double frostStrength;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = rimWidth > 0 ? MangrinColors.of(context) : null;
    final baseTint = tintColor ??
        (isDark ? MangrinColors.darkTokens.surfaceElevated : MangrinColors.brandLightBackground);
    final sx = (blurSigma + motionBlurX).clamp(0.0, 16.0);
    final sy = (blurSigma + motionBlurY).clamp(0.0, 16.0);
    final hasBlur = sx > 0.05 || sy > 0.05;
    final alpha = tintOpacity ?? (isDark ? 0.84 : 0.88);
    final frostedFill = baseTint.withValues(alpha: alpha.clamp(0.0, 1.0));

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: frostedFill,
      ),
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.none,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (padding != null) Padding(padding: padding!, child: child) else child,
            if (rimWidth > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: MangrinGlassRimPainter(
                      borderRadius: borderRadius,
                      isDark: isDark,
                      strokeWidth: rimWidth,
                      accentColor: rimAccent ?? colors!.borderSubtle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (hasBlur) {
      content = RepaintBoundary(
        child: ClipRRect(
          borderRadius: borderRadius,
          clipBehavior: clipBehavior,
          child: BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: sx,
              sigmaY: sy,
              tileMode: TileMode.clamp,
            ),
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

/// Applies directional Gaussian motion blur to [child] only while either sigma
/// exceeds `0.05`. Zero `saveLayer` / GPU overhead when settled at rest.
class MangrinMotionBlur extends StatelessWidget {
  const MangrinMotionBlur({
    super.key,
    required this.child,
    this.sigmaX = 0.0,
    this.sigmaY = 0.0,
    this.tileMode = TileMode.clamp,
  });

  final Widget child;
  final double sigmaX;
  final double sigmaY;
  final TileMode tileMode;

  @override
  Widget build(BuildContext context) {
    final sx = sigmaX.isFinite ? sigmaX.clamp(0.0, 24.0) : 0.0;
    final sy = sigmaY.isFinite ? sigmaY.clamp(0.0, 24.0) : 0.0;
    if (sx <= 0.05 && sy <= 0.05) return child;
    return ImageFiltered(
      imageFilter: ImageFilter.blur(
        sigmaX: sx,
        sigmaY: sy,
        tileMode: tileMode,
      ),
      child: child,
    );
  }
}

/// Swipe-reactive frosted atmospheric motion veil for hero cards and
/// carousels. Rendered purely with gradients (zero `BackdropFilter` /
/// `saveLayer`) so swiping stays locked at full refresh rate with no shutter.
class MangrinDirectionalBlurVeil extends StatelessWidget {
  const MangrinDirectionalBlurVeil({
    super.key,
    required this.progress,
    this.opacity = 1.0,
    this.borderRadius = BorderRadius.zero,
  });

  /// Normalized swipe offset in `[-1.0, 1.0]`.
  final double progress;
  final double opacity;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final safe = progress.isFinite ? progress.clamp(-1.0, 1.0) : 0.0;
    final mag = safe.abs();
    final effective = (mag * opacity).clamp(0.0, 1.0);
    if (effective <= 0.02) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mistColor = isDark ? Colors.black : Colors.white;
    final dirSign = safe >= 0 ? 1.0 : -1.0;

    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: LinearGradient(
            begin: Alignment(-1.0 * dirSign, 0.0),
            end: Alignment(1.0 * dirSign, 0.0),
            colors: [
              mistColor.withValues(alpha: (isDark ? 0.28 : 0.30) * effective),
              mistColor.withValues(alpha: (isDark ? 0.14 : 0.18) * effective),
              mistColor.withValues(alpha: (isDark ? 0.24 : 0.26) * effective),
            ],
            stops: const [0.0, 0.5, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Paints a soft, uniform matte frosted glass border without glossy specular
/// corner flares.
class MangrinGlassRimPainter extends CustomPainter {
  const MangrinGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    this.strokeWidth = 0.9,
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
      Rect.fromLTWH(
        half,
        half,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
    );
    final k = intensity.clamp(0.0, 1.5);
    final frostBase = accentColor ??
        (isDark ? const Color(0xFF3E3B35) : const Color(0xFFCEC9C0));
    final baseColor = frostBase.withValues(
      alpha: (accentColor != null ? 0.9 : 0.55) * k,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = baseColor;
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

/// Soft matte frosted glass border overlay for `Stack` children such as cover
/// cards, hero banners, and pills.
class MangrinGlassRim extends StatelessWidget {
  const MangrinGlassRim({
    super.key,
    required this.borderRadius,
    this.strokeWidth = 0.9,
    this.accentColor,
    this.intensity = 1.0,
  });

  final BorderRadius borderRadius;
  final double strokeWidth;
  final Color? accentColor;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

/// Kept for source compatibility; solid capsules are intentionally borderless
/// so they never show a thin white rim.
class MangrinFrostedCapsuleEdge extends StatelessWidget {
  const MangrinFrostedCapsuleEdge({
    super.key,
    required this.borderRadius,
    this.intensity = 0.85,
  });

  final BorderRadius borderRadius;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

/// Tracks vertical or horizontal scroll velocity as a smooth `[0.0, maxSigma]`
/// directional motion-blur amount that decays cleanly back to `0` at rest.
class MangrinScrollBlurTracker extends ValueNotifier<double> {
  MangrinScrollBlurTracker({this.maxSigma = 6.5}) : super(0.0);

  final double maxSigma;
  Timer? _decayTimer;
  DateTime? _lastEventAt;
  bool _disposed = false;

  void recordDelta(double delta) {
    if (_disposed || !delta.isFinite) return;
    final now = DateTime.now();
    final elapsedMs = _lastEventAt == null
        ? 16
        : now.difference(_lastEventAt!).inMilliseconds.clamp(6, 120);
    _lastEventAt = now;
    final pxPerSec = (delta.abs() / elapsedMs) * 1000.0;
    final normalized = (pxPerSec / 1800.0).clamp(0.0, 1.0);
    final target = normalized * maxSigma;
    value = value + (target - value) * 0.45;
    _scheduleDecay();
  }

  void _scheduleDecay() {
    _decayTimer?.cancel();
    _decayTimer = Timer(const Duration(milliseconds: 55), () {
      if (_disposed) return;
      if (value < 0.08) {
        value = 0.0;
        return;
      }
      value = value * 0.56;
      _scheduleDecay();
    });
  }

  void reset() {
    _decayTimer?.cancel();
    if (!_disposed && value != 0.0) {
      value = 0.0;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _decayTimer?.cancel();
    super.dispose();
  }
}
