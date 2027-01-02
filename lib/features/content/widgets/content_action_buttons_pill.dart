import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../shell/widgets/mangrin_glass.dart';

/// Top-right frosted broken-pill control with **Share** (AniList card link) and
/// **Heart** (toggle AniList favourite when signed in).
class ContentShareFavouritePill extends StatelessWidget {
  const ContentShareFavouritePill({
    super.key,
    required this.isFavourite,
    required this.onShare,
    required this.onToggleFavourite,
    this.busy = false,
  });

  final bool isFavourite;
  final VoidCallback onShare;
  final VoidCallback onToggleFavourite;
  final bool busy;

  static const double _gapWidth = 4.0;
  static const double _outerRadius = MangrinSpecs.circleButtonSize / 2;
  static const double _innerRadius = 6.0;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final neutralTint = isDark ? colors.surfaceElevated : colors.background;
    final neutralAlpha = isDark ? 0.84 : 0.88;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.12),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ];

    const leftRadius = BorderRadius.horizontal(
      left: Radius.circular(_outerRadius),
      right: Radius.circular(_innerRadius),
    );
    const rightRadius = BorderRadius.horizontal(
      left: Radius.circular(_innerRadius),
      right: Radius.circular(_outerRadius),
    );

    final heartBg = isFavourite ? colors.primary : neutralTint;
    final heartAlpha = isFavourite ? 0.94 : neutralAlpha;
    final heartFg = isFavourite ? colors.onPrimary : colors.onBackground;

    return AnimatedOpacity(
      duration: MangrinSpecs.fastAnim,
      opacity: busy ? 0.72 : 1.0,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: 'Share AniList card',
            child: MangrinGlassSurface(
              borderRadius: leftRadius,
              blurSigma: 10.0,
              tintColor: neutralTint,
              tintOpacity: neutralAlpha,
              shadows: shadow,
              child: InkWell(
                key: const ValueKey('content_share_button'),
                onTap: onShare,
                borderRadius: leftRadius,
                child: SizedBox(
                  height: MangrinSpecs.circleButtonSize,
                  width: 44,
                  child: Icon(
                    Icons.share_rounded,
                    size: 18,
                    color: colors.onBackground,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: _gapWidth),
          Semantics(
            button: true,
            selected: isFavourite,
            label: isFavourite
                ? 'Remove from AniList favourites'
                : 'Add to AniList favourites',
            child: MangrinGlassSurface(
              borderRadius: rightRadius,
              blurSigma: 10.0,
              tintColor: heartBg,
              tintOpacity: heartAlpha,
              shadows: shadow,
              child: InkWell(
                key: const ValueKey('content_favourite_button'),
                onTap: busy ? null : onToggleFavourite,
                borderRadius: rightRadius,
                child: SizedBox(
                  height: MangrinSpecs.circleButtonSize,
                  width: 46,
                  child: AnimatedSwitcher(
                    duration: MangrinSpecs.fastAnim,
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: Tween<double>(begin: 0.72, end: 1.0).animate(
                        CurvedAnimation(
                          parent: anim,
                          curve: Curves.easeOutBack,
                        ),
                      ),
                      child: child,
                    ),
                    child: Icon(
                      isFavourite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      key: ValueKey('fav_icon_$isFavourite'),
                      size: 19,
                      color: heartFg,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
