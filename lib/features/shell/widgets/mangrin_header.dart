import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// Sliver header with inverted capsule curves, animated "mangrin" wordmark,
/// and sleek low-opacity circular global search button.
///
/// Auto-scales to screen height and fully collapses (`minExtent = 0`) when the
/// user scrolls down through screen contents.
class MangrinSliverHeader extends StatelessWidget {
  const MangrinSliverHeader({
    super.key,
    required this.onSearchTap,
  });

  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final screenHeight = media.size.height;
    final screenWidth = media.size.width;

    // Generous, bold editorial height that scales responsively per screen.
    final bodyHeight = (screenHeight * 0.175).clamp(124.0, 178.0);
    const curveRadius = 28.0;
    final totalMaxExtent = topInset + bodyHeight + curveRadius;

    return SliverPersistentHeader(
      floating: true,
      pinned: false,
      delegate: _MangrinHeaderDelegate(
        maxHeaderExtent: totalMaxExtent,
        topInset: topInset,
        curveRadius: curveRadius,
        screenWidth: screenWidth,
        onSearchTap: onSearchTap,
      ),
    );
  }
}

class _MangrinHeaderDelegate extends SliverPersistentHeaderDelegate {
  _MangrinHeaderDelegate({
    required this.maxHeaderExtent,
    required this.topInset,
    required this.curveRadius,
    required this.screenWidth,
    required this.onSearchTap,
  });

  final double maxHeaderExtent;
  final double topInset;
  final double curveRadius;
  final double screenWidth;
  final VoidCallback onSearchTap;

  @override
  double get minExtent => 0.0;

  @override
  double get maxExtent => maxHeaderExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final currentHeight = (maxExtent - shrinkOffset).clamp(0.0, maxExtent);
    if (currentHeight <= 0.5) {
      return const SizedBox.shrink();
    }

    final collapseProgress = (shrinkOffset / maxExtent).clamp(0.0, 1.0);
    final contentOpacity = (1.0 - collapseProgress * 1.45).clamp(0.0, 1.0);
    final colors = MangrinColors.of(context);

    return SizedBox(
      height: currentHeight,
      width: double.infinity,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: maxExtent,
          maxHeight: maxExtent,
          child: CustomPaint(
            painter: _InvertedCapsuleHeaderPainter(
              color: colors.tertiary,
              curveRadius: curveRadius,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                topInset + 14,
                22,
                curveRadius + 16,
              ),
              child: Opacity(
                opacity: contentOpacity,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _AnimatedMangrinWordmark(
                        key: const ValueKey('mangrin_wordmark'),
                        fontSize: (screenWidth * 0.098).clamp(34.0, 44.0),
                      ),
                      _SleekSearchButton(onTap: onSearchTap),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MangrinHeaderDelegate oldDelegate) {
    return maxHeaderExtent != oldDelegate.maxHeaderExtent ||
        topInset != oldDelegate.topInset ||
        screenWidth != oldDelegate.screenWidth ||
        onSearchTap != oldDelegate.onSearchTap;
  }
}

/// Paints the tertiary header with inverted bottom-corner curves so the header
/// visually capsules the screen below.
class _InvertedCapsuleHeaderPainter extends CustomPainter {
  const _InvertedCapsuleHeaderPainter({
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
  bool shouldRepaint(covariant _InvertedCapsuleHeaderPainter oldDelegate) {
    return color != oldDelegate.color || curveRadius != oldDelegate.curveRadius;
  }
}

/// Renders "mangrin" in Nunito with "mang" in primary, "rin" in contrasting
/// background color, and an animated squiggling secondary-color curly underline
/// spanning "grin" (including the shared 'g').
class _AnimatedMangrinWordmark extends StatefulWidget {
  const _AnimatedMangrinWordmark({super.key, required this.fontSize});

  final double fontSize;

  @override
  State<_AnimatedMangrinWordmark> createState() =>
      _AnimatedMangrinWordmarkState();
}

class _AnimatedMangrinWordmarkState extends State<_AnimatedMangrinWordmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final baseStyle = TextStyle(
      fontFamily: MangrinTheme.fontFamily,
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.1,
      height: 1.05,
    );

    final prefixPainter = TextPainter(
      text: TextSpan(text: 'man', style: baseStyle),
      textDirection: TextDirection.ltr,
    )..layout();

    final fullPainter = TextPainter(
      text: TextSpan(text: 'mangrin', style: baseStyle),
      textDirection: TextDirection.ltr,
    )..layout();

    final underlineStartX = prefixPainter.width;
    final underlineEndX = fullPainter.width;

    return Semantics(
      label: 'mangrin',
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
                  text: 'mang',
                  style: TextStyle(color: colors.primary),
                ),
                TextSpan(
                  text: 'rin',
                  style: TextStyle(color: colors.onBackground),
                ),
              ],
            ),
          ),
          const SizedBox(height: 1),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                size: Size(fullPainter.width, 8),
                painter: _SquiggleUnderlinePainter(
                  startX: underlineStartX,
                  endX: underlineEndX,
                  phase: _controller.value * 2 * math.pi,
                  color: colors.secondary,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SquiggleUnderlinePainter extends CustomPainter {
  const _SquiggleUnderlinePainter({
    required this.startX,
    required this.endX,
    required this.phase,
    required this.color,
  });

  final double startX;
  final double endX;
  final double phase;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final span = endX - startX;
    if (span <= 2) return;

    final path = Path();
    const amplitude = 2.2;
    const cycles = 3.2;
    final midY = size.height * 0.5;
    final steps = math.max(24, span.round());

    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = startX + t * span;
      // Taper wave slightly at both ends for sleek ink strokes.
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
        ..strokeWidth = 2.3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SquiggleUnderlinePainter oldDelegate) {
    return startX != oldDelegate.startX ||
        endX != oldDelegate.endX ||
        phase != oldDelegate.phase ||
        color != oldDelegate.color;
  }
}

class _SleekSearchButton extends StatelessWidget {
  const _SleekSearchButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Material(
      color: colors.onBackground.withValues(alpha: 0.10),
      shape: CircleBorder(
        side: BorderSide(
          color: colors.onBackground.withValues(alpha: 0.14),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            Icons.search_rounded,
            size: 25,
            color: colors.onBackground,
          ),
        ),
      ),
    );
  }
}
