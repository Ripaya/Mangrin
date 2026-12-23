import 'package:material_ui/material_ui.dart';

/// Smooth, lively route transition used across all Mangrin screens.
class MangrinPageRoute<T> extends PageRouteBuilder<T> {
  MangrinPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 230),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = animation.drive(
              CurveTween(curve: Curves.easeOutCubic),
            );

            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: curved.drive(
                  Tween<Offset>(
                    begin: const Offset(0, 0.035),
                    end: Offset.zero,
                  ),
                ),
                child: child,
              ),
            );
          },
        );
}
