import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../data/models/tracked_entry.dart';

/// Shared snapped-in-two `[ Menu | Read / Continue ]` pill used identically on
/// both `ContentDetailScreen` and `ChaptersScreen` so styling, ripples,
/// labels, and active-download feedback stay strictly in sync.
class ContentActionPill extends StatelessWidget {
  const ContentActionPill({
    super.key,
    required this.tracked,
    required this.onMenuTap,
    required this.onReadTap,
    this.loading = false,
    this.activeDownloadCount = 0,
    this.readLabelOverride,
  });

  final TrackedEntry? tracked;
  final VoidCallback onMenuTap;
  final VoidCallback? onReadTap;
  final bool loading;
  final int activeDownloadCount;
  final String? readLabelOverride;

  String _resolvedReadLabel() {
    if (loading) return 'Loading...';
    if (readLabelOverride != null && readLabelOverride!.isNotEmpty) {
      return readLabelOverride!;
    }
    final chaptersRead = tracked?.chaptersRead ?? 0;
    if (chaptersRead > 0) {
      return 'Continue · Ch ${formatChapterNumber(chaptersRead)}';
    }
    return 'Read';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final label = _resolvedReadLabel();
    const leftRadius = BorderRadius.only(
      topLeft: Radius.circular(27),
      bottomLeft: Radius.circular(27),
      topRight: Radius.circular(9),
      bottomRight: Radius.circular(9),
    );
    const rightRadius = BorderRadius.only(
      topLeft: Radius.circular(9),
      bottomLeft: Radius.circular(9),
      topRight: Radius.circular(27),
      bottomRight: Radius.circular(27),
    );

    return SizedBox(
      height: MangrinSpecs.actionPillHeight,
      child: Row(
        children: [
          // Left 1 part: Menu button in secondary color
          Expanded(
            flex: 1,
            child: Material(
              color: colors.secondary,
              borderRadius: leftRadius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onMenuTap,
                borderRadius: leftRadius,
                child: Tooltip(
                  message: 'Menu',
                  child: Center(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          Icons.menu_rounded,
                          color: colors.onSecondary,
                          size: 24,
                        ),
                        if (activeDownloadCount > 0)
                          Positioned(
                            top: -2,
                            right: -4,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.secondary,
                                  width: 1.4,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          // Right 3 parts: solid opaque "Read" / "Continue" button in primary color
          Expanded(
            flex: 3,
            child: Material(
              color: colors.primary,
              borderRadius: rightRadius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: loading ? null : onReadTap,
                borderRadius: rightRadius,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (loading)
                        const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      else
                        const Icon(
                          Icons.menu_book_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
