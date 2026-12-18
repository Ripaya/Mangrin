import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'story_viewer_screen.dart';

/// Horizontal Instagram-story-style squircle strip for tracked Stack updates & news.
class StoryUpdatesStrip extends StatelessWidget {
  const StoryUpdatesStrip({
    super.key,
    required this.bundles,
  });

  final List<StoryBundle> bundles;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    if (bundles.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 102,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        itemCount: bundles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final bundle = bundles[index];
          final media = bundle.entry.media;
          final hasNews = bundle.panels.any((p) => p.isNews);

          return GestureDetector(
            onTap: () => StoryViewerScreen.open(
              context,
              bundles: bundles,
              initialIndex: index,
            ),
            child: SizedBox(
              width: 74,
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                        colors: hasNews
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
                        child: media.coverUrl != null &&
                                media.coverUrl!.isNotEmpty
                            ? Image.network(
                                media.coverUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  color: colors.surfaceElevated,
                                ),
                              )
                            : Container(
                                color: colors.surfaceElevated,
                                alignment: Alignment.center,
                                child: Text(
                                  media.title.isNotEmpty
                                      ? media.title.characters.first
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
          );
        },
      ),
    );
  }
}
