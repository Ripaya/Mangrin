import 'package:material_ui/material_ui.dart';

/// Shared state for the expandable Mangrin header search bar, filter, and sort.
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

  bool get isOpen => _isOpen;
  String get query => _query;
  String? get activeFilter => _activeFilter;
  String? get activeSort => _activeSort;

  bool get isActive =>
      _query.trim().isNotEmpty || _activeFilter != null || _activeSort != null;

  bool get shouldShowExpanded => _isOpen || isActive;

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
    _activeFilter = next;
    if (next != null) _isOpen = true;
    notifyListeners();
  }

  void setSort(String? value) {
    final next = (value == null || value == 'Default' || value == _activeSort)
        ? null
        : value;
    _activeSort = next;
    if (next != null) _isOpen = true;
    notifyListeners();
  }

  void clearAll() {
    _query = '';
    _activeFilter = null;
    _activeSort = null;
    _isOpen = false;
    notifyListeners();
  }
}
