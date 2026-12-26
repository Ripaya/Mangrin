import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/media_collection_view.dart';

/// Curated exposure list (Famous, Best, New) that expands downwards inline
/// and adapts between List, Cards, and Grid via `Preferred format`.
class ExpandableMediaSection extends StatefulWidget {
  const ExpandableMediaSection({
    super.key,
    required this.title,
    required this.items,
    required this.library,
    required this.layout,
    this.initialCount = 4,
    this.gridColumns = 3,
  });

  final String title;
  final List<MediaItem> items;
  final LibraryRepository library;
  final ContentViewLayout layout;
  final int initialCount;
  final int gridColumns;

  @override
  State<ExpandableMediaSection> createState() => _ExpandableMediaSectionState();
}

class _ExpandableMediaSectionState extends State<ExpandableMediaSection> {
  bool _expanded = false;

  int get _effectiveInitialCount {
    final cols = widget.gridColumns.clamp(2, 4);
    return switch (widget.layout) {
      ContentViewLayout.cards => 3,
      ContentViewLayout.list => widget.initialCount.clamp(4, 6),
      ContentViewLayout.grid || ContentViewLayout.coverOnlyGrid => cols * 2,
      ContentViewLayout.compactGrid => (cols + 1).clamp(3, 5) * 2,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final initial = _effectiveInitialCount;
    final canExpand = widget.items.length > initial;
    final visibleItems = _expanded
        ? widget.items
        : widget.items.take(initial).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
          const SizedBox(height: 10),
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: MediaCollectionView(
              items: visibleItems,
              layout: widget.layout,
              gridColumns: widget.gridColumns,
              onTapItem: (item) => ContentDetailScreen.open(
                context,
                media: item,
                library: widget.library,
              ),
            ),
          ),
          if (canExpand)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: MangrinSpecs.fastAnim,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.9, end: 1.0)
                              .animate(anim),
                          child: child,
                        ),
                      ),
                      child: Text(
                        _expanded ? 'Show less' : 'Show more',
                        key: ValueKey(_expanded),
                        style: TextStyle(
                          color: colors.primaryInk,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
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
