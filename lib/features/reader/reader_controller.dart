import 'dart:async';
import 'dart:typed_data';

import '../../../data/models/source_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/chapter_utils.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/mahomi_service.dart';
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
    ReaderMode? initialMode,
    ReaderFitMode? initialFitMode,
    ReaderSettings? initialSettings,
    this.hasSeriesOverride = false,
    this.mediaId,
    this.library,
    this.onChapterChanged,
    this.prefs,
    this.pageLoader,
    ReaderChapterCache? cache,
    ChapterDownloadService? downloads,
  })  : _currentChapterIndex = initialChapterIndex.clamp(
          0,
          chapters.isEmpty ? 0 : chapters.length - 1,
        ),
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
  final LibraryRepository? library;
  final ValueChanged<DEpisode>? onChapterChanged;
  final AppPreferencesRepository? prefs;
  final Future<List<PageUrl>> Function(DEpisode chapter)? pageLoader;
  final ReaderChapterCache _cache;
  final ChapterDownloadService _downloads;

  int _currentChapterIndex;
  int _currentPageIndex = 0;
  ReaderSettings _settings;
  bool hasSeriesOverride;
  bool _overlayVisible = true;
  bool _loading = false;
  String? _error;
  bool _challengeBlocked = false;
  String? _challengeSourceId;
  List<PageUrl> _pages = const [];
  List<Uint8List>? _localPages;
  bool _disposed = false;
  int _loadToken = 0;
  int _pageTurnCounter = 0;

  int get currentChapterIndex => _currentChapterIndex;
  int get currentPageIndex => _currentPageIndex;
  ReaderSettings get settings => _settings;
  ReaderMode get readerMode => _settings.mode;
  ReaderFitMode get fitMode => _settings.fitMode;
  bool get overlayVisible => _overlayVisible;
  bool get loading => _loading;
  String? get error => _error;
  bool get challengeBlocked => _challengeBlocked;
  String? get challengeSourceId => _challengeSourceId;
  List<PageUrl> get pages => _pages;
  bool get isUsingLocalPages => _localPages != null;
  int get pageTurnCounter => _pageTurnCounter;
  ReaderChapterCache get cache => _cache;

  DEpisode? get currentChapter =>
      chapters.isEmpty ? null : chapters[_currentChapterIndex];

  bool get hasNextChapter => _findNextChapterIndex() != null;
  bool get hasPreviousChapter => _findPreviousChapterIndex() != null;

  int? _findNextChapterIndex() {
    if (_currentChapterIndex + 1 >= chapters.length) return null;
    if (!_settings.skipReadChapters || mediaId == null || library == null) {
      return _currentChapterIndex + 1;
    }
    final entry = library!.entryFor(mediaId!);
    for (var i = _currentChapterIndex + 1; i < chapters.length; i++) {
      final read = entry != null &&
          isChapterMarkedRead(
            chapters[i],
            chaptersRead: entry.chaptersRead,
            readKeys: entry.readChapterKeys,
            unreadKeys: entry.unreadChapterKeys,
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
    final entry = library!.entryFor(mediaId!);
    for (var i = _currentChapterIndex - 1; i >= 0; i--) {
      final read = entry != null &&
          isChapterMarkedRead(
            chapters[i],
            chaptersRead: entry.chaptersRead,
            readKeys: entry.readChapterKeys,
            unreadKeys: entry.unreadChapterKeys,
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

  Future<void> loadChapter(int index) async {
    if (_disposed || chapters.isEmpty || index < 0 || index >= chapters.length) {
      return;
    }
    final token = ++_loadToken;
    final chapter = chapters[index];
    final key = chapterKey(chapter);

    _currentChapterIndex = index;
    _currentPageIndex = 0;
    _pages = const [];
    _localPages = null;
    _loading = true;
    _error = null;
    _challengeBlocked = false;
    _challengeSourceId = null;
    _cache.activateChapter(key);
    _notify();

    // 1. Offline local files (CBZ / folder) always load first.
    if (mediaId != null) {
      final local = await _downloads.loadLocalChapterPages(mediaId!, key);
      if (_disposed || token != _loadToken) return;
      if (local != null && local.isNotEmpty) {
        _localPages = local;
        _pages = List.generate(
          local.length,
          (i) => PageUrl('local://$key/$i'),
          growable: false,
        );
        for (var i = 0; i < local.length; i++) {
          _cache.putBytes(_pages[i].url, local[i]);
        }
        _loading = false;
        onChapterChanged?.call(chapter);
        _notify();
        return;
      }
    }

    // 2. Remote pages via pageLoader or MahomiService.
    try {
      final rawPages = pageLoader != null
          ? await pageLoader!(chapter)
          : await MahomiService.shared.getChapterPages(chapter);
      final fetched = rawPages.where((p) => p.url.trim().isNotEmpty).toList();
      if (_disposed || token != _loadToken) return;
      if (fetched.isEmpty) {
        _pages = const [];
        _error = 'No pages found for this chapter.';
      } else {
        _pages = fetched;
        _currentPageIndex = 0;
        _cache.preloadAhead(_pages, 0, count: _settings.preloadPages);
        onChapterChanged?.call(chapter);
      }
    } on MahomiChallengeException catch (e) {
      if (_disposed || token != _loadToken) return;
      _pages = const [];
      _challengeBlocked = true;
      _challengeSourceId = e.sourceId;
      _error = e.message;
    } catch (e) {
      if (_disposed || token != _loadToken) return;
      _pages = const [];
      _error = _describeError(e);
    } finally {
      if (!_disposed && token == _loadToken) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> nextChapter() async {
    final target = _findNextChapterIndex();
    if (target == null) return;
    await loadChapter(target);
  }

  Future<void> previousChapter() async {
    final target = _findPreviousChapterIndex();
    if (target == null) return;
    await loadChapter(target);
  }

  void setPage(int index) {
    if (_pages.isEmpty) return;
    final clamped = index.clamp(0, _pages.length - 1);
    if (clamped == _currentPageIndex) return;
    _currentPageIndex = clamped;
    _pageTurnCounter++;
    if (!isUsingLocalPages && _settings.preloadPages > 0) {
      _cache.preloadAhead(_pages, clamped + 1, count: _settings.preloadPages);
    }
    _notify();
  }

  void setReaderMode(ReaderMode mode) {
    updateSettings(_settings.copyWith(mode: mode));
  }

  void setFitMode(ReaderFitMode mode) {
    updateSettings(_settings.copyWith(fitMode: mode));
  }

  void setUseSeriesOverride(bool enabled) {
    hasSeriesOverride = enabled;
    if (mediaId != null && library != null) {
      final entry = library!.entryFor(mediaId!);
      if (entry != null) {
        unawaited(
          library!.upsertEntry(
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
    _settings = next;
    if (hasSeriesOverride && mediaId != null && library != null) {
      final entry = library!.entryFor(mediaId!);
      if (entry != null) {
        unawaited(
          library!.upsertEntry(
            entry.copyWith(perSeriesReaderSettings: next.toJson()),
          ),
        );
      }
    } else if (prefs != null) {
      unawaited(_persist(() => prefs!.updateReaderSettings(next)));
    }
    _notify();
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

  String _describeError(Object error) {
    final raw = error.toString().trim();
    if (raw.startsWith('Exception: ')) return raw.substring(11);
    if (raw.startsWith('Bad state: ')) return raw.substring(11);
    return raw;
  }

  @override
  void dispose() {
    _disposed = true;
    _cache.clear();
    super.dispose();
  }
}
