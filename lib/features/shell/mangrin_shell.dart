import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/app_lock_service.dart';
import '../home/home_tab_view.dart';
import '../stack/stack_tab_view.dart';
import '../you/you_tab_view.dart';
import 'widgets/mangrin_floating_nav_bar.dart';

/// Root 3-tab shell (`Home`, `Stack`, `You`) keeping all tab state alive via
/// `IndexedStack` for instant switching and effortless data handling.
class MangrinShell extends StatefulWidget {
  const MangrinShell({
    super.key,
    required this.library,
    required this.prefs,
    required this.metadata,
    required this.newsRepository,
    required this.authenticator,
    this.anilistAuth,
  });

  final LibraryRepository library;
  final AppPreferencesRepository prefs;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final LockAuthenticator authenticator;
  final AniListAuthService? anilistAuth;

  @override
  State<MangrinShell> createState() => _MangrinShellState();
}

class _MangrinShellState extends State<MangrinShell> {
  MangrinTab _currentTab = MangrinTab.home;
  bool _navVisible = true;
  late final AniListAuthService _anilistAuth =
      widget.anilistAuth ?? AniListAuthService();

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16) {
        if (!_navVisible) setState(() => _navVisible = true);
      } else if (delta > 6 && _navVisible) {
        setState(() => _navVisible = false);
      } else if (delta < -6 && !_navVisible) {
        setState(() => _navVisible = true);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: Stack(
          children: [
            IndexedStack(
              index: _currentTab.index,
              children: [
                HomeTabView(
                  library: widget.library,
                  prefs: widget.prefs,
                  metadata: widget.metadata,
                  newsRepository: widget.newsRepository,
                ),
                StackTabView(
                  library: widget.library,
                  prefs: widget.prefs,
                ),
                YouTabView(
                  prefs: widget.prefs,
                  library: widget.library,
                  authenticator: widget.authenticator,
                  anilistAuth: _anilistAuth,
                ),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                ignoring: !_navVisible,
                child: AnimatedSlide(
                  offset: _navVisible ? Offset.zero : const Offset(0, 1.6),
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _navVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: ListenableBuilder(
                      listenable: widget.prefs,
                      builder: (context, _) => MangrinFloatingNavBar(
                        currentTab: _currentTab,
                        youPfpBytes: widget.prefs.pfpBytes,
                        onTabSelected: (tab) {
                          if (tab == _currentTab) return;
                          setState(() {
                            _currentTab = tab;
                            _navVisible = true;
                          });
                        },
                      ),
                    ),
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
