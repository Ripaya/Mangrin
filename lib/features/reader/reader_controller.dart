import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

enum ReaderMode {
  webtoonVertical('Webtoon'),
  pagedLeftToRight('LTR'),
  pagedRightToLeft('RTL');

  const ReaderMode(this.label);
  final String label;
}

enum ReaderFitMode {
  fitWidth('Fit Width'),
  fitHeight('Fit Height'),
  fitContain('Contain');

  const ReaderFitMode(this.label);
  final String label;
}

/// Controller managing chapter loading, page state, reading direction,
/// and overlay visibility for [ReaderScreen].
class ReaderController extends ChangeNotifier {
  ReaderController({
    required this.source,
    required this.chapters,
    int initialChapterIndex = 0,
    ReaderMode initialMode = ReaderMode.webtoonVertical,
    this.onChapterChanged,
  })  : _currentChapterIndex =
            initialChapterIndex.clamp(0, chapters.isEmpty ? 0 : chapters.length - 1),
        _readerMode = initialMode;

  final Source source;
  final List<DEpisode> chapters;
  final ValueChanged<DEpisode>? onChapterChanged;

  int _currentChapterIndex;
  int _currentPageIndex = 0;
  ReaderMode _readerMode;
  ReaderFitMode _fitMode = ReaderFitMode.fitWidth;
  bool _overlayVisible = true;
  bool _loading = false;
  String? _error;
  List<PageUrl> _pages = const [];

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
    if (chapters.isEmpty || index < 0 || index >= chapters.length) return;
    _currentChapterIndex = index;
    _currentPageIndex = 0;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final chapter = chapters[index];
      final fetched = await source.methods.getPageList(chapter);
      _pages = fetched;
      onChapterChanged?.call(chapter);
    } catch (e) {
      _error = e.toString();
      _pages = const [];
    } finally {
      _loading = false;
      notifyListeners();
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
    notifyListeners();
  }

  void setReaderMode(ReaderMode mode) {
    if (_readerMode == mode) return;
    _readerMode = mode;
    notifyListeners();
  }

  void setFitMode(ReaderFitMode mode) {
    if (_fitMode == mode) return;
    _fitMode = mode;
    notifyListeners();
  }

  void toggleOverlay() {
    _overlayVisible = !_overlayVisible;
    notifyListeners();
  }
}
