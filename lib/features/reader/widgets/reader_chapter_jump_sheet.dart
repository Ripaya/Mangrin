import 'dart:ui';

import '../../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';

/// Frosted curved chapter jump sheet launched from the outside dropdown button
/// on the reader top bar, with quick search and auto-scroll to current chapter.
class ReaderChapterJumpSheet extends StatefulWidget {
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
  State<ReaderChapterJumpSheet> createState() => _ReaderChapterJumpSheetState();
}

class _ReaderChapterJumpSheetState extends State<ReaderChapterJumpSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final ScrollController _scrollCtrl;
  String _query = '';

  @override
  void initState() {
    super.initState();
    const approxRowHeight = 56.0;
    final initialOffset = (widget.currentIndex * approxRowHeight - 112.0)
        .clamp(0.0, double.infinity);
    _scrollCtrl = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final q = _query.trim().toLowerCase();
    final entries = <({int index, DEpisode ep})>[
      for (var i = 0; i < widget.chapters.length; i++)
        if (q.isEmpty ||
            (widget.chapters[i].name ?? '').toLowerCase().contains(q) ||
            widget.chapters[i].episodeNumber.toLowerCase().contains(q))
          (index: i, ep: widget.chapters[i]),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 24, 14, 14 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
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
                  'Jump to Chapter (${widget.chapters.length})',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                if (widget.chapters.length > 10) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Find chapter number or title',
                      isDense: true,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: colors.tertiary,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: colors.tertiary,
                              ),
                            )
                          : null,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'No matching chapters',
                      style: TextStyle(
                        color: colors.tertiary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      controller: _scrollCtrl,
                      shrinkWrap: true,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (ctx, idx) {
                        final entry = entries[idx];
                        final i = entry.index;
                        final ep = entry.ep;
                        final key = chapterKey(ep);
                        final isCurrent = i == widget.currentIndex;
                        final isRead = isChapterMarkedRead(
                          ep,
                          chaptersRead: widget.chaptersRead,
                          chapterReadWatermark: widget.chapterReadWatermark,
                          readKeys: widget.readKeys,
                          unreadKeys: widget.unreadKeys,
                          title: widget.mediaTitle,
                        );
                        final isBm = widget.bookmarkedKeys.contains(key);
                        final isDl = isChapterDownloaded(
                          ep,
                          widget.downloadedKeys,
                          title: widget.mediaTitle,
                        );
                        return Material(
                          color: isCurrent
                              ? colors.primary.withValues(alpha: 0.16)
                              : colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(16),
                          child: ListTile(
                            dense: true,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              widget.onSelectIndex(i);
                            },
                            leading: isBm
                                ? Icon(
                                    Icons.bookmark_rounded,
                                    size: 18,
                                    color: colors.secondaryInk,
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
                                    color: colors.secondaryInk,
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
