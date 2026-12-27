import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../shell/widgets/mangrin_glass.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/mangrin_motion.dart';
import 'rankings_screen.dart';

/// Netflix-style horizontal Top 10 ranking strip with red digits peeking behind covers
/// and a trailing arrow button to open the full Top 50 Rankings screen.
class RankingsStrip extends StatelessWidget {
  const RankingsStrip({
    super.key,
    required this.top50,
    required this.library,
    this.prefs,
  });

  final List<MediaItem> top50;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    if (top50.isEmpty) {
      return const SizedBox.shrink();
    }

    final top10 = top50.take(10).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Top 10',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 222,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: top10.length + 1,
            itemBuilder: (context, index) {
              if (index == top10.length) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: MangrinGlassSurface(
                      borderRadius: BorderRadius.circular(999),
                      blurSigma: 10,
                      tintColor: colors.surfaceElevated,
                      tintOpacity: 0.72,
                      glossIntensity: 1.0,
                      rimWidth: 1.0,
                      shadows: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                      child: Material(
                        type: MaterialType.transparency,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => RankingsScreen.open(
                            context,
                            top50: top50,
                            library: library,
                            prefs: prefs,
                          ),
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: 54,
                            height: 54,
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              color: colors.primaryInk,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              final item = top10[index];
              final rank = index + 1;
              final isDoubleDigit = rank >= 10;
              final slotWidth = isDoubleDigit ? 198.0 : 172.0;
              final coverLeft = isDoubleDigit ? 66.0 : 42.0;

              return TweenAnimationBuilder<double>(
                key: ValueKey('rank_${item.id}'),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 220 + (index.clamp(0, 6) * 45)),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(16 * (1 - t), 0),
                    child: child,
                  ),
                ),
                child: MangrinPressScale(
                  pressedScale: 0.94,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => ContentDetailScreen.open(
                      context,
                      media: item,
                      library: library,
                    ),
                    child: SizedBox(
                      width: slotWidth,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 2,
                            bottom: 8,
                            child: Text(
                              '$rank',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: isDoubleDigit ? 82 : 108,
                                fontWeight: FontWeight.w800,
                                height: 0.85,
                                letterSpacing: isDoubleDigit ? -5 : -4,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          Positioned(
                            left: coverLeft,
                            top: 4,
                            right: 4,
                            bottom: 14,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    blurRadius: 14,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    MangrinNetworkImage(
                                      url: item.coverUrl,
                                      fit: BoxFit.cover,
                                      cacheWidth: 384,
                                      fallbackColor: colors.surfaceElevated,
                                    ),
                                    const MangrinGlossOverlay(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(20)),
                                      intensity: 0.65,
                                    ),
                                    const MangrinGlassRim(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(20)),
                                      strokeWidth: 1.0,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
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
