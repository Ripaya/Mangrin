import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'mangrin_glass.dart';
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

/// Static-width floating frosted-glass capsule navigation bar supporting:
/// - Tap selection with crisp morphing icon → label pill
/// - Continuous horizontal drag scrubbing across tabs (velocity-aware snap,
///   gentle edge rubber-banding, and haptic slot ticks)
/// - Subtle elastic vertical drag follow
/// - Long-press quick actions with medium haptic feedback
class MangrinFloatingNavBar extends StatefulWidget {
  const MangrinFloatingNavBar({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
    this.onTabLongPressed,
    this.youPfpBytes,
  });

  final MangrinTab currentTab;
  final ValueChanged<MangrinTab> onTabSelected;
  final ValueChanged<MangrinTab>? onTabLongPressed;
  final Uint8List? youPfpBytes;

  static const double _slotWidth = 90;
  static const double _slotHeight = 46;
  static const double _innerPadding = 6;

  @override
  State<MangrinFloatingNavBar> createState() => _MangrinFloatingNavBarState();
}

class _MangrinFloatingNavBarState extends State<MangrinFloatingNavBar> {
  double? _dragOffsetPx;
  double _verticalNudge = 0.0;
  double _pillStretch = 1.0;
  int? _hoverIndex;
  int? _longPressedIndex;
  bool _barPressed = false;

  int get _maxIndex => MangrinTab.values.length - 1;
  double get _maxTrackX => _maxIndex * MangrinFloatingNavBar._slotWidth;

  double _rubberBand(double raw, double min, double max) {
    if (raw < min) {
      return min - ((min - raw) * 0.16).clamp(0.0, 12.0);
    }
    if (raw > max) {
      return max + ((raw - max) * 0.16).clamp(0.0, 12.0);
    }
    return raw;
  }

  int _indexForOffset(double offsetPx) {
    return (offsetPx / MangrinFloatingNavBar._slotWidth)
        .round()
        .clamp(0, _maxIndex);
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    final activeIdx = MangrinTab.values.indexOf(widget.currentTab);
    setState(() {
      _barPressed = true;
      _dragOffsetPx = activeIdx * MangrinFloatingNavBar._slotWidth;
      _hoverIndex = activeIdx;
      _pillStretch = 1.06;
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    final current = _dragOffsetPx ??
        (MangrinTab.values.indexOf(widget.currentTab) *
            MangrinFloatingNavBar._slotWidth);
    final raw = current + details.delta.dx;
    final bounded = _rubberBand(raw, 0, _maxTrackX);
    final newHover = _indexForOffset(raw);
    final overscroll = raw < 0
        ? (-raw / 60.0).clamp(0.0, 1.0)
        : (raw > _maxTrackX ? ((raw - _maxTrackX) / 60.0).clamp(0.0, 1.0) : 0.0);

    if (newHover != _hoverIndex) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _dragOffsetPx = bounded;
      _hoverIndex = newHover;
      _pillStretch = 1.06 + (overscroll * 0.05);
    });
  }

  void _finishHorizontalDrag({double velocityX = 0}) {
    final offset = _dragOffsetPx;
    if (offset == null) return;
    var targetIdx = _indexForOffset(offset);
    final activeIdx = MangrinTab.values.indexOf(widget.currentTab);
    if (velocityX.abs() > 380 && targetIdx == activeIdx) {
      targetIdx = (activeIdx + (velocityX > 0 ? 1 : -1)).clamp(0, _maxIndex);
    }
    final targetTab = MangrinTab.values[targetIdx];
    setState(() {
      _dragOffsetPx = null;
      _hoverIndex = null;
      _pillStretch = 1.0;
      _barPressed = false;
    });
    if (targetTab != widget.currentTab) {
      HapticFeedback.selectionClick();
      widget.onTabSelected(targetTab);
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _verticalNudge = (_verticalNudge + details.delta.dy * 0.25)
          .clamp(-5.0, 6.0);
    });
  }

  void _onVerticalDragEnd() {
    if (_verticalNudge == 0.0) return;
    setState(() => _verticalNudge = 0.0);
  }

  void _handleLongPress(int index) {
    final tab = MangrinTab.values[index];
    HapticFeedback.mediumImpact();
    setState(() => _longPressedIndex = index);
    Future<void>.delayed(const Duration(milliseconds: 190), () {
      if (mounted && _longPressedIndex == index) {
        setState(() => _longPressedIndex = null);
      }
    });
    if (widget.onTabLongPressed != null) {
      widget.onTabLongPressed!(tab);
    } else if (tab != widget.currentTab) {
      widget.onTabSelected(tab);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalWidth =
        MangrinFloatingNavBar._slotWidth * MangrinTab.values.length +
            MangrinFloatingNavBar._innerPadding * 2;
    final activeIndex = MangrinTab.values.indexOf(widget.currentTab);
    final visualIndex = _hoverIndex ?? activeIndex;
    final isDragging = _dragOffsetPx != null;
    final indicatorLeft =
        _dragOffsetPx ?? (activeIndex * MangrinFloatingNavBar._slotWidth);
    final capsuleScale = _barPressed
        ? 0.985
        : (_longPressedIndex != null ? 1.02 : 1.0);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 14),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _onHorizontalDragStart,
        onHorizontalDragUpdate: _onHorizontalDragUpdate,
        onHorizontalDragEnd: (d) =>
            _finishHorizontalDrag(velocityX: d.primaryVelocity ?? 0),
        onHorizontalDragCancel: () => _finishHorizontalDrag(),
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: (_) => _onVerticalDragEnd(),
        onVerticalDragCancel: _onVerticalDragEnd,
        child: AnimatedContainer(
          duration: isDragging
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: MangrinCurves.spring,
          transform: Matrix4.translationValues(0, _verticalNudge, 0),
          child: AnimatedScale(
            scale: capsuleScale,
            duration: const Duration(milliseconds: 160),
            curve: MangrinCurves.spring,
            child: SizedBox(
              width: totalWidth,
              height: MangrinFloatingNavBar._slotHeight +
                  MangrinFloatingNavBar._innerPadding * 2,
              child: MangrinGlassSurface(
                borderRadius: BorderRadius.circular(999),
                blurSigma: 12,
                tintColor: isDark ? colors.surfaceElevated : colors.background,
                tintOpacity: isDark ? 0.80 : 0.88,
                rimWidth: 0.0,
                padding:
                    const EdgeInsets.all(MangrinFloatingNavBar._innerPadding),
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.07),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
                child: Stack(
                  children: [
                    AnimatedPositioned(
                      duration: isDragging
                          ? Duration.zero
                          : MangrinSpecs.normalAnim,
                      curve: MangrinCurves.spring,
                      left: indicatorLeft,
                      top: 0,
                      bottom: 0,
                      width: MangrinFloatingNavBar._slotWidth,
                      child: AnimatedScale(
                        scale: isDragging
                            ? lerpDouble(1.0, _pillStretch, 0.7)!
                            : (_longPressedIndex != null ? 0.96 : 1.0),
                        duration: const Duration(milliseconds: 140),
                        curve: MangrinCurves.spring,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < MangrinTab.values.length; i++)
                          SizedBox(
                            width: MangrinFloatingNavBar._slotWidth,
                            height: MangrinFloatingNavBar._slotHeight,
                            child: _FloatingNavItem(
                              tab: MangrinTab.values[i],
                              selected: i == visualIndex,
                              emphasized:
                                  _longPressedIndex == i || (isDragging && i == visualIndex),
                              onTap: () {
                                final tab = MangrinTab.values[i];
                                if (tab != widget.currentTab) {
                                  HapticFeedback.selectionClick();
                                }
                                widget.onTabSelected(tab);
                              },
                              onLongPress: () => _handleLongPress(i),
                              pfpBytes: MangrinTab.values[i] == MangrinTab.you
                                  ? widget.youPfpBytes
                                  : null,
                            ),
                          ),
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

class _FloatingNavItem extends StatefulWidget {
  const _FloatingNavItem({
    required this.tab,
    required this.selected,
    required this.emphasized,
    required this.onTap,
    required this.onLongPress,
    this.pfpBytes,
  });

  final MangrinTab tab;
  final bool selected;
  final bool emphasized;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Uint8List? pfpBytes;

  @override
  State<_FloatingNavItem> createState() => _FloatingNavItemState();
}

class _FloatingNavItemState extends State<_FloatingNavItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final targetScale = _pressed
        ? 0.88
        : (widget.emphasized ? 1.07 : 1.0);

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.tab.label,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: targetScale,
          duration: const Duration(milliseconds: 140),
          curve: _pressed ? Curves.easeOutCubic : MangrinCurves.spring,
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: MangrinCurves.spring,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale:
                        Tween<double>(begin: 0.78, end: 1.0).animate(animation),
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
                              color: colors.tertiary.withValues(alpha: 0.45),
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
                          color: colors.onBackground.withValues(alpha: 0.70),
                        ),
            ),
          ),
        ),
      ),
    );
  }
}
