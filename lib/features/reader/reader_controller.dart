import 'dart:async';
import 'dart:typed_data';

import '../../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/chapter_utils.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/mahomi/mahomi_models.dart';
import '../../../data/services/source_router.dart';
import 'models/reader_settings.dart';
import 'services/reader_chapter_cache.dart';

export 'models/reader_settings.dart' show ReaderFitMode, ReaderMode;

/// Controller managing chapter loading, in-memory page caching, offline local
/// chapter loading, reading settings (global + per-series override),
/// skip-read rules, and overlay state for [ReaderScreen].
class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.source,
    required this.chapters,
    int initialChapterIndex = 0,
    int initialPageIndex = 0,
    ReaderMode? initialMode,
    ReaderFitMode? initialFitMode,
    ReaderSettings? initialSettings,
    this.hasSeriesOverride = false,
    this.mediaId,
    this.mediaTitle,
    this.activeLanguage,
    this.activeScanlator,
    this.library,
    this.onChapterChanged,
    this.prefs,
    this.pageLoader,
    this.primaryScanlator,
    this.primaryScanlatorMaxChapter,
    this.continuationScanlators = const [],
    this.onScanlatorLimitReached,
    this.onContinueWithScanlator,
    ReaderChapterCache? cache,
    ChapterDownloadService? downloads,
  })  : _currentChapterIndex = initialChapterIndex.clamp(
          0,
          chapters.isEmpty ? 0 : chapters.length - 1,
        ),
        _pendingInitialPageIndex = initialPageIndex > 0 ? initialPageIndex : null,
        _settings = (initialSettings ??
                prefs?.readerSettings ??
                const ReaderSettings())
            .copyWith(
          mode: initialMode,
          fitMode: initialFitMode,
        ),
        _cache = cache ?? ReaderChapterCache(),
        _downloads = downloads ?? ChapterDownloadService.shared;

  final Source source;
  /// Expected in canonical ascending order (`old → new`) so Prev = earlier,
  /// Next = later.
  final List<DEpisode> chapters;
  final String? mediaId;
  final String? mediaTitle;
  final String? activeLanguage;
  final String? activeScanlator;
  final LibraryRepository? library;
  final ValueChanged<DEpisode>? onChapterChanged;
  final AppPreferencesRepository? prefs;
  final Future<List<PageUrl>> Function(DEpisode chapter)? pageLoader;
  final String? primaryScanlator;
  final double? primaryScanlatorMaxChapter;
  final List<String> continuationScanlators;
  /// Invoked when the user finishes/advances past [primaryScanlator]'s limit
  /// and another scanlator has posted further chapters. Return `true` to
  /// continue with the new scanlator, `false` to stick to the current one.
  final Future<bool> Function({
    required String currentScanlator,
    required String nextScanlator,
    required double limitChapter,
  })? onScanlatorLimitReached;
  final Future<void> Function(String nextScanlator)? onContinueWithScanlator;
  bool _allowScanlatorSwitch = false;
  bool _promptedScanlatorSwitch = false;
  final ReaderChapterCache _cache;
  final ChapterDownloadService _downloads;

  int _currentChapterIndex;
  int _currentPageIndex = 0;
  int? _pendingInitialPageIndex;
  Timer? _pageSaveDebounce;
  ReaderSettings _settings;
  bool hasSeriesOverride;
  bool _overlayVisible = true;
  bool _loading = false;
  String? _error;
  int? _failedChapterIndex;
  bool _challengeBlocked = false;
  String? _challengeSourceId;
  List<PageUrl> _pages = const [];
  List<Uint8List>? _localPages;
  final Map<String, List<PageUrl>> _chapterPagesCache = {};
  final Map<String, Future<List<PageUrl>>> _pageRequests = {};
  final Set<String> _prefetchingChapters = {};
  final Set<String> _reportedReadKeys = {};
  bool _disposed = false;
  int _loadToken = 0;
  int _pageTurnCounter = 0;

  /// Marks [currentChapter] finished only when the user finishes reading it
  /// (reaching the final page or advancing past a single-page/final page).
  void _reportChapterFinished() {
    final chapter = currentChapter;
    if (chapter == null || _pages.isEmpty || _error != null) return;
    final key = chapterKey(chapter);
    if (_reportedReadKeys.contains(key)) {
      if (mediaId != null && library != null) {
        final entry = library!.stateFor(mediaId!);
        final markedRead = entry != null &&
            isChapterMarkedRead(
              chapter,
              chaptersRead: entry.chaptersRead,
              chapterReadWatermark: entry.chapterReadWatermark,
              readKeys: entry.readChapterKeys,
              unreadKeys: entry.unreadChapterKeys,
              title: mediaTitle,
            );
        if (markedRead) return;
        _reportedReadKeys.remove(key);
      } else {
        return;
      }
    }
    _reportedReadKeys.add(key);
    onChapterChanged?.call(chapter);
  }

  int get currentChapterIndex => _currentChapterIndex;
  int get currentPageIndex => _currentPageIndex;
  ReaderSettings get settings => _settings;
  ReaderMode get readerMode => _settings.mode;
  ReaderFitMode get fitMode => _settings.fitMode;
  bool get overlayVisible => _overlayVisible;
  bool get loading => _loading;
  String? get error => _error;
  int? get failedChapterIndex => _failedChapterIndex;
  bool get challengeBlocked => _challengeBlocked;
  String? get challengeSourceId => _challengeSourceId;
  List<PageUrl> get pages => _pages;
  bool get isUsingLocalPages => _localPages != null;
  int get pageTurnCounter => _pageTurnCounter;
  ReaderChapterCache get cache => _cache;
  double get readingProgress =>
      _pages.isEmpty ? 0.0 : ((_currentPageIndex + 1) / _pages.length).clamp(0.0, 1.0);

  DEpisode? get currentChapter =>
      chapters.isEmpty ? null : chapters[_currentChapterIndex];

  bool get hasNextChapter =>
      _findNextChapterIndex() != null ||
      (continuationScanlators.isNotEmpty &&
          primaryScanlator != null &&
          primaryScanlatorMaxChapter != null &&
          !_promptedScanlatorSwitch &&
          _currentChapterIndex == chapters.length - 1);
  bool get hasPreviousChapter => _findPreviousChapterIndex() != null;

  int? _findNextChapterIndex() {
    if (_currentChapterIndex + 1 >= chapters.length) return null;
    if (!_settings.skipReadChapters || mediaId == null || library == null) {
      return _currentChapterIndex + 1;
    }
    final entry = library!.stateFor(mediaId!);
    for (var i = _currentChapterIndex + 1; i < chapters.length; i++) {
      final read = entry != null &&
          isChapterMarkedRead(
            chapters[i],
            chaptersRead: entry.chaptersRead,
            chapterReadWatermark: entry.chapterReadWatermark,
            readKeys: entry.readChapterKeys,
            unreadKeys: entry.unreadChapterKeys,
            title: mediaTitle,
          );
      if (!read) return i;
    }
    return null;
  }

  int? _findPreviousChapterIndex() {
    if (_currentChapterIndex <= 0) return null;
    if (!_settings.skipReadChapters || mediaId == null || library == null) {
      return _currentChapterIndex - 1;
    }
    final entry = library!.stateFor(mediaId!);
    for (var i = _currentChapterIndex - 1; i >= 0; i--) {
      final read = entry != null &&
          isChapterMarkedRead(
            chapters[i],
            chaptersRead: entry.chaptersRead,
            chapterReadWatermark: entry.chapterReadWatermark,
            readKeys: entry.readChapterKeys,
            unreadKeys: entry.unreadChapterKeys,
            title: mediaTitle,
          );
      if (!read) return i;
    }
    return null;
  }

  Uint8List? localBytesAt(int index) {
    final local = _localPages;
    if (local == null || index < 0 || index >= local.length) return null;
    return local[index];
  }

  Future<Uint8List> loadPageBytes(int index) {
    final local = localBytesAt(index);
    if (local != null) return Future<Uint8List>.value(local);
    return _cache.getOrFetch(_pages[index]);
  }

  Future<void> loadCurrentChapter() => loadChapter(_currentChapterIndex);

  Future<void> retryLastLoad() =>
      loadChapter(_failedChapterIndex ?? _currentChapterIndex);

  void clearError() {
    if (_error == null && !_challengeBlocked && _failedChapterIndex == null) {
      return;
    }
    _error = null;
    _failedChapterIndex = null;
    _challengeBlocked = false;
    _challengeSourceId = null;
    _notify();
  }

  Future<List<PageUrl>> _loadPagesForChapter(DEpisode chapter) {
    final key = chapterKey(chapter);
    final cached = _chapterPagesCache[key];
    if (cached != null) return Future<List<PageUrl>>.value(cached);
    final pending = _pageRequests[key];
    if (pending != null) return pending;
    late final Future<List<PageUrl>> future;
    future = () async {
      try {
        final raw = pageLoader != null
            ? await pageLoader!(chapter)
            : await SourceRouter.getChapterPages(
                chapter,
                prefs: prefs,
                sourceId: source.id,
              );
        if (_disposed) return const <PageUrl>[];
        final fetched = raw
            .where((p) => p.url.trim().isNotEmpty)
            .toList(growable: false);
        if (fetched.isNotEmpty) {
          if (_chapterPagesCache.length >= 60) {
            _chapterPagesCache.remove(_chapterPagesCache.keys.first);
          }
          _chapterPagesCache[key] = fetched;
        }
        return fetched;
      } finally {
        if (identical(_pageRequests[key], future)) {
          _pageRequests.remove(key);
        }
      }
    }();
    _pageRequests[key] = future;
    return future;
  }

  void _prefetchNextChapter() {
    if (_disposed) return;
    final nextIndex = _findNextChapterIndex();
    if (nextIndex == null) return;
    final chapter = chapters[nextIndex];
    final key = chapterKey(chapter);
    final canonical = canonicalChapterNumberKey(chapter, title: mediaTitle);
    if (_prefetchingChapters.contains(key)) return;
    _prefetchingChapters.add(key);
    unawaited(() async {
      try {
        if (mediaId != null) {
          final downloaded = await _downloads.isChapterDownloadedOnDisk(
            mediaId!,
            key,
            canonicalKey: canonical,
          );
          if (_disposed || downloaded) return;
        }
        final pages = await _loadPagesForChapter(chapter);
        if (_disposed || pages.isEmpty || _settings.preloadPages <= 0) return;
        final maxPages = (_settings.preloadPages + 1).clamp(1, 12);
        _cache.prefetchChapter(key, pages, maxPages: maxPages);
      } catch (_) {
        // Prefetching is best-effort and never surfaces errors.
      } finally {
        _prefetchingChapters.remove(key);
      }
    }());
  }

  Future<void> loadChapter(int index) async {
    if (_disposed || chapters.isEmpty || index < 0 || index >= chapters.length) {
      return;
    }
    _pageSaveDebounce?.cancel();
    final token = ++_loadToken;
    final chapter = chapters[index];
    final key = chapterKey(chapter);

    // Keep previously displayed pages/chapter visible while the next chapter
    // resolves; switch only once pages are ready (or surface an error).
    _loading = true;
    _error = null;
    _failedChapterIndex = null;
    _challengeBlocked = false;
    _challengeSourceId = null;
    _notify();

    // 1. Offline local files (CBZ / folder) always load first — including
    // chapters downloaded from a different source via canonicalKey fallback.
    if (mediaId != null) {
      final canonical = canonicalChapterNumberKey(chapter, title: mediaTitle);
      final local = await _downloads.loadLocalChapterPages(
        mediaId!,
        key,
        canonicalKey: canonical,
      );
      if (_disposed || token != _loadToken) return;
      if (local != null && local.isNotEmpty) {
        final resumePage = _pendingInitialPageIndex != null
            ? _pendingInitialPageIndex!.clamp(0, local.length - 1)
            : 0;
        _pendingInitialPageIndex = null;
        _currentChapterIndex = index;
        _currentPageIndex = resumePage;
        _localPages = local;
        _pages = List.generate(
          local.length,
          (i) => PageUrl('local://$key/$i'),
          growable: false,
        );
        _cache.activateChapter(key);
        for (var i = 0; i < local.length; i++) {
          _cache.putBytes(_pages[i].url, local[i]);
        }
        _loading = false;
        _scheduleSavePageProgress(immediate: true);
        _notify();
        _prefetchNextChapter();
        return;
      }
    }

    // 2. Remote pages via pageLoader or MahomiService.
    try {
      final rawPages = await _loadPagesForChapter(chapter);
      if (_disposed || token != _loadToken) return;
      final fetched = rawPages.where((p) => p.url.trim().isNotEmpty).toList();
      if (fetched.isEmpty) {
        _pendingInitialPageIndex = null;
        if (_pages.isEmpty) {
          _currentChapterIndex = index;
          _localPages = null;
          _cache.activateChapter(key);
        }
        _failedChapterIndex = index;
        _error = 'No pages found for this chapter.';
      } else {
        final resumePage = _pendingInitialPageIndex != null
            ? _pendingInitialPageIndex!.clamp(0, fetched.length - 1)
            : 0;
        _pendingInitialPageIndex = null;
        _currentChapterIndex = index;
        _currentPageIndex = resumePage;
        _localPages = null;
        _pages = fetched;
        _cache.activateChapter(key);
        _cache.preloadAhead(_pages, resumePage, count: _settings.preloadPages);
        _loading = false;
        _scheduleSavePageProgress(immediate: true);
        _notify();
        _prefetchNextChapter();
      }
    } on MahomiChallengeException catch (e) {
      if (_disposed || token != _loadToken) return;
      _pendingInitialPageIndex = null;
      if (_pages.isEmpty) {
        _currentChapterIndex = index;
        _localPages = null;
        _cache.activateChapter(key);
      }
      _failedChapterIndex = index;
      _challengeBlocked = true;
      _challengeSourceId = e.sourceId;
      _error = e.message;
    } catch (e) {
      if (_disposed || token != _loadToken) return;
      _pendingInitialPageIndex = null;
      if (_pages.isEmpty) {
        _currentChapterIndex = index;
        _localPages = null;
        _cache.activateChapter(key);
      }
      _failedChapterIndex = index;
      _error = _describeError(e);
    } finally {
      if (!_disposed && token == _loadToken && _loading) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> nextChapter() async {
    if (_loading) return;
    final target = _findNextChapterIndex();
    final primary = primaryScanlator?.trim();
    final limit = primaryScanlatorMaxChapter;
    final hasCont = continuationScanlators.isNotEmpty;

    if (target == null) {
      // User reached the end of their stuck scanlator's chapters, but others
      // have posted further ahead -> ask whether to stick or continue.
      if (hasCont &&
          primary != null &&
          limit != null &&
          onScanlatorLimitReached != null &&
          !_promptedScanlatorSwitch) {
        _promptedScanlatorSwitch = true;
        final cont = await onScanlatorLimitReached!(
          currentScanlator: primary,
          nextScanlator: continuationScanlators.first,
          limitChapter: limit,
        );
        if (cont) {
          if (_pages.isNotEmpty &&
              _error == null &&
              _currentPageIndex >= _pages.length - 1) {
            _reportChapterFinished();
          }
          _allowScanlatorSwitch = true;
          await onContinueWithScanlator?.call(continuationScanlators.first);
        } else if (mediaId != null && library != null) {
          final st = library!.stateFor(mediaId!);
          if (st != null) {
            await library!.upsertControlState(
              st.copyWith(preferredScanlator: primary, stickToScanlator: true),
            );
          }
        }
      } else if (_pages.isNotEmpty &&
          _error == null &&
          _pages.length == 1) {
        _reportChapterFinished();
      }
      return;
    }

    // Check if stepping from primary scanlator into another scanlator past limit.
    if (!_allowScanlatorSwitch &&
        primary != null &&
        limit != null &&
        onScanlatorLimitReached != null) {
      final cur = chapters[_currentChapterIndex];
      final next = chapters[target];
      final curScan = (cur.scanlator ?? '').trim();
      final nextScan = (next.scanlator ?? '').trim();
      final nextNum = parseEpisodeNumber(next, title: mediaTitle);
      final isCrossingLimit =
          nextNum != null && nextNum > limit + 1e-6 &&
          nextScan.isNotEmpty &&
          nextScan.toLowerCase() != primary.toLowerCase() &&
          (curScan.isEmpty || curScan.toLowerCase() == primary.toLowerCase());
      if (isCrossingLimit) {
        final cont = await onScanlatorLimitReached!(
          currentScanlator: primary,
          nextScanlator: nextScan,
          limitChapter: limit,
        );
        if (!cont) {
          _promptedScanlatorSwitch = true;
          if (mediaId != null && library != null) {
            final st = library!.stateFor(mediaId!);
            if (st != null) {
              await library!.upsertControlState(
                st.copyWith(preferredScanlator: primary, stickToScanlator: true),
              );
            }
          }
          return;
        }
        _allowScanlatorSwitch = true;
      }
    }

    if (_pages.isNotEmpty &&
        _error == null &&
        _currentPageIndex >= _pages.length - 1) {
      _reportChapterFinished();
    }
    await loadChapter(target);
  }

  Future<void> previousChapter() async {
    if (_loading) return;
    final target = _findPreviousChapterIndex();
    if (target == null) return;
    if (_pages.isNotEmpty &&
        _error == null &&
        _currentPageIndex >= _pages.length - 1) {
      _reportChapterFinished();
    }
    await loadChapter(target);
  }

  void setPage(int index, {bool allowComplete = true}) {
    if (_loading || _pages.isEmpty) return;
    final clamped = index.clamp(0, _pages.length - 1);
    final changed = clamped != _currentPageIndex;
    if (changed) {
      _currentPageIndex = clamped;
      _pageTurnCounter++;
    }
    if (allowComplete && clamped >= _pages.length - 1) {
      _reportChapterFinished();
    }
    if (!changed) return;
    _scheduleSavePageProgress();
    if (!isUsingLocalPages && _settings.preloadPages > 0) {
      _cache.preloadAhead(_pages, clamped + 1, count: _settings.preloadPages);
    }
    _notify();
  }

  void _scheduleSavePageProgress({bool immediate = false}) {
    final chapter = currentChapter;
    if (chapter == null ||
        mediaId == null ||
        library == null ||
        _pages.isEmpty ||
        _error != null) {
      return;
    }
    if (prefs?.incognitoMode == true) return;
    _pageSaveDebounce?.cancel();
    void persistNow() {
      final ch = currentChapter;
      if (ch == null || _pages.isEmpty) return;
      final sourceId = SourceRouter.rawSourceIdFromExtension(source.id) ?? source.id;
      unawaited(
        library!.saveReadingPageProgress(
          mediaId: mediaId!,
          chapterKey: chapterKey(ch),
          chapterNumber: parseEpisodeNumber(ch, title: mediaTitle),
          pageIndex: _currentPageIndex,
          totalPages: _pages.length,
          sourceId: sourceId,
          language: activeLanguage ?? ch.language,
          scanlator: activeScanlator ?? ch.scanlator,
        ),
      );
    }
    if (immediate) {
      persistNow();
    } else {
      _pageSaveDebounce = Timer(const Duration(milliseconds: 500), () {
        if (!_disposed) persistNow();
      });
    }
  }

  void setReaderMode(ReaderMode mode) {
    updateSettings(_settings.copyWith(mode: mode));
  }

  void setFitMode(ReaderFitMode mode) {
    updateSettings(_settings.copyWith(fitMode: mode));
  }

  void setUseSeriesOverride(bool enabled) {
    hasSeriesOverride = enabled;
    if (!enabled && prefs != null) {
      _settings = prefs!.readerSettings;
    }
    if (mediaId != null && library != null) {
      final entry = library!.stateFor(mediaId!);
      if (entry != null) {
        unawaited(
          library!.upsertControlState(
            enabled
                ? entry.copyWith(perSeriesReaderSettings: _settings.toJson())
                : entry.copyWith(clearPerSeriesReaderSettings: true),
          ),
        );
      }
    }
    _notify();
  }

  void updateSettings(ReaderSettings next) {
    final prevPreload = _settings.preloadPages;
    _settings = next;
    if (hasSeriesOverride && mediaId != null && library != null) {
      final entry = library!.stateFor(mediaId!);
      if (entry != null) {
        unawaited(
          library!.upsertControlState(
            entry.copyWith(perSeriesReaderSettings: next.toJson()),
          ),
        );
      }
    } else if (prefs != null) {
      unawaited(_persist(() => prefs!.updateReaderSettings(next)));
    }
    _notify();
    if (_pages.isNotEmpty && next.preloadPages > prevPreload) {
      _prefetchNextChapter();
    }
  }

  void toggleOverlay() {
    _overlayVisible = !_overlayVisible;
    _notify();
  }

  void setOverlayVisible(bool visible) {
    if (_overlayVisible == visible) return;
    _overlayVisible = visible;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  Future<void> _persist(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  String _describeError(Object error) => mahomiErrorMessage(error);

  @override
  void dispose() {
    _pageSaveDebounce?.cancel();
    if (_pages.isNotEmpty &&
        _error == null &&
        currentChapter != null &&
        mediaId != null &&
        library != null &&
        prefs?.incognitoMode != true) {
      final ch = currentChapter!;
      final sourceId =
          SourceRouter.rawSourceIdFromExtension(source.id) ?? source.id;
      unawaited(
        library!.saveReadingPageProgress(
          mediaId: mediaId!,
          chapterKey: chapterKey(ch),
          chapterNumber: parseEpisodeNumber(ch, title: mediaTitle),
          pageIndex: _currentPageIndex,
          totalPages: _pages.length,
          sourceId: sourceId,
          language: activeLanguage ?? ch.language,
          scanlator: activeScanlator ?? ch.scanlator,
        ),
      );
    }
    _disposed = true;
    _cache.clear();
    super.dispose();
  }
}
