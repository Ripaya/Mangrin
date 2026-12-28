import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/media_collection_view.dart';

/// Curated exposure list (Famous, Best, New) that smoothly reveals and
/// collapses extra items inline while keeping the scroll position anchored so
/// tapping `Show less` never leaves a blank void or triggers overscroll bounce.
class ExpandableMediaSection extends StatefulWidget {
  const ExpandableMediaSection({
    super.key,
    required this.title,
    required this.items,
    required this.library,
    required this.layout,
    this.initialCount = 4,
    this.gridColumns = 3,
    this.compact = false,
  });

  final String title;
  final List<MediaItem> items;
  final LibraryRepository library;
  final ContentViewLayout layout;
  final int initialCount;
  final int gridColumns;

  /// Shows fewer initial items (one crisp row for grids, fewer rows for list/cards)
  /// without shrinking individual item dimensions.
  final bool compact;

  @override
  State<ExpandableMediaSection> createState() => _ExpandableMediaSectionState();
}

class _ExpandableMediaSectionState extends State<ExpandableMediaSection>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  final GlobalKey _headerKey = GlobalKey();
  final GlobalKey _extraKey = GlobalKey();
  late final AnimationController _expandCtrl;
  late final CurvedAnimation _sizeAnim;

  bool _expanded = false;
  bool _keepExtraMounted = false;

  @override
  bool get wantKeepAlive => _expanded || _keepExtraMounted;

  static const Duration _animDuration = Duration(milliseconds: 260);
  static const Curve _animCurve = Curves.easeOutCubic;

  @override
  void initState() {
    super.initState();
    _expandCtrl = AnimationController(vsync: this, duration: _animDuration)
      ..addStatusListener(_handleAnimationStatus);
    _sizeAnim = CurvedAnimation(
      parent: _expandCtrl,
      curve: _animCurve,
      reverseCurve: Curves.easeInOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant ExpandableMediaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length <= _effectiveInitialCount &&
        (_expanded || _keepExtraMounted)) {
      _expanded = false;
      _keepExtraMounted = false;
      _expandCtrl.value = 0.0;
      updateKeepAlive();
    }
  }

  @override
  void dispose() {
    _sizeAnim.dispose();
    _expandCtrl.dispose();
    super.dispose();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !_expanded &&
        _keepExtraMounted &&
        mounted) {
      setState(() => _keepExtraMounted = false);
      updateKeepAlive();
    }
  }

  int get _effectiveInitialCount {
    final cols = widget.gridColumns.clamp(2, 4);
    if (widget.compact) {
      return switch (widget.layout) {
        ContentViewLayout.cards => 2,
        ContentViewLayout.list => 3,
        ContentViewLayout.grid || ContentViewLayout.coverOnlyGrid => cols,
        ContentViewLayout.compactGrid => (cols + 1).clamp(3, 5),
      };
    }
    return switch (widget.layout) {
      ContentViewLayout.cards => 3,
      ContentViewLayout.list => widget.initialCount.clamp(4, 6),
      ContentViewLayout.grid || ContentViewLayout.coverOnlyGrid => cols * 2,
      ContentViewLayout.compactGrid => (cols + 1).clamp(3, 5) * 2,
    };
  }

  double get _extraTopGap {
    return switch (widget.layout) {
      ContentViewLayout.list => 0.0,
      ContentViewLayout.cards => 0.0,
      ContentViewLayout.compactGrid => 8.0,
      ContentViewLayout.grid || ContentViewLayout.coverOnlyGrid => 12.0,
    };
  }

  void _toggleExpanded() {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    if (!_expanded) {
      setState(() {
        _expanded = true;
        _keepExtraMounted = true;
      });
      updateKeepAlive();
      if (disableAnim) {
        _expandCtrl.value = 1.0;
      } else {
        unawaited(_expandCtrl.forward());
      }
      return;
    }

    // Measure current height of the collapsible slice and the section heading
    // before collapsing so the scroll position moves in lockstep and never
    // slams into overscroll or strands the user below the section.
    final extraRender = _extraKey.currentContext?.findRenderObject();
    final currentExtraHeight =
        (extraRender is RenderBox && extraRender.hasSize)
            ? extraRender.size.height * _sizeAnim.value
            : 0.0;
    final headerRender = _headerKey.currentContext?.findRenderObject();
    final headerTopDy = (headerRender is RenderBox && headerRender.hasSize)
        ? headerRender.localToGlobal(Offset.zero).dy
        : null;
    final pos = Scrollable.maybeOf(context)?.position;
    final topClearance = MediaQuery.paddingOf(context).top + 16.0;

    double? targetOffset;
    if (pos != null && pos.hasPixels && pos.hasContentDimensions) {
      final maxAfterCollapse = math.max(
        0.0,
        pos.maxScrollExtent - currentExtraHeight,
      );
      if (headerTopDy != null && headerTopDy < topClearance) {
        targetOffset = (pos.pixels + (headerTopDy - topClearance)).clamp(
          0.0,
          maxAfterCollapse,
        );
      } else if (pos.pixels > maxAfterCollapse) {
        targetOffset = maxAfterCollapse;
      }
    }

    setState(() => _expanded = false);

    if (disableAnim) {
      _expandCtrl.value = 0.0;
      setState(() => _keepExtraMounted = false);
      updateKeepAlive();
      if (pos != null &&
          targetOffset != null &&
          (targetOffset - pos.pixels).abs() > 1.0) {
        pos.jumpTo(targetOffset);
      }
      return;
    }

    unawaited(_expandCtrl.reverse());
    if (pos != null &&
        targetOffset != null &&
        (targetOffset - pos.pixels).abs() > 2.0) {
      unawaited(
        pos.animateTo(
          targetOffset,
          duration: _animDuration,
          curve: Curves.easeInOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = MangrinColors.of(context);
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final initial = _effectiveInitialCount;
    final canExpand = widget.items.length > initial;
    final baseItems = widget.items.take(initial).toList(growable: false);
    final extraItems = canExpand
        ? widget.items.skip(initial).toList(growable: false)
        : const <MediaItem>[];
    final extraTopGap = _extraTopGap;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            key: _headerKey,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
          const SizedBox(height: 10),
          MediaCollectionView(
            items: baseItems,
            layout: widget.layout,
            gridColumns: widget.gridColumns,
            onTapItem: (item) => ContentDetailScreen.open(
              context,
              media: item,
              library: widget.library,
            ),
          ),
          if (canExpand && _keepExtraMounted)
            AnimatedBuilder(
              animation: _sizeAnim,
              builder: (context, child) {
                final f = _sizeAnim.value.clamp(0.0, 1.0);
                return ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: f,
                    // Keep Opacity mounted unconditionally so crossing 1.0 never
                    // tears down extra MediaCollectionView images; opacity 1.0
                    // uses Flutter's fast path without a saveLayer.
                    child: Opacity(opacity: f >= 0.999 ? 1.0 : f, child: child),
                  ),
                );
              },
              child: RepaintBoundary(
                child: IgnorePointer(
                  ignoring: !_expanded,
                  child: KeyedSubtree(
                    key: _extraKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (extraTopGap > 0) SizedBox(height: extraTopGap),
                        MediaCollectionView(
                          items: extraItems,
                          layout: widget.layout,
                          gridColumns: widget.gridColumns,
                          onTapItem: (item) => ContentDetailScreen.open(
                            context,
                            media: item,
                            library: widget.library,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (canExpand)
            Center(
              child: TextButton(
                onPressed: _toggleExpanded,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _expanded ? 'Show less' : 'Show more',
                      style: TextStyle(
                        color: colors.primaryInk,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 2),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: colors.primaryInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
