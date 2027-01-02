import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../shell/widgets/mangrin_glass.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/mangrin_motion.dart';
import 'story_viewer_screen.dart';

/// Horizontal Instagram-story-style squircle strip for tracked Stack updates & news.
class StoryUpdatesStrip extends StatelessWidget {
  const StoryUpdatesStrip({
    super.key,
    required this.bundles,
    required this.hasStackContent,
    this.prefs,
  });

  final List<StoryBundle> bundles;
  final bool hasStackContent;
  final AppPreferencesRepository? prefs;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Text(
                'Updates & News',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              if (bundles.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceControl,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${bundles.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: colors.mutedInk,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (!hasStackContent)
          _StoryEmptyPrompt(
            message: 'You have nothing in your stack',
            colors: colors,
          )
        else if (bundles.isEmpty)
          _StoryEmptyPrompt(
            message: 'No new Updates or News to check',
            colors: colors,
          )
        else
          SizedBox(
            height: (104 * MediaQuery.textScalerOf(context).scale(1.0))
                    .clamp(104.0, 140.0) +
                6,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
              itemCount: bundles.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final bundle = bundles[index];
                final media = bundle.entry.media;
                final hasNews = bundle.panels.any((p) => p.isNews);
                final allSeen = prefs?.isStoryBundleSeen(
                      media.id,
                      bundle.panels.map((p) => p.signature),
                    ) ??
                    false;

                return MangrinPressScale(
                  pressedScale: 0.92,
                  child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => StoryViewerScreen.open(
                    context,
                    bundles: bundles,
                    initialIndex: index,
                    prefs: prefs,
                  ),
                  child: SizedBox(
                    width: 74,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedScale(
                          scale: allSeen ? 0.94 : 1.0,
                          duration: MangrinSpecs.fastAnim,
                          curve: Curves.easeOutCubic,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 70,
                                height: 70,
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: allSeen
                                        ? [
                                            colors.tertiary
                                                .withValues(alpha: 0.45),
                                            colors.tertiary
                                                .withValues(alpha: 0.25),
                                          ]
                                        : hasNews
                                            ? [colors.primary, colors.secondary]
                                            : [colors.primary, colors.tertiary],
                                  ),
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: colors.background,
                                    borderRadius: BorderRadius.circular(19),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(17),
                                    child: ColorFiltered(
                                      colorFilter: allSeen
                                          ? const ColorFilter.matrix(<double>[
                                              0.2126, 0.7152, 0.0722, 0, 0,
                                              0.2126, 0.7152, 0.0722, 0, 0,
                                              0.2126, 0.7152, 0.0722, 0, 0,
                                              0, 0, 0, 0.72, 0,
                                            ])
                                          : const ColorFilter.mode(
                                              Colors.transparent,
                                              BlendMode.dst,
                                            ),
                                      child: media.coverUrl != null &&
                                              media.coverUrl!.isNotEmpty
                                          ? MangrinNetworkImage(
                                              url: media.coverUrl,
                                              fit: BoxFit.cover,
                                              cacheWidth: 210,
                                              fallbackColor:
                                                  colors.surfaceElevated,
                                            )
                                          : Container(
                                              color: colors.surfaceElevated,
                                              alignment: Alignment.center,
                                              child: Text(
                                                media.title.isNotEmpty
                                                    ? media.title.characters
                                                        .first
                                                        .toUpperCase()
                                                    : 'M',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.onBackground,
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                              if (!allSeen)
                                Positioned(
                                  top: -2,
                                  right: -2,
                                  child: Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: hasNews
                                          ? (Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? colors.secondary
                                                : const Color(0xFF8EA11A))
                                          : colors.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.background,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          media.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onBackground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                );
              },
              ),
          ),
      ],
    );
  }
}

class _StoryEmptyPrompt extends StatelessWidget {
  const _StoryEmptyPrompt({
    required this.message,
    required this.colors,
  });

  final String message;
  final MangrinColors colors;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        blurSigma: 0,
        tintColor: colors.surfaceElevated,
        tintOpacity: isDark ? 0.92 : 0.96,
        rimWidth: 0.0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.025),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
        child: SizedBox(
          width: double.infinity,
          child: Text(
            message,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: colors.mutedInk,
            ),
          ),
        ),
      ),
    );
  }
}
