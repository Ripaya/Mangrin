import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/services/voting/vote_models.dart';
import '../../shell/widgets/mangrin_glass.dart';

/// Top-right broken-pill voting control matching Mangrin's borderless matte
/// frosted glass aesthetic.
///
/// Renders two distinct rounded pill-half segments separated by a narrow
/// visible gap:
/// - Left half: upvote icon + live compact net score (e.g. `12`, `1.2k`, `-3`)
/// - Right half: downvote icon
class ContentVotePill extends StatelessWidget {
  const ContentVotePill({
    super.key,
    required this.netScore,
    required this.vote,
    required this.onVoteChanged,
    this.busy = false,
  });

  final int netScore;
  final TitleVote vote;
  final ValueChanged<TitleVote> onVoteChanged;
  final bool busy;

  static const double _gapWidth = 4.0;
  static const double _outerRadius = MangrinSpecs.circleButtonSize / 2;
  static const double _innerRadius = 6.0;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final upActive = vote == TitleVote.up;
    final downActive = vote == TitleVote.down;

    final neutralTint = isDark ? colors.surfaceElevated : colors.background;
    final neutralAlpha = isDark ? 0.84 : 0.88;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.14),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ];

    final leftRadius = const BorderRadius.horizontal(
      left: Radius.circular(_outerRadius),
      right: Radius.circular(_innerRadius),
    );
    final rightRadius = const BorderRadius.horizontal(
      left: Radius.circular(_innerRadius),
      right: Radius.circular(_outerRadius),
    );

    final leftFg = upActive ? colors.onSecondary : colors.onBackground;
    final rightFg = downActive ? colors.onPrimary : colors.onBackground;
    final formattedCount = VoteTally.formatCompact(netScore);

    return AnimatedOpacity(
      duration: MangrinSpecs.fastAnim,
      opacity: busy ? 0.78 : 1.0,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            selected: upActive,
            label: upActive
                ? 'Remove upvote, score $formattedCount'
                : 'Upvote, score $formattedCount',
            child: MangrinGlassSurface(
              borderRadius: leftRadius,
              blurSigma: 10.0,
              tintColor: upActive ? colors.secondary : neutralTint,
              tintOpacity: upActive ? 0.94 : neutralAlpha,
              shadows: shadow,
              child: InkWell(
                key: const ValueKey('vote_pill_up'),
                onTap: () =>
                    onVoteChanged(upActive ? TitleVote.none : TitleVote.up),
                borderRadius: leftRadius,
                child: SizedBox(
                  height: MangrinSpecs.circleButtonSize,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          upActive
                              ? Icons.thumb_up_rounded
                              : Icons.thumb_up_outlined,
                          size: 16,
                          color: leftFg,
                        ),
                        const SizedBox(width: 5),
                        AnimatedSwitcher(
                          duration: MangrinSpecs.fastAnim,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.88, end: 1.0)
                                  .animate(anim),
                              child: child,
                            ),
                          ),
                          child: Text(
                            formattedCount,
                            key: ValueKey('vote_count_$formattedCount'),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: leftFg,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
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
          const SizedBox(width: _gapWidth),
          Semantics(
            button: true,
            selected: downActive,
            label: downActive ? 'Remove downvote' : 'Downvote',
            child: MangrinGlassSurface(
              borderRadius: rightRadius,
              blurSigma: 10.0,
              tintColor: downActive ? colors.primary : neutralTint,
              tintOpacity: downActive ? 0.94 : neutralAlpha,
              shadows: shadow,
              child: InkWell(
                key: const ValueKey('vote_pill_down'),
                onTap: () => onVoteChanged(
                  downActive ? TitleVote.none : TitleVote.down,
                ),
                borderRadius: rightRadius,
                child: SizedBox(
                  width: 38,
                  height: MangrinSpecs.circleButtonSize,
                  child: Center(
                    child: Icon(
                      downActive
                          ? Icons.thumb_down_rounded
                          : Icons.thumb_down_outlined,
                      size: 16,
                      color: rightFg,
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
