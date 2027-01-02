import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/shell/widgets/mangrin_motion.dart';
import '../theme/mangrin_theme.dart';

/// Semantic visual tone for Mangrin's floating editorial toast & snackbar.
enum MangrinToastTone { info, success, warning, error }

class _ToastPayload {
  _ToastPayload({
    required this.id,
    required this.message,
    required this.duration,
    required this.tone,
    this.title,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String? title;
  final String message;
  final Duration duration;
  final MangrinToastTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
}

int _toastSeq = 0;
OverlayState? _hostOverlay;
OverlayEntry? _hostEntry;
final ValueNotifier<_ToastPayload?> _activePayload =
    ValueNotifier<_ToastPayload?>(null);

/// Shows a crisp, theme-native editorial toast notification floating neatly
/// below the top safe area:
/// - **Matches light and dark themes** (`surfaceElevated` / `#FFFFFF` in light,
///   warm charcoal `#1B1B18` in dark) with a subtle hairline border instead of
///   a harsh hardcoded black slab.
/// - **Single persistent overlay host** smoothly morphs width and content on
///   rapid updates without flickering, jumping, or stacking.
/// - **Soft tonal icon badge**, **optional title & action pill**, and a sleek
///   **2px bottom countdown bar** that visibly pauses while held.
/// - **Smooth drag gesture**: flick up or swipe sideways to dismiss with
///   rubber-banding and spring return.
void showMangrinSnackBar(
  BuildContext context,
  String message, {
  String? title,
  Duration? duration,
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  MangrinToastTone? tone,
  double? bottomOffset,
}) {
  final cleanMessage = message.trim();
  if (cleanMessage.isEmpty) return;

  final resolvedTone =
      tone ?? (isError ? MangrinToastTone.error : MangrinToastTone.info);
  final effectiveDuration = duration ??
      _computeReadableDuration(
        cleanMessage,
        title: title,
        tone: resolvedTone,
        hasAction: actionLabel != null && onAction != null,
      );

  if (resolvedTone == MangrinToastTone.error ||
      resolvedTone == MangrinToastTone.warning) {
    HapticFeedback.mediumImpact();
  } else {
    HapticFeedback.lightImpact();
  }

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    _showFallbackSnackBar(
      context,
      cleanMessage,
      title: title,
      duration: effectiveDuration,
      actionLabel: actionLabel,
      onAction: onAction,
      tone: resolvedTone,
      bottomOffset: bottomOffset,
    );
    return;
  }

  _ensureHostMounted(overlay);
  _activePayload.value = _ToastPayload(
    id: ++_toastSeq,
    title: title?.trim().isNotEmpty == true ? title!.trim() : null,
    message: cleanMessage,
    duration: effectiveDuration,
    tone: resolvedTone,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Immediately clears any active toast or queued snackbar safely.
void clearMangrinSnackBars(BuildContext context) {
  _activePayload.value = null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
}

void _ensureHostMounted(OverlayState overlay) {
  if (identical(_hostOverlay, overlay) &&
      _hostEntry != null &&
      _hostEntry!.mounted) {
    return;
  }
  final previous = _hostEntry;
  _hostEntry = null;
  _hostOverlay = overlay;
  try {
    if (previous != null && previous.mounted) previous.remove();
  } catch (_) {}

  final entry = OverlayEntry(
    builder: (_) => const _MangrinToastHost(),
  );
  _hostEntry = entry;
  overlay.insert(entry);
}

Duration _computeReadableDuration(
  String message, {
  String? title,
  required MangrinToastTone tone,
  required bool hasAction,
}) {
  final charCount = message.length + (title?.length ?? 0);
  if (hasAction) return const Duration(milliseconds: 5200);
  if (tone == MangrinToastTone.error) {
    return Duration(milliseconds: 3600 + (charCount * 22).clamp(0, 2600));
  }
  if (tone == MangrinToastTone.warning) {
    return Duration(milliseconds: 3200 + (charCount * 20).clamp(0, 2200));
  }
  return Duration(milliseconds: 2400 + (charCount * 16).clamp(0, 1600));
}

({
  Color accent,
  Color badgeBg,
  Color badgeFg,
  Color surface,
  Color border,
  Color fg,
  Color muted,
  Color actionBg,
  Color actionFg,
  IconData icon,
}) _resolveToastPalette(
  MangrinColors colors,
  bool isDark,
  MangrinToastTone tone,
) {
  final surface = isDark ? const Color(0xFF1C1C19) : const Color(0xFFFFFFFF);
  final fg = isDark ? const Color(0xFFF6F5F1) : const Color(0xFF141412);
  final muted = isDark ? const Color(0xFFB3AEA5) : const Color(0xFF5D5952);
  final subtleBorder = isDark
      ? Colors.white.withValues(alpha: 0.10)
      : colors.borderSubtle.withValues(alpha: 0.72);

  return switch (tone) {
    MangrinToastTone.error => (
        accent: colors.primary,
        badgeBg: colors.primaryTint,
        badgeFg: colors.primaryInk,
        surface: surface,
        border: colors.primary.withValues(alpha: isDark ? 0.38 : 0.28),
        fg: fg,
        muted: muted,
        actionBg: colors.primary,
        actionFg: colors.onPrimary,
        icon: Icons.error_outline_rounded,
      ),
    MangrinToastTone.warning => (
        accent: const Color(0xFFD97706),
        badgeBg: isDark ? const Color(0xFF362811) : const Color(0xFFFEF3C7),
        badgeFg: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
        surface: surface,
        border: const Color(0xFFD97706).withValues(alpha: isDark ? 0.36 : 0.26),
        fg: fg,
        muted: muted,
        actionBg: isDark ? const Color(0xFF362811) : const Color(0xFFFEF3C7),
        actionFg: isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
        icon: Icons.warning_amber_rounded,
      ),
    MangrinToastTone.success => (
        accent: isDark ? colors.secondary : colors.secondaryInk,
        badgeBg: colors.secondaryTint,
        badgeFg: colors.secondaryInk,
        surface: surface,
        border: subtleBorder,
        fg: fg,
        muted: muted,
        actionBg: colors.secondaryTint,
        actionFg: colors.secondaryInk,
        icon: Icons.check_rounded,
      ),
    MangrinToastTone.info => (
        accent: colors.onBackground.withValues(alpha: isDark ? 0.72 : 0.60),
        badgeBg: colors.surfaceControl,
        badgeFg: colors.onBackground,
        surface: surface,
        border: subtleBorder,
        fg: fg,
        muted: muted,
        actionBg: colors.surfaceControl,
        actionFg: colors.onBackground,
        icon: Icons.info_outline_rounded,
      ),
  };
}

void _showFallbackSnackBar(
  BuildContext context,
  String message, {
  String? title,
  required Duration duration,
  String? actionLabel,
  VoidCallback? onAction,
  required MangrinToastTone tone,
  double? bottomOffset,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final colors = MangrinColors.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final p = _resolveToastPalette(colors, isDark, tone);

  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottomOffset ?? 16.0),
      padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.border, width: 1),
      ),
      backgroundColor: p.surface,
      duration: duration,
      content: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: p.badgeBg,
              shape: BoxShape.circle,
            ),
            child: Icon(p.icon, size: 16, color: p.badgeFg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title.trim().isNotEmpty)
                  Text(
                    title.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: p.muted,
                    ),
                  ),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.fg,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: p.actionFg,
              backgroundColor: p.actionBg,
              onPressed: onAction,
            )
          : null,
    ),
  );
}

class _MangrinToastHost extends StatefulWidget {
  const _MangrinToastHost();

  @override
  State<_MangrinToastHost> createState() => _MangrinToastHostState();
}

class _MangrinToastHostState extends State<_MangrinToastHost>
    with TickerProviderStateMixin {
  late final AnimationController _visibilityCtrl;
  late final AnimationController _timerCtrl;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  late final Animation<Offset> _slide;

  _ToastPayload? _current;
  Offset _drag = Offset.zero;
  bool _holding = false;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    _visibilityCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 190),
    );
    _opacity = CurvedAnimation(
      parent: _visibilityCtrl,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOutCubic),
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 0.93, end: 1.0).animate(
      CurvedAnimation(
        parent: _visibilityCtrl,
        curve: MangrinCurves.spring,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.38),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _visibilityCtrl,
        curve: MangrinCurves.expressive,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    _timerCtrl = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _dismissCurrent();
        }
      });

    _activePayload.addListener(_onPayloadChanged);
    if (_activePayload.value != null) {
      _present(_activePayload.value!);
    }
  }

  @override
  void dispose() {
    _activePayload.removeListener(_onPayloadChanged);
    _timerCtrl.dispose();
    _visibilityCtrl.dispose();
    super.dispose();
  }

  void _onPayloadChanged() {
    if (!mounted) return;
    final next = _activePayload.value;
    if (next == null) {
      _dismissCurrent();
      return;
    }
    _present(next);
  }

  void _present(_ToastPayload payload) {
    final wasVisible = _current != null && !_exiting;
    setState(() {
      _current = payload;
      _drag = Offset.zero;
      _holding = false;
      _exiting = false;
    });

    _timerCtrl
      ..stop()
      ..duration = payload.duration
      ..value = 0.0
      ..forward();

    if (!wasVisible) {
      _visibilityCtrl.forward(from: 0.0);
    } else if (_visibilityCtrl.status != AnimationStatus.completed) {
      _visibilityCtrl.forward();
    }
  }

  void _dismissCurrent() {
    if (_current == null || _exiting) return;
    _exiting = true;
    _timerCtrl.stop();
    final dismissedId = _current!.id;
    _visibilityCtrl.reverse().whenComplete(() {
      if (!mounted) return;
      if (_current?.id == dismissedId) {
        setState(() {
          _current = null;
          _drag = Offset.zero;
          _exiting = false;
        });
        if (_activePayload.value?.id == dismissedId) {
          _activePayload.value = null;
        }
      }
    });
  }

  void _onPanStart(DragStartDetails _) {
    if (_current == null || _exiting) return;
    _holding = true;
    _timerCtrl.stop();
    setState(() {});
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_current == null || _exiting) return;
    final nextX = (_drag.dx + details.delta.dx).clamp(-240.0, 240.0);
    final rawY = _drag.dy + details.delta.dy;
    final nextY =
        rawY < 0 ? rawY.clamp(-96.0, 0.0) : (rawY * 0.22).clamp(0.0, 18.0);
    setState(() => _drag = Offset(nextX, nextY));
  }

  void _onPanEnd(DragEndDetails details) {
    if (_current == null || _exiting) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    final vy = details.velocity.pixelsPerSecond.dy;
    final shouldDismiss = _drag.dy < -24 ||
        vy < -280 ||
        _drag.dx.abs() > 78 ||
        vx.abs() > 480;
    if (shouldDismiss) {
      _dismissCurrent();
      return;
    }
    _holding = false;
    setState(() => _drag = Offset.zero);
    if (_timerCtrl.value < 1.0) _timerCtrl.forward();
  }

  void _onHoldStart(LongPressStartDetails _) {
    if (_current == null || _exiting) return;
    _holding = true;
    _timerCtrl.stop();
    setState(() {});
  }

  void _onHoldEnd(LongPressEndDetails _) {
    if (_current == null || _exiting) return;
    _holding = false;
    setState(() {});
    if (_timerCtrl.value < 1.0) _timerCtrl.forward();
  }

  @override
  Widget build(BuildContext context) {
    final payload = _current;
    if (payload == null) return const SizedBox.shrink();

    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPad = MediaQuery.paddingOf(context).top;
    final p = _resolveToastPalette(colors, isDark, payload.tone);
    final hasAction =
        payload.actionLabel != null && payload.onAction != null;
    final swipeFade =
        (1.0 - (_drag.dx.abs() / 230.0) - ((-_drag.dy).clamp(0.0, 96.0) / 140.0))
            .clamp(0.35, 1.0);

    return Positioned(
      top: topPad + 10,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: _exiting,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Material(
              type: MaterialType.transparency,
              child: SlideTransition(
                position: _slide,
                child: ScaleTransition(
                  scale: _scale,
                  alignment: Alignment.topCenter,
                  child: FadeTransition(
                    opacity: _opacity,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _dismissCurrent,
                      onLongPressStart: _onHoldStart,
                      onLongPressEnd: _onHoldEnd,
                      onPanStart: _onPanStart,
                      onPanUpdate: _onPanUpdate,
                      onPanEnd: _onPanEnd,
                      child: AnimatedContainer(
                        duration: _drag == Offset.zero
                            ? const Duration(milliseconds: 220)
                            : Duration.zero,
                        curve: MangrinCurves.spring,
                        transform:
                            Matrix4.translationValues(_drag.dx, _drag.dy, 0),
                        child: Opacity(
                          opacity: swipeFade,
                          child: AnimatedScale(
                            scale: _holding ? 1.015 : 1.0,
                            duration: const Duration(milliseconds: 140),
                            curve: MangrinCurves.spring,
                            child: Semantics(
                              liveRegion: true,
                              label: payload.title != null
                                  ? '${payload.title}: ${payload.message}'
                                  : payload.message,
                              child: Container(
                                key: const ValueKey('mangrin_active_top_toast'),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: p.border, width: 1),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.30 : 0.08,
                                      ),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedSize(
                                      duration: const Duration(milliseconds: 220),
                                      curve: MangrinCurves.expressive,
                                      alignment: Alignment.center,
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          12,
                                          11,
                                          hasAction ? 10 : 12,
                                          10,
                                        ),
                                        child: AnimatedSwitcher(
                                          duration:
                                              const Duration(milliseconds: 180),
                                          switchInCurve:
                                              MangrinCurves.expressive,
                                          switchOutCurve: Curves.easeInCubic,
                                          transitionBuilder: (child, anim) =>
                                              FadeTransition(
                                            opacity: anim,
                                            child: SlideTransition(
                                              position: Tween<Offset>(
                                                begin: const Offset(0, 0.14),
                                                end: Offset.zero,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          ),
                                          child: Row(
                                            key: ValueKey(payload.id),
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 30,
                                                height: 30,
                                                decoration: BoxDecoration(
                                                  color: p.badgeBg,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  p.icon,
                                                  size: 16,
                                                  color: p.badgeFg,
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Flexible(
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (payload.title !=
                                                        null) ...[
                                                      Text(
                                                        payload.title!,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: p.muted,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 1),
                                                    ],
                                                    Text(
                                                      payload.message,
                                                      maxLines: 3,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        height: 1.24,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: p.fg,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (hasAction) ...[
                                                const SizedBox(width: 10),
                                                Material(
                                                  color: p.actionBg,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    999,
                                                  ),
                                                  clipBehavior: Clip.antiAlias,
                                                  child: InkWell(
                                                    onTap: () {
                                                      final cb =
                                                          payload.onAction;
                                                      _dismissCurrent();
                                                      try {
                                                        cb?.call();
                                                      } catch (_) {}
                                                    },
                                                    child: Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 12,
                                                        vertical: 6.5,
                                                      ),
                                                      child: Text(
                                                        payload.actionLabel!,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: p.actionFg,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ] else ...[
                                                const SizedBox(width: 6),
                                                Icon(
                                                  Icons.close_rounded,
                                                  size: 15,
                                                  color: p.muted.withValues(
                                                    alpha: 0.65,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Sleek 2px bottom countdown sweep (pauses visibly when held)
                                    AnimatedBuilder(
                                      animation: _timerCtrl,
                                      builder: (context, _) {
                                        final remaining =
                                            (1.0 - _timerCtrl.value)
                                                .clamp(0.0, 1.0);
                                        return SizedBox(
                                          height: 2.2,
                                          width: double.infinity,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: FractionallySizedBox(
                                              widthFactor: remaining,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: _holding
                                                      ? p.accent.withValues(
                                                          alpha: 0.45,
                                                        )
                                                      : p.accent,
                                                ),
                                                child: const SizedBox.expand(),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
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
            ),
          ),
        ),
      ),
    );
  }
}
