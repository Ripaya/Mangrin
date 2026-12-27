import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../data/models/tracked_entry.dart';
import '../../shell/widgets/mangrin_glass.dart';
import 'content_menu_launcher.dart';

/// Shared snapped-in-two `[ Menu | Read / Continue ]` pill used identically on
/// both `ContentDetailScreen` and `ChaptersScreen` so styling, ripples,
/// labels, expanding capsule menu, and active-download feedback stay in sync.
class ContentActionPill extends StatefulWidget {
  const ContentActionPill({
    super.key,
    required this.tracked,
    required this.onReadTap,
    this.menu,
    this.onMenuTap,
    this.loading = false,
    this.activeDownloadCount = 0,
    this.readLabelOverride,
  }) : assert(
         menu != null || onMenuTap != null,
         'Provide either menu or onMenuTap.',
       );

  final TrackedEntry? tracked;
  final ContentMenuContext? menu;
  final VoidCallback? onMenuTap;
  final VoidCallback? onReadTap;
  final bool loading;
  final int activeDownloadCount;
  final String? readLabelOverride;

  @override
  State<ContentActionPill> createState() => _ContentActionPillState();
}

class _ContentActionPillState extends State<ContentActionPill> {
  final GlobalKey _menuButtonKey = GlobalKey();
  bool _menuOpen = false;

  String _resolvedReadLabel() {
    if (widget.loading) return 'Loading...';
    if (widget.readLabelOverride != null &&
        widget.readLabelOverride!.isNotEmpty) {
      return widget.readLabelOverride!;
    }
    final chaptersRead = widget.tracked?.chaptersRead ?? 0;
    final savedPage = widget.tracked?.lastPageIndex;
    final savedCh = widget.tracked?.lastPageChapterNumber;
    if (savedCh != null && savedCh > 0 && savedPage != null && savedPage > 0) {
      return 'Continue · Ch ${formatChapterNumber(savedCh)} · p.${savedPage + 1}';
    }
    if (chaptersRead > 0) {
      return 'Continue · Ch ${formatChapterNumber(chaptersRead)}';
    }
    return 'Read';
  }

  void _handleMenuTap() {
    final menu = widget.menu;
    if (menu == null) {
      widget.onMenuTap?.call();
      return;
    }
    if (_menuOpen) {
      ContentMenuLauncher.dismissActive();
      return;
    }
    setState(() => _menuOpen = true);
    ContentMenuLauncher.showExpandingCapsules(
      context,
      menu: menu,
      anchorKey: _menuButtonKey,
      onDismissed: () {
        if (mounted && _menuOpen) {
          setState(() => _menuOpen = false);
        }
      },
    );
  }

  @override
  void dispose() {
    if (_menuOpen) {
      ContentMenuLauncher.dismissActive();
    }
    super.dispose();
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
          // Left 1 part: Menu toggle in glossy secondary color (expands section capsules)
          Expanded(
            flex: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: leftRadius,
                boxShadow: [
                  BoxShadow(
                    color: colors.secondary.withValues(alpha: 0.28),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Material(
                key: _menuButtonKey,
                color: colors.secondary,
                borderRadius: leftRadius,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _handleMenuTap,
                  borderRadius: leftRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const MangrinCapsuleGloss(
                        borderRadius: leftRadius,
                        strength: 0.9,
                      ),
                      Tooltip(
                        message: _menuOpen ? 'Close menu' : 'Menu',
                        child: Center(
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedRotation(
                                turns: _menuOpen ? 0.25 : 0.0,
                                duration: MangrinSpecs.fastAnim,
                                curve: Curves.easeOutCubic,
                                child: Icon(
                                  _menuOpen
                                      ? Icons.close_rounded
                                      : Icons.menu_rounded,
                                  color: colors.onSecondary,
                                  size: 24,
                                ),
                              ),
                              if (widget.activeDownloadCount > 0 && !_menuOpen)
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
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          // Right 3 parts: glossy "Read" / "Continue" button in primary color
          Expanded(
            flex: 3,
            child: Opacity(
              opacity: widget.onReadTap == null && !widget.loading ? 0.52 : 1.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: rightRadius,
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.34),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Material(
                  color: colors.primary,
                  borderRadius: rightRadius,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.loading ? null : widget.onReadTap,
                    borderRadius: rightRadius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const MangrinCapsuleGloss(
                          borderRadius: rightRadius,
                          strength: 1.0,
                        ),
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.loading)
                                SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: colors.onPrimary,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.menu_book_rounded,
                                  color: colors.onPrimary,
                                  size: 19,
                                ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.onPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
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
  }
}
