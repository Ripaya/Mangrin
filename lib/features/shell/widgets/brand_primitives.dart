import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Paints a tertiary header/top-cap with inverted bottom-corner curves so it
/// visually capsules the content area below.
class InvertedCapsulePainter extends CustomPainter {
  const InvertedCapsulePainter({
    required this.color,
    required this.curveRadius,
  });

  final Color color;
  final double curveRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(
      math.min(curveRadius, size.height * 0.45),
      size.width * 0.5,
    );
    final bodyBottom = size.height - r;

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..quadraticBezierTo(size.width, bodyBottom, size.width - r, bodyBottom)
      ..lineTo(r, bodyBottom)
      ..quadraticBezierTo(0, bodyBottom, 0, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant InvertedCapsulePainter oldDelegate) {
    return color != oldDelegate.color || curveRadius != oldDelegate.curveRadius;
  }
}

/// Continuously squiggling thin curly underline painter.
class SquiggleWavePainter extends CustomPainter {
  const SquiggleWavePainter({
    required this.startX,
    required this.endX,
    required this.phase,
    required this.color,
    this.strokeWidth = 2.3,
    this.amplitude = 2.2,
    this.cycles = 3.2,
  });

  final double startX;
  final double endX;
  final double phase;
  final Color color;
  final double strokeWidth;
  final double amplitude;
  final double cycles;

  @override
  void paint(Canvas canvas, Size size) {
    final span = endX - startX;
    if (span <= 2) return;

    final path = Path();
    final midY = size.height * 0.5;
    final steps = math.max(24, (span / 2.5).round());

    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = startX + t * span;
      final envelope = math.sin(t * math.pi).clamp(0.35, 1.0);
      final y = midY +
          math.sin(t * cycles * 2 * math.pi - phase) * amplitude * envelope;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant SquiggleWavePainter oldDelegate) {
    return startX != oldDelegate.startX ||
        endX != oldDelegate.endX ||
        phase != oldDelegate.phase ||
        color != oldDelegate.color ||
        strokeWidth != oldDelegate.strokeWidth ||
        amplitude != oldDelegate.amplitude ||
        cycles != oldDelegate.cycles;
  }
}

/// Dynamic squiggly reading progress bar inspired by Mangrin's header wave.
///
/// Renders a crisp rounded remaining track, an animated dual-layer flowing
/// sinusoidal active segment (with soft glow + amplitude damping at ends), and
/// a sleek pill thumb dot at the live progress position. Automatically pauses
/// motion when settled at `0%` / `100%` or when animations are disabled.
class MangrinSquiggleProgressBar extends StatefulWidget {
  const MangrinSquiggleProgressBar({
    super.key,
    required this.value,
    this.activeColor,
    this.trackColor,
    this.height = 14.0,
    this.strokeWidth = 3.2,
    this.amplitude = 2.6,
    this.showHeadDot = true,
  });

  final double value;
  final Color? activeColor;
  final Color? trackColor;
  final double height;
  final double strokeWidth;
  final double amplitude;
  final bool showHeadDot;

  @override
  State<MangrinSquiggleProgressBar> createState() =>
      _MangrinSquiggleProgressBarState();
}

class _MangrinSquiggleProgressBarState extends State<MangrinSquiggleProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  void _syncWaveAnimation() {
    if (!mounted) return;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final v = widget.value.clamp(0.0, 1.0);
    final shouldWave = !disableAnim && v > 0.01 && v < 0.999;
    if (shouldWave && !_waveCtrl.isAnimating) {
      _waveCtrl.repeat();
    } else if (!shouldWave && _waveCtrl.isAnimating) {
      _waveCtrl.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncWaveAnimation();
  }

  @override
  void didUpdateWidget(covariant MangrinSquiggleProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _syncWaveAnimation();
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final track = widget.trackColor ?? scheme.surfaceContainerHighest;
    final target = widget.value.clamp(0.0, 1.0);

    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: target),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          builder: (context, progress, _) => AnimatedBuilder(
            animation: _waveCtrl,
            builder: (context, _) => CustomPaint(
              painter: _SquiggleProgressPainter(
                progress: progress,
                phase: _waveCtrl.value * 2 * math.pi,
                activeColor: active,
                trackColor: track,
                strokeWidth: widget.strokeWidth,
                amplitude: widget.amplitude,
                showHeadDot: widget.showHeadDot,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SquiggleProgressPainter extends CustomPainter {
  const _SquiggleProgressPainter({
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
    required this.amplitude,
    required this.showHeadDot,
  });

  final double progress;
  final double phase;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;
  final double amplitude;
  final bool showHeadDot;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.5;
    final pad = showHeadDot ? strokeWidth * 1.45 : strokeWidth * 0.6;
    final usableW = math.max(0.0, size.width - pad * 2);
    final headX = pad + usableW * progress.clamp(0.0, 1.0);

    // 1. Remaining flat capsule track
    if (headX < size.width - pad || progress <= 0.001) {
      canvas.drawLine(
        Offset(progress <= 0.001 ? pad : headX, midY),
        Offset(size.width - pad, midY),
        Paint()
          ..color = trackColor
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }

    // 2. Active squiggly wave segment (damped gently near 0% and 100%)
    final span = headX - pad;
    if (span > 2) {
      final path = Path();
      final steps = math.max(20, (span / 2.2).round());
      final endFade = ((1.0 - progress) / 0.04).clamp(0.0, 1.0);
      final waveLength = 22.0;
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = pad + t * span;
        final edgeEnv = math.sin(t * math.pi).clamp(0.18, 1.0);
        final y =
            midY +
            math.sin((x / waveLength) * 2 * math.pi - phase) *
                amplitude *
                edgeEnv *
                endFade;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      // Subtle ambient glow stroke
      canvas.drawPath(
        path,
        Paint()
          ..color = activeColor.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 3.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 3. Crisp rounded progress head dot
    if (showHeadDot && progress > 0.005) {
      canvas.drawCircle(
        Offset(headX, midY),
        strokeWidth * 1.15,
        Paint()..color = activeColor,
      );
      canvas.drawCircle(
        Offset(headX, midY),
        strokeWidth * 0.45,
        Paint()
          ..color = activeColor.computeLuminance() > 0.45
              ? const Color(0xFF141508)
              : Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SquiggleProgressPainter old) {
    return old.progress != progress ||
        old.phase != phase ||
        old.activeColor != activeColor ||
        old.trackColor != trackColor ||
        old.strokeWidth != strokeWidth ||
        old.amplitude != amplitude ||
        old.showHeadDot != showHeadDot;
  }
}

/// Reusable animated squiggling wordmark supporting "mangrin" and "Rankings".
class AnimatedBrandWordmark extends StatefulWidget {
  const AnimatedBrandWordmark({
    super.key,
    required this.primaryPrefix,
    required this.contrastSuffix,
    required this.underlineFromPrefix,
    required this.fontSize,
    required this.primaryColor,
    required this.contrastColor,
    required this.underlineColor,
    required this.fontFamily,
  });

  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final double fontSize;
  final Color primaryColor;
  final Color contrastColor;
  final Color underlineColor;
  final String fontFamily;

  @override
  State<AnimatedBrandWordmark> createState() => _AnimatedBrandWordmarkState();
}

class _AnimatedBrandWordmarkState extends State<AnimatedBrandWordmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double? _cachedPrefixWidth;
  double? _cachedFullWidth;
  String? _cachedKey;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    if (disableAnim && _controller.isAnimating) {
      _controller.stop();
    } else if (!disableAnim && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _ensureMeasured(
    TextStyle baseStyle,
    String fullWord,
    TextScaler textScaler,
  ) {
    final scaleKey = textScaler.scale(widget.fontSize).toStringAsFixed(2);
    final key =
        '${widget.underlineFromPrefix}|$fullWord|${widget.fontSize}|$scaleKey|${widget.fontFamily}';
    if (_cachedKey == key &&
        _cachedPrefixWidth != null &&
        _cachedFullWidth != null) {
      return;
    }
    final prefixPainter = TextPainter(
      text: TextSpan(text: widget.underlineFromPrefix, style: baseStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    _cachedPrefixWidth = prefixPainter.width;
    prefixPainter.dispose();

    final fullPainter = TextPainter(
      text: TextSpan(text: fullWord, style: baseStyle),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    _cachedFullWidth = fullPainter.width;
    fullPainter.dispose();

    _cachedKey = key;
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontFamily: widget.fontFamily,
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.1,
      height: 1.05,
    );

    final fullWord = '${widget.primaryPrefix}${widget.contrastSuffix}';
    final textScaler = MediaQuery.textScalerOf(context);
    _ensureMeasured(baseStyle, fullWord, textScaler);
    final prefixWidth = _cachedPrefixWidth!;
    final fullWidth = _cachedFullWidth!;

    return Semantics(
      label: fullWord,
      header: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            textScaler: textScaler,
            text: TextSpan(
              style: baseStyle,
              children: [
                TextSpan(
                  text: widget.primaryPrefix,
                  style: TextStyle(color: widget.primaryColor),
                ),
                TextSpan(
                  text: widget.contrastSuffix,
                  style: TextStyle(color: widget.contrastColor),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  size: Size(fullWidth, 7),
                  painter: SquiggleWavePainter(
                    startX: prefixWidth,
                    endX: fullWidth,
                    phase: _controller.value * 2 * math.pi,
                    color: widget.underlineColor,
                    amplitude: 2.0,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
