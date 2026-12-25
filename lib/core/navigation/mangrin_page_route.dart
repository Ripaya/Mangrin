import 'package:material_ui/material_ui.dart';

/// Smooth, lively route transition used across all Mangrin screens with subtle
/// depth recess when a newer route pushes on top.
class MangrinPageRoute<T> extends PageRouteBuilder<T> {
  MangrinPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 230),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final enter = CurvedAnimation(
              parent: animation,
              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
              reverseCurve: Curves.easeInCubic,
            );
            final exit = CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
            );

            return SlideTransition(
              position: exit.drive(
                Tween<Offset>(
                  begin: Offset.zero,
                  end: const Offset(0, -0.015),
                ),
              ),
              child: ScaleTransition(
                scale: exit.drive(
                  Tween<double>(begin: 1.0, end: 0.972),
                ),
                child: FadeTransition(
                  opacity: enter,
                  child: SlideTransition(
                    position: enter.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.032),
                        end: Offset.zero,
                      ),
                    ),
                    child: ScaleTransition(
                      scale: enter.drive(
                        Tween<double>(begin: 0.985, end: 1.0),
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        );
}
