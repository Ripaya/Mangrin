import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/shell/widgets/mangrin_motion.dart';
import '../theme/mangrin_theme.dart';

/// Semantic visual tone for Mangrin's floating capsule toast.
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

/// Shows a sleek, high-contrast editorial floating capsule toast anchored
/// below the top safe area:
/// - **Single persistent overlay host** smoothly morphs between rapid updates
///   without flickering, jumping, or stacking.
/// - **Solid crisp capsule** with zero `BackdropFilter` jank over scroll views.
/// - **Circular countdown ring** wrapping the status icon badge (pauses cleanly
///   while held).
/// - **Unified pan gesture** supporting flick-up or horizontal swipe dismissal
///   with rubber-banding and zero `Dismissible` arena conflicts.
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

  final resolvedTone = tone ??
      (isError ? MangrinToastTone.error : MangrinToastTone.info);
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
      duration: effectiveDuration,
      actionLabel: actionLabel,
      onAction: onAction,
      isError: resolvedTone == MangrinToastTone.error,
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
  if (hasAction) return const Duration(milliseconds: 5000);
  if (tone == MangrinToastTone.error) {
    return Duration(milliseconds: 3600 + (charCount * 22).clamp(0, 2400));
  }
  if (tone == MangrinToastTone.warning) {
    return Duration(milliseconds: 3100 + (charCount * 20).clamp(0, 2000));
  }
  return Duration(milliseconds: 2200 + (charCount * 16).clamp(0, 1600));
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
  final colors = MangrinColors.of(context);
  final bg = isError ? colors.primary : const Color(0xFF18181B);
  const fg = Color(0xFFF9FAFB);

  messenger
    ..removeCurrentSnackBar()
    ..clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottomOffset ?? 16.0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: bg,
      duration: duration,
      content: Text(
        message,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: colors.secondary,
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
  late final AnimationController _accentCtrl;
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
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 190),
    );
    _opacity = CurvedAnimation(
      parent: _visibilityCtrl,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOutCubic),
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(
        parent: _visibilityCtrl,
        curve: MangrinCurves.spring,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.45),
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

    _accentCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    _activePayload.addListener(_onPayloadChanged);
    if (_activePayload.value != null) {
      _present(_activePayload.value!);
    }
  }

  @override
  void dispose() {
    _activePayload.removeListener(_onPayloadChanged);
    _timerCtrl.dispose();
    _accentCtrl.dispose();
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

    _accentCtrl
      ..stop()
      ..value = 0.0
      ..forward();

    if (wasVisible) {
      // Smoothly replay only the subtle bounce without dropping out.
      _visibilityCtrl.value = 0.72;
      _visibilityCtrl.forward();
    } else {
      _visibilityCtrl.forward(from: 0.0);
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
    final nextX = (_drag.dx + details.delta.dx).clamp(-220.0, 220.0);
    final rawY = _drag.dy + details.delta.dy;
    // Allow natural flick-up; rubber-band downward pulls.
    final nextY = rawY < 0 ? rawY.clamp(-90.0, 0.0) : (rawY * 0.25).clamp(0.0, 20.0);
    setState(() => _drag = Offset(nextX, nextY));
  }

  void _onPanEnd(DragEndDetails details) {
    if (_current == null || _exiting) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    final vy = details.velocity.pixelsPerSecond.dy;
    final shouldDismiss = _drag.dy < -28 ||
        vy < -320 ||
        _drag.dx.abs() > 84 ||
        vx.abs() > 520;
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

    final ({Color accent, Color surface, Color fg, Color muted, IconData icon})
        palette = switch (payload.tone) {
      MangrinToastTone.error => (
          accent: colors.primary,
          surface: isDark ? const Color(0xFF231618) : const Color(0xFF221416),
          fg: const Color(0xFFFDF2F2),
          muted: const Color(0xFFFCA5A5),
          icon: Icons.error_outline_rounded,
        ),
      MangrinToastTone.warning => (
          accent: const Color(0xFFF59E0B),
          surface: isDark ? const Color(0xFF231E14) : const Color(0xFF1F1B14),
          fg: const Color(0xFFFEFCE8),
          muted: const Color(0xFFFCD34D),
          icon: Icons.warning_amber_rounded,
        ),
      MangrinToastTone.success => (
          accent: colors.secondary,
          surface: isDark ? const Color(0xFF1A1E15) : const Color(0xFF181C14),
          fg: const Color(0xFFF7FEE7),
          muted: const Color(0xFFBEF264),
          icon: Icons.check_rounded,
        ),
      MangrinToastTone.info => (
          accent: colors.secondary,
          surface: isDark ? const Color(0xFF1C1C20) : const Color(0xFF18181B),
          fg: const Color(0xFFFAFAFA),
          muted: const Color(0xFFA1A1AA),
          icon: Icons.info_outline_rounded,
        ),
    };

    final hasAction =
        payload.actionLabel != null && payload.onAction != null;
    final swipeFade =
        (1.0 - (_drag.dx.abs() / 220.0) - ((-_drag.dy).clamp(0.0, 90.0) / 140.0))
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
                            scale: _holding ? 1.018 : 1.0,
                            duration: const Duration(milliseconds: 140),
                            curve: MangrinCurves.spring,
                            child: Semantics(
                              liveRegion: true,
                              label: payload.title != null
                                  ? '${payload.title}: ${payload.message}'
                                  : payload.message,
                              child: Container(
                                key: const ValueKey('mangrin_active_top_toast'),
                                padding:
                                    const EdgeInsets.fromLTRB(10, 10, 14, 10),
                                decoration: BoxDecoration(
                                  color: palette.surface,
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: palette.accent.withValues(
                                      alpha: payload.tone ==
                                              MangrinToastTone.error
                                          ? 0.45
                                          : 0.24,
                                    ),
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.34 : 0.18,
                                      ),
                                      blurRadius: 20,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 180),
                                  switchInCurve: MangrinCurves.expressive,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: Row(
                                    key: ValueKey(payload.id),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedBuilder(
                                        animation: Listenable.merge(
                                          [_timerCtrl, _accentCtrl],
                                        ),
                                        builder: (context, _) {
                                          final t = _accentCtrl.value;
                                          final dx = payload.tone ==
                                                      MangrinToastTone.error ||
                                                  payload.tone ==
                                                      MangrinToastTone.warning
                                              ? math.sin(t * math.pi * 4) *
                                                  (1.0 - t) *
                                                  3.5
                                              : 0.0;
                                          final scale = payload.tone ==
                                                      MangrinToastTone
                                                          .success ||
                                                  payload.tone ==
                                                      MangrinToastTone.info
                                              ? (0.78 +
                                                  Curves.easeOutBack.transform(
                                                        t.clamp(0.0, 1.0),
                                                      ) *
                                                      0.22)
                                              : 1.0;
                                          return Transform.translate(
                                            offset: Offset(dx, 0),
                                            child: Transform.scale(
                                              scale: scale.clamp(0.75, 1.15),
                                              child: SizedBox(
                                                width: 34,
                                                height: 34,
                                                child: CustomPaint(
                                                  painter: _CountdownRingPainter(
                                                    progress: (1.0 -
                                                            _timerCtrl.value)
                                                        .clamp(0.0, 1.0),
                                                    color: palette.accent,
                                                    trackColor: palette.accent
                                                        .withValues(alpha: 0.16),
                                                    dimmed: _holding,
                                                  ),
                                                  child: Center(
                                                    child: Icon(
                                                      palette.icon,
                                                      size: 16,
                                                      color: palette.accent,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 11),
                                      Flexible(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (payload.title != null) ...[
                                              Text(
                                                payload.title!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.1,
                                                  color: palette.muted,
                                                ),
                                              ),
                                              const SizedBox(height: 1),
                                            ],
                                            Text(
                                              payload.message,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                height: 1.26,
                                                fontWeight: FontWeight.w700,
                                                color: palette.fg,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (hasAction) ...[
                                        const SizedBox(width: 10),
                                        Material(
                                          color: palette.accent,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            onTap: () {
                                              final cb = payload.onAction;
                                              _dismissCurrent();
                                              try {
                                                cb?.call();
                                              } catch (_) {}
                                            },
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 6.5,
                                              ),
                                              child: Text(
                                                payload.actionLabel!,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: payload.tone ==
                                                          MangrinToastTone.error
                                                      ? Colors.white
                                                      : const Color(0xFF111310),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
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
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.dimmed,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final bool dimmed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 3) / 2;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = dimmed ? color.withValues(alpha: 0.45) : color;
    final sweep = (math.pi * 2) * progress;
    if (sweep > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.dimmed != dimmed;
}
