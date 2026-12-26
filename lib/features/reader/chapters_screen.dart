import 'dart:async';

import '../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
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
import '../../data/services/tracking_sync_service.dart';
import '../content/widgets/content_action_pill.dart';
import '../content/widgets/content_menu_launcher.dart';
import '../content/widgets/sheets/content_source_dialogs.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/brand_primitives.dart';
import '../stack/widgets/downloads_queue_sheet.dart';
import 'models/reader_settings.dart';
import 'reader_screen.dart';
import 'services/reading_session_launcher.dart';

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

  bool _handleChapterScroll(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16) {
        if (!_filterSortVisible) setState(() => _filterSortVisible = true);
      } else if (delta > 6 && _filterSortVisible) {
        setState(() => _filterSortVisible = false);
      } else if (delta < -6 && !_filterSortVisible) {
        setState(() => _filterSortVisible = true);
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

  Future<TrackedEntry> _ensureEntry({
    ReadingStatus status = ReadingStatus.planToRead,
  }) async {
    return widget.library.ensureState(widget.media, status: status);
  }

  Future<void> _refreshChapters({
    String? overrideSourceId,
    bool clearSource = false,
    String? overrideLanguage,
    bool clearLanguage = false,
    String? overrideScanlator,
    bool clearScanlator = false,
    bool? overrideStickToScanlator,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    bool clearManualMatch = false,
    bool forceRefresh = false,
    bool rethrowOnError = false,
  }) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    final prevSourceId = MahomiService.sourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final rawSourceId = clearSource ? null : (overrideSourceId ?? prevSourceId);
    final strictSource =
        overrideSourceId != null ||
        (!clearSource && state?.sourcePinned == true && prevSourceId != null);
    final hasForcedMatch =
        forcedMatchedId != null && forcedMatchedId.trim().isNotEmpty;
    final rawSourceChanged =
        clearSource ||
        (overrideSourceId != null && overrideSourceId != prevSourceId);
    final dropMatch =
        clearManualMatch || (rawSourceChanged && !hasForcedMatch);
    final requestLanguage = clearLanguage
        ? null
        : (overrideLanguage ?? state?.preferredLanguage ?? _activeLanguage);
    final requestPreferenceLanguage = clearLanguage
        ? null
        : (overrideLanguage ?? state?.preferredLanguage);
    final requestScanlator = clearScanlator
        ? null
        : (overrideScanlator ?? _selectedScanlator ?? state?.preferredScanlator);
    final requestPreferenceScanlator = clearScanlator
        ? null
        : (overrideScanlator ?? state?.preferredScanlator);
    final requestStick =
        overrideStickToScanlator ?? state?.stickToScanlator ?? false;
    final requestMatchedId = dropMatch
        ? null
        : (forcedMatchedId ?? _matchedId ?? state?.matchedSourceId);
    final requestMatchedUrl =
        dropMatch ? null : (forcedMatchedUrl ?? state?.matchedUrl);
    final requestMatchedSlug =
        dropMatch ? null : (forcedMatchedSlug ?? state?.matchedSlug);
    final requestMatchedTitle = dropMatch
        ? null
        : (forcedMatchedTitle ?? _matchedTitle ?? state?.matchedTitle);
    if (mounted) setState(() => _refreshing = true);
    try {
      final result = await MahomiService.shared.loadChaptersForMedia(
        widget.media,
        forcedSourceId: rawSourceId,
        strictSource: strictSource,
        overrideLanguage: requestLanguage,
        preferredScanlator: requestScanlator,
        stickToScanlator: requestStick,
        forcedMatchedId: requestMatchedId,
        forcedMatchedUrl: requestMatchedUrl,
        forcedMatchedSlug: requestMatchedSlug,
        forcedMatchedTitle: requestMatchedTitle,
        prefs: prefs,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _chapters = result.chapters;
        _activeSource = result.source;
        _activeLanguage = result.language;
        _availableLanguages = result.availableLanguages;
        _scanlators = result.scanlators;
        _scanlatorChapterCounts = result.scanlatorChapterCounts;
        _primaryScanlator = result.primaryScanlator;
        _primaryScanlatorMaxChapter = result.primaryScanlatorMaxChapter;
        _continuationScanlators = result.continuationScanlators;
        _matchedId = result.matchedId;
        _matchedTitle = result.matchedTitle;
        _confirmedChapterCount = result.confirmedChapterCount;
        _chapterCountFromSource = result.chapterCountFromSource;
      });
      await persistMahomiLoadResult(
        media: widget.media,
        result: result,
        library: widget.library,
        sourcePinned: strictSource,
        fallbackSourceId: rawSourceId,
        preferredLanguage: requestPreferenceLanguage,
        preferredScanlator: requestPreferenceScanlator,
        stickToScanlator: requestStick,
      );
    } on MahomiChallengeException catch (e) {
      if (rethrowOnError) rethrow;
      if (!mounted) return;
      final ok = await showMahomiChallengeDialog(
        context,
        e,
        title: 'Verification Needed',
      );
      if (ok == true && mounted) {
        await _refreshChapters(
          overrideSourceId: overrideSourceId,
          clearSource: clearSource,
          overrideLanguage: overrideLanguage,
          clearLanguage: clearLanguage,
          overrideScanlator: overrideScanlator,
          clearScanlator: clearScanlator,
          overrideStickToScanlator: overrideStickToScanlator,
          forcedMatchedId: forcedMatchedId,
          forcedMatchedUrl: forcedMatchedUrl,
          forcedMatchedSlug: forcedMatchedSlug,
          forcedMatchedTitle: forcedMatchedTitle,
          clearManualMatch: clearManualMatch,
          forceRefresh: forceRefresh,
        );
      } else if (ok == false && mounted) {
        _showMessage('Verification was not completed');
      }
    } on MahomiLanguageUnavailableException catch (e) {
      if (rethrowOnError) rethrow;
      if (!mounted) return;
      await _pickLanguage(
        e.availableLanguages,
        onPicked: (picked) => _refreshChapters(
          overrideSourceId: overrideSourceId,
          clearSource: clearSource,
          overrideLanguage: picked,
          overrideScanlator: overrideScanlator,
          clearScanlator: clearScanlator,
          overrideStickToScanlator: overrideStickToScanlator,
          forcedMatchedId: e.matchedId,
          forcedMatchedUrl: e.matchedUrl ?? forcedMatchedUrl,
          forcedMatchedSlug: e.matchedSlug ?? forcedMatchedSlug,
          forcedMatchedTitle: e.matchedTitle ?? forcedMatchedTitle,
          clearManualMatch: clearManualMatch,
          forceRefresh: forceRefresh,
        ),
      );
    } catch (e) {
      if (rethrowOnError) rethrow;
      _showMessage(mahomiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _pickLanguage(
    List<String> options, {
    required Future<void> Function(String picked) onPicked,
  }) async {
    final langs = options.isNotEmpty
        ? options
        : MahomiService.knownLanguages.keys.where((k) => k != 'system').toList();
    final picked = await showMahomiLanguagePickerSheet(
      context,
      availableLanguages: langs,
      title: 'Language for this title',
      selectedLanguage: _activeLanguage,
    );
    if (picked == null) return;
    await onPicked(picked);
  }

  List<DEpisode> _canonicalAscendingChapters() =>
      sortChaptersAscending(_chapters, title: widget.media.title);

  Future<void> _markChaptersRead(
    Set<String> keys, {
    bool updateWatermark = false,
  }) async {
    if (keys.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    final effectiveKeys = Set<String>.from(keys);
    final episodes = <DEpisode>[
      for (final ep in _chapters)
        if (keys.contains(chapterKey(ep))) ep,
    ];

    // Add canonical `ch:<num>` keys when auto-marking duplicates so read state
    // stays consistent across scanlators and source refreshes.
    final syncDupes = prefs?.autoMarkDuplicateChapters != false;
    final readNums = <double>{
      for (final ep in episodes)
        if (parseEpisodeNumber(ep, title: widget.media.title) != null)
          parseEpisodeNumber(ep, title: widget.media.title)!,
    };
    if (syncDupes) {
      for (final n in readNums) {
        final nk = canonicalNumberKey(n);
        if (nk != null) effectiveKeys.add(nk);
      }
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n != null && readNums.contains(n)) {
          effectiveKeys.add(chapterKey(ep));
        }
      }
    }

    final existing = await _ensureEntry();
    var progress = existing.chaptersRead;
    var watermark = existing.chapterReadWatermark ?? existing.chaptersRead;
    var maxNumMarked = 0.0;
    for (final n in readNums) {
      if (n > maxNumMarked) maxNumMarked = n;
    }

    final mergedReadKeys = {...existing.readChapterKeys, ...effectiveKeys};
    final mergedUnreadKeys = {...existing.unreadChapterKeys}
      ..removeAll(effectiveKeys);

    if (updateWatermark && maxNumMarked > 0) {
      if (maxNumMarked > watermark) watermark = maxNumMarked;
      if (maxNumMarked > progress) progress = maxNumMarked;
    } else if (readNums.isNotEmpty || mergedReadKeys.isNotEmpty) {
      watermark = advanceChapterReadWatermark(
        currentWatermark: watermark,
        chaptersRead: progress,
        readKeys: mergedReadKeys,
        unreadKeys: mergedUnreadKeys,
      );
      if (watermark > progress) progress = watermark;
    }

    final nextStatus = (existing.inStack &&
            existing.status == ReadingStatus.planToRead &&
            progress > 0)
        ? ReadingStatus.reading
        : existing.status;
    final now = DateTime.now();
    final autoStart =
        existing.startDate ??
        (progress > 0 ? DateTime(now.year, now.month, now.day) : null);

    final updated = existing.copyWith(
      status: nextStatus,
      chaptersRead: progress,
      chapterReadWatermark: watermark,
      startDate: autoStart,
      readChapterKeys: mergedReadKeys,
      unreadChapterKeys: mergedUnreadKeys,
      lastReadAt:
          prefs?.incognitoMode == true ? existing.lastReadAt : now,
    );

    final progressChanged =
        existing.chaptersRead != progress || existing.status != nextStatus;
    if (existing.inStack &&
        progressChanged &&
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
      await widget.library.upsertControlState(updated);
    }
  }

  Future<void> _markChaptersUnread(Set<String> keys) async {
    if (keys.isEmpty) return;
    final entry = await _ensureEntry();
    final effectiveKeys = Set<String>.from(keys);
    double? lowestUnreadNum;
    for (final ep in _chapters) {
      if (!keys.contains(chapterKey(ep))) continue;
      final numVal = parseEpisodeNumber(ep, title: widget.media.title);
      if (numVal != null &&
          (lowestUnreadNum == null || numVal < lowestUnreadNum)) {
        lowestUnreadNum = numVal;
      }
      final nk = canonicalChapterNumberKey(ep, title: widget.media.title);
      if (nk != null) effectiveKeys.add(nk);
    }
    var nextWatermark = entry.chapterReadWatermark;
    if (lowestUnreadNum != null &&
        nextWatermark != null &&
        lowestUnreadNum <= nextWatermark + 1e-9) {
      // Lower the contiguous watermark to the highest chapter strictly below
      // the newly-unread chapter so progress reflects the gap.
      var lowered = 0.0;
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n != null && n < lowestUnreadNum - 1e-9 && n > lowered) {
          lowered = n;
        }
      }
      nextWatermark = lowered;
    }
    await widget.library.upsertControlState(
      entry.copyWith(
        chapterReadWatermark: nextWatermark,
        readChapterKeys: {...entry.readChapterKeys}..removeAll(effectiveKeys),
        unreadChapterKeys: {...entry.unreadChapterKeys, ...effectiveKeys},
      ),
    );
  }

  Future<void> _markPreviousRead(DEpisode targetEp) async {
    final ordered = _canonicalAscendingChapters();
    final targetKey = chapterKey(targetEp);
    final idx = ordered.indexWhere((ep) => chapterKey(ep) == targetKey);
    if (idx < 0) return;
    final keys = {for (var i = 0; i <= idx; i++) chapterKey(ordered[i])};
    await _markChaptersRead(keys, updateWatermark: true);
  }

  Future<void> _markReadTillSelection() async {
    if (_selectedIds.isEmpty) return;
    final targets = chaptersUpToSelection(
      _chapters,
      _selectedIds,
      title: widget.media.title,
    );
    if (targets.isEmpty) return;
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _lastSelectedKey = null;
      });
    }
    await _markChaptersRead(
      {for (final ep in targets) chapterKey(ep)},
      updateWatermark: true,
    );
  }

  Future<void> _toggleRead(DEpisode ep) async {
    final key = chapterKey(ep);
    final existing = widget.library.stateFor(widget.media.id);
    final currentlyRead = isChapterMarkedRead(
      ep,
      chaptersRead: existing?.chaptersRead ?? 0,
      chapterReadWatermark: existing?.chapterReadWatermark,
      readKeys: existing?.readChapterKeys ?? const {},
      unreadKeys: existing?.unreadChapterKeys ?? const {},
      title: widget.media.title,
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
    await widget.library.upsertControlState(
      entry.copyWith(bookmarkedChapterKeys: tags),
    );
  }

  Future<void> _maybePromptBatteryOptimization(
    AppPreferencesRepository? prefs,
  ) async {
    if (prefs == null || prefs.batteryOptPrompted) return;
    final ignoring =
        await NativePlatformService.instance.isIgnoringBatteryOptimizations();
    await prefs.markBatteryOptPrompted();
    if (ignoring || !mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Background Downloads'),
        content: const Text(
          'Allow unrestricted battery usage so Mangrin can finish downloading chapters reliably in the background.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allow == true) {
      await NativePlatformService.instance.requestIgnoreBatteryOptimizations();
    }
  }

  Future<void> _toggleDownload(DEpisode ep) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final key = chapterKey(ep);
    final canonical = canonicalChapterNumberKey(ep, title: widget.media.title);
    final entry = await _ensureEntry();
    final isDl = isChapterDownloaded(
          ep,
          entry.downloadedChapterKeys,
          title: widget.media.title,
        ) ||
        await _downloads.isChapterDownloadedOnDisk(
          entry.id,
          key,
          canonicalKey: canonical,
        );
    if (isDl) {
      await _downloads.deleteDownloadedChapter(
        mediaId: entry.id,
        key: key,
        canonicalKey: canonical,
        library: widget.library,
      );
      _showMessage('Download removed');
    } else {
      final activeSource = _activeSource ?? widget.source;
      final dlSourceId = MahomiService.sourceIdFromExtension(
        activeSource?.id ?? entry.sourceExtensionId,
      );
      if (activeSource?.id == 'offline' && dlSourceId == null) {
        _showMessage('Connect to a source first to download chapters');
        return;
      }
      await _maybePromptBatteryOptimization(prefs);
      final queued = await _downloads.enqueueChapter(
        entry: entry,
        episode: ep,
        library: widget.library,
        prefs: prefs,
        sourceId: dlSourceId,
        pageLoader: _downloadPageLoader(prefs),
      );
      _showMessage(
        queued ? 'Added to download queue' : 'Already downloaded or queued',
      );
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
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _lastSelectedKey = null;
    });
    final activeSource = _activeSource ?? widget.source;
    final dlSourceId = MahomiService.sourceIdFromExtension(
      activeSource?.id ?? entry.sourceExtensionId,
    );
    if (activeSource?.id == 'offline' && dlSourceId == null) {
      _showMessage('Connect to a source first to download chapters');
      return;
    }
    await _maybePromptBatteryOptimization(prefs);
    final added = await _downloads.enqueueMultiple(
      entry: entry,
      episodes: episodes,
      library: widget.library,
      prefs: prefs,
      sourceId: dlSourceId,
      pageLoader: _downloadPageLoader(prefs),
    );
    if (added == 0) {
      _showMessage('Selected chapters are already downloaded or queued');
    } else if (added < episodes.length) {
      _showMessage(
        'Queued $added chapter(s) (${episodes.length - added} already saved/queued)',
      );
    } else {
      _showMessage('Queued $added chapter(s)');
    }
  }

  Future<void> _deleteSelectedDownloads() async {
    if (_selectedIds.isEmpty) return;
    final keys = Set<String>.from(_selectedIds);
    final selectedEpisodes = _chapters
        .where((e) => keys.contains(chapterKey(e)))
        .toList();
    setState(() {
      _selectedIds.clear();
      _lastSelectedKey = null;
    });
    var removed = 0;
    final handled = <String>{};
    for (final ep in selectedEpisodes) {
      final k = chapterKey(ep);
      handled.add(k);
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: k,
        canonicalKey: canonicalChapterNumberKey(ep, title: widget.media.title),
        library: widget.library,
      );
      removed++;
    }
    for (final k in keys) {
      if (handled.contains(k)) continue;
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: k,
        library: widget.library,
      );
      removed++;
    }
    _showMessage('Removed $removed download(s)');
  }

  void _openManageSheet(
    TrackedEntry? tracked,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
  ) {
    ContentMenuLauncher.showMenu(
      context,
      menu: ContentMenuContext(
        media: tracked?.media ?? widget.media,
        library: widget.library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        chapters: _chapters,
        activeLanguage: _activeLanguage,
        availableLanguages: _availableLanguages,
        scanlators: _scanlators,
        scanlatorChapterCounts: _scanlatorChapterCounts,
        primaryScanlator: _primaryScanlator,
        activeScanlator: _selectedScanlator ?? tracked?.preferredScanlator,
        matchedSourceId: _matchedId,
        matchedTitle: _matchedTitle,
        confirmedChapterCount: _confirmedChapterCount,
        chapterCountFromSource: _chapterCountFromSource,
        onSourceChanged: ({
          String? sourceId,
          bool clearSource = false,
          String? language,
          bool clearLanguage = false,
          String? scanlator,
          bool clearScanlator = false,
          bool? stickToScanlator,
          MahomiSearchCandidate? manualMatch,
          bool clearManualMatch = false,
        }) async {
          if (mounted) {
            setState(
              () => _selectedScanlator = clearScanlator ? null : scanlator,
            );
          }
          await _refreshChapters(
            overrideSourceId: clearSource ? null : sourceId,
            clearSource: clearSource,
            overrideLanguage: clearLanguage ? null : language,
            clearLanguage: clearLanguage,
            overrideScanlator: clearScanlator ? null : scanlator,
            clearScanlator: clearScanlator,
            overrideStickToScanlator: stickToScanlator,
            forcedMatchedId: manualMatch?.id,
            forcedMatchedUrl: manualMatch?.url,
            forcedMatchedSlug: manualMatch?.slug,
            forcedMatchedTitle: manualMatch?.title,
            clearManualMatch: clearManualMatch,
            forceRefresh: true,
            rethrowOnError: true,
          );
        },
        ensureChaptersLoaded: () async => _chapters,
      ),
    );
  }

  Future<void> _openFilterSheet(
    AppPreferencesRepository? prefs,
    ChapterDisplayMode displayMode,
  ) async {
    final colors = MangrinColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.tertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Filter',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in const [
                      'All',
                      'Unread',
                      'Read',
                      'Bookmarked',
                      'Downloaded',
                    ])
                      ChoiceChip(
                        label: Text(f),
                        selected: _filter == f,
                        selectedColor: colors.primary.withValues(alpha: 0.18),
                        onSelected: (_) {
                          setState(() => _filter = f);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                if (prefs != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Display Mode',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.tertiary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: ChapterDisplayMode.values.map((m) {
                      final active = prefs.chapterDisplayMode == m;
                      return ChoiceChip(
                        label: Text(m.label),
                        selected: active,
                        selectedColor: colors.secondary.withValues(alpha: 0.35),
                        onSelected: (_) {
                          prefs.setChapterDisplayMode(m);
                          setModalState(() {});
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSortSheet() async {
    final colors = MangrinColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.tertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Sort',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 10),
                for (final option in const ['Number', 'Source'])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'By $option',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    leading: Icon(
                      _sortBy == option
                          ? (_newestFirst
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded)
                          : Icons.sort_rounded,
                      color: _sortBy == option
                          ? colors.primary
                          : colors.tertiary,
                    ),
                    trailing: _sortBy == option
                        ? Text(
                            _newestFirst ? 'Newest' : 'Oldest',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: colors.primary,
                            ),
                          )
                        : null,
                    onTap: () {
                      setState(() {
                        if (_sortBy == option) {
                          _newestFirst = !_newestFirst;
                        } else {
                          _sortBy = option;
                        }
                      });
                      setModalState(() {});
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<List<PageUrl>> Function(DEpisode) _mahomiPageLoader(
    String? sourceExtensionId,
    AppPreferencesRepository? prefs,
  ) {
    final sourceId = MahomiService.sourceIdFromExtension(sourceExtensionId);
    return (episode) => MahomiService.shared.getChapterPages(
          episode,
          prefs: prefs,
          sourceId: sourceId,
        );
  }

  Future<List<PageUrl>> Function(DEpisode) _downloadPageLoader(
    AppPreferencesRepository? prefs,
  ) {
    final activeSource = _activeSource ?? widget.source;
    return _mahomiPageLoader(activeSource?.id, prefs);
  }

  void _openReader(DEpisode episode) {
    final activeSource = _activeSource ?? widget.source;
    if (activeSource == null || _chapters.isEmpty) {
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
    final ctrl = ReadingSessionLauncher.buildController(
      media: widget.media,
      source: activeSource,
      orderedChapters: ordered,
      initialChapterIndex: initialIdx >= 0 ? initialIdx : 0,
      library: widget.library,
      prefs: prefs,
      anilistAuth: auth,
      downloads: _downloads,
      pageLoader: activeSource.id == 'offline'
          ? (_) async => const []
          : ((activeSource.id?.startsWith('mahomi') ?? false)
                ? _mahomiPageLoader(activeSource.id, prefs)
                : null),
      downloadPageLoader: activeSource.id == 'offline'
          ? null
          : _downloadPageLoader(prefs),
      primaryScanlator: _primaryScanlator,
      primaryScanlatorMaxChapter: _primaryScanlatorMaxChapter,
      continuationScanlators: _continuationScanlators,
      onScanlatorLimitReached: ({
        required String currentScanlator,
        required String nextScanlator,
        required double limitChapter,
      }) =>
          showScanlatorLimitDialog(
        context,
        currentScanlator: currentScanlator,
        nextScanlator: nextScanlator,
        limitChapter: limitChapter,
      ),
      onContinueWithScanlator: (nextScanlator) async {
        final st = widget.library.stateFor(widget.media.id);
        final prevLimit = _primaryScanlatorMaxChapter;
        if (st != null) {
          await widget.library.upsertControlState(
            st.copyWith(stickToScanlator: false),
          );
        }
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        await _refreshChapters(
          overrideStickToScanlator: false,
          clearScanlator: true,
          forceRefresh: true,
        );
        if (mounted && _chapters.isNotEmpty) {
          final asc = _canonicalAscendingChapters();
          var nextIdx = asc.indexWhere((c) {
            final scanMatch = (c.scanlator ?? '').trim().toLowerCase() ==
                nextScanlator.trim().toLowerCase();
            final numVal = parseEpisodeNumber(c, title: widget.media.title);
            if (prevLimit != null && numVal != null) {
              return scanMatch && numVal > prevLimit + 1e-6;
            }
            return scanMatch;
          });
          if (nextIdx < 0 && prevLimit != null) {
            nextIdx = asc.indexWhere((c) {
              final numVal = parseEpisodeNumber(c, title: widget.media.title);
              return numVal != null && numVal > prevLimit + 1e-6;
            });
          }
          _openReader(asc[nextIdx >= 0 ? nextIdx : asc.length - 1]);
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
                          IconButton(
                            tooltip: 'Downloads Queue',
                            icon: Badge(
                              isLabelVisible: _downloads.activeCount > 0,
                              label: Text('${_downloads.activeCount}'),
                              child: Icon(
                                Icons.download_for_offline_rounded,
                                color: headerFg,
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

                  // Top snapped pill + live progress summary (synced with Content View)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                    child: Column(
                      children: [
                        ContentActionPill(
                          tracked: tracked,
                          loading: _refreshing,
                          activeDownloadCount: activeTitleDownloads,
                          onMenuTap: () => _openManageSheet(
                            tracked,
                            prefs,
                            anilistAuth,
                          ),
                          onReadTap: _chapters.isEmpty
                              ? null
                              : () {
                                  final ordered = _canonicalAscendingChapters();
                                  if (ordered.isEmpty) return;
                                  final idx = nextUnreadChapterIndex(
                                    ordered,
                                    chaptersReadCount,
                                    chapterReadWatermark: chapterWatermark,
                                    readKeys: readKeys,
                                    unreadKeys: unreadKeys,
                                    title: widget.media.title,
                                  );
                                  _openReader(ordered[idx]);
                                },
                        ),
                        if (_chapters.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Text(
                                unreadTotal == 0
                                    ? 'All caught up'
                                    : '$unreadTotal unread · ${_chapters.length} total',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: colors.mutedInk,
                                ),
                              ),
                              const Spacer(),
                              if (downloadedKeys.isNotEmpty)
                                Text(
                                  '${countOfflineChapters(downloadedKeys)} offline',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: colors.secondaryInk,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(end: readFraction),
                              duration: MangrinSpecs.normalAnim,
                              curve: Curves.easeOutCubic,
                              builder: (_, val, _) => LinearProgressIndicator(
                                value: val,
                                minHeight: 4,
                                backgroundColor:
                                    colors.tertiary.withValues(alpha: 0.18),
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Chapters List with Floating Auto-Hiding Filter & Sort Pills
                  Expanded(
                    child: Stack(
                      children: [
                        NotificationListener<ScrollNotification>(
                          onNotification: _handleChapterScroll,
                          child: RefreshIndicator(
                            color: colors.primary,
                            onRefresh: () =>
                                _refreshChapters(forceRefresh: true),
                            child: rows.isEmpty
                                ? ListView(
                                    physics:
                                        const AlwaysScrollableScrollPhysics(
                                      parent: BouncingScrollPhysics(),
                                    ),
                                    padding: const EdgeInsets.fromLTRB(
                                      24,
                                      96,
                                      24,
                                      48,
                                    ),
                                    children: [
                                      Icon(
                                        Icons.filter_alt_off_rounded,
                                        size: 40,
                                        color: colors.tertiary
                                            .withValues(alpha: 0.6),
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
                                          child: TextButton(
                                            onPressed: () =>
                                                setState(() => _filter = 'All'),
                                            child: Text(
                                              'Clear filter',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: colors.primary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  )
                                : ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: EdgeInsets.fromLTRB(
                                16,
                                58,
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
                                      ? colors.tertiary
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
                                      ? colors.primary
                                      : colors.tertiary,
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
                                  else if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.queued)
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 18,
                                      color: colors.tertiary,
                                    )
                                  else if (dlTask != null &&
                                      dlTask.status ==
                                          DownloadTaskStatus.paused)
                                    Icon(
                                      Icons.pause_circle_outline_rounded,
                                      size: 18,
                                      color: colors.tertiary,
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
                                        color: colors.primary,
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
                        // Floating auto-hiding Filter & Sort pills
                        Positioned(
                          top: 8,
                          left: 20,
                          right: 20,
                          child: IgnorePointer(
                            ignoring: !_filterSortVisible,
                            child: AnimatedSlide(
                              offset: _filterSortVisible
                                  ? Offset.zero
                                  : const Offset(0, -1.5),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: AnimatedOpacity(
                                opacity: _filterSortVisible ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 180),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Material(
                                        color: _filter != 'All'
                                            ? colors.primary
                                            : colors.surfaceElevated,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        elevation: 4,
                                        shadowColor: Colors.black
                                            .withValues(alpha: 0.22),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: () => _openFilterSheet(
                                            prefs,
                                            displayMode,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  Icons.filter_list_rounded,
                                                  size: 18,
                                                  color: _filter != 'All'
                                                      ? Colors.white
                                                      : colors.onBackground,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    _filter == 'All'
                                                        ? 'Filter'
                                                        : 'Filter · $_filter',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.5,
                                                      color: _filter != 'All'
                                                          ? Colors.white
                                                          : colors.onBackground,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Material(
                                        color: colors.surfaceElevated,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        elevation: 4,
                                        shadowColor: Colors.black
                                            .withValues(alpha: 0.22),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: _openSortSheet,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  _newestFirst
                                                      ? Icons
                                                          .arrow_downward_rounded
                                                      : Icons
                                                          .arrow_upward_rounded,
                                                  size: 18,
                                                  color: colors.onBackground,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    'Sort · $_sortBy',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.5,
                                                      color:
                                                          colors.onBackground,
                                                    ),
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
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Stack-style floating capsule selection toolbar
              Positioned(
                left: 16,
                right: 16,
                bottom: 20 + bottomPad,
                child: IgnorePointer(
                  ignoring: !_selectionMode,
                  child: AnimatedSlide(
                    offset:
                        _selectionMode ? Offset.zero : const Offset(0, 1.5),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _selectionMode ? 1.0 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      child: Builder(
                        builder: (context) {
                        var dlCount = 0;
                        var nonDlCount = 0;
                        var readCount = 0;
                        var unreadCount = 0;
                        var bmCount = 0;
                        var unbmCount = 0;

                        for (final ep in _chapters) {
                          final key = chapterKey(ep);
                          if (!_selectedIds.contains(key)) continue;
                          if (isChapterDownloaded(
                            ep,
                            downloadedKeys,
                            title: widget.media.title,
                          )) {
                            dlCount++;
                          } else {
                            nonDlCount++;
                          }
                          final isRead = isChapterMarkedRead(
                            ep,
                            chaptersRead: chaptersReadCount,
                            chapterReadWatermark: chapterWatermark,
                            readKeys: readKeys,
                            unreadKeys: unreadKeys,
                            title: widget.media.title,
                          );
                          if (isRead) {
                            readCount++;
                          } else {
                            unreadCount++;
                          }
                          if (bookmarkedKeys.contains(key)) {
                            bmCount++;
                          } else {
                            unbmCount++;
                          }
                        }

                        // Majority decides; ties / confusion default to Download,
                        // Mark Read, and Bookmark respectively.
                        final showDelete = dlCount > nonDlCount;
                        final showMarkUnread = readCount > unreadCount;
                        final showRemoveBookmark = bmCount > unbmCount;
                        final allVisibleSelected = visible.isNotEmpty &&
                            visible.every(
                              (e) => _selectedIds.contains(chapterKey(e)),
                            );

                        final barBg = colors.onBackground;
                        final fg = colors.background;

                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: barBg,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.24),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: fg.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${_selectedIds.length}',
                                  style: TextStyle(
                                    color: fg,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: showDelete
                                    ? 'Delete downloads'
                                    : 'Download selected',
                                icon: Icon(
                                  showDelete
                                      ? Icons.delete_outline_rounded
                                      : Icons.download_rounded,
                                  color: showDelete ? colors.primary : fg,
                                ),
                                onPressed: showDelete
                                    ? _deleteSelectedDownloads
                                    : _downloadSelected,
                              ),
                              IconButton(
                                tooltip: showRemoveBookmark
                                    ? 'Remove bookmark'
                                    : 'Bookmark selected',
                                icon: Icon(
                                  showRemoveBookmark
                                      ? Icons.bookmark_remove_rounded
                                      : Icons.bookmark_add_rounded,
                                  color: fg,
                                ),
                                onPressed: () async {
                                  final keys = Set<String>.from(_selectedIds);
                                  final entry = await _ensureEntry();
                                  final nextBm = {
                                    ...entry.bookmarkedChapterKeys,
                                  };
                                  if (showRemoveBookmark) {
                                    nextBm.removeAll(keys);
                                  } else {
                                    nextBm.addAll(keys);
                                  }
                                  await widget.library.upsertControlState(
                                    entry.copyWith(
                                      bookmarkedChapterKeys: nextBm,
                                    ),
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _selectedIds.clear();
                                      _lastSelectedKey = null;
                                    });
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Read till here',
                                icon: Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: fg,
                                ),
                                onPressed: _markReadTillSelection,
                              ),
                              IconButton(
                                tooltip: showMarkUnread
                                    ? 'Mark unread'
                                    : 'Mark read',
                                icon: Icon(
                                  showMarkUnread
                                      ? Icons.remove_done_rounded
                                      : Icons.done_all_rounded,
                                  color: fg,
                                ),
                                onPressed: () async {
                                  final keys = Set<String>.from(_selectedIds);
                                  setState(() {
                                    _selectedIds.clear();
                                    _lastSelectedKey = null;
                                  });
                                  if (showMarkUnread) {
                                    await _markChaptersUnread(keys);
                                  } else {
                                    await _markChaptersRead(keys);
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: allVisibleSelected
                                    ? 'Deselect all'
                                    : 'Select all',
                                icon: Icon(
                                  allVisibleSelected
                                      ? Icons.deselect_rounded
                                      : Icons.select_all_rounded,
                                  color: fg,
                                ),
                                onPressed: () => setState(() {
                                  if (allVisibleSelected) {
                                    _selectedIds.clear();
                                    _lastSelectedKey = null;
                                  } else {
                                    for (final ep in visible) {
                                      _selectedIds.add(chapterKey(ep));
                                    }
                                    if (visible.isNotEmpty) {
                                      _lastSelectedKey =
                                          chapterKey(visible.last);
                                    }
                                  }
                                }),
                              ),
                              IconButton(
                                tooltip: 'Clear selection',
                                icon: Icon(Icons.close_rounded, color: fg),
                                onPressed: () => setState(() {
                                  _selectedIds.clear();
                                  _lastSelectedKey = null;
                                }),
                              ),
                            ],
                          ),
                        );
                      },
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
