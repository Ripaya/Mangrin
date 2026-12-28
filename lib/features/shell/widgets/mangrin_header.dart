import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'brand_primitives.dart';
import 'header_search_controller.dart';
import 'mangrin_controls.dart';
import 'mangrin_glass.dart';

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
    this.trailingActions = const [],
    this.showSearchButton = true,
  });

  final HeaderSearchController searchController;
  final String primaryPrefix;
  final String contrastSuffix;
  final String underlineFromPrefix;
  final Key wordmarkKey;
  final ValueChanged<String>? onSubmitSearch;
  final List<Widget> trailingActions;
  final bool showSearchButton;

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
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) => TapRegion(
          groupId: ctrl,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 20),
            child: MangrinGlassSurface(
              borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
              blurSigma: 12,
              tintColor: colors.background,
              tintOpacity: 0.88,
              rimWidth: 0.0,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.68,
                ),
                child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const MangrinSheetHandle(),
                        const SizedBox(height: 10),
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
                                onPressed: ctrl.clearFiltersOnly,
                                child: Text(
                                  'Clear',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: colors.primaryInk,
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
                              onTap: () => ctrl.setFilter(opt),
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
                              color: colors.mutedInk,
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
                                onTap: () => ctrl.toggleGenre(g),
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
                              color: colors.mutedInk,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: {
                              ...ctrl.selectedTags,
                              ...ctrl.availableTags.take(30),
                            }.map((t) {
                              final selected = ctrl.selectedTags.contains(t);
                              return _FilterPill(
                                label: '#$t',
                                selected: selected,
                                onTap: () => ctrl.toggleTag(t),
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
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => TapRegion(
        groupId: widget.searchController,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: MangrinGlassSurface(
            borderRadius: BorderRadius.circular(28),
            blurSigma: 12,
            tintColor: colors.background,
            tintOpacity: 0.88,
            rimWidth: 0.0,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const MangrinSheetHandle(),
                    const SizedBox(height: 10),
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
                        return Material(
                          color: isSelected
                              ? colors.primary
                              : colors.surfaceControl,
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              onSelected(opt);
                              Navigator.of(context).pop();
                            },
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              child: Text(
                                opt,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: isSelected
                                      ? colors.onPrimary
                                      : colors.onBackground,
                                ),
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
        );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final screenHeight = media.size.height;
    final screenWidth = media.size.width;
    final textScaler = media.textScaler;
    const curveRadius = 28.0;

    return ListenableBuilder(
      listenable: widget.searchController,
      builder: (context, _) {
        final expanded = widget.searchController.shouldShowExpanded;
        final fontSize = (screenWidth * 0.098).clamp(34.0, 44.0);
        final minWordmarkBody =
            (textScaler.scale(fontSize) * 1.05 + 42.0).clamp(78.0, 166.0);
        final baseBody = (screenHeight * 0.165).clamp(118.0, 166.0);
        final effectiveBaseBody =
            baseBody > minWordmarkBody ? baseBody : minWordmarkBody;
        final chipHeight = (textScaler.scale(12.0) * 1.35 + 14).clamp(30.0, 52.0);
        final scaledSearchExtra = 14.0 + 46.0 + 8.0 + chipHeight;
        final searchExtra = expanded
            ? (scaledSearchExtra > 104.0 ? scaledSearchExtra : 104.0)
            : 0.0;
        final totalMaxExtent =
            topInset + effectiveBaseBody + searchExtra + curveRadius;

        final ctrl = widget.searchController;
        final filterLabel = ctrl.activeFilterCount > 1
            ? 'Filter (${ctrl.activeFilterCount})'
            : ctrl.activeFilter ??
                (ctrl.selectedGenres.isNotEmpty
                    ? ctrl.selectedGenres.first
                    : ctrl.selectedTags.isNotEmpty
                        ? '#${ctrl.selectedTags.first}'
                        : 'Filter');
        final sortLabel = ctrl.activeSort ?? 'Sort';
        return SliverPersistentHeader(
          floating: true,
          pinned: false,
          delegate: _MangrinHeaderDelegate(
            maxHeaderExtent: totalMaxExtent,
            topInset: topInset,
            curveRadius: curveRadius,
            screenWidth: screenWidth,
            expanded: expanded,
            searchController: ctrl,
            textController: _textController,
            primaryPrefix: widget.primaryPrefix,
            contrastSuffix: widget.contrastSuffix,
            underlineFromPrefix: widget.underlineFromPrefix,
            wordmarkKey: widget.wordmarkKey,
            onSubmitSearch: widget.onSubmitSearch,
            trailingActions: widget.trailingActions,
            showSearchButton: widget.showSearchButton,
            filterLabel: filterLabel,
            sortLabel: sortLabel,
            queryActive: ctrl.isActive,
            activeFilterCount: ctrl.activeFilterCount,
            hasActiveSort: ctrl.activeSort != null,
            trailingCount: widget.trailingActions.length,
            onOpenFilter: ctrl.filterOptions.isEmpty &&
                    ctrl.availableGenres.isEmpty &&
                    ctrl.availableTags.isEmpty
                ? null
                : _openFilterSheet,
            onOpenSort: ctrl.sortOptions.isEmpty
                ? null
                : () => _openOptionPicker(
                      title: 'Sort',
                      options: ctrl.sortOptions,
                      selected: ctrl.activeSort,
                      onSelected: ctrl.setSort,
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
    required this.filterLabel,
    required this.sortLabel,
    required this.queryActive,
    required this.activeFilterCount,
    required this.hasActiveSort,
    required this.trailingCount,
    this.onSubmitSearch,
    this.trailingActions = const [],
    this.showSearchButton = true,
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
  final String filterLabel;
  final String sortLabel;
  final bool queryActive;
  final int activeFilterCount;
  final bool hasActiveSort;
  final int trailingCount;
  final ValueChanged<String>? onSubmitSearch;
  final List<Widget> trailingActions;
  final bool showSearchButton;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Use high-contrast editorial masthead surfaces when on the default stone
    // palette so the Crimson + Ink + Chartreuse wordmark meets WCAG contrast,
    // while still honoring any custom user hex tint.
    final isDefaultTertiary =
        colors.tertiary.toARGB32() == MangrinColors.brandTertiary.toARGB32();
    final headerSurface = isDefaultTertiary
        ? (isDark ? const Color(0xFF161614) : const Color(0xFFECEAE4))
        : colors.tertiary;
    final headerContrast = isDefaultTertiary
        ? colors.onBackground
        : colors.onTertiary;
    final underlineTone = isDefaultTertiary && !isDark
        ? colors.secondaryInk
        : colors.secondary;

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
            child: RepaintBoundary(
              child: CustomPaint(
                painter: InvertedCapsulePainter(
                  color: headerSurface,
                  curveRadius: curveRadius,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    topInset + 14,
                    22,
                    curveRadius + 14,
                  ),
                  child: contentOpacity >= 0.995
                      ? _buildHeaderContent(
                          context,
                          colors: colors,
                          headerContrast: headerContrast,
                          underlineTone: underlineTone,
                        )
                      : Opacity(
                          opacity: contentOpacity,
                          child: _buildHeaderContent(
                            context,
                            colors: colors,
                            headerContrast: headerContrast,
                            underlineTone: underlineTone,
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

  Widget _buildHeaderContent(
    BuildContext context, {
    required MangrinColors colors,
    required Color headerContrast,
    required Color underlineTone,
  }) {
    return Column(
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
                                  contrastColor: headerContrast,
                                  underlineColor: underlineTone,
                                  fontFamily: MangrinTheme.fontFamily,
                                ),
                              ),
                            ),
                          ),
                          if (trailingActions.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            for (var i = 0; i < trailingActions.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              trailingActions[i],
                            ],
                          ],
                          if (showSearchButton) ...[
                            const SizedBox(width: 10),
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
                                  onChanged: searchController.setQuery,
                                  onSubmitted: (val) {
                                    searchController.setQuery(val);
                                    onSubmitSearch?.call(val);
                                  },
                                  textAlignVertical: TextAlignVertical.center,
                                  textInputAction: TextInputAction.search,
                                  style: TextStyle(
                                    color: colors.onBackground,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Search',
                                    filled: false,
                                    isDense: true,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    focusedErrorBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    suffixIconConstraints:
                                        const BoxConstraints.tightFor(
                                      width: 42,
                                      height: 42,
                                    ),
                                    suffixIcon: searchController.isActive
                                        ? IconButton(
                                            padding: EdgeInsets.zero,
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints:
                                                const BoxConstraints.tightFor(
                                              width: 40,
                                              height: 40,
                                            ),
                                            onPressed: searchController.clearAll,
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: colors.mutedInk,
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
                              Flexible(
                                child: _HeaderControlChip(
                                  icon: Icons.tune_rounded,
                                  label: filterLabel,
                                  active: activeFilterCount > 0,
                                  onTap: onOpenFilter!,
                                ),
                              ),
                            if (onOpenFilter != null && onOpenSort != null)
                              const SizedBox(width: 8),
                            if (onOpenSort != null)
                              Flexible(
                                child: _HeaderControlChip(
                                  icon: Icons.swap_vert_rounded,
                                  label: sortLabel,
                                  active: hasActiveSort,
                                  onTap: onOpenSort!,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  );
  }

  @override
  bool shouldRebuild(covariant _MangrinHeaderDelegate oldDelegate) {
    final actionsChanged =
        trailingActions.length != oldDelegate.trailingActions.length ||
            !identical(trailingActions, oldDelegate.trailingActions);
    return maxHeaderExtent != oldDelegate.maxHeaderExtent ||
        topInset != oldDelegate.topInset ||
        curveRadius != oldDelegate.curveRadius ||
        screenWidth != oldDelegate.screenWidth ||
        expanded != oldDelegate.expanded ||
        primaryPrefix != oldDelegate.primaryPrefix ||
        contrastSuffix != oldDelegate.contrastSuffix ||
        underlineFromPrefix != oldDelegate.underlineFromPrefix ||
        wordmarkKey != oldDelegate.wordmarkKey ||
        searchController != oldDelegate.searchController ||
        textController != oldDelegate.textController ||
        filterLabel != oldDelegate.filterLabel ||
        sortLabel != oldDelegate.sortLabel ||
        queryActive != oldDelegate.queryActive ||
        activeFilterCount != oldDelegate.activeFilterCount ||
        hasActiveSort != oldDelegate.hasActiveSort ||
        trailingCount != oldDelegate.trailingCount ||
        showSearchButton != oldDelegate.showSearchButton ||
        actionsChanged ||
        (onOpenFilter == null) != (oldDelegate.onOpenFilter == null) ||
        (onOpenSort == null) != (oldDelegate.onOpenSort == null) ||
        onSubmitSearch != oldDelegate.onSubmitSearch;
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

    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: colors.background.withValues(alpha: 0.94),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: AnimatedSwitcher(
              duration: MangrinSpecs.fastAnim,
              switchInCurve: const Cubic(0.22, 1.14, 0.36, 1.0),
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => RotationTransition(
                turns:
                    Tween<double>(begin: 0.85, end: 1.0).animate(animation),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1.0)
                      .animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
              ),
              child: Icon(
                isOpen ? Icons.close_rounded : Icons.search_rounded,
                key: ValueKey(isOpen),
                size: 24,
                color: colors.onBackground,
              ),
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
    return AnimatedContainer(
      duration: MangrinSpecs.fastAnim,
      decoration: BoxDecoration(
        color: selected ? colors.primary : colors.surfaceControl,
        borderRadius: BorderRadius.circular(999),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.28),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: selected ? colors.onPrimary : colors.onBackground,
              ),
            ),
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
    final fg = active ? colors.onSecondary : colors.onBackground;
    return Material(
      color: active ? colors.secondary : colors.background,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
