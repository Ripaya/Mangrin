import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'mangrin_controls.dart';
import 'mangrin_glass.dart';
import 'mangrin_motion.dart';

/// Describes a single labeled action button inside [MangrinSelectionToolbar].
class MangrinSelectionAction {
  const MangrinSelectionAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = MangrinTone.neutral,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final MangrinTone tone;
  final String? tooltip;
}

/// Shared borderless matte frosted-glass multi-select toolbar used across
/// Stack, Chapters, and History screens so every long-press selection mode
/// shares one cohesive, airy, readable silhouette.
class MangrinSelectionToolbar extends StatelessWidget {
  const MangrinSelectionToolbar({
    super.key,
    required this.visible,
    required this.selectedCount,
    required this.actions,
    required this.onClose,
    this.onSelectAll,
    this.allSelected = false,
    this.onInvertSelection,
    this.bottomOffset = 20,
  });

  final bool visible;
  final int selectedCount;
  final List<MangrinSelectionAction> actions;
  final VoidCallback onClose;
  final VoidCallback? onSelectAll;
  final bool allSelected;
  final VoidCallback? onInvertSelection;
  final double bottomOffset;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = isDark ? colors.surfaceElevated : colors.background;

    return Positioned(
      left: 14,
      right: 14,
      bottom: bottomOffset,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, 1.35),
          duration: MangrinSpecs.fastAnim,
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: visible ? 1.0 : 0.0,
            duration: MangrinSpecs.fastAnim,
            child: MangrinGlassSurface(
              borderRadius: BorderRadius.circular(28),
              blurSigma: 14,
              tintColor: tint,
              tintOpacity: isDark ? 0.88 : 0.92,
              rimWidth: 0.0,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.16),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Top header row: count pill + selection utilities + close
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$selectedCount',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'selected',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        if (onInvertSelection != null) ...[
                          _HeaderUtilButton(
                            icon: Icons.flip_rounded,
                            tooltip: 'Invert selection',
                            onTap: onInvertSelection!,
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (onSelectAll != null) ...[
                          _HeaderUtilButton(
                            icon: allSelected
                                ? Icons.deselect_rounded
                                : Icons.select_all_rounded,
                            tooltip: allSelected
                                ? 'Deselect all'
                                : 'Select all',
                            onTap: onSelectAll!,
                          ),
                          const SizedBox(width: 6),
                        ],
                        _HeaderUtilButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Clear selection',
                          onTap: onClose,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Divider(
                      height: 1,
                      color: colors.borderSubtle.withValues(alpha: 0.35),
                    ),
                    const SizedBox(height: 8),
                    // Bottom action strip: labeled, tactile, evenly spaced tiles
                    Row(
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            child: _ToolbarActionTile(action: actions[i]),
                          ),
                        ],
                      ],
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
}

class _HeaderUtilButton extends StatelessWidget {
  const _HeaderUtilButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surfaceControl,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 17, color: colors.onBackground),
          ),
        ),
      ),
    );
  }
}

class _ToolbarActionTile extends StatelessWidget {
  const _ToolbarActionTile({required this.action});

  final MangrinSelectionAction action;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final (bg, fg) = switch (action.tone) {
      MangrinTone.primary => (colors.primaryTint, colors.primaryInk),
      MangrinTone.secondary => (colors.secondaryTint, colors.secondaryInk),
      MangrinTone.destructive => (colors.primaryTint, colors.primaryInk),
      MangrinTone.neutral => (colors.surfaceControl, colors.onBackground),
    };

    return MangrinPressScale(
      pressedScale: 0.94,
      child: Tooltip(
        message: action.tooltip ?? action.label,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action.onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(action.icon, size: 19, color: fg),
                  const SizedBox(height: 3),
                  Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.8,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
