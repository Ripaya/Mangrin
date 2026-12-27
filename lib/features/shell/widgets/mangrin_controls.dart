import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'mangrin_glass.dart';
import 'mangrin_motion.dart';

/// Visual emphasis variants shared across Mangrin pill buttons and chips.
enum MangrinTone { primary, secondary, neutral, destructive }

/// Size presets for [MangrinPillButton].
enum MangrinButtonSize { regular, compact }

/// Generalized pill-shaped button keeping height, radius, typography,
/// loading state, and AA+ foreground contrast identical across all screens.
class MangrinPillButton extends StatelessWidget {
  const MangrinPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = MangrinTone.primary,
    this.outlined = false,
    this.loading = false,
    this.expand = false,
    this.size = MangrinButtonSize.regular,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final MangrinTone tone;
  final bool outlined;
  final bool loading;
  final bool expand;
  final MangrinButtonSize size;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final height = size == MangrinButtonSize.compact ? 38.0 : 46.0;
    final fontSize = size == MangrinButtonSize.compact ? 12.5 : 14.0;
    final iconSize = size == MangrinButtonSize.compact ? 16.0 : 18.0;

    final Color bg;
    final Color fg;
    final Color border;
    switch (tone) {
      case MangrinTone.primary:
        bg = outlined ? Colors.transparent : colors.primary;
        fg = outlined ? colors.primaryInk : colors.onPrimary;
        border = outlined ? colors.primary.withValues(alpha: 0.55) : Colors.transparent;
      case MangrinTone.secondary:
        bg = outlined ? Colors.transparent : colors.secondary;
        fg = outlined ? colors.secondaryInk : colors.onSecondary;
        border = outlined ? colors.secondaryInk.withValues(alpha: 0.55) : Colors.transparent;
      case MangrinTone.neutral:
        bg = outlined ? Colors.transparent : colors.surfaceControl;
        fg = colors.onBackground;
        border = colors.borderSubtle;
      case MangrinTone.destructive:
        bg = outlined ? Colors.transparent : colors.primaryTint;
        fg = colors.primaryInk;
        border = colors.primary.withValues(alpha: 0.45);
    }

    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: iconSize - 1,
            height: iconSize - 1,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (icon != null)
          Icon(icon, size: iconSize, color: fg),
        if (loading || icon != null) const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ),
      ],
    );

    final disabled = onPressed == null || loading;
    final hasGloss = !outlined &&
        (tone == MangrinTone.primary || tone == MangrinTone.secondary);
    final btn = Opacity(
      opacity: disabled ? 0.52 : 1.0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: hasGloss && !disabled
              ? [
                  BoxShadow(
                    color: bg.withValues(alpha: 0.32),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: bg,
          shape: StadiumBorder(side: BorderSide(color: border, width: 1.0)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onPressed,
            customBorder: const StadiumBorder(),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (hasGloss)
                  const Positioned.fill(
                    child: MangrinCapsuleGloss(
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                      strength: 0.9,
                    ),
                  ),
                Container(
                  constraints: BoxConstraints(minHeight: height),
                  width: expand ? double.infinity : null,
                  padding: EdgeInsets.symmetric(
                    horizontal: size == MangrinButtonSize.compact ? 14 : 18,
                    vertical: 6,
                  ),
                  alignment: Alignment.center,
                  child: content,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return disabled ? btn : MangrinPressScale(pressedScale: 0.97, child: btn);
  }
}

/// Unified capsule selection chip used for filters, sorts, modes, statuses,
/// formats, categories, and service toggles with guaranteed contrast in both
/// light and dark themes.
class MangrinSelectChip extends StatelessWidget {
  const MangrinSelectChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailing,
    this.tone = MangrinTone.primary,
    this.expand = false,
    this.dense = false,
    this.onSurface = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? trailing;
  final MangrinTone tone;
  final bool expand;
  final bool dense;
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final Color bg;
    final Color fg;
    final Color border;

    if (selected) {
      switch (tone) {
        case MangrinTone.primary:
          bg = colors.primary;
          fg = colors.onPrimary;
          border = colors.primary;
        case MangrinTone.secondary:
          bg = colors.secondary;
          fg = colors.onSecondary;
          border = colors.secondary;
        case MangrinTone.neutral:
          bg = colors.onBackground;
          fg = colors.background;
          border = colors.onBackground;
        case MangrinTone.destructive:
          bg = colors.primaryTint;
          fg = colors.primaryInk;
          border = colors.primary.withValues(alpha: 0.65);
      }
    } else {
      bg = onSurface ? colors.surfaceElevated : colors.surfaceControl;
      fg = colors.onBackground;
      border = colors.borderSubtle;
    }

    final chipGloss = selected &&
        (tone == MangrinTone.primary || tone == MangrinTone.secondary);
    return MangrinPressScale(
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: MangrinSpecs.fastAnim,
        curve: Curves.easeOutCubic,
        width: expand ? double.infinity : null,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: chipGloss ? Colors.transparent : border,
            width: 0.9,
          ),
          boxShadow: chipGloss
              ? [
                  BoxShadow(
                    color: bg.withValues(alpha: 0.30),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (chipGloss)
              const Positioned.fill(
                child: MangrinCapsuleGloss(
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                  strength: 0.85,
                ),
              )
            else if (!selected)
              const Positioned.fill(
                child: MangrinGlossOverlay(
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                  intensity: 0.45,
                  diagonalSheen: false,
                ),
              ),
            Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: dense ? 11 : 14,
                    vertical: dense ? 6.5 : 8.5,
                  ),
                  child: Row(
                    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: dense ? 14 : 15.5, color: fg),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: dense ? 12.0 : 12.8,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                      ),
                      if (trailing != null) ...[
                        const SizedBox(width: 5),
                        trailing!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Unified horizontal segmented capsule selector used inside Settings,
/// Accounts, and Mahomi cards.
class MangrinSegmentGroup<T> extends StatelessWidget {
  const MangrinSegmentGroup({
    super.key,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
    this.tone = MangrinTone.primary,
  });

  final List<T> options;
  final T value;
  final String Function(T option) labelOf;
  final ValueChanged<T> onChanged;
  final MangrinTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return MangrinGlassSurface(
      borderRadius: BorderRadius.circular(999),
      blurSigma: 0,
      tintColor: colors.surfaceControl,
      tintOpacity: 0.86,
      glossIntensity: 0.55,
      rimWidth: 0.9,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: Builder(
                builder: (_) {
                  final selected = option == value;
                  final Color activeBg;
                  final Color activeFg;
                  switch (tone) {
                    case MangrinTone.primary:
                      activeBg = colors.primary;
                      activeFg = colors.onPrimary;
                    case MangrinTone.secondary:
                      activeBg = colors.secondary;
                      activeFg = colors.onSecondary;
                    case MangrinTone.neutral:
                      activeBg = colors.onBackground;
                      activeFg = colors.background;
                    case MangrinTone.destructive:
                      activeBg = colors.primaryTint;
                      activeFg = colors.primaryInk;
                  }
                  return AnimatedContainer(
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: selected ? activeBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: activeBg.withValues(alpha: 0.28),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (selected)
                          const Positioned.fill(
                            child: MangrinCapsuleGloss(
                              borderRadius:
                                  BorderRadius.all(Radius.circular(999)),
                              strength: 0.8,
                            ),
                          ),
                        Material(
                          type: MaterialType.transparency,
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => onChanged(option),
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8.5,
                                horizontal: 6,
                              ),
                              child: Center(
                                child: Text(
                                  labelOf(option),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w800,
                                    color: selected
                                        ? activeFg
                                        : colors.onBackground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared rounded surface card with consistent padding and subtle hairline.
class MangrinSectionCard extends StatelessWidget {
  const MangrinSectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        blurSigma: 0,
        tintColor: colors.surfaceElevated,
        tintOpacity: isDark ? 0.78 : 0.88,
        glossIntensity: isDark ? 0.65 : 0.85,
        rimWidth: 0.9,
        padding: padding,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        child: child,
      ),
    );
  }
}

/// Shared high-contrast section heading above card groups.
class MangrinSectionHeader extends StatelessWidget {
  const MangrinSectionHeader({
    super.key,
    required this.title,
    this.padding = const EdgeInsets.only(left: 4, bottom: 2),
  });

  final String title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: padding,
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
          color: colors.mutedInk,
        ),
      ),
    );
  }
}

/// Shared modal bottom sheet drag handle.
class MangrinSheetHandle extends StatelessWidget {
  const MangrinSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Center(
      child: Container(
        width: 38,
        height: 4,
        decoration: BoxDecoration(
          color: colors.borderSubtle,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Compact pill status badge with guaranteed AA+ contrast.
class MangrinBadge extends StatelessWidget {
  const MangrinBadge({
    super.key,
    required this.label,
    this.tone = MangrinTone.neutral,
    this.icon,
  });

  final String label;
  final MangrinTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final (bg, fg) = switch (tone) {
      MangrinTone.primary => (colors.primaryTint, colors.primaryInk),
      MangrinTone.secondary => (colors.secondaryTint, colors.secondaryInk),
      MangrinTone.neutral => (colors.surfaceControl, colors.onBackground),
      MangrinTone.destructive => (colors.primaryTint, colors.primaryInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
