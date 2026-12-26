import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../../data/models/media_format.dart';
import '../../data/models/publishing_status.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/chapter_download_service.dart';
import '../content/content_detail_screen.dart';
import '../content/media_collection_view.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_header.dart';
import 'widgets/downloads_queue_sheet.dart';

part 'widgets/stack_tab_sheets.dart';
part 'widgets/stack_tab_chips.dart';


/// Tri-state filter state shared across Stack library filters.
enum TriFilterState {
  off,
  include,
  exclude;

  TriFilterState get next => switch (this) {
        TriFilterState.off => TriFilterState.include,
        TriFilterState.include => TriFilterState.exclude,
        TriFilterState.exclude => TriFilterState.off,
      };
}

/// Stack tab with morphed "Stack" header, fixed secondary-color category capsule,
/// tri-state filter / directional sort sheet, per-category display overrides,
/// downloaded-only & incognito indicators, cover badges, pull-to-refresh,
/// and long-press multi-select bulk actions.
class StackTabView extends StatefulWidget {
  const StackTabView({
    super.key,
    required this.library,
    required this.prefs,
  });

  final LibraryRepository library;
  final AppPreferencesRepository prefs;

  @override
  State<StackTabView> createState() => _StackTabViewState();
}

class _StackTabViewState extends State<StackTabView> {
  final _scrollController = ScrollController();
  final _capsuleScrollController = ScrollController();
  late final HeaderSearchController _searchController;

  ReadingStatus? _selectedStatus;
  String? _selectedCustomCategory;
  MediaFormat? _halfPillFormat;
  String _halfPillSort = 'Updated';
  bool _sortAscending = false;
  int _randomSeed = DateTime.now().millisecondsSinceEpoch;
  bool _halfPillVisible = true;
  double _lastOffset = 0;

  final Map<String, TriFilterState> _triFilters = {
    'Downloaded': TriFilterState.off,
    'Unread': TriFilterState.off,
    'Started': TriFilterState.off,
    'Bookmarked': TriFilterState.off,
    'Completed': TriFilterState.off,
    'Tracked': TriFilterState.off,
  };

  final Set<String> _selectedIds = {};
  bool get _selectionMode => _selectedIds.isNotEmpty;

  static const List<String> _sortOptions = [
    'Updated',
    'Last Read',
    'Title',
    'Unread',
    'Latest Ch.',
    'Date Added',
    'Total Ch.',
    'Rating',
    'Random',
  ];

  String get _currentCategoryKey {
    if (_selectedCustomCategory != null) return 'cat:$_selectedCustomCategory';
    if (_selectedStatus != null) return 'status:${_selectedStatus!.name}';
    return 'all';
  }

  String _effectiveSort() {
    if (widget.prefs.perCategorySortEnabled) {
      final cfg = widget.prefs.categoryConfigs[_currentCategoryKey];
      final s = cfg?['sort'] as String?;
      if (s != null && _sortOptions.contains(s)) return s;
    }
    return _halfPillSort;
  }

  bool _effectiveAscending() {
    if (widget.prefs.perCategorySortEnabled) {
      final cfg = widget.prefs.categoryConfigs[_currentCategoryKey];
      final asc = cfg?['ascending'];
      if (asc is bool) return asc;
    }
    return _sortAscending;
  }

  ContentViewLayout _effectiveLayout() {
    if (widget.prefs.perCategorySortEnabled) {
      final cfg = widget.prefs.categoryConfigs[_currentCategoryKey];
      final l = cfg?['layout'] as String?;
      if (l != null) return ContentViewLayout.fromKey(l);
    }
    return widget.prefs.preferredLayout;
  }

  Future<void> _setActiveSort(String sort) async {
    if (sort == 'Random') {
      _randomSeed = DateTime.now().millisecondsSinceEpoch;
    }
    if (widget.prefs.perCategorySortEnabled) {
      final existing = Map<String, dynamic>.from(
        widget.prefs.categoryConfigs[_currentCategoryKey] ?? const {},
      );
      existing['sort'] = sort;
      await widget.prefs.setCategoryConfig(_currentCategoryKey, existing);
    } else {
      setState(() => _halfPillSort = sort);
    }
  }

  Future<void> _toggleAscending() async {
    final next = !_effectiveAscending();
    if (widget.prefs.perCategorySortEnabled) {
      final existing = Map<String, dynamic>.from(
        widget.prefs.categoryConfigs[_currentCategoryKey] ?? const {},
      );
      existing['ascending'] = next;
      await widget.prefs.setCategoryConfig(_currentCategoryKey, existing);
    } else {
      setState(() => _sortAscending = next);
    }
  }

  Future<void> _setActiveLayout(ContentViewLayout layout) async {
    if (widget.prefs.perCategorySortEnabled) {
      final existing = Map<String, dynamic>.from(
        widget.prefs.categoryConfigs[_currentCategoryKey] ?? const {},
      );
      existing['layout'] = layout.name;
      await widget.prefs.setCategoryConfig(_currentCategoryKey, existing);
    } else {
      await widget.prefs.setPreferredLayout(layout);
    }
  }

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: [
        'All',
        ...MediaFormat.values.map((f) => f.label),
      ],
      sortOptions: const ['Default', 'Updated', 'Last Read', 'Title', 'Rating', 'Unread'],
    );
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _capsuleScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    final delta = offset - _lastOffset;
    _lastOffset = offset;

    if (offset <= 8) {
      if (!_halfPillVisible) setState(() => _halfPillVisible = true);
    } else if (delta > 3 && _halfPillVisible) {
      setState(() => _halfPillVisible = false);
    } else if (delta < -3 && !_halfPillVisible) {
      setState(() => _halfPillVisible = true);
    }
  }

  bool get _isInsideCategory =>
      _selectedStatus != null || _selectedCustomCategory != null;

  int get _activeTriFilterCount =>
      _triFilters.values.where((v) => v != TriFilterState.off).length;

  int _unreadCount(TrackedEntry e) => computeUnreadCount(
        totalChapters: e.media.totalChapters,
        chaptersRead: e.chaptersRead,
        chapterReadWatermark: e.chapterReadWatermark,
        explicitUnreadCount: e.unreadCount,
      );

  bool _matchesTriFilter(String key, TriFilterState state, TrackedEntry e) {
    if (state == TriFilterState.off) return true;
    final hit = switch (key) {
      'Downloaded' => e.downloadedChapterKeys.isNotEmpty,
      'Unread' => _unreadCount(e) > 0 ||
          (e.media.totalChapters == null && e.status != ReadingStatus.completed),
      'Started' => e.chaptersRead > 0 || e.readChapterKeys.isNotEmpty,
      'Bookmarked' => e.bookmarkedChapterKeys.isNotEmpty,
      'Completed' => e.status == ReadingStatus.completed ||
          e.media.publishingStatus == PublishingStatus.finished,
      'Tracked' => e.trackerStates.containsKey('AniList'),
      _ => true,
    };
    return state == TriFilterState.include ? hit : !hit;
  }

  List<TrackedEntry> _applyFiltersAndSort(
    List<TrackedEntry> all, {
    required bool searchMode,
  }) {
    final q = _searchController.query.trim().toLowerCase();
    final filterFormat = searchMode
        ? _searchController.activeFilter
        : _halfPillFormat?.label;
    final sortMode = searchMode
        ? (_searchController.activeSort ?? _effectiveSort())
        : _effectiveSort();
    final asc = _effectiveAscending();
    final dlOnly = widget.prefs.downloadedOnlyMode;

    final filtered = all.where((e) {
      if (dlOnly && e.downloadedChapterKeys.isEmpty) return false;

      if (!searchMode) {
        if (_selectedStatus != null && e.status != _selectedStatus) {
          return false;
        }
        if (_selectedCustomCategory != null &&
            !e.customTags.contains(_selectedCustomCategory)) {
          return false;
        }
        for (final entry in _triFilters.entries) {
          if (!_matchesTriFilter(entry.key, entry.value, e)) return false;
        }
      }

      if (filterFormat != null && filterFormat != 'All') {
        if (e.media.format.label.toLowerCase() != filterFormat.toLowerCase()) {
          return false;
        }
      }

      if (searchMode && q.isNotEmpty) {
        final inTitle = e.media.title.toLowerCase().contains(q);
        final inSub = (e.media.subtitle ?? '').toLowerCase().contains(q);
        final inTags = e.customTags.any((t) => t.toLowerCase().contains(q));
        if (!inTitle && !inSub && !inTags) return false;
      }
      return true;
    }).toList();

    if (sortMode == 'Random') {
      filtered.shuffle(math.Random(_randomSeed));
      return filtered;
    }

    int cmp(TrackedEntry a, TrackedEntry b) {
      return switch (sortMode) {
        'Title' =>
          a.media.title.toLowerCase().compareTo(b.media.title.toLowerCase()),
        'Last Read' => (a.lastReadAt ?? a.updatedAt)
            .compareTo(b.lastReadAt ?? b.updatedAt),
        'Unread' => _unreadCount(a).compareTo(_unreadCount(b)),
        'Latest Ch.' => (a.latestChapterNumber ?? a.media.totalChapters ?? 0)
            .compareTo(b.latestChapterNumber ?? b.media.totalChapters ?? 0),
        'Date Added' =>
          (a.addedAt ?? a.updatedAt).compareTo(b.addedAt ?? b.updatedAt),
        'Total Ch.' =>
          (a.media.totalChapters ?? 0).compareTo(b.media.totalChapters ?? 0),
        'Rating' => (a.rating ?? 0).compareTo(b.rating ?? 0),
        'Chapters' => a.chaptersRead.compareTo(b.chaptersRead),
        _ => a.updatedAt.compareTo(b.updatedAt),
      };
    }

    filtered.sort((a, b) => asc ? cmp(a, b) : cmp(b, a));
    return filtered;
  }

  Future<void> _refreshStack() async {
    for (final entry in widget.library.entries) {
      if (entry.downloadedChapterKeys.isNotEmpty) {
        await ChapterDownloadService.shared
            .reconcileEntryDownloads(entry, widget.library);
      }
    }
  }


  void _rebuild(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.library,
        widget.prefs,
        _searchController,
      ]),
      builder: (context, _) {
        final searchMode = _searchController.isActive;
        final items = _applyFiltersAndSort(
          widget.library.entries.where((e) => !e.isHidden).toList(),
          searchMode: searchMode,
        );
        final categories = widget.library.allCustomTags;
        final activeSort = _effectiveSort();
        final activeAsc = _effectiveAscending();
        final activeLayout = _effectiveLayout();
        final cols = isLandscape
            ? widget.prefs.landscapeGridColumns
            : widget.prefs.gridColumns;

        void stepCategory(int delta) {
          final slots = <({ReadingStatus? status, String? cat})>[
            (status: null, cat: null),
            for (final s in ReadingStatus.values) (status: s, cat: null),
            for (final c in categories) (status: null, cat: c),
          ];
          var currentIdx = slots.indexWhere(
            (slot) =>
                slot.status == _selectedStatus &&
                slot.cat == _selectedCustomCategory,
          );
          if (currentIdx < 0) currentIdx = 0;
          final nextIdx = (currentIdx + delta).clamp(0, slots.length - 1);
          if (nextIdx == currentIdx) return;
          setState(() {
            _selectedStatus = slots[nextIdx].status;
            _selectedCustomCategory = slots[nextIdx].cat;
          });
          if (_capsuleScrollController.hasClients) {
            final max = _capsuleScrollController.position.maxScrollExtent;
            final ratio =
                slots.length <= 1 ? 0.0 : nextIdx / (slots.length - 1);
            _capsuleScrollController.animateTo(
              (max * ratio).clamp(0.0, max),
              duration: MangrinSpecs.normalAnim,
              curve: Curves.easeOutCubic,
            );
          }
        }

        final filterLabel = [
          if (widget.prefs.downloadedOnlyMode) 'Offline',
          if (widget.prefs.incognitoMode) 'Incognito',
          _halfPillFormat?.label ?? 'All',
          if (_activeTriFilterCount > 0) '$_activeTriFilterCount f',
          activeAsc ? '$activeSort ↑' : activeSort,
        ].join(' • ');

        final bottomPad = MediaQuery.paddingOf(context).bottom;
        final barBg = colors.onBackground;
        final deleteColor = barBg.computeLuminance() > 0.5
            ? const Color(0xFFB00001)
            : const Color(0xFFFF6B6B);
        const compactIconConstraints = BoxConstraints.tightFor(
          width: 38,
          height: 38,
        );
        return PopScope(
          canPop: !_selectionMode,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selectionMode) {
              setState(() => _selectedIds.clear());
            }
          },
          child: Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: searchMode || _selectionMode
                  ? null
                  : (details) {
                      final vx = details.primaryVelocity ?? 0;
                      if (vx < -280) {
                        stepCategory(1);
                      } else if (vx > 280) {
                        stepCategory(-1);
                      }
                    },
              child: RefreshIndicator(
                color: colors.primary,
                onRefresh: _refreshStack,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    MangrinSliverHeader(
                      searchController: _searchController,
                      primaryPrefix: 'Sta',
                      contrastSuffix: 'ck',
                      underlineFromPrefix: 'St',
                      wordmarkKey: const ValueKey('stack_wordmark'),
                    ),
                    if (!searchMode)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: Column(
                            children: [
                              Container(
                                height: 46,
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.secondary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: ListView(
                                  controller: _capsuleScrollController,
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  children: [
                                    _CategoryCapsuleChip(
                                      label: 'All',
                                      selected: !_isInsideCategory,
                                      onTap: () {
                                        if (_isInsideCategory) {
                                          HapticFeedback.selectionClick();
                                        }
                                        setState(() {
                                          _selectedStatus = null;
                                          _selectedCustomCategory = null;
                                        });
                                      },
                                    ),
                                    for (final status in ReadingStatus.values)
                                      _CategoryCapsuleChip(
                                        label: status.shortLabel,
                                        selected: _selectedStatus == status,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() {
                                            _selectedCustomCategory = null;
                                            _selectedStatus =
                                                _selectedStatus == status
                                                    ? null
                                                    : status;
                                          });
                                        },
                                      ),
                                    for (final cat in categories)
                                      _CategoryCapsuleChip(
                                        label: '#$cat',
                                        selected:
                                            _selectedCustomCategory == cat,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() {
                                            _selectedStatus = null;
                                            _selectedCustomCategory =
                                                _selectedCustomCategory == cat
                                                    ? null
                                                    : cat;
                                          });
                                        },
                                      ),
                                  ],
                                ),
                              ),
                              ClipRect(
                                child: AnimatedAlign(
                                  alignment: Alignment.topCenter,
                                  heightFactor: _halfPillVisible ? 1.0 : 0.0,
                                  duration: const Duration(milliseconds: 160),
                                  curve: Curves.easeOutCubic,
                                  child: Container(
                                    height: 30,
                                    constraints: const BoxConstraints(
                                      maxWidth: 290,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: colors.surfaceElevated,
                                      borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(18),
                                      ),
                                      border: Border.all(
                                        color: colors.borderSubtle,
                                      ),
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: InkWell(
                                        onTap: _openHalfPillDropdown,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                          bottom: Radius.circular(18),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                Icons.tune_rounded,
                                                size: 13,
                                                color: colors.onBackground,
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: AnimatedSwitcher(
                                                  duration:
                                                      MangrinSpecs.fastAnim,
                                                  child: Text(
                                                    filterLabel,
                                                    key: ValueKey(filterLabel),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          colors.onBackground,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 3),
                                              Icon(
                                                Icons
                                                    .keyboard_arrow_down_rounded,
                                                size: 15,
                                                color: colors.primaryInk,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (items.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.layers_outlined,
                                  size: 44,
                                  color: colors.mutedInk,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  widget.library.entries.isEmpty
                                      ? 'Your Stack is empty'
                                      : 'No titles match these filters',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onBackground,
                                  ),
                                ),
                                if (widget.library.entries.isNotEmpty &&
                                    (_activeTriFilterCount > 0 ||
                                        _halfPillFormat != null ||
                                        _selectedStatus != null ||
                                        _selectedCustomCategory != null ||
                                        searchMode)) ...[
                                  const SizedBox(height: 10),
                                  TextButton(
                                    onPressed: () {
                                      setState(() {
                                        _halfPillFormat = null;
                                        _selectedStatus = null;
                                        _selectedCustomCategory = null;
                                        for (final k in _triFilters.keys) {
                                          _triFilters[k] = TriFilterState.off;
                                        }
                                      });
                                      if (searchMode) {
                                        _searchController.clearAll();
                                      }
                                    },
                                    child: Text(
                                      'Clear filters',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: colors.primaryInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          8,
                          18,
                          (_selectionMode ? 176 : 112) + bottomPad,
                        ),
                        sliver: TrackedCollectionView(
                          entries: items,
                          layout: activeLayout,
                          gridColumns: cols,
                          selectedIds: _selectedIds,
                          showUnreadBadges: widget.prefs.showUnreadBadges,
                          showDownloadedBadges:
                              widget.prefs.showDownloadedBadges,
                          showLanguageBadges: widget.prefs.showLanguageBadges,
                          onLongPressEntry: (entry) => setState(() {
                            if (!_selectedIds.add(entry.id)) {
                              _selectedIds.remove(entry.id);
                            }
                          }),
                          onTapEntry: (entry) {
                            if (_selectionMode) {
                              setState(() {
                                if (!_selectedIds.add(entry.id)) {
                                  _selectedIds.remove(entry.id);
                                }
                              });
                            } else {
                              ContentDetailScreen.open(
                                context,
                                media: entry.media,
                                library: widget.library,
                              );
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // Multi-select bulk action capsule floating above nav bar
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 84,
              child: IgnorePointer(
                ignoring: !_selectionMode,
                child: AnimatedSlide(
                  offset: _selectionMode ? Offset.zero : const Offset(0, 1.5),
                  duration: MangrinSpecs.fastAnim,
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _selectionMode ? 1.0 : 0.0,
                    duration: MangrinSpecs.fastAnim,
                    child: Container(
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
                              color: colors.background.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_selectedIds.length}',
                              style: TextStyle(
                                color: colors.background,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Select All',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.select_all_rounded,
                              color: colors.background,
                            ),
                            onPressed: () => setState(() {
                              _selectedIds.addAll(items.map((e) => e.id));
                            }),
                          ),
                          IconButton(
                            tooltip: 'Invert Selection',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.flip_rounded,
                              color: colors.background,
                            ),
                            onPressed: () => setState(() {
                              final next = <String>{};
                              for (final e in items) {
                                if (!_selectedIds.contains(e.id)) {
                                  next.add(e.id);
                                }
                              }
                              _selectedIds
                                ..clear()
                                ..addAll(next);
                            }),
                          ),
                          IconButton(
                            tooltip: 'Category',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.label_outline_rounded,
                              color: colors.background,
                            ),
                            onPressed: _bulkMoveCategory,
                          ),
                          IconButton(
                            tooltip: 'Status',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.check_circle_outline_rounded,
                              color: colors.background,
                            ),
                            onPressed: _bulkSetStatus,
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: deleteColor,
                            ),
                            onPressed: _bulkRemove,
                          ),
                          IconButton(
                            tooltip: 'Close',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: compactIconConstraints,
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.background,
                            ),
                            onPressed: () =>
                                setState(() => _selectedIds.clear()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        );
      },
    );
  }
}

