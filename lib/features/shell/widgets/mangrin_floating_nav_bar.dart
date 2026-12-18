import 'dart:typed_data';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// The three top-level destinations of Mangrin.
enum MangrinTab {
  home('Home', Icons.home_rounded),
  stack('Stack', Icons.layers_rounded),
  you('You', Icons.person_rounded);

  const MangrinTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Floating frosted-glass capsule navigation bar where the active tab smoothly
/// morphs from its bold icon into its label inside an accent capsule.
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

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: colors.onBackground.withValues(alpha: 0.12),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.74),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.28),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: MangrinTab.values.map((tab) {
                    return _FloatingNavItem(
                      tab: tab,
                      selected: tab == currentTab,
                      onTap: () => onTabSelected(tab),
                      pfpBytes: tab == MangrinTab.you ? youPfpBytes : null,
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingNavItem extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: selected ? 24 : 18),
          decoration: BoxDecoration(
            color: selected ? colors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.82, end: 1.0)
                        .animate(animation),
                    child: child,
                  ),
                );
              },
              child: selected
                  ? Text(
                      tab.label,
                      key: ValueKey('label_${tab.name}'),
                      style: const TextStyle(
                        fontFamily: MangrinTheme.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        color: Colors.white,
                      ),
                    )
                  : pfpBytes != null
                      ? Container(
                          key: ValueKey('pfp_${tab.name}'),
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
                          child: Image.memory(pfpBytes!, fit: BoxFit.cover),
                        )
                      : Icon(
                          tab.icon,
                          key: ValueKey('icon_${tab.name}'),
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
