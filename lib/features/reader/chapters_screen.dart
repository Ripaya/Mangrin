import 'dart:async';

import '../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/personalization/on_device_personalization_engine.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/chapter_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/chapter_download_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/personalization_service.dart';
import '../../data/services/tracking_sync_service.dart';
import '../content/widgets/content_action_pill.dart';
import '../content/widgets/content_menu_launcher.dart';
import '../content/widgets/sheets/content_source_dialogs.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/brand_primitives.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_glass.dart';
import '../shell/widgets/mangrin_selection_toolbar.dart';
import 'models/reader_settings.dart';
import 'reader_screen.dart';
import 'services/reading_session_launcher.dart';

part 'widgets/chapters_screen_actions.dart';
part 'widgets/chapters_screen_sheets.dart';
part 'widgets/chapters_screen_bars.dart';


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
    this.scanlatorChapterCounts = const {},
    this.primaryScanlator,
    this.primaryScanlatorMaxChapter,
    this.continuationScanlators = const [],
    this.matchedId,
    this.matchedTitle,
    this.confirmedChapterCount,
    this.chapterCountFromSource = false,
    this.refreshOnOpen = false,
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
  final Map<String, int> scanlatorChapterCounts;
  final String? primaryScanlator;
  final double? primaryScanlatorMaxChapter;
  final List<String> continuationScanlators;
  final String? matchedId;
  final String? matchedTitle;
  final int? confirmedChapterCount;
  final bool chapterCountFromSource;
  final bool refreshOnOpen;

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
    Map<String, int> scanlatorChapterCounts = const {},
    String? primaryScanlator,
    double? primaryScanlatorMaxChapter,
    List<String> continuationScanlators = const [],
    String? matchedId,
    String? matchedTitle,
    int? confirmedChapterCount,
    bool chapterCountFromSource = false,
    bool refreshOnOpen = false,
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
          scanlatorChapterCounts: scanlatorChapterCounts,
          primaryScanlator: primaryScanlator,
          primaryScanlatorMaxChapter: primaryScanlatorMaxChapter,
          continuationScanlators: continuationScanlators,
          matchedId: matchedId,
          matchedTitle: matchedTitle,
          confirmedChapterCount: confirmedChapterCount,
          chapterCountFromSource: chapterCountFromSource,
          refreshOnOpen: refreshOnOpen,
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
  bool _filterSortVisible = true;
  bool _showFloatingPill = false;

  bool _handleChapterScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      final px = notification.metrics.pixels;
      final delta = notification.scrollDelta ?? 0;
      final nextFloating = px > 70;
      var nextFilter = _filterSortVisible;
      if (px <= 16) {
        nextFilter = true;
      } else if (delta > 6) {
        nextFilter = false;
      } else if (delta < -6) {
        nextFilter = true;
      }
      if (nextFloating != _showFloatingPill ||
          nextFilter != _filterSortVisible) {
        setState(() {
          _showFloatingPill = nextFloating;
          _filterSortVisible = nextFilter;
        });
      }
    }
    return false;
  }

  late List<DEpisode> _chapters;
  late Source? _activeSource;
  late String? _activeLanguage;
  late List<String> _availableLanguages;
  late List<String> _scanlators;
  late Map<String, int> _scanlatorChapterCounts;
  String? _primaryScanlator;
  double? _primaryScanlatorMaxChapter;
  List<String> _continuationScanlators = const [];
  String? _matchedId;
  String? _matchedTitle;
  int? _confirmedChapterCount;
  bool _chapterCountFromSource = false;
  bool _refreshing = false;

  final ChapterDownloadService _downloads = ChapterDownloadService.shared;

  bool get _selectionMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _chapters = List<DEpisode>.from(widget.chapters);
    _activeSource = widget.source;
    _activeLanguage = widget.activeLanguage;
    _availableLanguages = List<String>.from(widget.availableLanguages);
    _scanlators = List<String>.from(widget.scanlators);
    _scanlatorChapterCounts = Map<String, int>.from(widget.scanlatorChapterCounts);
    _primaryScanlator = widget.primaryScanlator;
    _primaryScanlatorMaxChapter = widget.primaryScanlatorMaxChapter;
    _continuationScanlators = List<String>.from(widget.continuationScanlators);
    _matchedId = widget.matchedId;
    _matchedTitle = widget.matchedTitle;
    _confirmedChapterCount = widget.confirmedChapterCount;
    _chapterCountFromSource = widget.chapterCountFromSource;
    final state = widget.library.stateFor(widget.media.id);
    if (state != null) {
      unawaited(_downloads.reconcileEntryDownloads(state, widget.library));
    }
    if (widget.refreshOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refreshChapters(forceRefresh: true));
      });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showMangrinSnackBar(context, message);
  }


  void _rebuild(VoidCallback fn) => setState(fn);

  DEpisode? _targetChapterForPill({
    required TrackedEntry? tracked,
    required double chaptersReadCount,
    required double? chapterWatermark,
    required Set<String> readKeys,
    required Set<String> unreadKeys,
  }) {
    final ordered = _canonicalAscendingChapters();
    if (ordered.isEmpty) return null;
    final savedCh = tracked?.lastPageChapterNumber;
    final savedPage = tracked?.lastPageIndex;
    if (savedCh != null && savedCh > 0 && savedPage != null && savedPage > 0) {
      final savedIdx = ordered.indexWhere((ep) {
        final numVal = parseEpisodeNumber(ep, title: widget.media.title);
        return numVal != null && (numVal - savedCh).abs() < 1e-6;
      });
      if (savedIdx >= 0 &&
          !isChapterMarkedRead(
            ordered[savedIdx],
            chaptersRead: chaptersReadCount,
            chapterReadWatermark: chapterWatermark,
            readKeys: readKeys,
            unreadKeys: unreadKeys,
            title: widget.media.title,
          )) {
        return ordered[savedIdx];
      }
    }
    final idx = nextUnreadChapterIndex(
      ordered,
      chaptersReadCount,
      chapterReadWatermark: chapterWatermark,
      readKeys: readKeys,
      unreadKeys: unreadKeys,
      title: widget.media.title,
    );
    return ordered[idx];
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final anilistAuth = widget.anilistAuth ?? scope?.anilistAuth;

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          setState(() {
            _selectedIds.clear();
            _lastSelectedKey = null;
          });
        }
      },
      child: Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.library,
          _downloads,
          ?prefs,
        ]),
        builder: (context, _) {
          final displayMode =
              prefs?.chapterDisplayMode ?? ChapterDisplayMode.full;
          final swipeLeft =
              prefs?.chapterSwipeLeftAction ?? ChapterSwipeAction.toggleRead;
          final swipeRight =
              prefs?.chapterSwipeRightAction ??
              ChapterSwipeAction.toggleBookmark;
          final hideGaps = prefs?.hideMissingChapterGaps ?? false;
          final dlOnly = prefs?.downloadedOnlyMode ?? false;
          final tracked = widget.library.stateFor(widget.media.id);
          final chaptersReadCount = tracked?.chaptersRead ?? 0;
          final chapterWatermark = tracked?.chapterReadWatermark;
          final readKeys = tracked?.readChapterKeys ?? const <String>{};
          final unreadKeys = tracked?.unreadChapterKeys ?? const <String>{};
          final bookmarkedKeys =
              tracked?.bookmarkedChapterKeys ?? const <String>{};
          final downloadedKeys =
              tracked?.downloadedChapterKeys ?? const <String>{};

          final visible = _chapters.where((ep) {
            final key = chapterKey(ep);
            final epDownloaded = isChapterDownloaded(
              ep,
              downloadedKeys,
              title: widget.media.title,
            );
            if (dlOnly && !epDownloaded) return false;
            if (_selectedScanlator != null &&
                (ep.scanlator ?? '') != _selectedScanlator) {
              return false;
            }
            final isRead = isChapterMarkedRead(
              ep,
              chaptersRead: chaptersReadCount,
              chapterReadWatermark: chapterWatermark,
              readKeys: readKeys,
              unreadKeys: unreadKeys,
              title: widget.media.title,
            );
            return switch (_filter) {
              'Unread' => !isRead,
              'Read' => isRead,
              'Bookmarked' => bookmarkedKeys.contains(key),
              'Downloaded' => epDownloaded,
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
          final unreadTotal = countUnreadChapters(
            _chapters,
            chaptersRead: chaptersReadCount,
            chapterReadWatermark: chapterWatermark,
            readKeys: readKeys,
            unreadKeys: unreadKeys,
            title: widget.media.title,
          );
          final readTotal = (_chapters.length - unreadTotal).clamp(0, _chapters.length);
          final readFraction = _chapters.isEmpty
              ? 0.0
              : (readTotal / _chapters.length).clamp(0.0, 1.0);
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final isDefaultTertiary = colors.tertiary.toARGB32() ==
              MangrinColors.brandTertiary.toARGB32();
          final headerBg = isDefaultTertiary
              ? (isDark ? const Color(0xFF161614) : const Color(0xFFECEAE4))
              : colors.tertiary;
          final headerFg =
              isDefaultTertiary ? colors.onBackground : colors.onTertiary;

          final allowFloating = rows.isNotEmpty && _showFloatingPill;
          final pillTargetChapter = _targetChapterForPill(
            tracked: tracked,
            chaptersReadCount: chaptersReadCount,
            chapterWatermark: chapterWatermark,
            readKeys: readKeys,
            unreadKeys: unreadKeys,
          );
          final activeTitleDownloads = _downloads.queue
              .where(
                (t) =>
                    t.mediaId == widget.media.id &&
                    (t.status == DownloadTaskStatus.queued ||
                        t.status == DownloadTaskStatus.downloading),
              )
              .length;
          return Stack(
            children: [
              Column(
                children: [
                  CustomPaint(
                    painter: InvertedCapsulePainter(
                      color: headerBg,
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
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(
                                  Icons.arrow_back_rounded,
                                  size: 20,
                                  color: colors.onBackground,
                                ),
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
                                color: headerFg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Chapters List with Hybrid Top Pill, Static Squiggle Progress Bar & Floating Filter/Sort Pills
                  Expanded(
                    child: Stack(
                      children: [
                        NotificationListener<ScrollNotification>(
                          onNotification: _handleChapterScroll,
                          child: RefreshIndicator(
                            color: colors.primary,
                            onRefresh: () =>
                                _refreshChapters(forceRefresh: true),
                            child: CustomScrollView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              slivers: [
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      8,
                                      20,
                                      10,
                                    ),
                                    child: Column(
                                      children: [
                                        ContentActionPill(
                                          tracked: tracked,
                                          loading: _refreshing,
                                          activeDownloadCount:
                                              activeTitleDownloads,
                                          menu: _buildMenuContext(
                                            tracked,
                                            prefs,
                                            anilistAuth,
                                          ),
                                          onReadTap: pillTargetChapter == null
                                              ? null
                                              : () => _openReader(
                                                  pillTargetChapter,
                                                ),
                                        ),
                                        if (_chapters.isNotEmpty) ...[
                                          const SizedBox(height: 12),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  unreadTotal == 0
                                                      ? 'All caught up'
                                                      : '$unreadTotal unread · ${_chapters.length} total',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: colors.mutedInk,
                                                  ),
                                                ),
                                              ),
                                              if (downloadedKeys.isNotEmpty) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  '${countOfflineChapters(downloadedKeys)} offline',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: colors.secondaryInk,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          MangrinSquiggleProgressBar(
                                            value: readFraction,
                                            activeColor: colors.primary,
                                            trackColor: colors.surfaceControl,
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        _buildFilterSortRow(
                                          colors: colors,
                                          prefs: prefs,
                                          displayMode: displayMode,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (rows.isEmpty)
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        24,
                                        40,
                                        24,
                                        48,
                                      ),
                                      child: Column(
                                        children: [
                                          Icon(
                                            Icons.filter_alt_off_rounded,
                                            size: 40,
                                            color: colors.mutedInk,
                                          ),
                                          const SizedBox(height: 12),
                                          Text(
                                            _filter == 'All'
                                                ? 'No chapters found'
                                                : 'No $_filter chapters',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: colors.onBackground,
                                            ),
                                          ),
                                          if (_filter != 'All') ...[
                                            const SizedBox(height: 10),
                                            Center(
                                              child: MangrinPillButton(
                                                label: 'Clear filter',
                                                size: MangrinButtonSize.compact,
                                                tone: MangrinTone.primary,
                                                onPressed: () => setState(() {
                                                  _filter = 'All';
                                                  _showFloatingPill = false;
                                                  _filterSortVisible = true;
                                                }),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      4,
                                      16,
                                      (_selectionMode ? 156 : 24) + bottomPad,
                                    ),
                                    sliver: SliverList.separated(
                                      itemCount: rows.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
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
                                        color: colors.mutedInk,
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
                            chapterReadWatermark: chapterWatermark,
                            readKeys: readKeys,
                            unreadKeys: unreadKeys,
                            title: widget.media.title,
                          );
                          final isBookmarked = bookmarkedKeys.contains(key);
                          final isDownloaded = isChapterDownloaded(
                            ep,
                            downloadedKeys,
                            title: widget.media.title,
                          );
                          final canonical = canonicalChapterNumberKey(
                            ep,
                            title: widget.media.title,
                          );
                          final dlTask = _downloads.taskFor(
                            widget.media.id,
                            key,
                            canonicalKey: canonical,
                          );
                          final numVal =
                              parseEpisodeNumber(ep, title: widget.media.title);
                          final displayTitle =
                              displayMode == ChapterDisplayMode.compact &&
                                      numVal != null
                                  ? 'Chapter ${formatChapterNumber(numVal)}'
                                  : (ep.name ?? 'Chapter ${ep.episodeNumber}');
                          final uploadDateLabel =
                              formatChapterUploadDate(ep.dateUpload);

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
                                          color: colors.secondaryInk,
                                        )
                                      : null,
                              title: Text(
                                displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: isRead
                                      ? colors.mutedInk
                                      : colors.onBackground,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  if (uploadDateLabel != null &&
                                      uploadDateLabel.isNotEmpty)
                                    uploadDateLabel,
                                  if (ep.language != null &&
                                      ep.language!.isNotEmpty)
                                    ep.language!.toUpperCase(),
                                  if (ep.scanlator != null &&
                                      ep.scanlator!.isNotEmpty)
                                    ep.scanlator!,
                                  if (ep.altScanlators.isNotEmpty)
                                    '+${ep.altScanlators.length} ${ep.altScanlators.length == 1 ? 'group' : 'groups'}',
                                  if (tracked != null)
                                    ...(() {
                                      final saved = tracked.savedPageForChapter(
                                        chapterKey: key,
                                        chapterNumber: parseEpisodeNumber(
                                          ep,
                                          title: widget.media.title,
                                        ),
                                        sourceId: _activeSource != null
                                            ? (MahomiService
                                                    .sourceIdFromExtension(
                                                  _activeSource!.id,
                                                ) ??
                                                _activeSource!.id)
                                            : null,
                                        language: ep.language ?? _activeLanguage,
                                        scanlator: ep.scanlator,
                                      );
                                      if (saved == null || saved <= 0) {
                                        return const <String>[];
                                      }
                                      return [
                                        tracked.lastPageTotal != null
                                            ? 'p.${saved + 1}/${tracked.lastPageTotal}'
                                            : 'p.${saved + 1}',
                                      ];
                                    })(),
                                  if (isDownloaded) 'Downloaded',
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.downloading)
                                    dlTask.totalPages > 0
                                        ? '${dlTask.downloadedPages}/${dlTask.totalPages}'
                                        : 'Downloading...',
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.queued)
                                    'Queued',
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.paused)
                                    dlTask.error ?? 'Paused',
                                  if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.failed)
                                    'Failed',
                                ].join(' • '),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color:
                                      dlTask?.status ==
                                          DownloadTaskStatus.failed
                                      ? colors.primaryInk
                                      : colors.mutedInk,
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
                                        color: colors.secondaryInk,
                                      ),
                                    )
                                  else if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.queued)
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 18,
                                      color: colors.mutedInk,
                                    )
                                  else if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.paused)
                                    Icon(
                                      Icons.pause_circle_outline_rounded,
                                      size: 18,
                                      color: colors.mutedInk,
                                    )
                                  else if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.failed)
                                    IconButton(
                                      tooltip: 'Retry download',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.error_outline_rounded,
                                        size: 19,
                                        color: colors.primaryInk,
                                      ),
                                      onPressed: () => _downloads.retryTask(
                                        dlTask.mediaId,
                                        dlTask.key,
                                        library: widget.library,
                                        prefs: prefs,
                                      ),
                                    )
                                  else if (isDownloaded)
                                    Icon(
                                      Icons.download_done_rounded,
                                      size: 18,
                                      color: colors.secondaryInk,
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
                                      } else if (act == 'retry' &&
                                          dlTask != null) {
                                        _downloads.retryTask(
                                          dlTask.mediaId,
                                          dlTask.key,
                                          library: widget.library,
                                          prefs: prefs,
                                        );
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
                                        child: Text('Read till here'),
                                      ),
                                      PopupMenuItem(
                                        value: 'bookmark',
                                        child: Text(
                                          isBookmarked
                                              ? 'Remove Bookmark'
                                              : 'Bookmark',
                                        ),
                                      ),
                                      if (dlTask != null &&
                                          dlTask.status ==
                                              DownloadTaskStatus.failed)
                                        const PopupMenuItem(
                                          value: 'retry',
                                          child: Text('Retry Download'),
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
                            key: ValueKey('swipe_${key}_$index'),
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
                                color: colors.secondaryTint,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                swipeRight.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: colors.secondaryInk,
                                ),
                              ),
                            ),
                            secondaryBackground: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 18),
                              decoration: BoxDecoration(
                                color: colors.primaryTint,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                swipeLeft.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: colors.primaryInk,
                                ),
                              ),
                            ),
                            child: tile,
                          );
                                    },
                                  ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        // Floating Filter/Sort pills placed before the Read pill
                        // so they tuck cleanly behind it when scrolled away.
                        _buildFloatingFilterSortPills(
                          context: context,
                          colors: colors,
                          prefs: prefs,
                          displayMode: displayMode,
                          shown: allowFloating && _filterSortVisible,
                          topOffset: 70.0,
                        ),
                        // Hybrid floating Read+Menu pill at top (mirrors Content View's bottom pill)
                        Positioned(
                          top: 8,
                          left: 20,
                          right: 20,
                          child: IgnorePointer(
                            ignoring: !allowFloating,
                            child: AnimatedSlide(
                              offset: allowFloating
                                  ? Offset.zero
                                  : const Offset(0, -1.4),
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                              child: AnimatedOpacity(
                                opacity: allowFloating ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 200),
                                child: ContentActionPill(
                                  tracked: tracked,
                                  loading: _refreshing,
                                  activeDownloadCount: activeTitleDownloads,
                                  menu: _buildMenuContext(
                                    tracked,
                                    prefs,
                                    anilistAuth,
                                  ),
                                  onReadTap: pillTargetChapter == null
                                      ? null
                                      : () => _openReader(pillTargetChapter),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              _buildSelectionToolbar(
                context: context,
                colors: colors,
                bottomPad: bottomPad,
                visible: visible,
                chaptersReadCount: chaptersReadCount,
                chapterWatermark: chapterWatermark,
                readKeys: readKeys,
                unreadKeys: unreadKeys,
                bookmarkedKeys: bookmarkedKeys,
                downloadedKeys: downloadedKeys,
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}
