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

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final canExpand = widget.items.length > widget.initialCount;
    final visibleItems = _expanded
        ? widget.items
        : widget.items.take(widget.initialCount).toList();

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
                child: Text(
                  _expanded ? 'Show less' : 'Show more',
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
