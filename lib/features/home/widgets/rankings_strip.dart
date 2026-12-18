import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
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
          height: 182,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: top10.length + 1,
            itemBuilder: (context, index) {
              if (index == top10.length) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Material(
                      color: colors.surfaceElevated,
                      shape: CircleBorder(
                        side: BorderSide(
                          color: colors.tertiary.withValues(alpha: 0.25),
                        ),
                      ),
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
                            color: colors.primary,
                            size: 26,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              final item = top10[index];
              final rank = index + 1;

              return GestureDetector(
                onTap: () => ContentDetailScreen.open(
                  context,
                  media: item,
                  library: library,
                ),
                child: SizedBox(
                  width: 144,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 2,
                        bottom: 4,
                        child: Text(
                          '$rank',
                          style: TextStyle(
                            fontSize: rank >= 10 ? 78 : 92,
                            fontWeight: FontWeight.w800,
                            height: 0.85,
                            letterSpacing: -4,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 34,
                        top: 4,
                        right: 4,
                        bottom: 14,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: colors.tertiary.withValues(alpha: 0.22),
                              ),
                            ),
                            child: item.coverUrl != null &&
                                    item.coverUrl!.isNotEmpty
                                ? Image.network(
                                    item.coverUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: colors.surfaceElevated,
                                    ),
                                  )
                                : Container(color: colors.surfaceElevated),
                          ),
                        ),
                      ),
                    ],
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
