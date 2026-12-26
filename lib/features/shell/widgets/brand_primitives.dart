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
    final r = math.min(curveRadius, size.height * 0.45);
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

  void _ensureMeasured(TextStyle baseStyle, String fullWord) {
    final key =
        '${widget.underlineFromPrefix}|$fullWord|${widget.fontSize}|${widget.fontFamily}';
    if (_cachedKey == key &&
        _cachedPrefixWidth != null &&
        _cachedFullWidth != null) {
      return;
    }
    final prefixPainter = TextPainter(
      text: TextSpan(text: widget.underlineFromPrefix, style: baseStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    _cachedPrefixWidth = prefixPainter.width;
    prefixPainter.dispose();

    final fullPainter = TextPainter(
      text: TextSpan(text: fullWord, style: baseStyle),
      textDirection: TextDirection.ltr,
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
    _ensureMeasured(baseStyle, fullWord);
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
          const SizedBox(height: 1),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  size: Size(fullWidth, 8),
                  painter: SquiggleWavePainter(
                    startX: prefixWidth,
                    endX: fullWidth,
                    phase: _controller.value * 2 * math.pi,
                    color: widget.underlineColor,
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
