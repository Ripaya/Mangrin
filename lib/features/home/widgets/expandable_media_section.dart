import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';

/// Curated exposure list (Famous, Best, New) that expands downwards inline
/// when the user taps "Show more".
class ExpandableMediaSection extends StatefulWidget {
  const ExpandableMediaSection({
    super.key,
    required this.title,
    required this.items,
    required this.library,
    this.initialCount = 4,
  });

  final String title;
  final List<MediaItem> items;
  final LibraryRepository library;
  final int initialCount;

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
            child: Column(
              children: visibleItems.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      onTap: () => ContentDetailScreen.open(
                        context,
                        media: item,
                        library: widget.library,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                width: 48,
                                height: 68,
                                color: colors.background,
                                child: item.coverUrl != null &&
                                        item.coverUrl!.isNotEmpty
                                    ? Image.network(
                                        item.coverUrl!,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const SizedBox.shrink(),
                                      )
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      item.format.label,
                                      if (item.averageScore != null)
                                        '★ ${item.averageScore!.toStringAsFixed(1)}',
                                      item.publishingStatus.label,
                                    ].join('  •  '),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.tertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: colors.tertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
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
