import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/services/history_service.dart';
import '../../../data/services/tracking_sync_service.dart';
import 'content_menu_launcher.dart';

/// Shared 3-part snapped action pill `[ Menu | Save/Stack | Read/Continue ]`
/// used identically on both `ContentDetailScreen` and `ChaptersScreen`.
///
/// - **Menu:** expands secondary tools (`Source`, `Downloads`, `Extras`).
/// - **Save / In Stack:** 1-tap instant save when unsaved (`Plan to Read`, or
///   `Reading` if already started); tapping again opens the unified Stack sheet.
/// - **Read / Continue:** launches the reader directly (offline-first).
class ContentActionPill extends StatefulWidget {
  const ContentActionPill({
    super.key,
    required this.tracked,
    required this.onReadTap,
    this.menu,
    this.onMenuTap,
    this.onSaveTap,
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
  final VoidCallback? onSaveTap;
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
  bool _saving = false;

  bool get _inStack => widget.tracked?.inStack == true;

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

  Future<void> _handleSaveTap() async {
    if (widget.onSaveTap != null) {
      widget.onSaveTap!.call();
      return;
    }
    final menu = widget.menu;
    if (menu == null || _saving) return;
    if (_inStack) {
      await ContentMenuLauncher.showTracking(context, menu: menu);
      return;
    }
    setState(() => _saving = true);
    try {
      final entry = await menu.library.trackMedia(menu.media);
      unawaited(
        HistoryService.shared.recordTracked(
          menu.media,
          statusLabel: entry.status.label,
          incognito: menu.prefs?.incognitoMode ?? false,
        ),
      );
      if (entry.anilistTrackingEnabled &&
          menu.anilistAuth?.isLoggedIn == true) {
        unawaited(
          TrackingSyncService.saveAndSyncEntry(
            entry: entry,
            library: menu.library,
            prefs: menu.prefs,
            anilistAuth: menu.anilistAuth,
          ),
        );
      }
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Saved · ${entry.status.label}',
        actionLabel: 'Edit',
        onAction: () {
          if (mounted) {
            unawaited(ContentMenuLauncher.showTracking(context, menu: menu));
          }
        },
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final inStack = _inStack;
    const leftRadius = BorderRadius.only(
      topLeft: Radius.circular(27),
      bottomLeft: Radius.circular(27),
      topRight: Radius.circular(9),
      bottomRight: Radius.circular(9),
    );
    const middleRadius = BorderRadius.all(Radius.circular(9));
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
          // Left: secondary overflow Menu toggle (Source, Downloads, Extras)
          Expanded(
            flex: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: leftRadius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                key: _menuButtonKey,
                color: colors.surfaceControl,
                borderRadius: leftRadius,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _handleMenuTap,
                  borderRadius: leftRadius,
                  child: Tooltip(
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
                              color: colors.onBackground,
                              size: 22,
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
                                    color: colors.surfaceControl,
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
          ),
          const SizedBox(width: 4),
          // Middle: 1-tap Save to Stack (or open unified Stack sheet when saved)
          Expanded(
            flex: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: middleRadius,
                boxShadow: [
                  BoxShadow(
                    color: (inStack ? colors.secondary : Colors.black)
                        .withValues(alpha: inStack ? 0.24 : 0.12),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                key: const ValueKey('action_pill_save'),
                color: inStack ? colors.secondary : colors.secondaryTint,
                borderRadius: middleRadius,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _saving ? null : () => unawaited(_handleSaveTap()),
                  borderRadius: middleRadius,
                  child: Tooltip(
                    message: inStack ? 'Manage in Stack' : 'Save to Stack',
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: MangrinSpecs.fastAnim,
                        transitionBuilder: (child, anim) => ScaleTransition(
                          scale: CurvedAnimation(
                            parent: anim,
                            curve: Curves.easeOutBack,
                          ),
                          child: FadeTransition(opacity: anim, child: child),
                        ),
                        child: Icon(
                          inStack
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_add_outlined,
                          key: ValueKey(inStack),
                          color: inStack
                              ? colors.onSecondary
                              : colors.secondaryInk,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          // Right: primary "Read" / "Continue" action
          Expanded(
            flex: 3,
            child: Opacity(
              opacity: widget.onReadTap == null && !widget.loading ? 0.52 : 1.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: rightRadius,
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.28),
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
                    child: Center(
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
