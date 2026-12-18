import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'brand_primitives.dart';
import 'header_search_controller.dart';

/// Sliver header with inverted capsule curves, animated morphed wordmark,
/// opaque background-colored search button, and expandable search/filter/sort panel.
class MangrinSliverHeader extends StatefulWidget {
  const MangrinSliverHeader({
    super.key,
    required this.searchController,
    this.primaryPrefix = 'mang',
    this.contrastSuffix = 'rin',
    this.underlineFromPrefix = 'man',
    this.wordmarkKey = const ValueKey('mangrin_wordmark'),
    this.onSubmitSearch,
  });

  final HeaderSearchController searchController;
  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final Key wordmarkKey;
  final ValueChanged<String>? onSubmitSearch;

  @override
  State<MangrinSliverHeader> createState() => _MangrinSliverHeaderState();
}

class _MangrinSliverHeaderState extends State<MangrinSliverHeader> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.searchController.query);
    widget.searchController.addListener(_syncTextFromController);
  }

  @override
  void didUpdateWidget(covariant MangrinSliverHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchController != widget.searchController) {
      oldWidget.searchController.removeListener(_syncTextFromController);
      widget.searchController.addListener(_syncTextFromController);
      _textController.text = widget.searchController.query;
    }
  }

  void _syncTextFromController() {
    if (_textController.text != widget.searchController.query) {
      _textController.value = TextEditingValue(
        text: widget.searchController.query,
        selection:
            TextSelection.collapsed(offset: widget.searchController.query.length),
      );
    }
  }

  @override
  void dispose() {
    widget.searchController.removeListener(_syncTextFromController);
    _textController.dispose();
    super.dispose();
  }

  void _openFilterSheet() {
    final colors = MangrinColors.of(context);
    final ctrl = widget.searchController;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => TapRegion(
          groupId: ctrl,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 20),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.68,
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  decoration: BoxDecoration(
                    color: colors.background.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: colors.tertiary.withValues(alpha: 0.28),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Filter',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                            const Spacer(),
                            if (ctrl.activeFilterCount > 0)
                              TextButton(
                                onPressed: () {
                                  ctrl.clearFiltersOnly();
                                  setModalState(() {});
                                },
                                child: Text(
                                  'Clear',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: ctrl.filterOptions.map((opt) {
                            final isSelected = ctrl.activeFilter == opt ||
                                (ctrl.activeFilter == null && opt == 'All');
                            return _FilterPill(
                              label: opt,
                              selected: isSelected,
                              onTap: () {
                                ctrl.setFilter(opt);
                                setModalState(() {});
                              },
                            );
                          }).toList(),
                        ),
                        if (ctrl.availableGenres.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Genres',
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
                            children: ctrl.availableGenres.map((g) {
                              final selected = ctrl.selectedGenres.contains(g);
                              return _FilterPill(
                                label: g,
                                selected: selected,
                                onTap: () {
                                  ctrl.toggleGenre(g);
                                  setModalState(() {});
                                },
                              );
                            }).toList(),
                          ),
                        ],
                        if (ctrl.availableTags.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Tags',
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
                            children: ctrl.availableTags.take(30).map((t) {
                              final selected = ctrl.selectedTags.contains(t);
                              return _FilterPill(
                                label: '#$t',
                                selected: selected,
                                onTap: () {
                                  ctrl.toggleTag(t);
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
            ),
          ),
        ),
      ),
    );
  }

  void _openOptionPicker({
    required String title,
    required List<String> options,
    required String? selected,
    required ValueChanged<String?> onSelected,
  }) {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => TapRegion(
        groupId: widget.searchController,
        child: Padding(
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
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: options.map((opt) {
                        final isSelected = selected == opt ||
                            (selected == null &&
                                (opt == 'All' || opt == 'Default'));
                        return InkWell(
                          onTap: () {
                            onSelected(opt);
                            Navigator.of(context).pop();
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colors.primary
                                  : colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              opt,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: isSelected
                                    ? Colors.white
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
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
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final screenHeight = media.size.height;
    final screenWidth = media.size.width;
    const curveRadius = 28.0;

    return ListenableBuilder(
      listenable: widget.searchController,
      builder: (context, _) {
        final expanded = widget.searchController.shouldShowExpanded;
        final baseBody = (screenHeight * 0.165).clamp(118.0, 166.0);
        final searchExtra = expanded ? 104.0 : 0.0;
        final totalMaxExtent = topInset + baseBody + searchExtra + curveRadius;

        return SliverPersistentHeader(
          floating: true,
          pinned: false,
          delegate: _MangrinHeaderDelegate(
            maxHeaderExtent: totalMaxExtent,
            topInset: topInset,
            curveRadius: curveRadius,
            screenWidth: screenWidth,
            expanded: expanded,
            searchController: widget.searchController,
            textController: _textController,
            primaryPrefix: widget.primaryPrefix,
            contrastSuffix: widget.contrastSuffix,
            underlineFromPrefix: widget.underlineFromPrefix,
            wordmarkKey: widget.wordmarkKey,
            onSubmitSearch: widget.onSubmitSearch,
            onOpenFilter: widget.searchController.filterOptions.isEmpty &&
                    widget.searchController.availableGenres.isEmpty
                ? null
                : _openFilterSheet,
            onOpenSort: widget.searchController.sortOptions.isEmpty
                ? null
                : () => _openOptionPicker(
                      title: 'Sort',
                      options: widget.searchController.sortOptions,
                      selected: widget.searchController.activeSort,
                      onSelected: widget.searchController.setSort,
                    ),
          ),
        );
      },
    );
  }
}

class _MangrinHeaderDelegate extends SliverPersistentHeaderDelegate {
  _MangrinHeaderDelegate({
    required this.maxHeaderExtent,
    required this.topInset,
    required this.curveRadius,
    required this.screenWidth,
    required this.expanded,
    required this.searchController,
    required this.textController,
    required this.primaryPrefix,
    required this.contrastSuffix,
    required this.underlineFromPrefix,
    required this.wordmarkKey,
    this.onSubmitSearch,
    this.onOpenFilter,
    this.onOpenSort,
  });

  final double maxHeaderExtent;
  final double topInset;
  final double curveRadius;
  final double screenWidth;
  final bool expanded;
  final HeaderSearchController searchController;
  final TextEditingController textController;
  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final Key wordmarkKey;
  final ValueChanged<String>? onSubmitSearch;
  final VoidCallback? onOpenFilter;
  final VoidCallback? onOpenSort;

  @override
  double get minExtent => 0.0;

  @override
  double get maxExtent => maxHeaderExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final currentHeight = (maxExtent - shrinkOffset).clamp(0.0, maxExtent);
    if (currentHeight <= 0.5) {
      return const SizedBox.shrink();
    }

    final collapseProgress = (shrinkOffset / maxExtent).clamp(0.0, 1.0);
    final contentOpacity = (1.0 - collapseProgress * 1.45).clamp(0.0, 1.0);
    final colors = MangrinColors.of(context);

    return SizedBox(
      height: currentHeight,
      width: double.infinity,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: maxExtent,
          maxHeight: maxExtent,
          child: TapRegion(
            groupId: searchController,
            onTapOutside: (_) => searchController.closeIfIdle(),
            child: CustomPaint(
              painter: InvertedCapsulePainter(
                color: colors.tertiary,
                curveRadius: curveRadius,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  topInset + 14,
                  22,
                  curveRadius + 14,
                ),
                child: Opacity(
                  opacity: contentOpacity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: AnimatedBrandWordmark(
                                  key: wordmarkKey,
                                  primaryPrefix: primaryPrefix,
                                  contrastSuffix: contrastSuffix,
                                  underlineFromPrefix: underlineFromPrefix,
                                  fontSize:
                                      (screenWidth * 0.098).clamp(34.0, 44.0),
                                  primaryColor: colors.primary,
                                  contrastColor: colors.onBackground,
                                  underlineColor: colors.secondary,
                                  fontFamily: MangrinTheme.fontFamily,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          _OpaqueSearchButton(
                            isOpen: expanded,
                            onTap: () {
                              if (searchController.isActive) {
                                searchController.clearAll();
                              } else if (searchController.isOpen) {
                                searchController.closeIfIdle();
                              } else {
                                searchController.open();
                              }
                            },
                          ),
                        ],
                      ),
                      if (expanded) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 46,
                                decoration: BoxDecoration(
                                  color: colors.background,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: TextField(
                                  controller: textController,
                                  autofocus: searchController.isOpen &&
                                      searchController.query.isEmpty,
                                  onChanged: searchController.setQuery,
                                  onSubmitted: (val) {
                                    searchController.setQuery(val);
                                    onSubmitSearch?.call(val);
                                  },
                                  textInputAction: TextInputAction.search,
                                  style: TextStyle(
                                    color: colors.onBackground,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Search',
                                    filled: false,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    suffixIcon: searchController.isActive
                                        ? IconButton(
                                            onPressed: searchController.clearAll,
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: colors.tertiary,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Material(
                              color: colors.background,
                              shape: const CircleBorder(),
                              child: InkWell(
                                onTap: () {
                                  searchController.setQuery(textController.text);
                                  onSubmitSearch?.call(textController.text);
                                },
                                customBorder: const CircleBorder(),
                                child: SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 21,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (onOpenFilter != null)
                              _HeaderControlChip(
                                icon: Icons.tune_rounded,
                                label: searchController.activeFilterCount > 1
                                    ? 'Filter (${searchController.activeFilterCount})'
                                    : searchController.activeFilter ??
                                        (searchController
                                                .selectedGenres.isNotEmpty
                                            ? searchController
                                                .selectedGenres.first
                                            : searchController
                                                    .selectedTags.isNotEmpty
                                                ? '#${searchController.selectedTags.first}'
                                                : 'Filter'),
                                active: searchController.activeFilterCount > 0,
                                onTap: onOpenFilter!,
                              ),
                            if (onOpenFilter != null && onOpenSort != null)
                              const SizedBox(width: 8),
                            if (onOpenSort != null)
                              _HeaderControlChip(
                                icon: Icons.swap_vert_rounded,
                                label: searchController.activeSort ?? 'Sort',
                                active: searchController.activeSort != null,
                                onTap: onOpenSort!,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MangrinHeaderDelegate oldDelegate) {
    return maxHeaderExtent != oldDelegate.maxHeaderExtent ||
        topInset != oldDelegate.topInset ||
        screenWidth != oldDelegate.screenWidth ||
        expanded != oldDelegate.expanded ||
        primaryPrefix != oldDelegate.primaryPrefix ||
        contrastSuffix != oldDelegate.contrastSuffix ||
        searchController != oldDelegate.searchController;
  }
}

class _OpaqueSearchButton extends StatelessWidget {
  const _OpaqueSearchButton({
    required this.onTap,
    required this.isOpen,
  });

  final VoidCallback onTap;
  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Material(
      color: colors.background,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 48,
          height: 48,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(
              isOpen ? Icons.close_rounded : Icons.search_rounded,
              key: ValueKey(isOpen),
              size: 24,
              color: colors.onBackground,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
      child: AnimatedContainer(
        duration: MangrinSpecs.fastAnim,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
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

class _HeaderControlChip extends StatelessWidget {
  const _HeaderControlChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: active ? colors.secondary : colors.background,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: colors.onBackground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
