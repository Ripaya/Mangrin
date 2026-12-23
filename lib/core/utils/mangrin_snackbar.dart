import 'package:material_ui/material_ui.dart';

import '../theme/mangrin_theme.dart';

/// Displays a single, clean floating snackbar that never stacks out of control
/// and safely dismisses on tap without throwing if the widget tree changes.
void showMangrinSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(milliseconds: 1800),
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  final theme = Theme.of(context);
  final colors = MangrinColors.of(context);
  final bg = isError ? theme.colorScheme.error : colors.onBackground;
  final fg = isError ? theme.colorScheme.onError : colors.background;

  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();

  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      backgroundColor: bg,
      duration: actionLabel != null
          ? const Duration(milliseconds: 2800)
          : duration,
      dismissDirection: DismissDirection.horizontal,
      content: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          try {
            messenger.hideCurrentSnackBar();
          } catch (_) {
            // Safely ignore if messenger was detached mid-animation.
          }
        },
        child: Text(
          message,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: isError ? fg : colors.secondary,
              onPressed: () {
                try {
                  onAction();
                } catch (_) {
                  // Never allow a stale snackbar callback to crash the app.
                }
              },
            )
          : null,
    ),
  );
}

/// Immediately clears any queued or visible snackbars safely.
void clearMangrinSnackBars(BuildContext context) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
}
