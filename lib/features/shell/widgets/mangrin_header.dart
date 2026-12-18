import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'brand_primitives.dart';

/// Sliver header with inverted capsule curves, animated wordmark, and sleek
/// low-opacity circular global search button.
///
/// Auto-scales to screen height and fully collapses (`minExtent = 0`) when the
/// user scrolls down through screen contents.
class MangrinSliverHeader extends StatelessWidget {
  const MangrinSliverHeader({
    super.key,
    required this.onSearchTap,
    this.primaryPrefix = 'mang',
    this.contrastSuffix = 'rin',
    this.underlineFromPrefix = 'man',
    this.wordmarkKey = const ValueKey('mangrin_wordmark'),
  });

  final VoidCallback onSearchTap;
  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final Key wordmarkKey;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final screenHeight = media.size.height;
    final screenWidth = media.size.width;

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
        primaryPrefix: primaryPrefix,
        contrastSuffix: contrastSuffix,
        underlineFromPrefix: underlineFromPrefix,
        wordmarkKey: wordmarkKey,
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
    required this.primaryPrefix,
    required this.contrastSuffix,
    required this.underlineFromPrefix,
    required this.wordmarkKey,
  });

  final double maxHeaderExtent;
  final double topInset;
  final double curveRadius;
  final double screenWidth;
  final VoidCallback onSearchTap;
  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final Key wordmarkKey;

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
            painter: InvertedCapsulePainter(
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
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: AnimatedBrandWordmark(
                              key: wordmarkKey,
                              primaryPrefix: primaryPrefix,
                              contrastSuffix: contrastSuffix,
                              underlineFromPrefix: underlineFromPrefix,
                              fontSize: (screenWidth * 0.098).clamp(34.0, 44.0),
                              primaryColor: colors.primary,
                              contrastColor: colors.onBackground,
                              underlineColor: colors.secondary,
                              fontFamily: MangrinTheme.fontFamily,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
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
        primaryPrefix != oldDelegate.primaryPrefix ||
        contrastSuffix != oldDelegate.contrastSuffix ||
        onSearchTap != oldDelegate.onSearchTap;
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
