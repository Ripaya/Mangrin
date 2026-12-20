import 'dart:async';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/mihon_extension_service.dart';
import '../../data/services/tracking_sync_service.dart';
import '../content/stack_category_sheet.dart';
import '../shell/mangrin_shell_scope.dart';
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
    this.anilistAuth,
    this.extensions,
  });

  final MediaItem media;
  final LibraryRepository library;
  final List<DEpisode> chapters;
  final Source? source;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final MihonExtensionService? extensions;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    required List<DEpisode> chapters,
    Source? source,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    MihonExtensionService? extensions,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ChaptersScreen(
          media: media,
          library: library,
          chapters: chapters,
          source: source,
          prefs: prefs,
          anilistAuth: anilistAuth,
          extensions: extensions,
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
  final Set<String> _selectedIds = {};

  bool get _selectionMode => _selectedIds.isNotEmpty;

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<TrackedEntry> _ensureEntry({
    ReadingStatus status = ReadingStatus.planToRead,
  }) async {
    final existing = widget.library.entryFor(widget.media.id);
    if (existing != null) return existing;
    return widget.library.trackMedia(widget.media, status: status);
  }

  Future<void> _markChaptersRead(Set<String> keys) async {
    if (keys.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    final episodes = <DEpisode>[
      for (final ep in widget.chapters)
        if (keys.contains(chapterKey(ep))) ep,
    ];

    var entry = widget.library.entryFor(widget.media.id);
    final created = entry == null;
    var progress = entry?.chaptersRead ?? 0.0;
    for (final ep in episodes) {
      final number = parseEpisodeNumber(ep, title: widget.media.title);
      if (number != null && number > progress) {
        progress = number;
      }
    }

    final nextStatus = entry == null
        ? ReadingStatus.reading
        : (entry.status == ReadingStatus.planToRead && progress > 0
            ? ReadingStatus.reading
            : entry.status);

    entry ??= await widget.library.trackMedia(
      widget.media,
      status: nextStatus,
      chaptersRead: progress,
    );

    final updated = entry.copyWith(
      status: nextStatus,
      chaptersRead: progress,
      readChapterKeys: {...entry.readChapterKeys, ...keys},
      unreadChapterKeys: {...entry.unreadChapterKeys}..removeAll(keys),
    );
    final progressChanged =
        entry.chaptersRead != progress || entry.status != nextStatus;
    if (created || progressChanged) {
      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: prefs,
        anilistAuth: auth,
        targetService: 'Local',
      );
      if (result.hasError && result.error != null) {
        _showError(result.error!);
      }
    } else {
      await widget.library.upsertEntry(updated);
    }
  }

  Future<void> _toggleRead(DEpisode ep) async {
    final key = chapterKey(ep);
    final existing = widget.library.entryFor(widget.media.id);
    final currentlyRead = isChapterMarkedRead(
      ep,
      chaptersRead: existing?.chaptersRead ?? 0,
      readKeys: existing?.readChapterKeys ?? const {},
      unreadKeys: existing?.unreadChapterKeys ?? const {},
    );
    if (!currentlyRead) {
      await _markChaptersRead({key});
      return;
    }
    final entry = existing ?? await _ensureEntry();
    final updated = entry.copyWith(
      readChapterKeys: {...entry.readChapterKeys}..remove(key),
      unreadChapterKeys: {...entry.unreadChapterKeys, key},
    );
    await widget.library.upsertEntry(updated);
  }

  Future<void> _toggleBookmark(DEpisode ep) async {
    final key = chapterKey(ep);
    final entry = await _ensureEntry();
    final tags = {...entry.bookmarkedChapterKeys};
    if (!tags.add(key)) {
      tags.remove(key);
    }
    await widget.library.upsertEntry(entry.copyWith(bookmarkedChapterKeys: tags));
  }

  Future<void> _toggleDownload(DEpisode ep) async {
    final key = chapterKey(ep);
    final entry = await _ensureEntry();
    final tags = {...entry.downloadedChapterKeys};
    if (!tags.add(key)) {
      tags.remove(key);
    }
    await widget.library.upsertEntry(
      entry.copyWith(downloadedChapterKeys: tags),
    );
  }

  Future<void> _markSelectedRead() async {
    if (_selectedIds.isEmpty) return;
    final keys = Set<String>.from(_selectedIds);
    setState(() => _selectedIds.clear());
    await _markChaptersRead(keys);
  }

  Future<void> _applySelectedToKeys({required bool bookmark}) async {
    if (_selectedIds.isEmpty) return;
    final keys = Set<String>.from(_selectedIds);
    final entry = await _ensureEntry();
    final updated = bookmark
        ? entry.copyWith(
            bookmarkedChapterKeys: {...entry.bookmarkedChapterKeys, ...keys},
          )
        : entry.copyWith(
            downloadedChapterKeys: {...entry.downloadedChapterKeys, ...keys},
          );
    await widget.library.upsertEntry(updated);
    if (mounted) {
      setState(() => _selectedIds.clear());
    }
  }

  void _openReader(int index) {
    if (widget.source == null || widget.chapters.isEmpty) {
      _showError('No active extension source selected');
      return;
    }
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;
    final ctrl = ReaderController(
      source: widget.source!,
      chapters: widget.chapters,
      initialChapterIndex: index,
      initialMode: ReaderMode.fromKey(prefs?.readerDefaultMode),
      initialFitMode: ReaderFitMode.fromKey(prefs?.readerDefaultFit),
      prefs: prefs,
      pageLoader: widget.source?.id == 'mahomi:mangafire'
          ? MahomiService.shared.getChapterPages
          : null,
      onChapterChanged: (ep) {
        final chapterNumber =
            parseEpisodeNumber(ep, title: widget.media.title);
        if (chapterNumber == null) return;
        unawaited(
          TrackingSyncService.syncReadingProgress(
            mediaId: widget.media.id,
            chaptersRead: chapterNumber,
            chapterKey: chapterKey(ep),
            library: widget.library,
            prefs: prefs,
            anilistAuth: auth,
          ),
        );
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
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final anilistAuth = widget.anilistAuth ?? scope?.anilistAuth;
    final extensions = widget.extensions ?? scope?.extensions;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final tracked = widget.library.entryFor(widget.media.id);
          final chaptersReadCount = tracked?.chaptersRead ?? 0;
          final readKeys = tracked?.readChapterKeys ?? const <String>{};
          final unreadKeys = tracked?.unreadChapterKeys ?? const <String>{};
          final bookmarkedKeys =
              tracked?.bookmarkedChapterKeys ?? const <String>{};
          final downloadedKeys =
              tracked?.downloadedChapterKeys ?? const <String>{};

          final visible = widget.chapters.where((ep) {
            final key = chapterKey(ep);
            final isRead = isChapterMarkedRead(
              ep,
              chaptersRead: chaptersReadCount,
              readKeys: readKeys,
              unreadKeys: unreadKeys,
            );
            return switch (_filter) {
              'Unread' => !isRead,
              'Read' => isRead,
              'Bookmarked' => bookmarkedKeys.contains(key),
              'Downloaded' => downloadedKeys.contains(key),
              _ => true,
            };
          }).toList();

          double chapterNumber(DEpisode ep) =>
              parseEpisodeNumber(ep, title: widget.media.title) ?? 0;

          if (_sort == 'Oldest') {
            visible.sort(
              (a, b) => chapterNumber(a).compareTo(chapterNumber(b)),
            );
          } else {
            visible.sort(
              (a, b) => chapterNumber(b).compareTo(chapterNumber(a)),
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
                                          prefs: prefs,
                                          anilistAuth: anilistAuth,
                                          extensions: extensions,
                                        );
                                      } else {
                                        StackEntrySheet.show(
                                          context,
                                          entry: tracked,
                                          library: widget.library,
                                          showOpenDetailButton: false,
                                          prefs: prefs,
                                          anilistAuth: anilistAuth,
                                          extensions: extensions,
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
                                      nextUnreadChapterIndex(
                                        widget.chapters,
                                        chaptersReadCount,
                                        readKeys: readKeys,
                                        unreadKeys: unreadKeys,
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
                        final key = chapterKey(ep);
                        final selected = _selectedIds.contains(key);
                        final isRead = isChapterMarkedRead(
                          ep,
                          chaptersRead: chaptersReadCount,
                          readKeys: readKeys,
                          unreadKeys: unreadKeys,
                        );
                        final isBookmarked = bookmarkedKeys.contains(key);
                        final isDownloaded = downloadedKeys.contains(key);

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
                                if (act == 'read') {
                                  _toggleRead(ep);
                                } else if (act == 'bookmark') {
                                  _toggleBookmark(ep);
                                } else if (act == 'download') {
                                  _toggleDownload(ep);
                                }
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
                                PopupMenuItem(
                                  value: 'download',
                                  child: Text(
                                    isDownloaded
                                        ? 'Remove Download'
                                        : 'Download',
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
                            onPressed: () =>
                                _applySelectedToKeys(bookmark: false),
                          ),
                          IconButton(
                            tooltip: 'Bookmark selected',
                            icon: Icon(Icons.bookmark_add_rounded,
                                color: colors.background),
                            onPressed: () =>
                                _applySelectedToKeys(bookmark: true),
                          ),
                          IconButton(
                            tooltip: 'Mark read',
                            icon: Icon(Icons.done_all_rounded,
                                color: colors.background),
                            onPressed: _markSelectedRead,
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
