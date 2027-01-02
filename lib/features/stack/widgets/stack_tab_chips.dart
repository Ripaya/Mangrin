part of '../stack_tab_view.dart';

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
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.95,
        duration: MangrinSpecs.fastAnim,
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: MangrinSpecs.normalAnim,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? colors.onBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? colors.background : colors.onSecondary,
                    ),
                  ),
                ),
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
    return MangrinSelectChip(
      label: label,
      selected: selected,
      onTap: onTap,
    );
  }
}

/// Compact split-pill sitting on the right side of the shelves row directly
/// beneath the Status capsule: left half = Filter, right half = Sort.
class _StackSplitFilterSortPill extends StatelessWidget {
  const _StackSplitFilterSortPill({
    required this.activeFilterCount,
    required this.hasActiveSort,
    required this.sortAscending,
    required this.onTapFilter,
    required this.onTapSort,
  });

  final int activeFilterCount;
  final bool hasActiveSort;
  final bool sortAscending;
  final VoidCallback onTapFilter;
  final VoidCallback onTapSort;

  static const double _height = 34.0;
  static const double _gapWidth = 3.0;
  static const double _outerRadius = _height / 2;
  static const double _innerRadius = 5.0;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filterActive = activeFilterCount > 0;

    final neutralTint = isDark ? colors.surfaceElevated : colors.background;
    final neutralAlpha = isDark ? 0.86 : 0.90;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.06),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ];

    const leftRadius = BorderRadius.horizontal(
      left: Radius.circular(_outerRadius),
      right: Radius.circular(_innerRadius),
    );
    const rightRadius = BorderRadius.horizontal(
      left: Radius.circular(_innerRadius),
      right: Radius.circular(_outerRadius),
    );

    final filterFg = filterActive ? colors.onSecondary : colors.onBackground;
    final sortFg = hasActiveSort ? colors.primaryInk : colors.onBackground;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: filterActive
              ? 'Filter ($activeFilterCount active)'
              : 'Filter',
          child: MangrinGlassSurface(
            borderRadius: leftRadius,
            blurSigma: 10.0,
            tintColor: filterActive ? colors.secondary : neutralTint,
            tintOpacity: filterActive ? 0.95 : neutralAlpha,
            shadows: shadow,
            child: InkWell(
              key: const ValueKey('stack_filter_pill'),
              onTap: onTapFilter,
              borderRadius: leftRadius,
              child: SizedBox(
                height: _height,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 11,
                    right: filterActive ? 9 : 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: filterFg,
                      ),
                      if (filterActive) ...[
                        const SizedBox(width: 4),
                        Text(
                          '$activeFilterCount',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: filterFg,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: _gapWidth),
        Semantics(
          button: true,
          label: sortAscending ? 'Sort ascending' : 'Sort descending',
          child: MangrinGlassSurface(
            borderRadius: rightRadius,
            blurSigma: 10.0,
            tintColor: hasActiveSort ? colors.primaryTint : neutralTint,
            tintOpacity: hasActiveSort ? 0.94 : neutralAlpha,
            shadows: shadow,
            child: InkWell(
              key: const ValueKey('stack_sort_pill'),
              onTap: onTapSort,
              borderRadius: rightRadius,
              child: SizedBox(
                height: _height,
                child: Padding(
                  padding: const EdgeInsets.only(left: 9, right: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.swap_vert_rounded,
                        size: 16,
                        color: sortFg,
                      ),
                      if (hasActiveSort) ...[
                        const SizedBox(width: 2),
                        Icon(
                          sortAscending
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 11,
                          color: sortFg,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Interactive horizontal shelves bar combining:
/// - a stationary `+` button on the far left for inline shelf creation,
/// - a scrollable list of shelves with organic fade-out boundaries,
/// - long-press-to-expand inline options (`Organize`, `Rename`, `Delete`) AND
///   direct long-press horizontal drag-and-drop reordering with zero popups,
/// - and the stationary split Filter / Sort pill floating on the right edge.
class _StackShelvesBar extends StatefulWidget {
  const _StackShelvesBar({
    required this.library,
    required this.shelves,
    required this.selectedShelf,
    required this.activeFilterCount,
    required this.hasActiveSort,
    required this.sortAscending,
    required this.onSelectShelf,
    required this.onCreateShelf,
    required this.onRenameShelf,
    required this.onDeleteShelf,
    required this.onReorderShelves,
    required this.onTapFilter,
    required this.onTapSort,
  });

  final LibraryRepository library;
  final List<String> shelves;
  final String? selectedShelf;
  final int activeFilterCount;
  final bool hasActiveSort;
  final bool sortAscending;
  final ValueChanged<String?> onSelectShelf;
  final Future<void> Function(String name) onCreateShelf;
  final Future<bool> Function(String oldName, String newName) onRenameShelf;
  final Future<void> Function(String name) onDeleteShelf;
  final Future<void> Function(List<String> newOrder) onReorderShelves;
  final VoidCallback onTapFilter;
  final VoidCallback onTapSort;

  @override
  State<_StackShelvesBar> createState() => _StackShelvesBarState();
}

class _StackShelvesBarState extends State<_StackShelvesBar> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _renameCtrl = TextEditingController();
  final FocusNode _renameFocus = FocusNode();
  final Map<String, GlobalKey> _chipKeys = {};

  late List<String> _order;
  bool _scrolledFromStart = false;
  String? _expandedShelf;
  String? _renamingShelf;

  String? _draggingShelf;
  double _dragStartGlobalX = 0;
  double _dragDeltaX = 0;
  bool _dragMovedPastSlop = false;

  static const List<String> _quickShelfSuggestions = [
    'Weekly',
    'Favorites',
    'Re-read',
    'Completed',
    'Peak',
    'Chill',
  ];

  @override
  void initState() {
    super.initState();
    _order = List<String>.from(widget.shelves);
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant _StackShelvesBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_draggingShelf == null && !listEquals(_order, widget.shelves)) {
      _order = List<String>.from(widget.shelves);
    }
    if (_expandedShelf != null && !widget.shelves.contains(_expandedShelf)) {
      _expandedShelf = null;
    }
    if (_renamingShelf != null && !widget.shelves.contains(_renamingShelf)) {
      _renamingShelf = null;
    }
    _chipKeys.removeWhere((k, _) => !_order.contains(k));
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _renameCtrl.dispose();
    _renameFocus.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final next = _scrollController.offset > 2.0;
    if (next != _scrolledFromStart) {
      setState(() => _scrolledFromStart = next);
    }
  }

  GlobalKey _keyFor(String shelf) =>
      _chipKeys.putIfAbsent(shelf, GlobalKey.new);

  Future<void> _openCreateShelfSheet() async {
    HapticFeedback.selectionClick();
    if (_expandedShelf != null || _renamingShelf != null) {
      setState(() {
        _expandedShelf = null;
        _renamingShelf = null;
      });
    }
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final existingLower =
        widget.shelves.map((s) => s.trim().toLowerCase()).toSet();
    final suggestions = _quickShelfSuggestions
        .where((s) => !existingLower.contains(s.toLowerCase()))
        .toList(growable: false);

    final createdName = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _NewShelfSheet(
        colors: colors,
        isDark: isDark,
        existingNamesLower: existingLower,
        suggestions: suggestions,
        onOpenManage: widget.shelves.isEmpty
            ? null
            : () {
                Navigator.of(sheetCtx).pop();
                _openManageShelvesSheet();
              },
      ),
    );
    if (createdName == null || createdName.trim().isEmpty) return;
    final clean = createdName.trim();
    await widget.onCreateShelf(clean);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    showMangrinSnackBar(
      context,
      'Created shelf #$clean',
      tone: MangrinToastTone.success,
    );
  }

  Future<void> _openManageShelvesSheet() async {
    HapticFeedback.selectionClick();
    if (_expandedShelf != null || _renamingShelf != null) {
      setState(() {
        _expandedShelf = null;
        _renamingShelf = null;
      });
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ManageShelvesSheet(
        library: widget.library,
        onCreateShelf: _openCreateShelfSheet,
        onRenameShelf: widget.onRenameShelf,
        onDeleteShelf: widget.onDeleteShelf,
        onReorderShelves: widget.onReorderShelves,
      ),
    );
  }

  void _startRename(String shelf) {
    setState(() {
      _renamingShelf = shelf;
      _renameCtrl.text = shelf;
      _renameCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: shelf.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _renameFocus.requestFocus();
    });
  }

  Future<void> _submitRename(String oldName) async {
    final next = _renameCtrl.text.trim();
    setState(() {
      _renamingShelf = null;
      _expandedShelf = null;
    });
    _renameFocus.unfocus();
    if (next.isEmpty || next == oldName) return;
    await widget.onRenameShelf(oldName, next);
  }

  void _beginDrag(String shelf, double globalX, {required bool immediate}) {
    HapticFeedback.mediumImpact();
    setState(() {
      _draggingShelf = shelf;
      _dragStartGlobalX = globalX;
      _dragDeltaX = 0;
      _dragMovedPastSlop = immediate;
      if (immediate) {
        _renamingShelf = null;
      }
    });
  }

  void _updateDrag(String shelf, double globalX) {
    if (_draggingShelf != shelf) return;
    final rawDelta = globalX - _dragStartGlobalX;
    if (!_dragMovedPastSlop && rawDelta.abs() > 8.0) {
      setState(() {
        _dragMovedPastSlop = true;
        _expandedShelf = null;
        _renamingShelf = null;
        _dragDeltaX = rawDelta;
      });
    } else if (_dragMovedPastSlop) {
      setState(() => _dragDeltaX = rawDelta);
    } else {
      return;
    }

    _maybeSwapDraggedShelf(shelf, globalX);
  }

  void _maybeSwapDraggedShelf(String shelf, double pointerGlobalX) {
    final curIdx = _order.indexOf(shelf);
    if (curIdx < 0) return;

    const chipGap = 6.0;
    if (curIdx > 0) {
      final prev = _order[curIdx - 1];
      final prevBox =
          _chipKeys[prev]?.currentContext?.findRenderObject() as RenderBox?;
      if (prevBox != null && prevBox.hasSize) {
        final prevCenterX =
            prevBox.localToGlobal(Offset(prevBox.size.width / 2, 0)).dx;
        if (pointerGlobalX < prevCenterX) {
          setState(() {
            _order[curIdx] = prev;
            _order[curIdx - 1] = shelf;
            final shift = prevBox.size.width + chipGap;
            _dragStartGlobalX -= shift;
            _dragDeltaX += shift;
          });
          HapticFeedback.selectionClick();
          return;
        }
      }
    }

    if (curIdx < _order.length - 1) {
      final next = _order[curIdx + 1];
      final nextBox =
          _chipKeys[next]?.currentContext?.findRenderObject() as RenderBox?;
      if (nextBox != null && nextBox.hasSize) {
        final nextCenterX =
            nextBox.localToGlobal(Offset(nextBox.size.width / 2, 0)).dx;
        if (pointerGlobalX > nextCenterX) {
          setState(() {
            _order[curIdx] = next;
            _order[curIdx + 1] = shelf;
            final shift = nextBox.size.width + chipGap;
            _dragStartGlobalX += shift;
            _dragDeltaX -= shift;
          });
          HapticFeedback.selectionClick();
        }
      }
    }
  }

  Future<void> _endDrag(String shelf, {required bool toggleExpandOnTap}) async {
    if (_draggingShelf != shelf) return;
    final didMove = _dragMovedPastSlop;
    final committedOrder = List<String>.from(_order);
    setState(() {
      _draggingShelf = null;
      _dragDeltaX = 0;
      _dragMovedPastSlop = false;
      if (!didMove && toggleExpandOnTap) {
        _expandedShelf = _expandedShelf == shelf ? null : shelf;
        _renamingShelf = null;
      }
    });
    if (didMove) {
      await widget.onReorderShelves(committedOrder);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rightReserve =
        84.0 +
        (widget.activeFilterCount > 0 ? 18.0 : 0.0) +
        (widget.hasActiveSort ? 14.0 : 0.0);
    const leftReserve = 40.0;

    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth > 0 ? constraints.maxWidth : 320.0;
          final leftFadeStart = (leftReserve - 8).clamp(0.0, width);
          final leftFadeEnd = (leftReserve + 12).clamp(0.0, width);
          final rightFadeStart =
              (width - rightReserve - 24).clamp(leftFadeEnd, width);
          final rightFadeMid =
              (width - rightReserve - 6).clamp(rightFadeStart, width);
          final rightFadeEnd =
              (width - rightReserve + 8).clamp(rightFadeMid, width);

          final bg = colors.background;

          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Layer 1: Left-aligned horizontal shelves strip directly beside
              // the + button, with organic edge vanish mask.
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ShaderMask(
                    key: const ValueKey('stack_shelves_mask'),
                    shaderCallback: (rect) {
                      final w = rect.width <= 0 ? 1.0 : rect.width;
                      return LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: _scrolledFromStart
                            ? [
                                (leftFadeStart / w).clamp(0.0, 1.0),
                                (leftFadeEnd / w).clamp(0.0, 1.0),
                                (rightFadeStart / w).clamp(0.0, 1.0),
                                (rightFadeMid / w).clamp(0.0, 1.0),
                                (rightFadeEnd / w).clamp(0.0, 1.0),
                              ]
                            : [
                                0.0,
                                (rightFadeStart / w).clamp(0.0, 1.0),
                                (rightFadeMid / w).clamp(0.0, 1.0),
                                (rightFadeEnd / w).clamp(0.0, 1.0),
                              ],
                        colors: _scrolledFromStart
                            ? const [
                                Colors.transparent,
                                Colors.white,
                                Colors.white,
                                Color(0x55FFFFFF),
                                Colors.transparent,
                              ]
                            : const [
                                Colors.white,
                                Colors.white,
                                Color(0x55FFFFFF),
                                Colors.transparent,
                              ],
                      ).createShader(rect);
                    },
                    blendMode: BlendMode.dstIn,
                    child: SizedBox(
                      width: width,
                      child: SingleChildScrollView(
                        key: const ValueKey('stack_shelves_row'),
                        controller: _scrollController,
                        scrollDirection: Axis.horizontal,
                        physics: _draggingShelf != null
                            ? const NeverScrollableScrollPhysics()
                            : const BouncingScrollPhysics(),
                        padding: EdgeInsets.only(
                          left: leftReserve,
                          right: rightReserve + 14,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            MangrinSelectChip(
                              label: 'All Shelves',
                              selected: widget.selectedShelf == null,
                              dense: true,
                              onTap: () {
                                if (_expandedShelf != null ||
                                    _renamingShelf != null) {
                                  setState(() {
                                    _expandedShelf = null;
                                    _renamingShelf = null;
                                  });
                                }
                                widget.onSelectShelf(null);
                              },
                            ),
                            for (final shelf in _order) ...[
                              const SizedBox(width: 6),
                              _buildShelfChip(shelf, colors, isDark),
                            ],
                            if (_order.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Material(
                                color: colors.surfaceControl,
                                shape: const StadiumBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  key: const ValueKey('stack_manage_shelves_btn'),
                                  onTap: _openManageShelvesSheet,
                                  customBorder: const StadiumBorder(),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.edit_rounded,
                                          size: 13.5,
                                          color: colors.mutedInk,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Edit',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: colors.mutedInk,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Layer 2: Soft organic dissolve ramps behind stationary left +
              // and right split-pill so shelves visibly vanish behind them.
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: leftReserve + 8,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.72, 1.0],
                        colors: [
                          bg,
                          bg.withValues(alpha: 0.72),
                          bg.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: rightReserve + 28,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.42, 1.0],
                        colors: [
                          bg.withValues(alpha: 0.0),
                          bg.withValues(alpha: 0.78),
                          bg,
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Layer 3: Stationary leftmost `+` button to create shelves.
              Positioned(
                left: 0,
                child: Semantics(
                  button: true,
                  label: 'Create shelf',
                  child: MangrinGlassSurface(
                    borderRadius: BorderRadius.circular(999),
                    blurSigma: 10,
                    tintColor: isDark
                        ? colors.surfaceElevated
                        : colors.background,
                    tintOpacity: isDark ? 0.88 : 0.92,
                    shadows: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.18 : 0.06,
                        ),
                        blurRadius: 7,
                        offset: const Offset(0, 2),
                      ),
                    ],
                    child: InkWell(
                      key: const ValueKey('stack_add_shelf_btn'),
                      onTap: _openCreateShelfSheet,
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(
                          Icons.add_rounded,
                          size: 19,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Layer 4: Stationary split Filter / Sort pill on the right.
              Positioned(
                right: 0,
                child: _StackSplitFilterSortPill(
                  activeFilterCount: widget.activeFilterCount,
                  hasActiveSort: widget.hasActiveSort,
                  sortAscending: widget.sortAscending,
                  onTapFilter: widget.onTapFilter,
                  onTapSort: widget.onTapSort,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildShelfChip(String shelf, MangrinColors colors, bool isDark) {
    final selected = widget.selectedShelf == shelf;
    final expanded = _expandedShelf == shelf;
    final renaming = _renamingShelf == shelf;
    final dragging = _draggingShelf == shelf && _dragMovedPastSlop;

    final bg = dragging
        ? colors.onBackground
        : (selected || expanded ? colors.secondary : colors.surfaceControl);
    final fg = dragging
        ? colors.background
        : (selected || expanded ? colors.onSecondary : colors.onBackground);

    Widget chipContent = AnimatedContainer(
      duration: dragging ? Duration.zero : MangrinSpecs.fastAnim,
      curve: Curves.easeOutCubic,
      height: 32,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: dragging
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.09),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : (selected || expanded)
                ? [
                    BoxShadow(
                      color: colors.secondary.withValues(alpha: 0.10),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (expanded && !renaming)
              GestureDetector(
                key: ValueKey('shelf_drag_handle_$shelf'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) =>
                    _beginDrag(shelf, d.globalPosition.dx, immediate: true),
                onHorizontalDragUpdate: (d) =>
                    _updateDrag(shelf, d.globalPosition.dx),
                onHorizontalDragEnd: (_) =>
                    _endDrag(shelf, toggleExpandOnTap: false),
                onHorizontalDragCancel: () =>
                    _endDrag(shelf, toggleExpandOnTap: false),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, right: 2),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 16,
                    color: fg,
                  ),
                ),
              ),
            if (renaming)
              SizedBox(
                width: 112,
                child: Padding(
                  padding: const EdgeInsets.only(left: 11),
                  child: TextField(
                    key: ValueKey('shelf_rename_input_$shelf'),
                    controller: _renameCtrl,
                    focusNode: _renameFocus,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submitRename(shelf),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              )
            else
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (expanded) {
                    setState(() => _expandedShelf = null);
                    return;
                  }
                  if (_expandedShelf != null || _renamingShelf != null) {
                    setState(() {
                      _expandedShelf = null;
                      _renamingShelf = null;
                    });
                  }
                  widget.onSelectShelf(selected ? null : shelf);
                },
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 6 : 11,
                    vertical: 6,
                  ),
                  child: Text(
                    '#$shelf',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: renaming
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          key: ValueKey('shelf_rename_save_$shelf'),
                          onTap: () => _submitRename(shelf),
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 6,
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: fg,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            _renameFocus.unfocus();
                            setState(() => _renamingShelf = null);
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.only(
                              left: 2,
                              right: 8,
                              top: 6,
                              bottom: 6,
                            ),
                            child: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: fg.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                      ],
                    )
                  : expanded
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: 'Rename',
                              child: InkWell(
                                key: ValueKey('shelf_rename_btn_$shelf'),
                                onTap: () => _startRename(shelf),
                                borderRadius: BorderRadius.circular(999),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 6,
                                  ),
                                  child: Icon(
                                    Icons.edit_rounded,
                                    size: 15,
                                    color: fg,
                                  ),
                                ),
                              ),
                            ),
                            Tooltip(
                              message: 'Delete',
                              child: InkWell(
                                key: ValueKey('shelf_delete_btn_$shelf'),
                                onTap: () async {
                                  setState(() => _expandedShelf = null);
                                  await widget.onDeleteShelf(shelf);
                                },
                                borderRadius: BorderRadius.circular(999),
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 4,
                                    right: 10,
                                    top: 6,
                                    bottom: 6,
                                  ),
                                  child: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: colors.primaryInk,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );

    if (!renaming) {
      chipContent = GestureDetector(
        key: ValueKey('shelf_chip_$shelf'),
        onLongPressStart: (d) =>
            _beginDrag(shelf, d.globalPosition.dx, immediate: false),
        onLongPressMoveUpdate: (d) =>
            _updateDrag(shelf, d.globalPosition.dx),
        onLongPressEnd: (_) =>
            _endDrag(shelf, toggleExpandOnTap: true),
        onLongPressCancel: () =>
            _endDrag(shelf, toggleExpandOnTap: false),
        child: chipContent,
      );
    }

    return KeyedSubtree(
      key: _keyFor(shelf),
      child: Transform.translate(
        offset: Offset(dragging ? _dragDeltaX : 0, 0),
        child: AnimatedScale(
          scale: dragging ? 1.07 : 1.0,
          duration: MangrinSpecs.fastAnim,
          curve: Curves.easeOutCubic,
          child: chipContent,
        ),
      ),
    );
  }
}

/// Matte frosted modal sheet for creating a new shelf with live duplicate
/// validation and 1-tap quick suggestions.
class _NewShelfSheet extends StatefulWidget {
  const _NewShelfSheet({
    required this.colors,
    required this.isDark,
    required this.existingNamesLower,
    required this.suggestions,
    this.onOpenManage,
  });

  final MangrinColors colors;
  final bool isDark;
  final Set<String> existingNamesLower;
  final List<String> suggestions;
  final VoidCallback? onOpenManage;

  @override
  State<_NewShelfSheet> createState() => _NewShelfSheetState();
}

class _NewShelfSheetState extends State<_NewShelfSheet> {
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _trimmed => _ctrl.text.trim();

  bool get _isDuplicate =>
      _trimmed.isNotEmpty &&
      widget.existingNamesLower.contains(_trimmed.toLowerCase());

  bool get _canSubmit => _trimmed.isNotEmpty && !_isDuplicate;

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop(_trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = widget.isDark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.88 : 0.92,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MangrinSheetHandle(),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.secondaryTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.tag_rounded,
                    size: 18,
                    color: colors.secondaryInk,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'New shelf',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                ),
                if (widget.onOpenManage != null)
                  TextButton.icon(
                    onPressed: widget.onOpenManage,
                    icon: Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: colors.mutedInk,
                    ),
                    label: Text(
                      'Manage',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: colors.mutedInk,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: colors.mutedInk),
                ),
              ],
            ),
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceControl,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 6),
                    child: Text(
                      '#',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: colors.secondaryInk,
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('stack_new_shelf_input'),
                      controller: _ctrl,
                      focusNode: _focus,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.onBackground,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Weekly, Favorites, Re-read…',
                        hintStyle: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.mutedInk,
                        ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  if (_ctrl.text.isNotEmpty)
                    IconButton(
                      onPressed: () {
                        _ctrl.clear();
                        setState(() {});
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: colors.mutedInk,
                      ),
                    ),
                ],
              ),
            ),
            AnimatedSize(
              duration: MangrinSpecs.fastAnim,
              curve: Curves.easeOutCubic,
              child: _isDuplicate
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: Text(
                        'A shelf named "#$_trimmed" already exists.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.primaryInk,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (widget.suggestions.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final suggestion in widget.suggestions)
                    MangrinSelectChip(
                      label: '#$suggestion',
                      dense: true,
                      selected: _trimmed.toLowerCase() ==
                          suggestion.toLowerCase(),
                      tone: MangrinTone.secondary,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _ctrl.text = suggestion;
                        _ctrl.selection = TextSelection.collapsed(
                          offset: suggestion.length,
                        );
                        setState(() {});
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: MangrinPillButton(
                key: const ValueKey('stack_new_shelf_submit'),
                label: _trimmed.isNotEmpty
                    ? 'Create #$_trimmed'
                    : 'Create shelf',
                icon: Icons.add_rounded,
                expand: true,
                onPressed: _canSubmit ? _submit : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full frosted bottom sheet for managing shelves: reorder vertically via drag
/// handles, see title counts, rename inline with full-width validation, delete
/// with undo toast, or add a new shelf.
class _ManageShelvesSheet extends StatefulWidget {
  const _ManageShelvesSheet({
    required this.library,
    required this.onCreateShelf,
    required this.onRenameShelf,
    required this.onDeleteShelf,
    required this.onReorderShelves,
  });

  final LibraryRepository library;
  final Future<void> Function() onCreateShelf;
  final Future<bool> Function(String oldName, String newName) onRenameShelf;
  final Future<void> Function(String name) onDeleteShelf;
  final Future<void> Function(List<String> newOrder) onReorderShelves;

  @override
  State<_ManageShelvesSheet> createState() => _ManageShelvesSheetState();
}

class _ManageShelvesSheetState extends State<_ManageShelvesSheet> {
  final TextEditingController _renameCtrl = TextEditingController();
  final FocusNode _renameFocus = FocusNode();
  String? _editingShelf;

  @override
  void dispose() {
    _renameCtrl.dispose();
    _renameFocus.dispose();
    super.dispose();
  }

  void _beginRename(String shelf) {
    setState(() {
      _editingShelf = shelf;
      _renameCtrl.text = shelf;
      _renameCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: shelf.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _renameFocus.requestFocus();
    });
  }

  Future<void> _saveRename(String oldName) async {
    final next = _renameCtrl.text.trim();
    if (next.isEmpty || next == oldName) {
      setState(() => _editingShelf = null);
      return;
    }
    final ok = await widget.onRenameShelf(oldName, next);
    if (!mounted) return;
    if (ok) {
      _renameFocus.unfocus();
      setState(() => _editingShelf = null);
    }
  }

  int _countForShelf(String shelf) => widget.library.entries
      .where((e) => e.customTags.contains(shelf))
      .length;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 24, 16, 16 + bottomInset),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.90 : 0.94,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: ListenableBuilder(
            listenable: widget.library,
            builder: (context, _) {
              final shelves = List<String>.from(widget.library.allCustomTags);
              final trimmed = _renameCtrl.text.trim();
              final isDup = _editingShelf != null &&
                  trimmed.isNotEmpty &&
                  shelves.any(
                    (s) =>
                        s != _editingShelf &&
                        s.toLowerCase() == trimmed.toLowerCase(),
                  );

              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const MangrinSheetHandle(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Text(
                                'Manage shelves',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              const SizedBox(width: 8),
                              MangrinBadge(
                                label: '${shelves.length}',
                                tone: MangrinTone.neutral,
                              ),
                            ],
                          ),
                        ),
                        MangrinPillButton(
                          label: 'New',
                          icon: Icons.add_rounded,
                          size: MangrinButtonSize.compact,
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onCreateShelf();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (shelves.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No shelves yet. Tap New to create one.',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colors.mutedInk,
                            ),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ReorderableListView.builder(
                          shrinkWrap: true,
                          buildDefaultDragHandles: false,
                          itemCount: shelves.length,
                          onReorderItem: (oldIndex, newIndex) async {
                            final next = List<String>.from(shelves);
                            final moved = next.removeAt(oldIndex);
                            next.insert(newIndex, moved);
                            HapticFeedback.selectionClick();
                            await widget.onReorderShelves(next);
                          },
                          proxyDecorator: (child, _, _) => Material(
                            color: Colors.transparent,
                            elevation: 6,
                            borderRadius: BorderRadius.circular(18),
                            child: child,
                          ),
                          itemBuilder: (context, index) {
                            final shelf = shelves[index];
                            final count = _countForShelf(shelf);
                            final editing = _editingShelf == shelf;

                            return Container(
                              key: ValueKey('manage_shelf_row_$shelf'),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                              decoration: BoxDecoration(
                                color: editing
                                    ? colors.secondaryTint
                                    : colors.surfaceControl,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: editing
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 8,
                                                right: 4,
                                              ),
                                              child: Text(
                                                '#',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.secondaryInk,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: TextField(
                                                key: ValueKey(
                                                  'manage_shelf_input_$shelf',
                                                ),
                                                controller: _renameCtrl,
                                                focusNode: _renameFocus,
                                                textInputAction:
                                                    TextInputAction.done,
                                                onChanged: (_) =>
                                                    setState(() {}),
                                                onSubmitted: (_) =>
                                                    _saveRename(shelf),
                                                style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.onBackground,
                                                ),
                                                decoration:
                                                    const InputDecoration(
                                                  border: InputBorder.none,
                                                  isDense: true,
                                                  contentPadding:
                                                      EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Save',
                                              onPressed: isDup ||
                                                      trimmed.isEmpty
                                                  ? null
                                                  : () => _saveRename(shelf),
                                              icon: Icon(
                                                Icons.check_rounded,
                                                color: colors.secondaryInk,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Cancel',
                                              onPressed: () {
                                                _renameFocus.unfocus();
                                                setState(
                                                  () => _editingShelf = null,
                                                );
                                              },
                                              icon: Icon(
                                                Icons.close_rounded,
                                                color: colors.mutedInk,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (isDup)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              left: 10,
                                              bottom: 4,
                                            ),
                                            child: Text(
                                              'Shelf "#$trimmed" already exists.',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: colors.primaryInk,
                                              ),
                                            ),
                                          ),
                                      ],
                                    )
                                  : Row(
                                      children: [
                                        ReorderableDragStartListener(
                                          index: index,
                                          child: Padding(
                                            padding: const EdgeInsets.all(6),
                                            child: Icon(
                                              Icons.drag_handle_rounded,
                                              size: 20,
                                              color: colors.mutedInk,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '#$shelf',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.onBackground,
                                                ),
                                              ),
                                              Text(
                                                count == 0
                                                    ? 'Empty'
                                                    : '$count ${count == 1 ? 'title' : 'titles'}',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.mutedInk,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Rename',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _beginRename(shelf),
                                          icon: Icon(
                                            Icons.edit_rounded,
                                            size: 18,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () async {
                                            await widget.onDeleteShelf(shelf);
                                          },
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 19,
                                            color: colors.primaryInk,
                                          ),
                                        ),
                                      ],
                                    ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
