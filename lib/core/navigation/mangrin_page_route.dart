import 'package:material_ui/material_ui.dart';

import '../../features/shell/widgets/mangrin_motion.dart';

/// Smooth, lively route transition used across all Mangrin screens with subtle
/// depth recess when a newer route pushes on top.
class MangrinPageRoute<T> extends PageRouteBuilder<T> {
  MangrinPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 310),
          reverseTransitionDuration: const Duration(milliseconds: 230),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.disableAnimationsOf(context)) return child;
            return _MangrinRouteTransition(
              animation: animation,
              secondaryAnimation: secondaryAnimation,
              child: child,
            );
          },
        );
}

class _MangrinRouteTransition extends StatefulWidget {
  const _MangrinRouteTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_MangrinRouteTransition> createState() => _MangrinRouteTransitionState();
}

class _MangrinRouteTransitionState extends State<_MangrinRouteTransition> {
  late CurvedAnimation _enter;
  late Animation<double> _exit;

  @override
  void initState() {
    super.initState();
    _enter = CurvedAnimation(
      parent: widget.animation,
      curve: MangrinCurves.expressive,
      reverseCurve: MangrinCurves.exit,
    );
    _exit = widget.secondaryAnimation.drive(
      CurveTween(curve: Curves.easeOutCubic),
    );
  }

  @override
  void didUpdateWidget(covariant _MangrinRouteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _enter.dispose();
      _enter = CurvedAnimation(
        parent: widget.animation,
        curve: MangrinCurves.expressive,
        reverseCurve: MangrinCurves.exit,
      );
    }
    if (oldWidget.secondaryAnimation != widget.secondaryAnimation) {
      _exit = widget.secondaryAnimation.drive(
        CurveTween(curve: Curves.easeOutCubic),
      );
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _exit.drive(
        Tween<Offset>(begin: Offset.zero, end: const Offset(-0.025, -0.012)),
      ),
      child: ScaleTransition(
        scale: _exit.drive(Tween<double>(begin: 1.0, end: 0.968)),
        child: FadeTransition(
          opacity: _enter,
          child: SlideTransition(
            position: _enter.drive(
              Tween<Offset>(begin: const Offset(0.032, 0.018), end: Offset.zero),
            ),
            child: ScaleTransition(
              scale: _enter.drive(Tween<double>(begin: 0.982, end: 1.0)),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
