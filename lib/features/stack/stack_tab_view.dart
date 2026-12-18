import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../content/content_detail_screen.dart';
import '../content/media_collection_view.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Stack tab with morphed "Stack" header, fixed secondary-color category capsule,
/// delicate auto-hiding half-pill filter/sort dropdown, and layout-aware items.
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
  bool _halfPillVisible = true;
  double _lastOffset = 0;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: [
        'All',
        ...MediaFormat.values.map((f) => f.label),
      ],
      sortOptions: const ['Default', 'Updated', 'Title', 'Rating', 'Chapters'],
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

  List<TrackedEntry> _applyFiltersAndSort(
    List<TrackedEntry> all, {
    required bool searchMode,
  }) {
    final q = _searchController.query.trim().toLowerCase();
    final filterFormat = searchMode
        ? _searchController.activeFilter
        : _halfPillFormat?.label;
    final sortMode = searchMode
        ? (_searchController.activeSort ?? 'Updated')
        : _halfPillSort;

    final filtered = all.where((e) {
      if (!searchMode) {
        if (_selectedStatus != null && e.status != _selectedStatus) {
          return false;
        }
        if (_selectedCustomCategory != null &&
            !e.customTags.contains(_selectedCustomCategory)) {
          return false;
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

    switch (sortMode) {
      case 'Title':
        filtered.sort((a, b) => a.media.title.compareTo(b.media.title));
        break;
      case 'Rating':
        filtered.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
        break;
      case 'Chapters':
        filtered.sort((a, b) => b.chaptersRead.compareTo(a.chaptersRead));
        break;
      case 'Updated':
      default:
        filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
    }

    return filtered;
  }

  void _openHalfPillDropdown() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.28),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Filter',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: colors.tertiary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _OptionChip(
                          label: 'All',
                          selected: _halfPillFormat == null,
                          onTap: () {
                            setState(() => _halfPillFormat = null);
                            setModalState(() {});
                          },
                        ),
                        ...MediaFormat.values.map(
                          (f) => _OptionChip(
                            label: f.label,
                            selected: _halfPillFormat == f,
                            onTap: () {
                              setState(() {
                                _halfPillFormat =
                                    _halfPillFormat == f ? null : f;
                              });
                              setModalState(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Sort',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: colors.tertiary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ['Updated', 'Title', 'Rating', 'Chapters']
                          .map(
                            (s) => _OptionChip(
                              label: s,
                              selected: _halfPillSort == s,
                              onTap: () {
                                setState(() => _halfPillSort = s);
                                setModalState(() {});
                              },
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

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
            final ratio = slots.length <= 1 ? 0.0 : nextIdx / (slots.length - 1);
            _capsuleScrollController.animateTo(
              (max * ratio).clamp(0.0, max),
              duration: MangrinSpecs.normalAnim,
              curve: Curves.easeOutCubic,
            );
          }
        }

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: searchMode
              ? null
              : (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -280) {
                    stepCategory(1);
                  } else if (vx > 280) {
                    stepCategory(-1);
                  }
                },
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
                      // Fixed-size secondary-color capsule for switching categories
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
                              onTap: () => setState(() {
                                _selectedStatus = null;
                                _selectedCustomCategory = null;
                              }),
                            ),
                            for (final status in ReadingStatus.values)
                              _CategoryCapsuleChip(
                                label: status.shortLabel,
                                selected: _selectedStatus == status,
                                onTap: () => setState(() {
                                  _selectedCustomCategory = null;
                                  _selectedStatus = _selectedStatus == status
                                      ? null
                                      : status;
                                }),
                              ),
                            for (final cat in categories)
                              _CategoryCapsuleChip(
                                label: '#$cat',
                                selected: _selectedCustomCategory == cat,
                                onTap: () => setState(() {
                                  _selectedStatus = null;
                                  _selectedCustomCategory =
                                      _selectedCustomCategory == cat
                                          ? null
                                          : cat;
                                }),
                              ),
                          ],
                        ),
                      ),
                      // Delicate auto-shifting fixed-size half-pill dropdown when inside a category
                      if (_isInsideCategory)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          height: _halfPillVisible ? 30 : 0,
                          width: 196,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(18),
                            ),
                            border: Border.all(
                              color: colors.tertiary.withValues(alpha: 0.25),
                            ),
                          ),
                          child: InkWell(
                            onTap: _openHalfPillDropdown,
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(18),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 13,
                                  color: colors.onBackground,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${_halfPillFormat?.label ?? 'All'} • $_halfPillSort',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onBackground,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 15,
                                  color: colors.primary,
                                ),
                              ],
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
                    child: Icon(
                      Icons.layers_outlined,
                      size: 42,
                      color: colors.tertiary,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 112),
                sliver: TrackedCollectionView(
                  entries: items,
                  layout: widget.prefs.preferredLayout,
                  gridColumns: widget.prefs.gridColumns,
                  onTapEntry: (entry) => ContentDetailScreen.open(
                    context,
                    media: entry.media,
                    library: widget.library,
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

class _CategoryCapsuleChip extends StatelessWidget {
  const _CategoryCapsuleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedScale(
          scale: selected ? 1.0 : 0.95,
          duration: MangrinSpecs.fastAnim,
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: MangrinSpecs.normalAnim,
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? colors.onBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: selected ? colors.background : Colors.black,
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.primary : colors.surfaceElevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : colors.onBackground,
          ),
        ),
      ),
    );
  }
}
