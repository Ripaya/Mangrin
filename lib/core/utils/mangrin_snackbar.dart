import 'package:material_ui/material_ui.dart';

import '../../features/shell/widgets/mangrin_glass.dart';
import '../theme/mangrin_theme.dart';

_ActiveToastHandle? _activeToast;

class _ActiveToastHandle {
  _ActiveToastHandle(this.entry, this.dismiss);

  final OverlayEntry entry;
  final VoidCallback dismiss;
}

/// Displays a single predictable, frosted-glass floating **top** toast pill that:
/// - never collides with the bottom floating nav bar, reader/content pills, or keyboard,
/// - replaces any previous toast cleanly without stacking,
/// - scales its reading duration naturally for short notices, errors, and undo actions,
/// - pauses while pressed so users can read longer messages comfortably, and
/// - uses an `AnimationController` (no dangling `Timer`s) with tap/swipe dismiss.
void showMangrinSnackBar(
  BuildContext context,
  String message, {
  String? title,
  Duration? duration,
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  double? bottomOffset,
}) {
  final cleanMessage = message.trim();
  if (cleanMessage.isEmpty) return;

  final effectiveDuration = duration ??
      _computeReadableDuration(
        cleanMessage,
        title: title,
        isError: isError,
        hasAction: actionLabel != null && onAction != null,
      );

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    _showFallbackSnackBar(
      context,
      cleanMessage,
      duration: effectiveDuration,
      actionLabel: actionLabel,
      onAction: onAction,
      isError: isError,
      bottomOffset: bottomOffset,
    );
    return;
  }

  _dismissActiveToastImmediate();

  late final OverlayEntry entry;
  VoidCallback? dismissFn;

  void removeEntry() {
    if (_activeToast?.entry == entry) {
      _activeToast = null;
    }
    try {
      if (entry.mounted) entry.remove();
    } catch (_) {}
  }

  entry = OverlayEntry(
    builder: (overlayContext) => _MangrinTopToast(
      title: title,
      message: cleanMessage,
      duration: effectiveDuration,
      actionLabel: actionLabel,
      onAction: onAction,
      isError: isError,
      onDismissed: removeEntry,
      onBindDismiss: (fn) => dismissFn = fn,
    ),
  );

  _activeToast = _ActiveToastHandle(entry, () => dismissFn?.call());
  overlay.insert(entry);
}

/// Immediately clears any active toast or queued snackbar safely.
void clearMangrinSnackBars(BuildContext context) {
  _dismissActiveToastImmediate();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
}

void _dismissActiveToastImmediate() {
  final current = _activeToast;
  if (current == null) return;
  _activeToast = null;
  try {
    if (current.entry.mounted) current.entry.remove();
  } catch (_) {}
}

Duration _computeReadableDuration(
  String message, {
  String? title,
  required bool isError,
  required bool hasAction,
}) {
  final charCount = message.length + (title?.length ?? 0);
  if (hasAction) return const Duration(milliseconds: 4800);
  if (isError) {
    final extraMs = (charCount * 24).clamp(0, 2600);
    return Duration(milliseconds: 3600 + extraMs);
  }
  final extraMs = (charCount * 18).clamp(0, 1800);
  return Duration(milliseconds: 2200 + extraMs);
}

void _showFallbackSnackBar(
  BuildContext context,
  String message, {
  required Duration duration,
  String? actionLabel,
  VoidCallback? onAction,
  required bool isError,
  double? bottomOffset,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final theme = Theme.of(context);
  final colors = MangrinColors.of(context);
  final bg = isError ? theme.colorScheme.error : colors.onBackground;
  final fg = isError ? theme.colorScheme.onError : colors.background;
  final actionColor = isError ? fg : colors.secondary;

  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottomOffset ?? 16.0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      backgroundColor: bg,
      duration: duration,
      dismissDirection: DismissDirection.horizontal,
      content: Text(
        message,
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: actionColor,
              onPressed: onAction,
            )
          : null,
    ),
  );
}

class _MangrinTopToast extends StatefulWidget {
  const _MangrinTopToast({
    required this.message,
    required this.duration,
    required this.isError,
    required this.onDismissed,
    required this.onBindDismiss,
    this.title,
    this.actionLabel,
    this.onAction,
  });

  final String? title;
  final String message;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;
  final VoidCallback onDismissed;
  final ValueChanged<VoidCallback> onBindDismiss;

  @override
  State<_MangrinTopToast> createState() => _MangrinTopToastState();
}

class _MangrinTopToastState extends State<_MangrinTopToast>
    with TickerProviderStateMixin {
  late final AnimationController _slideCtrl;
  late final AnimationController _holdCtrl;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _dismissing = false;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _opacity = CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutCubic));

    _holdCtrl = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _dismiss();
        }
      });

    widget.onBindDismiss(_dismiss);
    _slideCtrl.forward();
    _holdCtrl.forward();
  }

  @override
  void dispose() {
    _holdCtrl.dispose();
    _slideCtrl.dispose();
    super.dispose();
  }

  void _pauseHold() {
    if (_dismissing || _holding) return;
    _holding = true;
    _holdCtrl.stop();
  }

  void _resumeHold() {
    if (_dismissing || !_holding) return;
    _holding = false;
    if (_holdCtrl.value < 1.0) {
      _holdCtrl.forward();
    }
  }

  void _dismiss() {
    if (_dismissing) return;
    _dismissing = true;
    _holdCtrl.stop();
    if (!mounted) {
      widget.onDismissed();
      return;
    }
    _slideCtrl.reverse().whenComplete(() {
      widget.onDismissed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.paddingOf(context).top;

    final hasAction = widget.actionLabel != null && widget.onAction != null;
    final iconData = widget.isError
        ? Icons.error_outline_rounded
        : (hasAction ? Icons.info_outline_rounded : Icons.check_circle_rounded);
    final iconBg = widget.isError
        ? colors.primary.withValues(alpha: isDark ? 0.28 : 0.14)
        : colors.secondary.withValues(alpha: isDark ? 0.24 : 0.28);
    final iconFg = widget.isError ? colors.primaryInk : colors.secondaryInk;
    final tint = widget.isError
        ? Color.lerp(colors.surfaceElevated, colors.primaryTint, 0.45)!
        : colors.surfaceElevated;
    final textColor = colors.onBackground;

    return Positioned(
      top: topPad + 12,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            type: MaterialType.transparency,
            child: SlideTransition(
              position: _slide,
              child: FadeTransition(
                opacity: _opacity,
                child: Dismissible(
                  key: const ValueKey('mangrin_active_top_toast'),
                  direction: DismissDirection.horizontal,
                  onDismissed: (_) => widget.onDismissed(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _dismiss,
                    onLongPressStart: (_) => _pauseHold(),
                    onLongPressEnd: (_) => _resumeHold(),
                    onVerticalDragEnd: (details) {
                      if ((details.primaryVelocity ?? 0) < -120) {
                        _dismiss();
                      }
                    },
                    child: Semantics(
                      liveRegion: true,
                      label: widget.title != null
                          ? '${widget.title}: ${widget.message}'
                          : widget.message,
                      child: MangrinGlassSurface(
                        borderRadius: BorderRadius.circular(20),
                        blurSigma: 14,
                        tintColor: tint,
                        tintOpacity: isDark ? 0.90 : 0.94,
                        shadows: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.42 : 0.14,
                            ),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                12,
                                11,
                                12,
                                11,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: iconBg,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      iconData,
                                      size: 17,
                                      color: iconFg,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (widget.title != null &&
                                            widget.title!.trim().isNotEmpty) ...[
                                          Text(
                                            widget.title!.trim(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: widget.isError
                                                  ? colors.primaryInk
                                                  : colors.mutedInk,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                        ],
                                        Text(
                                          widget.message,
                                          maxLines: 4,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            height: 1.3,
                                            fontWeight: FontWeight.w700,
                                            color: textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (hasAction) ...[
                                    const SizedBox(width: 8),
                                    Material(
                                      color: widget.isError
                                          ? colors.primary
                                          : colors.secondary,
                                      borderRadius: BorderRadius.circular(999),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: () {
                                          final cb = widget.onAction;
                                          _dismiss();
                                          try {
                                            cb?.call();
                                          } catch (_) {}
                                        },
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          child: Text(
                                            widget.actionLabel!,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: widget.isError
                                                  ? colors.onPrimary
                                                  : colors.onSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            // Subtle auto-dismiss progress hairline so timing feels predictable.
                            AnimatedBuilder(
                              animation: _holdCtrl,
                              builder: (context, _) => Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: (1.0 - _holdCtrl.value)
                                      .clamp(0.0, 1.0),
                                  child: Container(
                                    height: 2,
                                    color: (widget.isError
                                            ? colors.primary
                                            : colors.secondary)
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
