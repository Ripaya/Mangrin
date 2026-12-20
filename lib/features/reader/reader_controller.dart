import 'dart:async';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories/app_preferences_repository.dart';

enum ReaderMode {
  webtoonVertical('Webtoon'),
  pagedLeftToRight('LTR'),
  pagedRightToLeft('RTL');

  const ReaderMode(this.label);
  final String label;

  static ReaderMode fromKey(String? key) {
    for (final mode in ReaderMode.values) {
      if (mode.name == key) return mode;
    }
    return ReaderMode.webtoonVertical;
  }
}

enum ReaderFitMode {
  fitWidth('Fit Width'),
  fitHeight('Fit Height'),
  fitContain('Contain');

  const ReaderFitMode(this.label);
  final String label;

  static ReaderFitMode fromKey(String? key) {
    for (final mode in ReaderFitMode.values) {
      if (mode.name == key) return mode;
    }
    return ReaderFitMode.fitWidth;
  }
}

/// Controller managing chapter loading, page state, reading direction,
/// and overlay visibility for [ReaderScreen].
class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.source,
    required this.chapters,
    int initialChapterIndex = 0,
    ReaderMode initialMode = ReaderMode.webtoonVertical,
    ReaderFitMode initialFitMode = ReaderFitMode.fitWidth,
    this.onChapterChanged,
    this.prefs,
    this.pageLoader,
  })  : _currentChapterIndex = initialChapterIndex.clamp(
          0,
          chapters.isEmpty ? 0 : chapters.length - 1,
        ),
        _readerMode = initialMode,
        _fitMode = initialFitMode;

  final Source source;
  final List<DEpisode> chapters;
  final ValueChanged<DEpisode>? onChapterChanged;
  final AppPreferencesRepository? prefs;
  final Future<List<PageUrl>> Function(DEpisode chapter)? pageLoader;

  int _currentChapterIndex;
  int _currentPageIndex = 0;
  ReaderMode _readerMode;
  ReaderFitMode _fitMode;
  bool _overlayVisible = true;
  bool _loading = false;
  String? _error;
  List<PageUrl> _pages = const [];
  bool _disposed = false;
  int _loadToken = 0;

  int get currentChapterIndex => _currentChapterIndex;
  int get currentPageIndex => _currentPageIndex;
  ReaderMode get readerMode => _readerMode;
  ReaderFitMode get fitMode => _fitMode;
  bool get overlayVisible => _overlayVisible;
  bool get loading => _loading;
  String? get error => _error;
  List<PageUrl> get pages => _pages;

  DEpisode? get currentChapter =>
      chapters.isEmpty ? null : chapters[_currentChapterIndex];

  bool get hasNextChapter => _currentChapterIndex + 1 < chapters.length;
  bool get hasPreviousChapter => _currentChapterIndex > 0;

  Future<void> loadCurrentChapter() => loadChapter(_currentChapterIndex);

  Future<void> loadChapter(int index) async {
    if (_disposed || chapters.isEmpty || index < 0 || index >= chapters.length) {
      return;
    }
    final token = ++_loadToken;
    _currentChapterIndex = index;
    _currentPageIndex = 0;
    _pages = const [];
    _loading = true;
    _error = null;
    _notify();

    try {
      final chapter = chapters[index];
      final rawPages = pageLoader != null
          ? await pageLoader!(chapter)
          : await source.methods.getPageList(chapter);
      final fetched = rawPages
          .where((p) => p.url.trim().isNotEmpty)
          .toList();
      if (_disposed || token != _loadToken) return;
      if (fetched.isEmpty) {
        _pages = const [];
        _error = 'No pages found for this chapter.';
      } else {
        _pages = fetched;
        _currentPageIndex = 0;
        onChapterChanged?.call(chapter);
      }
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
    if (!hasNextChapter) return;
    await loadChapter(_currentChapterIndex + 1);
  }

  Future<void> previousChapter() async {
    if (!hasPreviousChapter) return;
    await loadChapter(_currentChapterIndex - 1);
  }

  void setPage(int index) {
    if (_pages.isEmpty) return;
    final clamped = index.clamp(0, _pages.length - 1);
    if (clamped == _currentPageIndex) return;
    _currentPageIndex = clamped;
    _notify();
  }

  void setReaderMode(ReaderMode mode) {
    if (_readerMode == mode) return;
    _readerMode = mode;
    final repository = prefs;
    if (repository != null) {
      unawaited(_persist(() => repository.setReaderDefaultMode(mode.name)));
    }
    _notify();
  }

  void setFitMode(ReaderFitMode mode) {
    if (_fitMode == mode) return;
    _fitMode = mode;
    final repository = prefs;
    if (repository != null) {
      unawaited(_persist(() => repository.setReaderDefaultFit(mode.name)));
    }
    _notify();
  }

  void toggleOverlay() {
    _overlayVisible = !_overlayVisible;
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
    try {
      final text = Extension.describeError(error).trim();
      if (text.isNotEmpty) return text;
    } catch (_) {}
    final raw = error.toString();
    return raw.startsWith('Exception: ') ? raw.substring(11) : raw;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
