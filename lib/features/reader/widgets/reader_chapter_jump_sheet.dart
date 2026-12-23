import 'dart:ui';

import '../../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';

/// Frosted curved chapter jump sheet launched from the outside dropdown button
/// on the reader top bar.
class ReaderChapterJumpSheet extends StatelessWidget {
  const ReaderChapterJumpSheet({
    super.key,
    required this.chapters,
    required this.currentIndex,
    required this.onSelectIndex,
    this.chaptersRead = 0,
    this.chapterReadWatermark,
    this.readKeys = const {},
    this.unreadKeys = const {},
    this.bookmarkedKeys = const {},
    this.downloadedKeys = const {},
    this.mediaTitle,
  });

  final List<DEpisode> chapters;
  final int currentIndex;
  final ValueChanged<int> onSelectIndex;
  final double chaptersRead;
  final double? chapterReadWatermark;
  final Set<String> readKeys;
  final Set<String> unreadKeys;
  final Set<String> bookmarkedKeys;
  final Set<String> downloadedKeys;
  final String? mediaTitle;

  static Future<void> show(
    BuildContext context, {
    required List<DEpisode> chapters,
    required int currentIndex,
    required ValueChanged<int> onSelectIndex,
    double chaptersRead = 0,
    double? chapterReadWatermark,
    Set<String> readKeys = const {},
    Set<String> unreadKeys = const {},
    Set<String> bookmarkedKeys = const {},
    Set<String> downloadedKeys = const {},
    String? mediaTitle,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => ReaderChapterJumpSheet(
        chapters: chapters,
        currentIndex: currentIndex,
        onSelectIndex: onSelectIndex,
        chaptersRead: chaptersRead,
        chapterReadWatermark: chapterReadWatermark,
        readKeys: readKeys,
        unreadKeys: unreadKeys,
        bookmarkedKeys: bookmarkedKeys,
        downloadedKeys: downloadedKeys,
        mediaTitle: mediaTitle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.tertiary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Jump to Chapter (${chapters.length})',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: chapters.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (ctx, i) {
                      final ep = chapters[i];
                      final key = chapterKey(ep);
                      final isCurrent = i == currentIndex;
                      final isRead = isChapterMarkedRead(
                        ep,
                        chaptersRead: chaptersRead,
                        chapterReadWatermark: chapterReadWatermark,
                        readKeys: readKeys,
                        unreadKeys: unreadKeys,
                        title: mediaTitle,
                      );
                      final isBm = bookmarkedKeys.contains(key);
                      final isDl = downloadedKeys.contains(key);
                      return Material(
                        color: isCurrent
                            ? colors.primary.withValues(alpha: 0.16)
                            : colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(16),
                        child: ListTile(
                          dense: true,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            onSelectIndex(i);
                          },
                          leading: isBm
                              ? Icon(
                                  Icons.bookmark_rounded,
                                  size: 18,
                                  color: colors.secondary,
                                )
                              : isCurrent
                                  ? Icon(
                                      Icons.play_arrow_rounded,
                                      size: 20,
                                      color: colors.primary,
                                    )
                                  : null,
                          title: Text(
                            ep.name ?? 'Chapter ${ep.episodeNumber}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: isCurrent
                                  ? colors.primary
                                  : (isRead
                                      ? colors.tertiary
                                      : colors.onBackground),
                            ),
                          ),
                          trailing: isDl
                              ? Icon(
                                  Icons.download_done_rounded,
                                  size: 16,
                                  color: colors.secondary,
                                )
                              : null,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
