import 'package:material_ui/material_ui.dart';

/// Shared state for the expandable Mangrin header search bar, multi-select
/// filters (including AniList genres & tags), and sort.
///
/// Preserves state across header collapse/expand cycles whenever a query, filter,
/// or sort is active; collapses back to button-only form when idle.
class HeaderSearchController extends ChangeNotifier {
  HeaderSearchController({
    this.filterOptions = const [],
    this.sortOptions = const [],
  });

  final List<String> filterOptions;
  final List<String> sortOptions;

  bool _isOpen = false;
  String _query = '';
  String? _activeFilter;
  String? _activeSort;

  final Set<String> _selectedGenres = {};
  final Set<String> _selectedTags = {};
  List<String> _availableGenres = const [];
  List<String> _availableTags = const [];

  bool get isOpen => _isOpen;
  String get query => _query;
  String? get activeFilter => _activeFilter;
  String? get activeSort => _activeSort;

  Set<String> get selectedGenres => Set.unmodifiable(_selectedGenres);
  Set<String> get selectedTags => Set.unmodifiable(_selectedTags);
  List<String> get availableGenres => _availableGenres;
  List<String> get availableTags => _availableTags;

  int get activeFilterCount =>
      (_activeFilter != null ? 1 : 0) +
      _selectedGenres.length +
      _selectedTags.length;

  bool get isActive =>
      _query.trim().isNotEmpty ||
      _activeFilter != null ||
      _activeSort != null ||
      _selectedGenres.isNotEmpty ||
      _selectedTags.isNotEmpty;

  bool get shouldShowExpanded => _isOpen || isActive;

  void setAvailableGenresAndTags({
    required List<String> genres,
    required List<String> tags,
  }) {
    _availableGenres = genres;
    _availableTags = tags;
    notifyListeners();
  }

  void open() {
    if (_isOpen) return;
    _isOpen = true;
    notifyListeners();
  }

  void closeIfIdle() {
    if (!_isOpen || isActive) return;
    _isOpen = false;
    notifyListeners();
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    if (value.trim().isNotEmpty) {
      _isOpen = true;
    }
    notifyListeners();
  }

  void setFilter(String? value) {
    final next = (value == null || value == 'All' || value == _activeFilter)
        ? null
        : value;
    final openChanged = next != null && !_isOpen;
    if (next == _activeFilter && !openChanged) return;
    _activeFilter = next;
    if (next != null) _isOpen = true;
    notifyListeners();
  }

  void toggleGenre(String genre) {
    if (!_selectedGenres.add(genre)) {
      _selectedGenres.remove(genre);
    } else {
      _isOpen = true;
    }
    notifyListeners();
  }

  void toggleTag(String tag) {
    if (!_selectedTags.add(tag)) {
      _selectedTags.remove(tag);
    } else {
      _isOpen = true;
    }
    notifyListeners();
  }

  void applyGenreOrTag({String? genre, String? tag}) {
    var changed = false;
    if (genre != null && genre.trim().isNotEmpty) {
      changed = _selectedGenres.add(genre.trim()) || changed;
    }
    if (tag != null && tag.trim().isNotEmpty) {
      changed = _selectedTags.add(tag.trim()) || changed;
    }
    if (!changed) return;
    _isOpen = true;
    notifyListeners();
  }

  void clearFiltersOnly() {
    if (_activeFilter == null &&
        _selectedGenres.isEmpty &&
        _selectedTags.isEmpty) {
      return;
    }
    _activeFilter = null;
    _selectedGenres.clear();
    _selectedTags.clear();
    notifyListeners();
  }

  void setSort(String? value) {
    final next = (value == null || value == 'Default' || value == _activeSort)
        ? null
        : value;
    final openChanged = next != null && !_isOpen;
    if (next == _activeSort && !openChanged) return;
    _activeSort = next;
    if (next != null) _isOpen = true;
    notifyListeners();
  }

  void clearAll() {
    if (!_isOpen &&
        _query.isEmpty &&
        _activeFilter == null &&
        _activeSort == null &&
        _selectedGenres.isEmpty &&
        _selectedTags.isEmpty) {
      return;
    }
    _query = '';
    _activeFilter = null;
    _activeSort = null;
    _selectedGenres.clear();
    _selectedTags.clear();
    _isOpen = false;
    notifyListeners();
  }
}
