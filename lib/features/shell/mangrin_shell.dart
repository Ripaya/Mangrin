import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import 'widgets/mangrin_floating_nav_bar.dart';
import 'widgets/mangrin_header.dart';

/// Root 3-tab shell (`Home`, `Stack`, `You`) featuring the collapsing inverted-curve
/// header and floating frosted-glass capsule navigation bar.
class MangrinShell extends StatefulWidget {
  const MangrinShell({super.key});

  @override
  State<MangrinShell> createState() => _MangrinShellState();
}

class _MangrinShellState extends State<MangrinShell> {
  MangrinTab _currentTab = MangrinTab.home;

  void _openGlobalSearch() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.30),
                    width: 1,
                  ),
                ),
                child: TextField(
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(
                    color: colors.onBackground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: colors.primary,
                    ),
                    suffixIcon: IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.tertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _TabScrollCanvas(
              key: ValueKey(_currentTab),
              tab: _currentTab,
              onSearchTap: _openGlobalSearch,
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: MangrinFloatingNavBar(
              currentTab: _currentTab,
              onTabSelected: (tab) {
                if (tab == _currentTab) return;
                setState(() => _currentTab = tab);
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal text-free scrollable canvas per tab so header collapse and frosted
/// nav-bar blur can be interacted with before tab interiors are designed.
class _TabScrollCanvas extends StatelessWidget {
  const _TabScrollCanvas({
    super.key,
    required this.tab,
    required this.onSearchTap,
  });

  final MangrinTab tab;
  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        MangrinSliverHeader(onSearchTap: onSearchTap),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
          sliver: SliverList.separated(
            itemCount: 8,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              return Container(
                height: index.isEven ? 112 : 84,
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.16),
                    width: 1,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
