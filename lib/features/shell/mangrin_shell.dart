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
import 'mangrin_shell_scope.dart';
import 'widgets/header_search_controller.dart';
import 'widgets/mangrin_background.dart';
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
    this.filterBridge,
  });

  final LibraryRepository library;
  final AppPreferencesRepository prefs;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final LockAuthenticator authenticator;
  final AniListAuthService? anilistAuth;
  final HomeFilterBridge? filterBridge;

  @override
  State<MangrinShell> createState() => _MangrinShellState();
}

class _MangrinShellState extends State<MangrinShell> {
  MangrinTab _currentTab = MangrinTab.home;
  bool _navVisible = true;
  late final AniListAuthService _anilistAuth =
      widget.anilistAuth ?? AniListAuthService();
  final HeaderSearchController _homeSearchController = HeaderSearchController(
    filterOptions: const ['All', 'Manga', 'Manhwa', 'Webtoon', 'Novel'],
    sortOptions: const ['Default', 'Trending', 'Score', 'Popular', 'Newest'],
  );

  @override
  void initState() {
    super.initState();
    widget.filterBridge?.addListener(_onExternalHomeFilter);
  }

  void _onExternalHomeFilter() {
    final bridge = widget.filterBridge;
    if (bridge == null) return;
    final g = bridge.pendingGenre;
    final t = bridge.pendingTag;
    if (g == null && t == null) return;
    bridge.clearPending();
    _openHomeWithFilter(genre: g, tag: t);
  }

  @override
  void dispose() {
    widget.filterBridge?.removeListener(_onExternalHomeFilter);
    _homeSearchController.dispose();
    super.dispose();
  }

  void _openHomeWithFilter({String? genre, String? tag}) {
    _homeSearchController.applyGenreOrTag(genre: genre, tag: tag);
    setState(() {
      _currentTab = MangrinTab.home;
      _navVisible = true;
    });
  }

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
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showNav = _navVisible && !keyboardOpen;

    return MangrinShellScope(
      onOpenHomeFilter: _openHomeWithFilter,
      prefs: widget.prefs,
      library: widget.library,
      anilistAuth: _anilistAuth,
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.prefs, _anilistAuth]),
        builder: (context, _) {
          final hasFancyBg =
              widget.prefs.backgroundMode != AppBackgroundMode.staticColor;
          return Scaffold(
            backgroundColor: hasFancyBg ? Colors.transparent : colors.background,
            resizeToAvoidBottomInset: false,
            body: MangrinBackground(
              prefs: widget.prefs,
              anilistAuth: _anilistAuth,
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: Stack(
                  children: [
                    IndexedStack(
                      index: _currentTab.index,
                      children: [
                        _SmoothTabSlot(
                          active: _currentTab == MangrinTab.home,
                          child: HomeTabView(
                            library: widget.library,
                            prefs: widget.prefs,
                            metadata: widget.metadata,
                            newsRepository: widget.newsRepository,
                            externalSearchController: _homeSearchController,
                          ),
                        ),
                        _SmoothTabSlot(
                          active: _currentTab == MangrinTab.stack,
                          child: StackTabView(
                            library: widget.library,
                            prefs: widget.prefs,
                          ),
                        ),
                        _SmoothTabSlot(
                          active: _currentTab == MangrinTab.you,
                          child: YouTabView(
                            prefs: widget.prefs,
                            library: widget.library,
                            authenticator: widget.authenticator,
                            anilistAuth: _anilistAuth,
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: IgnorePointer(
                        ignoring: !showNav,
                        child: AnimatedSlide(
                          offset: showNav ? Offset.zero : const Offset(0, 1.5),
                          duration: const Duration(milliseconds: 260),
                          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                          child: AnimatedScale(
                            scale: showNav ? 1.0 : 0.94,
                            duration: const Duration(milliseconds: 220),
                            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                            child: AnimatedOpacity(
                              opacity: showNav ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 180),
                              child: MangrinFloatingNavBar(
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
            ),
          );
        },
      ),
    );
  }
}

class _SmoothTabSlot extends StatelessWidget {
  const _SmoothTabSlot({
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TickerMode(
      enabled: active,
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.0,
        duration: MangrinSpecs.fastAnim,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        child: AnimatedSlide(
          offset: active ? Offset.zero : const Offset(0, 0.012),
          duration: MangrinSpecs.fastAnim,
          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
          child: AnimatedScale(
            scale: active ? 1.0 : 0.985,
            duration: MangrinSpecs.fastAnim,
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            child: child,
          ),
        ),
      ),
    );
  }
}
