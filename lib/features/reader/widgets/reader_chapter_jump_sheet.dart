import '../../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../shell/widgets/mangrin_controls.dart';
import '../../shell/widgets/mangrin_glass.dart';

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
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final maxHeight =
        (mq.size.height - mq.padding.top - bottomInset - 48).clamp(
          200.0,
          mq.size.height * 0.78,
        );
    final q = _query.trim().toLowerCase();
    final entries = <({int index, DEpisode ep})>[
      for (var i = 0; i < widget.chapters.length; i++)
        if (q.isEmpty ||
            (widget.chapters[i].name ?? '').toLowerCase().contains(q) ||
            widget.chapters[i].episodeNumber.toLowerCase().contains(q))
          (index: i, ep: widget.chapters[i]),
    ];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 24, 14, 14 + bottomInset),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.84 : 0.88,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.16),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
        child: Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MangrinSheetHandle(),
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
                    onChanged: (v) {
                      setState(() => _query = v);
                      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
                    },
                    decoration: InputDecoration(
                      hintText: 'Find chapter number or title',
                      isDense: true,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: colors.mutedInk,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                                if (_scrollCtrl.hasClients) {
                                  _scrollCtrl.jumpTo(0);
                                }
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: colors.mutedInk,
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
                        color: colors.mutedInk,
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
                          clipBehavior: Clip.antiAlias,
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
                                        color: colors.primaryInk,
                                      )
                                    : null,
                            title: Text(
                              ep.name ?? 'Chapter ${ep.episodeNumber}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: isCurrent
                                    ? colors.primaryInk
                                    : (isRead
                                        ? colors.mutedInk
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
    );
  }
}
