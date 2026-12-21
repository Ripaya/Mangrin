import 'dart:async';

import '../../data/models/source_models.dart';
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
import '../../data/services/chapter_download_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/tracking_sync_service.dart';
import '../content/stack_category_sheet.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/brand_primitives.dart';
import '../stack/widgets/downloads_queue_sheet.dart';
import '../stack/widgets/stack_entry_sheet.dart';
import 'models/reader_settings.dart';
import 'reader_controller.dart';
import 'reader_screen.dart';

/// Chapters view with pull-to-refresh, per-title language override, scanlator
/// filter, missing-chapter gap notices, configurable swipe left/right actions,
/// full/compact display mode, range multi-select, and real offline downloads.
class ChaptersScreen extends StatefulWidget {
  const ChaptersScreen({
    super.key,
    required this.media,
    required this.library,
    required this.chapters,
    this.source,
    this.prefs,
    this.anilistAuth,
    this.activeLanguage,
    this.availableLanguages = const [],
    this.scanlators = const [],
    this.matchedId,
  });

  final MediaItem media;
  final LibraryRepository library;
  final List<DEpisode> chapters;
  final Source? source;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final String? activeLanguage;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final String? matchedId;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    required List<DEpisode> chapters,
    Source? source,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    String? activeLanguage,
    List<String> availableLanguages = const [],
    List<String> scanlators = const [],
    String? matchedId,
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
          activeLanguage: activeLanguage,
          availableLanguages: availableLanguages,
          scanlators: scanlators,
          matchedId: matchedId,
        ),
      ),
    );
  }

  @override
  State<ChaptersScreen> createState() => _ChaptersScreenState();
}

class _ChaptersScreenState extends State<ChaptersScreen> {
  String _filter = 'All';
  String _sortBy = 'Number'; // Number | Source
  bool _newestFirst = true;
  String? _selectedScanlator;
  final Set<String> _selectedIds = {};
  String? _lastSelectedKey;

  late List<DEpisode> _chapters;
  late String? _activeLanguage;
  late List<String> _availableLanguages;
  late List<String> _scanlators;
  String? _matchedId;

  final ChapterDownloadService _downloads = ChapterDownloadService.shared;

  bool get _selectionMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _chapters = List<DEpisode>.from(widget.chapters);
    _activeLanguage = widget.activeLanguage;
    _availableLanguages = List<String>.from(widget.availableLanguages);
    _scanlators = List<String>.from(widget.scanlators);
    _matchedId = widget.matchedId;
    final tracked = widget.library.entryFor(widget.media.id);
    if (tracked != null) {
      unawaited(_downloads.reconcileEntryDownloads(tracked, widget.library));
    }
  }

  void _showMessage(String message) {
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

  Future<void> _refreshChapters({String? overrideLanguage}) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final tracked = widget.library.entryFor(widget.media.id);
    try {
      final result = await MahomiService.shared.loadChaptersForMedia(
        widget.media,
        overrideLanguage:
            overrideLanguage ?? tracked?.preferredLanguage ?? _activeLanguage,
        preferredScanlator: _selectedScanlator ?? tracked?.preferredScanlator,
        forcedMatchedId: _matchedId,
        prefs: prefs,
      );
      if (!mounted) return;
      setState(() {
        _chapters = result.chapters;
        _activeLanguage = result.language;
        _availableLanguages = result.availableLanguages;
        _scanlators = result.scanlators;
        _matchedId = result.matchedId;
      });
      if (overrideLanguage != null) {
        final entry = await _ensureEntry();
        await widget.library.upsertEntry(
          entry.copyWith(preferredLanguage: overrideLanguage),
        );
      }
    } on MahomiChallengeException catch (e) {
      if (!mounted) return;
      final solve = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Verification Needed'),
          content: Text(e.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Open WebView'),
            ),
          ],
        ),
      );
      if (solve == true) {
        final ok = await MahomiService.shared.solveChallengeForSource(e.sourceId);
        if (ok) await _refreshChapters(overrideLanguage: overrideLanguage);
      }
    } on MahomiLanguageUnavailableException catch (e) {
      if (!mounted) return;
      await _pickLanguage(e.availableLanguages);
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _pickLanguage(List<String> options) async {
    final langs = options.isNotEmpty
        ? options
        : MahomiService.knownLanguages.keys.where((k) => k != 'system').toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Language for this title',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            for (final code in langs)
              ListTile(
                title: Text(
                  MahomiService.knownLanguages[code] ?? code.toUpperCase(),
                ),
                trailing: code == _activeLanguage
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(ctx).pop(code),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await _refreshChapters(overrideLanguage: picked);
  }

  List<DEpisode> _canonicalAscendingChapters() {
    final copy = List<DEpisode>.from(_chapters);
    copy.sort((a, b) {
      final na = parseEpisodeNumber(a, title: widget.media.title) ?? 0;
      final nb = parseEpisodeNumber(b, title: widget.media.title) ?? 0;
      return na.compareTo(nb);
    });
    return copy;
  }

  Future<void> _markChaptersRead(Set<String> keys) async {
    if (keys.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    final effectiveKeys = Set<String>.from(keys);
    final episodes = <DEpisode>[
      for (final ep in _chapters)
        if (keys.contains(chapterKey(ep))) ep,
    ];

    // Auto-mark duplicate chapter numbers from other scanlators as read.
    if (prefs?.autoMarkDuplicateChapters == true) {
      final readNums = <double>{
        for (final ep in episodes)
          if (parseEpisodeNumber(ep, title: widget.media.title) != null)
            parseEpisodeNumber(ep, title: widget.media.title)!,
      };
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n != null && readNums.contains(n)) {
          effectiveKeys.add(chapterKey(ep));
        }
      }
    }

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
      readChapterKeys: {...entry.readChapterKeys, ...effectiveKeys},
      unreadChapterKeys: {...entry.unreadChapterKeys}..removeAll(effectiveKeys),
      lastReadAt: prefs?.incognitoMode == true ? entry.lastReadAt : DateTime.now(),
    );
    final progressChanged =
        entry.chaptersRead != progress || entry.status != nextStatus;
    if ((created || progressChanged) &&
        prefs?.incognitoMode != true &&
        prefs?.syncOnManualMarkRead != false) {
      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: prefs,
        anilistAuth: auth,
        targetService: 'Local',
      );
      if (result.hasError && result.error != null) {
        _showMessage(result.error!);
      }
    } else {
      await widget.library.upsertEntry(updated);
    }
  }

  Future<void> _markChaptersUnread(Set<String> keys) async {
    if (keys.isEmpty) return;
    final entry = await _ensureEntry();
    await widget.library.upsertEntry(
      entry.copyWith(
        readChapterKeys: {...entry.readChapterKeys}..removeAll(keys),
        unreadChapterKeys: {...entry.unreadChapterKeys, ...keys},
      ),
    );
  }

  Future<void> _markPreviousRead(DEpisode targetEp) async {
    final ordered = _canonicalAscendingChapters();
    final idx = ordered.indexOf(targetEp);
    if (idx < 0) return;
    final keys = {for (var i = 0; i <= idx; i++) chapterKey(ordered[i])};
    await _markChaptersRead(keys);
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
    } else {
      await _markChaptersUnread({key});
    }
  }

  Future<void> _toggleBookmark(DEpisode ep) async {
    final key = chapterKey(ep);
    final entry = await _ensureEntry();
    final tags = {...entry.bookmarkedChapterKeys};
    if (!tags.add(key)) tags.remove(key);
    await widget.library.upsertEntry(entry.copyWith(bookmarkedChapterKeys: tags));
  }

  Future<void> _toggleDownload(DEpisode ep) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final key = chapterKey(ep);
    final entry = await _ensureEntry();
    final isDl = entry.downloadedChapterKeys.contains(key) ||
        await _downloads.isChapterDownloadedOnDisk(entry.id, key);
    if (isDl) {
      await _downloads.deleteDownloadedChapter(
        mediaId: entry.id,
        key: key,
        library: widget.library,
      );
      _showMessage('Download removed');
    } else {
      await _downloads.enqueueChapter(
        entry: entry,
        episode: ep,
        library: widget.library,
        prefs: prefs,
      );
      _showMessage('Added to download queue');
    }
  }

  Future<void> _runSwipeAction(ChapterSwipeAction action, DEpisode ep) async {
    switch (action) {
      case ChapterSwipeAction.disabled:
        break;
      case ChapterSwipeAction.toggleBookmark:
        await _toggleBookmark(ep);
        break;
      case ChapterSwipeAction.toggleRead:
        await _toggleRead(ep);
        break;
      case ChapterSwipeAction.download:
        await _toggleDownload(ep);
        break;
    }
  }

  void _selectRange(List<DEpisode> visible, String tappedKey) {
    final prevKey = _lastSelectedKey;
    if (prevKey == null) {
      setState(() {
        _selectedIds.add(tappedKey);
        _lastSelectedKey = tappedKey;
      });
      return;
    }
    final a = visible.indexWhere((e) => chapterKey(e) == prevKey);
    final b = visible.indexWhere((e) => chapterKey(e) == tappedKey);
    if (a < 0 || b < 0) return;
    final start = a < b ? a : b;
    final end = a < b ? b : a;
    setState(() {
      for (var i = start; i <= end; i++) {
        _selectedIds.add(chapterKey(visible[i]));
      }
      _lastSelectedKey = tappedKey;
    });
  }

  Future<void> _downloadSelected() async {
    if (_selectedIds.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final entry = await _ensureEntry();
    final episodes = _chapters
        .where((e) => _selectedIds.contains(chapterKey(e)))
        .toList();
    setState(() => _selectedIds.clear());
    await _downloads.enqueueMultiple(
      entry: entry,
      episodes: episodes,
      library: widget.library,
      prefs: prefs,
    );
    _showMessage('Queued ${episodes.length} chapter(s)');
  }

  Future<void> _deleteSelectedDownloads() async {
    if (_selectedIds.isEmpty) return;
    final keys = Set<String>.from(_selectedIds);
    setState(() => _selectedIds.clear());
    for (final k in keys) {
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: k,
        library: widget.library,
      );
    }
    _showMessage('Removed ${keys.length} download(s)');
  }

  void _openReader(DEpisode episode) {
    if (widget.source == null || _chapters.isEmpty) {
      _showMessage('No active source selected');
      return;
    }
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    // Canonical ascending order guarantees Prev = earlier, Next = later.
    final ordered = _canonicalAscendingChapters();
    final targetKey = chapterKey(episode);
    final initialIdx = ordered.indexWhere((e) => chapterKey(e) == targetKey);
    final tracked = widget.library.entryFor(widget.media.id);
    final baseSettings = prefs?.readerSettings ?? const ReaderSettings();
    final effectiveSettings = tracked?.perSeriesReaderSettings != null
        ? ReaderSettings.fromJson(
            tracked!.perSeriesReaderSettings,
            fallback: baseSettings,
          )
        : baseSettings;

    final ctrl = ReaderController(
      source: widget.source!,
      chapters: ordered,
      initialChapterIndex: initialIdx >= 0 ? initialIdx : 0,
      initialSettings: effectiveSettings,
      hasSeriesOverride: tracked?.perSeriesReaderSettings != null,
      mediaId: widget.media.id,
      library: widget.library,
      prefs: prefs,
      pageLoader: widget.source?.id == 'mahomi:mangafire'
          ? MahomiService.shared.getChapterPages
          : null,
      onChapterChanged: (ep) {
        final chapterNumber =
            parseEpisodeNumber(ep, title: widget.media.title);
        if (chapterNumber != null) {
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
        }
        if (prefs != null) {
          unawaited(
            _downloads.applyAutoDeleteAfterRead(
              mediaId: widget.media.id,
              readKey: chapterKey(ep),
              orderedChapters: ordered,
              library: widget.library,
              prefs: prefs,
            ),
          );
          if (prefs.downloadAheadCount > 0) {
            final idx = ordered.indexWhere((c) => chapterKey(c) == chapterKey(ep));
            final current = widget.library.entryFor(widget.media.id);
            if (idx >= 0 && current != null) {
              final ahead = ordered
                  .skip(idx + 1)
                  .take(prefs.downloadAheadCount)
                  .toList();
              unawaited(
                _downloads.enqueueMultiple(
                  entry: current,
                  episodes: ahead,
                  library: widget.library,
                  prefs: prefs,
                ),
              );
            }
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

  /// Inserts missing-chapter gap notices between consecutive chapter rows.
  List<({DEpisode? episode, int? missingCount})> _buildRowsWithGaps(
    List<DEpisode> visible, {
    required bool hideGaps,
  }) {
    final rows = <({DEpisode? episode, int? missingCount})>[];
    for (var i = 0; i < visible.length; i++) {
      final ep = visible[i];
      rows.add((episode: ep, missingCount: null));
      if (hideGaps || _sortBy != 'Number' || i + 1 >= visible.length) continue;
      final a = parseEpisodeNumber(ep, title: widget.media.title);
      final b = parseEpisodeNumber(visible[i + 1], title: widget.media.title);
      if (a == null || b == null) continue;
      final gap = (a - b).abs().floor() - 1;
      if (gap >= 1 && (a - a.truncate()).abs() < 1e-6 && (b - b.truncate()).abs() < 1e-6) {
        rows.add((episode: null, missingCount: gap));
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final anilistAuth = widget.anilistAuth ?? scope?.anilistAuth;

    final displayMode = prefs?.chapterDisplayMode ?? ChapterDisplayMode.full;
    final swipeLeft =
        prefs?.chapterSwipeLeftAction ?? ChapterSwipeAction.toggleRead;
    final swipeRight =
        prefs?.chapterSwipeRightAction ?? ChapterSwipeAction.toggleBookmark;
    final hideGaps = prefs?.hideMissingChapterGaps ?? false;
    final dlOnly = prefs?.downloadedOnlyMode ?? false;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.library,
          _downloads,
          ?prefs,
        ]),
        builder: (context, _) {
          final tracked = widget.library.entryFor(widget.media.id);
          final chaptersReadCount = tracked?.chaptersRead ?? 0;
          final readKeys = tracked?.readChapterKeys ?? const <String>{};
          final unreadKeys = tracked?.unreadChapterKeys ?? const <String>{};
          final bookmarkedKeys =
              tracked?.bookmarkedChapterKeys ?? const <String>{};
          final downloadedKeys =
              tracked?.downloadedChapterKeys ?? const <String>{};

          final visible = _chapters.where((ep) {
            final key = chapterKey(ep);
            if (dlOnly && !downloadedKeys.contains(key)) return false;
            if (_selectedScanlator != null &&
                (ep.scanlator ?? '') != _selectedScanlator) {
              return false;
            }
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

          if (_sortBy == 'Number') {
            visible.sort((a, b) {
              final na = parseEpisodeNumber(a, title: widget.media.title) ?? 0;
              final nb = parseEpisodeNumber(b, title: widget.media.title) ?? 0;
              return _newestFirst ? nb.compareTo(na) : na.compareTo(nb);
            });
          } else if (!_newestFirst) {
            visible.setAll(0, visible.reversed.toList());
          }

          final rows = _buildRowsWithGaps(visible, hideGaps: hideGaps);

          return Stack(
            children: [
              Column(
                children: [
                  CustomPaint(
                    painter: InvertedCapsulePainter(
                      color: colors.tertiary,
                      curveRadius: MangrinSpecs.compactHeaderCurveRadius,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        topPad + 10,
                        16,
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
                          IconButton(
                            tooltip: 'Downloads Queue',
                            icon: Badge(
                              isLabelVisible: _downloads.activeCount > 0,
                              label: Text('${_downloads.activeCount}'),
                              child: Icon(
                                Icons.download_for_offline_rounded,
                                color: colors.onBackground,
                              ),
                            ),
                            onPressed: () => DownloadsQueueSheet.show(
                              context,
                              library: widget.library,
                              prefs: prefs,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Top snapped pill + Filter/Sort/Lang/Display bar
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
                                        );
                                      } else {
                                        StackEntrySheet.show(
                                          context,
                                          entry: tracked,
                                          library: widget.library,
                                          showOpenDetailButton: false,
                                          prefs: prefs,
                                          anilistAuth: anilistAuth,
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
                                    onTap: () {
                                      final ordered =
                                          _canonicalAscendingChapters();
                                      if (ordered.isEmpty) return;
                                      final idx = nextUnreadChapterIndex(
                                        ordered,
                                        chaptersReadCount,
                                        readKeys: readKeys,
                                        unreadKeys: unreadKeys,
                                      );
                                      _openReader(ordered[idx]);
                                    },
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
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(f),
                                    selected: _filter == f,
                                    onSelected: (_) =>
                                        setState(() => _filter = f),
                                  ),
                                ),
                              ActionChip(
                                avatar: Icon(
                                  _newestFirst
                                      ? Icons.arrow_downward_rounded
                                      : Icons.arrow_upward_rounded,
                                  size: 15,
                                ),
                                label: Text(_sortBy),
                                onPressed: () => setState(() {
                                  _newestFirst = !_newestFirst;
                                }),
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                label: Text(
                                  _sortBy == 'Number' ? 'Num' : 'Src',
                                ),
                                onPressed: () => setState(() {
                                  _sortBy = _sortBy == 'Number'
                                      ? 'Source'
                                      : 'Number';
                                }),
                              ),
                              if (prefs != null) ...[
                                const SizedBox(width: 6),
                                ActionChip(
                                  label: Text(
                                    displayMode == ChapterDisplayMode.full
                                        ? 'Full'
                                        : 'Short',
                                  ),
                                  onPressed: () => prefs.setChapterDisplayMode(
                                    displayMode == ChapterDisplayMode.full
                                        ? ChapterDisplayMode.compact
                                        : ChapterDisplayMode.full,
                                  ),
                                ),
                              ],
                              if (_activeLanguage != null ||
                                  _availableLanguages.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                ActionChip(
                                  avatar: const Icon(Icons.translate_rounded,
                                      size: 15),
                                  label: Text(
                                    (_activeLanguage ?? 'en').toUpperCase(),
                                  ),
                                  onPressed: () =>
                                      _pickLanguage(_availableLanguages),
                                ),
                              ],
                              if (_scanlators.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                ActionChip(
                                  label: Text(_selectedScanlator ?? 'Group'),
                                  onPressed: () async {
                                    final picked =
                                        await showModalBottomSheet<String?>(
                                      context: context,
                                      builder: (ctx) => SafeArea(
                                        child: ListView(
                                          shrinkWrap: true,
                                          children: [
                                            ListTile(
                                              title: const Text('All groups'),
                                              onTap: () =>
                                                  Navigator.of(ctx).pop(''),
                                            ),
                                            for (final s in _scanlators)
                                              ListTile(
                                                title: Text(s),
                                                onTap: () =>
                                                    Navigator.of(ctx).pop(s),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                    if (picked == null) return;
                                    setState(() {
                                      _selectedScanlator =
                                          picked.isEmpty ? null : picked;
                                    });
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Chapters List with Pull-to-Refresh, Gap notices & Swipe actions
                  Expanded(
                    child: RefreshIndicator(
                      color: colors.primary,
                      onRefresh: _refreshChapters,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          (_selectionMode ? 104 : 24) + bottomPad,
                        ),
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          if (row.missingCount != null) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 2,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Divider(
                                      color: colors.tertiary
                                          .withValues(alpha: 0.25),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Text(
                                      'Missing ${row.missingCount} chapter${row.missingCount == 1 ? '' : 's'}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: colors.tertiary,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      color: colors.tertiary
                                          .withValues(alpha: 0.25),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          final ep = row.episode!;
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
                          final dlTask = _downloads.taskFor(widget.media.id, key);
                          final numVal =
                              parseEpisodeNumber(ep, title: widget.media.title);
                          final displayTitle =
                              displayMode == ChapterDisplayMode.compact &&
                                      numVal != null
                                  ? 'Chapter ${formatChapterNumber(numVal)}'
                                  : (ep.name ?? 'Chapter ${ep.episodeNumber}');

                          final tile = Material(
                            color: selected
                                ? colors.primary.withValues(alpha: 0.14)
                                : colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(18),
                            child: ListTile(
                              onLongPress: () => setState(() {
                                if (!_selectedIds.add(key)) {
                                  _selectedIds.remove(key);
                                } else {
                                  _lastSelectedKey = key;
                                }
                              }),
                              onTap: () {
                                if (_selectionMode) {
                                  setState(() {
                                    if (!_selectedIds.add(key)) {
                                      _selectedIds.remove(key);
                                    } else {
                                      _lastSelectedKey = key;
                                    }
                                  });
                                } else {
                                  _openReader(ep);
                                }
                              },
                              leading: _selectionMode
                                  ? Icon(
                                      selected
                                          ? Icons.check_circle_rounded
                                          : Icons
                                              .radio_button_unchecked_rounded,
                                      color: colors.primary,
                                    )
                                  : isBookmarked
                                      ? Icon(
                                          Icons.bookmark_rounded,
                                          color: colors.secondary,
                                        )
                                      : null,
                              title: Text(
                                displayTitle,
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
                                  if (ep.language != null &&
                                      ep.language!.isNotEmpty)
                                    ep.language!.toUpperCase(),
                                  if (ep.scanlator != null &&
                                      ep.scanlator!.isNotEmpty)
                                    ep.scanlator!,
                                  if (ep.altScanlators.isNotEmpty)
                                    '+${ep.altScanlators.length} ${ep.altScanlators.length == 1 ? 'group' : 'groups'}',
                                  if (isDownloaded) 'Downloaded',
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.downloading)
                                    '${dlTask.downloadedPages}/${dlTask.totalPages}',
                                ].join(' • '),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.tertiary,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.downloading)
                                    SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        value: dlTask.totalPages > 0
                                            ? dlTask.progress
                                            : null,
                                        color: colors.secondary,
                                      ),
                                    )
                                  else if (isDownloaded)
                                    Icon(
                                      Icons.download_done_rounded,
                                      size: 18,
                                      color: colors.secondary,
                                    ),
                                  PopupMenuButton<String>(
                                    onSelected: (act) {
                                      if (act == 'read') {
                                        _toggleRead(ep);
                                      } else if (act == 'prev') {
                                        _markPreviousRead(ep);
                                      } else if (act == 'bookmark') {
                                        _toggleBookmark(ep);
                                      } else if (act == 'download') {
                                        _toggleDownload(ep);
                                      } else if (act == 'range') {
                                        _selectRange(visible, key);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'read',
                                        child: Text(
                                          isRead ? 'Mark Unread' : 'Mark Read',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'prev',
                                        child: Text('Mark Previous Read'),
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
                                              ? 'Delete Download'
                                              : 'Download',
                                        ),
                                      ),
                                      if (_selectionMode)
                                        const PopupMenuItem(
                                          value: 'range',
                                          child: Text('Select Range'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );

                          if (_selectionMode ||
                              (swipeLeft == ChapterSwipeAction.disabled &&
                                  swipeRight == ChapterSwipeAction.disabled)) {
                            return tile;
                          }

                          return Dismissible(
                            key: ValueKey('swipe_$key'),
                            direction: swipeLeft != ChapterSwipeAction.disabled &&
                                    swipeRight != ChapterSwipeAction.disabled
                                ? DismissDirection.horizontal
                                : (swipeRight != ChapterSwipeAction.disabled
                                    ? DismissDirection.startToEnd
                                    : DismissDirection.endToStart),
                            confirmDismiss: (dir) async {
                              if (dir == DismissDirection.startToEnd) {
                                await _runSwipeAction(swipeRight, ep);
                              } else {
                                await _runSwipeAction(swipeLeft, ep);
                              }
                              return false;
                            },
                            background: Container(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 18),
                              decoration: BoxDecoration(
                                color: colors.secondary.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                swipeRight.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            secondaryBackground: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 18),
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                swipeLeft.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            child: tile,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),

              // Mass Selection Bottom Toolbar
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
                        12,
                        12,
                        12,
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
                            onPressed: _downloadSelected,
                          ),
                          IconButton(
                            tooltip: 'Delete downloaded',
                            icon: Icon(Icons.delete_outline_rounded,
                                color: colors.background),
                            onPressed: _deleteSelectedDownloads,
                          ),
                          IconButton(
                            tooltip: 'Bookmark selected',
                            icon: Icon(Icons.bookmark_add_rounded,
                                color: colors.background),
                            onPressed: () async {
                              final keys = Set<String>.from(_selectedIds);
                              final entry = await _ensureEntry();
                              await widget.library.upsertEntry(
                                entry.copyWith(
                                  bookmarkedChapterKeys: {
                                    ...entry.bookmarkedChapterKeys,
                                    ...keys,
                                  },
                                ),
                              );
                              if (mounted) {
                                setState(() => _selectedIds.clear());
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Mark read',
                            icon: Icon(Icons.done_all_rounded,
                                color: colors.background),
                            onPressed: () async {
                              final keys = Set<String>.from(_selectedIds);
                              setState(() => _selectedIds.clear());
                              await _markChaptersRead(keys);
                            },
                          ),
                          IconButton(
                            tooltip: 'Mark unread',
                            icon: Icon(Icons.remove_done_rounded,
                                color: colors.background),
                            onPressed: () async {
                              final keys = Set<String>.from(_selectedIds);
                              setState(() => _selectedIds.clear());
                              await _markChaptersUnread(keys);
                            },
                          ),
                          IconButton(
                            tooltip: 'Clear selection',
                            icon: Icon(Icons.close_rounded,
                                color: colors.background),
                            onPressed: () => setState(() {
                              _selectedIds.clear();
                              _lastSelectedKey = null;
                            }),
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
