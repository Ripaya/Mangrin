import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/mahomi_service.dart';
import 'sheets/content_downloads_sheet.dart';
import 'sheets/content_extras_sheet.dart';
import 'sheets/content_sheet_shell.dart';
import 'sheets/content_source_sheet.dart';
import 'sheets/content_tracking_sheet.dart';

export 'sheets/content_downloads_sheet.dart';
export 'sheets/content_extras_sheet.dart';
export 'sheets/content_sheet_shell.dart'
    show ContentMenuContext, SourceSettingsChanged;
export 'sheets/content_source_sheet.dart';
export 'sheets/content_tracking_sheet.dart';

/// Expanding list of section capsule buttons anchored directly to the Menu
/// button beside `Read` on both `ContentDetailScreen` and `ChaptersScreen`.
///
/// Opens **upward** when anchored near the bottom of the screen and
/// **downward** when anchored near the top, replacing the old modal popup menu.
/// Tapping any capsule collapses the list and opens that section's popup.
class ContentMenuLauncher {
  const ContentMenuLauncher._();

  static OverlayEntry? _activeEntry;
  static VoidCallback? _activeDismiss;

  static void dismissActive() {
    _activeDismiss?.call();
  }

  static void showMenu(
    BuildContext context, {
    required ContentMenuContext menu,
    GlobalKey? anchorKey,
  }) {
    showExpandingCapsules(
      context,
      menu: menu,
      anchorKey: anchorKey,
    );
  }

  static void showExpandingCapsules(
    BuildContext context, {
    required ContentMenuContext menu,
    GlobalKey? anchorKey,
    VoidCallback? onDismissed,
  }) {
    // Synchronously remove any prior overlay before inserting a new one so
    // rapid re-taps never leave two overlapping menus or race onClosed.
    _activeEntry?.remove();
    _activeEntry = null;
    _activeDismiss = null;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final hostContext = Navigator.of(context).context;

    Rect? anchorRect;
    final anchorCtx = anchorKey?.currentContext;
    if (anchorCtx != null) {
      final box = anchorCtx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final origin = box.localToGlobal(Offset.zero);
        anchorRect = origin & box.size;
      }
    }

    late OverlayEntry entry;
    var removed = false;
    void removeEntry() {
      if (removed) return;
      removed = true;
      if (identical(_activeEntry, entry)) {
        _activeEntry = null;
        _activeDismiss = null;
      }
      entry.remove();
      onDismissed?.call();
    }

    final closeController = _CapsuleCloseNotifier();
    _activeDismiss = () => closeController.triggerClose();

    entry = OverlayEntry(
      builder: (_) => _ExpandingCapsuleMenuOverlay(
        hostContext: hostContext,
        menu: menu,
        anchorRect: anchorRect,
        closeNotifier: closeController,
        onClosed: removeEntry,
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);
  }

  static Future<void> showSource(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentSourceSheet.show(context, menu);

  static Future<void> showTracking(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentTrackingSheet.show(context, menu);

  static Future<void> showDownloads(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentDownloadsSheet.show(context, menu);

  static Future<void> showExtras(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentExtrasSheet.show(context, menu);
}

class _CapsuleCloseNotifier extends ChangeNotifier {
  bool closing = false;

  void triggerClose() {
    if (closing) return;
    closing = true;
    notifyListeners();
  }
}

class _CapsuleEntrySpec {
  const _CapsuleEntrySpec({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.accent,
    required this.accentTint,
    required this.open,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color accent;
  final Color accentTint;
  final Future<void> Function(BuildContext hostContext, ContentMenuContext menu)
  open;
  final int badgeCount;
}

class _ExpandingCapsuleMenuOverlay extends StatefulWidget {
  const _ExpandingCapsuleMenuOverlay({
    required this.hostContext,
    required this.menu,
    required this.anchorRect,
    required this.closeNotifier,
    required this.onClosed,
  });

  final BuildContext hostContext;
  final ContentMenuContext menu;
  final Rect? anchorRect;
  final _CapsuleCloseNotifier closeNotifier;
  final VoidCallback onClosed;

  @override
  State<_ExpandingCapsuleMenuOverlay> createState() =>
      _ExpandingCapsuleMenuOverlayState();
}

class _ExpandingCapsuleMenuOverlayState
    extends State<_ExpandingCapsuleMenuOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 170),
  );
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.closeNotifier.addListener(_onExternalClose);
    if (widget.closeNotifier.closing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onClosed());
      return;
    }
    unawaited(_controller.forward());
  }

  void _onExternalClose() {
    if (!_closing) unawaited(_dismiss());
  }

  Future<void> _dismiss([
    Future<void> Function(BuildContext hostContext, ContentMenuContext menu)?
    afterOpen,
  ]) async {
    if (_closing) return;
    _closing = true;
    final disableAnim =
        mounted ? MediaQuery.disableAnimationsOf(context) : true;
    if (!disableAnim && _controller.value > 0) {
      await _controller.reverse();
    }
    widget.onClosed();
    if (afterOpen != null && widget.hostContext.mounted) {
      await afterOpen(widget.hostContext, widget.menu);
    }
  }

  @override
  void dispose() {
    widget.closeNotifier.removeListener(_onExternalClose);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final mq = MediaQuery.of(context);
    final screenH = mq.size.height;
    final screenW = mq.size.width;
    final minLeft = mq.padding.left + 14.0;
    final maxLeft = (screenW - mq.padding.right - 220.0).clamp(minLeft, screenW);
    final anchor = widget.anchorRect;
    final openUpward = anchor == null || anchor.center.dy > screenH * 0.52;
    final leftPos = (anchor?.left ?? (mq.padding.left + 20.0)).clamp(
      minLeft,
      maxLeft,
    );

    final bottomMax = (screenH - mq.padding.top - 12.0).clamp(16.0, screenH);
    final bottomOffset = anchor != null
        ? (screenH - anchor.top + 10).clamp(mq.padding.bottom + 12.0, bottomMax)
        : (mq.padding.bottom + 82.0).clamp(16.0, bottomMax);
    final topMin = mq.padding.top + 12.0;
    final topMax = (screenH - mq.padding.bottom - 12.0).clamp(topMin, screenH);
    final topOffset = anchor != null
        ? (anchor.bottom + 10).clamp(topMin, topMax)
        : (mq.padding.top + 88.0).clamp(topMin, topMax);
    final maxMenuHeight = openUpward
        ? (screenH - bottomOffset - mq.padding.top - 16.0).clamp(120.0, screenH)
        : (screenH - topOffset - mq.padding.bottom - 16.0).clamp(120.0, screenH);
    final maxMenuWidth = (screenW - leftPos - mq.padding.right - 16.0).clamp(
      120.0,
      screenW,
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_dismiss()),
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: _controller,
                  curve: Curves.easeOut,
                ),
                child: Container(color: Colors.black.withValues(alpha: 0.34)),
              ),
            ),
          ),
          Positioned(
            left: leftPos,
            top: openUpward ? null : topOffset,
            bottom: openUpward ? bottomOffset : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxMenuWidth,
                maxHeight: maxMenuHeight,
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    widget.menu.library,
                    ChapterDownloadService.shared,
                  ]),
                  builder: (context, _) {
                    final specs = _buildSpecs(colors);
                    final ordered = openUpward
                        ? specs.reversed.toList()
                        : specs;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < ordered.length; i++) ...[
                          _buildAnimatedCapsule(
                            spec: ordered[i],
                            index: openUpward ? (ordered.length - 1 - i) : i,
                            total: ordered.length,
                            openUpward: openUpward,
                          ),
                          if (i < ordered.length - 1) const SizedBox(height: 8),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<_CapsuleEntrySpec> _buildSpecs(MangrinColors colors) {
    final record = widget.menu.library.stateFor(widget.menu.media.id);
    final inStack = record?.inStack == true;
    final rawSourceId = MahomiService.sourceIdFromExtension(
      record?.sourceExtensionId,
    );
    final sourceSubtitle = rawSourceId != null
        ? (record?.sourcePinned == true
              ? MahomiService.shared.sourceDisplayName(rawSourceId)
              : 'Auto · ${MahomiService.shared.sourceDisplayName(rawSourceId)}')
        : 'Auto';
    final trackingSubtitle = [
      if (inStack)
        record!.chaptersRead > 0
            ? '${record.status.label} · Ch ${formatChapterNumber(record.chaptersRead)}'
            : record.status.label
      else
        'Not in Stack',
      if (record?.anilistTrackingEnabled == true) 'AniList',
    ].join(' · ');
    final offlineCount = countOfflineChapters(
      record?.downloadedChapterKeys ?? const {},
    );
    final activeQueueTasks = ChapterDownloadService.shared.queue
        .where(
          (t) =>
              t.mediaId == widget.menu.media.id &&
              (t.status == DownloadTaskStatus.queued ||
                  t.status == DownloadTaskStatus.downloading),
        )
        .length;
    final pausedQueueTasks = ChapterDownloadService.shared.queue
        .where(
          (t) =>
              t.mediaId == widget.menu.media.id &&
              t.status == DownloadTaskStatus.paused,
        )
        .length;
    final failedQueueTasks = ChapterDownloadService.shared.queue
        .where(
          (t) =>
              t.mediaId == widget.menu.media.id &&
              t.status == DownloadTaskStatus.failed,
        )
        .length;
    final totalBadge = activeQueueTasks + pausedQueueTasks + failedQueueTasks;
    final downloadsSubtitle = [
      if (offlineCount > 0) '$offlineCount offline',
      if (activeQueueTasks > 0) '$activeQueueTasks active',
      if (pausedQueueTasks > 0) '$pausedQueueTasks paused',
      if (failedQueueTasks > 0) '$failedQueueTasks failed',
      if (offlineCount == 0 && totalBadge == 0) 'Offline & presets',
    ].join(' · ');
    final extrasCount = record?.customTags.length ?? 0;
    final extrasSubtitle = [
      if (record != null && record.rereads > 0) '${record.rereads} re-reads',
      if (extrasCount > 0)
        '$extrasCount ${extrasCount == 1 ? 'category' : 'categories'}',
      if (record?.notes.trim().isNotEmpty == true) 'Notes',
    ].join(' · ');

    return [
      _CapsuleEntrySpec(
        icon: Icons.public_rounded,
        label: 'Source',
        subtitle: sourceSubtitle,
        accent: colors.primaryInk,
        accentTint: colors.primaryTint,
        open: ContentSourceSheet.show,
      ),
      _CapsuleEntrySpec(
        icon: Icons.sync_rounded,
        label: 'Tracking',
        subtitle: trackingSubtitle,
        accent: colors.secondaryInk,
        accentTint: colors.secondaryTint,
        open: ContentTrackingSheet.show,
      ),
      _CapsuleEntrySpec(
        icon: Icons.download_rounded,
        label: 'Downloads',
        subtitle: downloadsSubtitle,
        accent: totalBadge > 0 ? colors.primaryInk : colors.secondaryInk,
        accentTint: totalBadge > 0 ? colors.primaryTint : colors.secondaryTint,
        badgeCount: totalBadge,
        open: ContentDownloadsSheet.show,
      ),
      _CapsuleEntrySpec(
        icon: Icons.tune_rounded,
        label: 'Extras',
        subtitle: extrasSubtitle.isNotEmpty
            ? extrasSubtitle
            : 'Notes · Categories',
        accent: colors.onBackground,
        accentTint: colors.surfaceControl,
        open: ContentExtrasSheet.show,
      ),
    ];
  }

  Widget _buildAnimatedCapsule({
    required _CapsuleEntrySpec spec,
    required int index,
    required int total,
    required bool openUpward,
  }) {
    final start = (index * 0.11).clamp(0.0, 0.55);
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(0, openUpward ? 0.35 : -0.35),
          end: Offset.zero,
        ).animate(curve),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1.0).animate(curve),
          alignment: openUpward ? Alignment.bottomLeft : Alignment.topLeft,
          child: _ExpandingSectionCapsule(
            spec: spec,
            onTap: () => unawaited(_dismiss(spec.open)),
          ),
        ),
      ),
    );
  }
}

class _ExpandingSectionCapsule extends StatelessWidget {
  const _ExpandingSectionCapsule({required this.spec, required this.onTap});

  final _CapsuleEntrySpec spec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final capsuleBg = Theme.of(context).popupMenuTheme.color ?? colors.surfaceElevated;
    return Material(
      color: capsuleBg,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.34),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: spec.accentTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(spec.icon, size: 18, color: spec.accent),
              ),
              const SizedBox(width: 11),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      spec.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    Text(
                      spec.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                        color: colors.mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
              if (spec.badgeCount > 0) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${spec.badgeCount}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks the user whether to stick to their current scanlator or continue
/// reading knowing that subsequent chapters switch to [nextScanlator].
Future<bool> showScanlatorLimitDialog(
  BuildContext context, {
  required String currentScanlator,
  required String nextScanlator,
  required double limitChapter,
}) async {
  final colors = MangrinColors.of(context);
  final chLabel = formatChapterNumber(limitChapter);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Scanlator Limit Reached'),
      content: Text(
        '$currentScanlator only posted up to Chapter $chLabel.\n\n'
        'Other scanlators (e.g. $nextScanlator) have posted more chapters. '
        'Switching keeps your chapter progress but resets saved page position. '
        'Do you want to stick to $currentScanlator or switch to $nextScanlator?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Stick to $currentScanlator'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Continue (switch)'),
        ),
      ],
    ),
  );
  return result ?? false;
}
