import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../content/stack_category_sheet.dart';
import '../shell/widgets/brand_primitives.dart';
import '../stack/widgets/stack_entry_sheet.dart';
import 'reader_controller.dart';
import 'reader_screen.dart';

/// Chapters view reached from Content View pull-up gesture or back from Reader,
/// sharing the morphed Content View header, top snapped `[+/Edit | Read]` pill,
/// chapter filter/sort bar, 3-dot per-chapter menu, and long-press mass toolbar.
class ChaptersScreen extends StatefulWidget {
  const ChaptersScreen({
    super.key,
    required this.media,
    required this.library,
    required this.chapters,
    this.source,
    this.prefs,
  });

  final MediaItem media;
  final LibraryRepository library;
  final List<DEpisode> chapters;
  final Source? source;
  final AppPreferencesRepository? prefs;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    required List<DEpisode> chapters,
    Source? source,
    AppPreferencesRepository? prefs,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ChaptersScreen(
          media: media,
          library: library,
          chapters: chapters,
          source: source,
          prefs: prefs,
        ),
      ),
    );
  }

  @override
  State<ChaptersScreen> createState() => _ChaptersScreenState();
}

class _ChaptersScreenState extends State<ChaptersScreen> {
  String _filter = 'All';
  String _sort = 'Newest';
  final Set<String> _bookmarkedIds = {};
  final Set<String> _downloadedIds = {};
  final Set<String> _readIds = {};
  final Set<String> _selectedIds = {};

  bool get _selectionMode => _selectedIds.isNotEmpty;

  String _chapterKey(DEpisode ep) => ep.url ?? ep.name ?? ep.episodeNumber;

  ReaderMode _defaultReaderMode() {
    return switch (widget.prefs?.readerDefaultMode) {
      'pagedLeftToRight' => ReaderMode.pagedLeftToRight,
      'pagedRightToLeft' => ReaderMode.pagedRightToLeft,
      _ => ReaderMode.webtoonVertical,
    };
  }

  int _nextUnreadIndex(int chaptersRead) {
    if (widget.chapters.isEmpty) return 0;
    final nums = widget.chapters
        .map((e) => double.tryParse(e.episodeNumber))
        .toList();
    final firstNum = nums.first;
    final lastNum = nums.last;
    final isNewestFirst =
        firstNum != null && lastNum != null && firstNum > lastNum;

    if (chaptersRead <= 0) {
      return isNewestFirst ? widget.chapters.length - 1 : 0;
    }

    int? bestIdx;
    double bestNum = double.infinity;
    for (var i = 0; i < widget.chapters.length; i++) {
      final n = nums[i];
      if (n != null && n > chaptersRead && n < bestNum) {
        bestNum = n;
        bestIdx = i;
      }
    }
    if (bestIdx != null) return bestIdx;
    return isNewestFirst ? 0 : widget.chapters.length - 1;
  }

  void _openReader(int index) {
    if (widget.source == null || widget.chapters.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active extension source selected')),
      );
      return;
    }
    final ctrl = ReaderController(
      source: widget.source!,
      chapters: widget.chapters,
      initialChapterIndex: index,
      initialMode: _defaultReaderMode(),
      onChapterChanged: (ep) {
        final numVal = int.tryParse(ep.episodeNumber) ?? 0;
        if (numVal > 0 && widget.library.isTracked(widget.media.id)) {
          final existing = widget.library.entryFor(widget.media.id);
          if (existing != null && numVal > existing.chaptersRead) {
            widget.library.upsertEntry(
              existing.copyWith(chaptersRead: numVal),
            );
          }
        }
      },
    );
    ReaderScreen.open(
      context,
      title: widget.media.title,
      controller: ctrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final tracked = widget.library.entryFor(widget.media.id);
          final chaptersReadCount = tracked?.chaptersRead ?? 0;

          final visible = widget.chapters.where((ep) {
            final key = _chapterKey(ep);
            final numVal = double.tryParse(ep.episodeNumber) ?? 0;
            final isRead = _readIds.contains(key) ||
                (numVal > 0 && numVal <= chaptersReadCount);
            return switch (_filter) {
              'Unread' => !isRead,
              'Read' => isRead,
              'Bookmarked' => _bookmarkedIds.contains(key),
              'Downloaded' => _downloadedIds.contains(key),
              _ => true,
            };
          }).toList();

          if (_sort == 'Oldest') {
            visible.sort(
              (a, b) => (double.tryParse(a.episodeNumber) ?? 0)
                  .compareTo(double.tryParse(b.episodeNumber) ?? 0),
            );
          } else {
            visible.sort(
              (a, b) => (double.tryParse(b.episodeNumber) ?? 0)
                  .compareTo(double.tryParse(a.episodeNumber) ?? 0),
            );
          }

          return Stack(
            children: [
              Column(
                children: [
                  // Passed-on morphed Content View header
                  CustomPaint(
                    painter: InvertedCapsulePainter(
                      color: colors.tertiary,
                      curveRadius: MangrinSpecs.compactHeaderCurveRadius,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        topPad + 10,
                        20,
                        MangrinSpecs.compactHeaderCurveRadius + 10,
                      ),
                      child: Row(
                        children: [
                          Material(
                            color: colors.background,
                            shape: const CircleBorder(),
                            elevation: 2,
                            child: InkWell(
                              onTap: () => Navigator.of(context).pop(),
                              customBorder: const CircleBorder(),
                              child: const SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(Icons.arrow_back_rounded, size: 20),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              widget.media.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Top snapped pill + Filter/Sort bar
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    child: Column(
                      children: [
                        SizedBox(
                          height: MangrinSpecs.actionPillHeight,
                          child: Row(
                            children: [
                              Expanded(
                                flex: 1,
                                child: Material(
                                  color: colors.secondary,
                                  borderRadius: const BorderRadius.only(
                                    topLeft: Radius.circular(27),
                                    bottomLeft: Radius.circular(27),
                                    topRight: Radius.circular(9),
                                    bottomRight: Radius.circular(9),
                                  ),
                                  child: InkWell(
                                    onTap: () {
                                      if (tracked == null) {
                                        StackCategorySheet.show(
                                          context,
                                          media: widget.media,
                                          library: widget.library,
                                        );
                                      } else {
                                        StackEntrySheet.show(
                                          context,
                                          entry: tracked,
                                          library: widget.library,
                                          showOpenDetailButton: false,
                                          prefs: widget.prefs,
                                        );
                                      }
                                    },
                                    child: Center(
                                      child: Icon(
                                        tracked != null
                                            ? Icons.fact_check_rounded
                                            : Icons.add_rounded,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                flex: 3,
                                child: Material(
                                  color: colors.primary,
                                  borderRadius: const BorderRadius.only(
                                    topLeft: Radius.circular(9),
                                    bottomLeft: Radius.circular(9),
                                    topRight: Radius.circular(27),
                                    bottomRight: Radius.circular(27),
                                  ),
                                  child: InkWell(
                                    onTap: () => _openReader(
                                      _nextUnreadIndex(
                                        tracked?.chaptersRead ?? 0,
                                      ),
                                    ),
                                    child: const Center(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.menu_book_rounded,
                                            color: Colors.white,
                                            size: 19,
                                          ),
                                          SizedBox(width: 8),
                                          Text(
                                            'Read',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final f in const [
                                'All',
                                'Unread',
                                'Read',
                                'Bookmarked',
                                'Downloaded',
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(f),
                                    selected: _filter == f,
                                    onSelected: (_) =>
                                        setState(() => _filter = f),
                                  ),
                                ),
                              ActionChip(
                                avatar: const Icon(Icons.swap_vert_rounded,
                                    size: 16),
                                label: Text(_sort),
                                onPressed: () => setState(() {
                                  _sort =
                                      _sort == 'Newest' ? 'Oldest' : 'Newest';
                                }),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Chapters List
                  Expanded(
                    child: ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        (_selectionMode ? 96 : 24) + bottomPad,
                      ),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final ep = visible[index];
                        final key = _chapterKey(ep);
                        final selected = _selectedIds.contains(key);
                        final numVal = double.tryParse(ep.episodeNumber) ?? 0;
                        final isRead = _readIds.contains(key) ||
                            (numVal > 0 && numVal <= chaptersReadCount);
                        final isBookmarked = _bookmarkedIds.contains(key);
                        final isDownloaded = _downloadedIds.contains(key);

                        return Material(
                          color: selected
                              ? colors.primary.withValues(alpha: 0.14)
                              : colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(18),
                          child: ListTile(
                            onLongPress: () => setState(() {
                              if (!_selectedIds.add(key)) {
                                _selectedIds.remove(key);
                              }
                            }),
                            onTap: () {
                              if (_selectionMode) {
                                setState(() {
                                  if (!_selectedIds.add(key)) {
                                    _selectedIds.remove(key);
                                  }
                                });
                              } else {
                                final originalIdx =
                                    widget.chapters.indexOf(ep);
                                _openReader(originalIdx >= 0 ? originalIdx : 0);
                              }
                            },
                            leading: _selectionMode
                                ? Icon(
                                    selected
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: colors.primary,
                                  )
                                : isBookmarked
                                    ? Icon(Icons.bookmark_rounded,
                                        color: colors.secondary)
                                    : null,
                            title: Text(
                              ep.name ?? 'Chapter ${ep.episodeNumber}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: isRead
                                    ? colors.tertiary
                                    : colors.onBackground,
                              ),
                            ),
                            subtitle: Text(
                              [
                                if (ep.scanlator != null &&
                                    ep.scanlator!.isNotEmpty)
                                  ep.scanlator!,
                                if (isDownloaded) 'Downloaded',
                              ].join(' • '),
                              style: TextStyle(
                                  fontSize: 11.5, color: colors.tertiary),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (act) {
                                setState(() {
                                  if (act == 'read') {
                                    if (!_readIds.add(key)) {
                                      _readIds.remove(key);
                                    }
                                  } else if (act == 'bookmark') {
                                    if (!_bookmarkedIds.add(key)) {
                                      _bookmarkedIds.remove(key);
                                    }
                                  } else if (act == 'download') {
                                    _downloadedIds.add(key);
                                  }
                                });
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'read',
                                  child: Text(
                                    isRead ? 'Mark Unread' : 'Mark Read',
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'bookmark',
                                  child: Text(
                                    isBookmarked
                                        ? 'Remove Bookmark'
                                        : 'Bookmark',
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'download',
                                  child: Text('Download'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),

              // Mass Selection Bottom Toolbar with Inverted Corner Curves
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_selectionMode,
                  child: AnimatedSlide(
                    offset:
                        _selectionMode ? Offset.zero : const Offset(0, 1.3),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        12,
                        16,
                        12 + bottomPad,
                      ),
                      decoration: BoxDecoration(
                        color: colors.tertiary,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(26),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          IconButton(
                            tooltip: 'Download selected',
                            icon: Icon(Icons.download_rounded,
                                color: colors.background),
                            onPressed: () => setState(() {
                              _downloadedIds.addAll(_selectedIds);
                              _selectedIds.clear();
                            }),
                          ),
                          IconButton(
                            tooltip: 'Bookmark selected',
                            icon: Icon(Icons.bookmark_add_rounded,
                                color: colors.background),
                            onPressed: () => setState(() {
                              _bookmarkedIds.addAll(_selectedIds);
                              _selectedIds.clear();
                            }),
                          ),
                          IconButton(
                            tooltip: 'Mark read',
                            icon: Icon(Icons.done_all_rounded,
                                color: colors.background),
                            onPressed: () => setState(() {
                              _readIds.addAll(_selectedIds);
                              _selectedIds.clear();
                            }),
                          ),
                          IconButton(
                            tooltip: 'Clear selection',
                            icon: Icon(Icons.close_rounded,
                                color: colors.background),
                            onPressed: () =>
                                setState(() => _selectedIds.clear()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
