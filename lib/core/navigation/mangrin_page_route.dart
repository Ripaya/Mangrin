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

            final enter = CurvedAnimation(
              parent: animation,
              curve: MangrinCurves.expressive,
              reverseCurve: MangrinCurves.exit,
            );
            final exit = CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
            );

            return SlideTransition(
              position: exit.drive(
                Tween<Offset>(
                  begin: Offset.zero,
                  end: const Offset(0, -0.018),
                ),
              ),
              child: ScaleTransition(
                scale: exit.drive(
                  Tween<double>(begin: 1.0, end: 0.968),
                ),
                child: FadeTransition(
                  opacity: enter,
                  child: SlideTransition(
                    position: enter.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.036),
                        end: Offset.zero,
                      ),
                    ),
                    child: ScaleTransition(
                      scale: enter.drive(
                        Tween<double>(begin: 0.982, end: 1.0),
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
