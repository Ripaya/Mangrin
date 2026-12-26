import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'mangrin_image.dart';
import 'mangrin_motion.dart';

/// The three top-level destinations of Mangrin.
enum MangrinTab {
  home('Home', Icons.home_rounded),
  stack('Stack', Icons.layers_rounded),
  you('You', Icons.person_rounded);

  const MangrinTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Static-width floating frosted-glass capsule navigation bar.
///
/// Each tab occupies an identical fixed slot so the outer pill never changes
/// dimensions when switching tabs; only the inner `primary` indicator glides
/// smoothly and morphs the active icon into its label.
class MangrinFloatingNavBar extends StatelessWidget {
  const MangrinFloatingNavBar({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
    this.youPfpBytes,
  });

  final MangrinTab currentTab;
  final ValueChanged<MangrinTab> onTabSelected;
  final Uint8List? youPfpBytes;

  static const double _slotWidth = 90;
  static const double _slotHeight = 46;
  static const double _innerPadding = 6;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // +2 accounts for the 1px border on all four sides inside BoxDecoration.
    final totalWidth =
        _slotWidth * MangrinTab.values.length + _innerPadding * 2 + 2;
    final activeIndex = MangrinTab.values.indexOf(currentTab);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 14),
      child: Container(
        width: totalWidth,
        height: _slotHeight + _innerPadding * 2 + 2,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
              padding: const EdgeInsets.all(_innerPadding),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.76),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.28),
                  width: 1,
                ),
              ),
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: MangrinSpecs.normalAnim,
                    curve: MangrinCurves.spring,
                    left: activeIndex * _slotWidth,
                    top: 0,
                    bottom: 0,
                    width: _slotWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: colors.primary.withValues(alpha: 0.30),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: MangrinTab.values.map((tab) {
                      return SizedBox(
                        width: _slotWidth,
                        height: _slotHeight,
                        child: _FloatingNavItem(
                          tab: tab,
                          selected: tab == currentTab,
                          onTap: () {
                            if (tab != currentTab) {
                              HapticFeedback.selectionClick();
                            }
                            onTabSelected(tab);
                          },
                          pfpBytes: tab == MangrinTab.you ? youPfpBytes : null,
                        ),
                      );
                    }).toList(),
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

class _FloatingNavItem extends StatefulWidget {
  const _FloatingNavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
    this.pfpBytes,
  });

  final MangrinTab tab;
  final bool selected;
  final VoidCallback onTap;
  final Uint8List? pfpBytes;

  @override
  State<_FloatingNavItem> createState() => _FloatingNavItemState();
}

class _FloatingNavItemState extends State<_FloatingNavItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.tab.label,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: _pressed ? 0.90 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.80, end: 1.0).animate(animation),
                    child: child,
                  ),
                );
              },
              child: widget.selected
                  ? Padding(
                      key: ValueKey('label_${widget.tab.name}'),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          widget.tab.label,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: MangrinTheme.fontFamily,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    )
                  : widget.pfpBytes != null
                      ? Container(
                          key: ValueKey('pfp_${widget.tab.name}'),
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.tertiary.withValues(alpha: 0.5),
                              width: 1.5,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: MangrinAvatar(bytes: widget.pfpBytes, size: 26),
                        )
                      : Icon(
                          widget.tab.icon,
                          key: ValueKey('icon_${widget.tab.name}'),
                          size: 24,
                          color: colors.onBackground.withValues(alpha: 0.72),
                        ),
            ),
          ),
        ),
      ),
    );
  }
}
