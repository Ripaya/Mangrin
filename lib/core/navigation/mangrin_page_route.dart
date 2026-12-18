import 'package:material_ui/material_ui.dart';

/// Smooth, lively route transition used across all Mangrin screens.
class MangrinPageRoute<T> extends PageRouteBuilder<T> {
  MangrinPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 340),
          reverseTransitionDuration: const Duration(milliseconds: 280),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final exitCurved = CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
            );

            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.045),
                  end: Offset.zero,
                ).animate(curved),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.975, end: 1.0).animate(curved),
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 1.0, end: 0.98)
                        .animate(exitCurved),
                    child: child,
                  ),
                ),
              ),
            );
          },
        );
}
