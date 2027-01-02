import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// Shared expressive motion curves and tactile widgets used across Mangrin.
class MangrinCurves {
  const MangrinCurves._();

  /// Smooth deceleration curve for entrances, slides, and layout reveals.
  static const Curve expressive = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Subtle playful overshoot for capsules, badges, and micro-switches.
  static const Curve spring = Cubic(0.22, 1.14, 0.36, 1.0);

  /// Crisp exit curve for popping routes and collapsing elements.
  static const Curve exit = Curves.easeInCubic;
}

/// Lightweight tactile press-scale wrapper for cards, banners, tiles, and rows.
///
/// Uses a dedicated [AnimationController] with zero layout reflow and respects
/// `MediaQuery.disableAnimationsOf(context)`.
class MangrinPressScale extends StatefulWidget {
  const MangrinPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.965,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<MangrinPressScale> createState() => _MangrinPressScaleState();
}

class _MangrinPressScaleState extends State<MangrinPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!mounted || !widget.enabled || _pressed == value) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: _pressed ? MangrinSpecs.quickAnim : MangrinSpecs.fastAnim,
        curve: _pressed ? Curves.easeOutCubic : MangrinCurves.spring,
        child: widget.child,
      ),
    );
  }
}

/// Subtle one-shot entrance animation that fades, lifts, and gently scales a
/// child into place with a calm editorial settle.
class MangrinEntrance extends StatelessWidget {
  const MangrinEntrance({
    super.key,
    required this.child,
    this.delayIndex = 0,
    this.offset = const Offset(0, 14),
    this.duration = MangrinSpecs.normalAnim,
    this.initialScale = 0.985,
  });

  final Widget child;
  final int delayIndex;
  final Offset offset;
  final Duration duration;
  final double initialScale;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final clampedDelay = delayIndex.clamp(0, 6);
    final totalDuration = Duration(
      milliseconds: duration.inMilliseconds + (clampedDelay * 50),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: totalDuration,
      curve: MangrinCurves.expressive,
      builder: (context, t, inner) {
        final safe = t.clamp(0.0, 1.0);
        final scale = initialScale + (1.0 - initialScale) * safe;
        return Opacity(
          opacity: safe,
          child: Transform.translate(
            offset: Offset(offset.dx * (1.0 - safe), offset.dy * (1.0 - safe)),
            child: Transform.scale(
              scale: scale,
              child: inner,
            ),
          ),
        );
      },
      child: child,
    );
  }
}
