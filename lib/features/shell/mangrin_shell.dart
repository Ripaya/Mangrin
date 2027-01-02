import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../data/models/news_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/app_lock_service.dart';
import '../../data/services/app_update_service.dart';
import '../../data/services/update_events_service.dart';
import '../content/content_detail_screen.dart';
import '../home/home_tab_view.dart';
import '../home/widgets/story_viewer_screen.dart';
import '../stack/stack_tab_view.dart';
import '../stack/widgets/downloads_queue_sheet.dart';
import '../you/settings_screen.dart';
import '../you/widgets/update_prompt_sheet.dart';
import '../you/you_tab_view.dart';
import 'mangrin_shell_scope.dart';
import 'widgets/header_search_controller.dart';
import 'widgets/mangrin_background.dart';
import 'widgets/mangrin_floating_nav_bar.dart';
import 'widgets/mangrin_motion.dart';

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
  int _tabDirection = 1;
  bool _navVisible = true;
  DateTime? _lastBackPress;
  bool Function()? _stackBackHandler;
  int _lastHandledUpdateRevision = 0;
  String? _promptedUpdateSignature;
  bool _updateSheetOpen = false;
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
    _homeSearchController.addListener(_onHomeSearchChanged);
    AppUpdateService.shared.addListener(_onUpdateStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _onExternalHomeFilter();
        _onUpdateStateChanged();
      }
    });
  }

  void _onUpdateStateChanged() {
    if (!mounted || _updateSheetOpen) return;
    final updates = AppUpdateService.shared;
    if (updates.isChecking || updates.checkRevision == _lastHandledUpdateRevision) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _lastHandledUpdateRevision = updates.checkRevision;
    if (!updates.hasAnyActionableUpdate) return;
    final appKey = updates.hasActionableAppUpdate
        ? updates.appUpdate!.versionKey
        : '';
    final mahomiKey = updates.hasActionableMahomiUpdate
        ? '${updates.mahomiUpdate!.versionKey}:${updates.mahomiUpdate!.requiresAppUpdate}'
        : '';
    final sig = '$appKey|$mahomiKey';
    if (sig == _promptedUpdateSignature) return;
    _promptedUpdateSignature = sig;
    _updateSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        await showMangrinUpdateSheet(
          context,
          prefs: widget.prefs,
          updates: updates,
        );
      } finally {
        _updateSheetOpen = false;
      }
    });
  }

  @override
  void didUpdateWidget(covariant MangrinShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterBridge != widget.filterBridge) {
      oldWidget.filterBridge?.removeListener(_onExternalHomeFilter);
      widget.filterBridge?.addListener(_onExternalHomeFilter);
    }
  }

  void _onHomeSearchChanged() {
    if (_currentTab == MangrinTab.home &&
        _homeSearchController.isActive &&
        !_navVisible) {
      setState(() => _navVisible = true);
    }
  }

  void _onExternalHomeFilter() {
    final bridge = widget.filterBridge;
    if (bridge == null) return;
    final g = bridge.pendingGenre;
    final t = bridge.pendingTag;
    final tabIdx = bridge.pendingTabIndex;
    final openQueue = bridge.pendingOpenDownloadsQueue;
    final notif = bridge.pendingNotification;
    if (g == null && t == null && tabIdx == null && !openQueue && notif == null) {
      return;
    }
    bridge.clearPending();
    if (g != null || t != null) {
      _openHomeWithFilter(genre: g, tag: t);
    } else if (tabIdx != null) {
      final safeIdx = tabIdx.clamp(0, MangrinTab.values.length - 1);
      final target = MangrinTab.values[safeIdx];
      setState(() {
        _tabDirection = target.index >= _currentTab.index ? 1 : -1;
        _currentTab = target;
        _navVisible = true;
      });
    }
    if (openQueue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        DownloadsQueueSheet.show(
          context,
          library: widget.library,
          prefs: widget.prefs,
        );
      });
    }
    if (notif != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_handleNotificationRoute(notif));
      });
    }
  }

  Future<void> _handleNotificationRoute(NotificationRoute route) async {
    if (!mounted) return;
    switch (route.type) {
      case 'downloads_queue':
        setState(() {
          _currentTab = MangrinTab.stack;
          _navVisible = true;
        });
        await DownloadsQueueSheet.show(
          context,
          library: widget.library,
          prefs: widget.prefs,
        );
      case 'chapters_multi':
        setState(() {
          _currentTab = MangrinTab.stack;
          _navVisible = true;
        });
      case 'chapters':
      case 'update':
      case 'downloads':
        final mediaId = route.mediaId;
        if (mediaId == null || mediaId.isEmpty) {
          setState(() {
            _currentTab = MangrinTab.home;
            _navVisible = true;
          });
          return;
        }
        final entry = widget.library.stateFor(mediaId);
        if (entry != null) {
          await ContentDetailScreen.open(
            context,
            media: entry.media,
            library: widget.library,
            openChaptersOnStart:
                route.type == 'chapters' || route.type == 'downloads',
          );
        } else {
          setState(() {
            _currentTab = MangrinTab.home;
            _navVisible = true;
          });
        }
      case 'updates_multi':
      case 'news':
      case 'news_multi':
        setState(() {
          _currentTab = MangrinTab.home;
          _navVisible = true;
        });
        await UpdateEventsService.shared.load();
        await widget.newsRepository.loadDiskCache();
        if (!mounted) return;
        final bundles = StoryBundle.buildFrom(
          stackEntries: widget.library.entries,
          newsFeed: widget.newsRepository.cachedItems ?? const [],
          updateEvents: UpdateEventsService.shared.events,
          expireUpdates: widget.prefs.autoExpireUpdates,
        );
        if (bundles.isNotEmpty) {
          var targetIdx = -1;
          if (route.mediaId != null && route.mediaId!.isNotEmpty) {
            targetIdx = bundles.indexWhere(
              (b) => b.entry.media.id == route.mediaId,
            );
          }
          if (targetIdx < 0 && route.url != null && route.url!.isNotEmpty) {
            targetIdx = bundles.indexWhere(
              (b) => b.panels.any((p) => p.news?.url == route.url),
            );
          }
          if (targetIdx >= 0 || route.type == 'updates_multi') {
            await StoryViewerScreen.open(
              context,
              bundles: bundles,
              initialIndex: targetIdx >= 0 ? targetIdx : 0,
              prefs: widget.prefs,
            );
            return;
          }
        }
        if (route.title != null && route.title!.isNotEmpty) {
          await StoryViewerScreen.openStandaloneNews(
            context,
            news: NewsItem(
              id: route.url ?? route.title!,
              title: route.title!,
              summary: route.summary ?? '',
              url: route.url ?? '',
              category: 'News',
              sourceName: 'MAL',
              imageUrl: route.imageUrl,
              publishedAt: route.publishedAt ?? DateTime.now(),
            ),
            prefs: widget.prefs,
          );
          return;
        }
        final url = route.url;
        if (url != null && url.isNotEmpty) {
          final uri = Uri.tryParse(url);
          if (uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http')) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        }
    }
  }

  @override
  void dispose() {
    widget.filterBridge?.removeListener(_onExternalHomeFilter);
    _homeSearchController.removeListener(_onHomeSearchChanged);
    AppUpdateService.shared.removeListener(_onUpdateStateChanged);
    _homeSearchController.dispose();
    super.dispose();
  }

  void _openHomeWithFilter({String? genre, String? tag}) {
    _homeSearchController.applyGenreOrTag(genre: genre, tag: tag);
    setState(() {
      _tabDirection = -1;
      _currentTab = MangrinTab.home;
      _navVisible = true;
    });
  }

  void _handleTabLongPressed(MangrinTab tab) {
    switch (tab) {
      case MangrinTab.home:
        setState(() {
          _tabDirection = -1;
          _currentTab = MangrinTab.home;
          _navVisible = true;
          _lastBackPress = null;
        });
        _homeSearchController.open();
      case MangrinTab.stack:
        setState(() {
          _tabDirection = MangrinTab.stack.index >= _currentTab.index ? 1 : -1;
          _currentTab = MangrinTab.stack;
          _navVisible = true;
          _lastBackPress = null;
        });
        unawaited(
          DownloadsQueueSheet.show(
            context,
            library: widget.library,
            prefs: widget.prefs,
          ),
        );
      case MangrinTab.you:
        setState(() {
          _tabDirection = 1;
          _currentTab = MangrinTab.you;
          _navVisible = true;
          _lastBackPress = null;
        });
        unawaited(
          Navigator.of(context).push<void>(
            MangrinPageRoute<void>(
              builder: (_) => SettingsScreen(
                prefs: widget.prefs,
                library: widget.library,
              ),
            ),
          ),
        );
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (notification.metrics.outOfRange) return false;
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16 ||
          notification.metrics.maxScrollExtent <= 0) {
        if (!_navVisible) setState(() => _navVisible = true);
      } else if (delta > 6 && _navVisible) {
        setState(() => _navVisible = false);
      } else if (delta < -6 && !_navVisible) {
        setState(() => _navVisible = true);
      }
    }
    return false;
  }

  void _handleRootBack() {
    if (_currentTab == MangrinTab.stack &&
        (_stackBackHandler?.call() ?? false)) {
      _lastBackPress = null;
      return;
    }
    if (_currentTab == MangrinTab.home && _homeSearchController.isActive) {
      _homeSearchController.clearAll();
      _lastBackPress = null;
      return;
    }
    if (_currentTab != MangrinTab.home) {
      setState(() {
        _currentTab = MangrinTab.home;
        _navVisible = true;
      });
      _lastBackPress = null;
      return;
    }
    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      _lastBackPress = null;
      unawaited(SystemNavigator.pop());
      return;
    }
    _lastBackPress = now;
    showMangrinSnackBar(context, 'Press back again to exit');
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showNav = _navVisible && !keyboardOpen;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleRootBack();
      },
      child: MangrinShellScope(
      onOpenHomeFilter: _openHomeWithFilter,
      prefs: widget.prefs,
      library: widget.library,
      anilistAuth: _anilistAuth,
      metadata: widget.metadata,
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
                          direction: _tabDirection,
                          child: HomeTabView(
                            library: widget.library,
                            prefs: widget.prefs,
                            anilistAuth: _anilistAuth,
                            metadata: widget.metadata,
                            newsRepository: widget.newsRepository,
                            externalSearchController: _homeSearchController,
                          ),
                        ),
                        _SmoothTabSlot(
                          active: _currentTab == MangrinTab.stack,
                          direction: _tabDirection,
                          child: StackTabView(
                            library: widget.library,
                            prefs: widget.prefs,
                            onBindBackHandler: (handler) {
                              _stackBackHandler = handler;
                            },
                            onBrowseHome: () => setState(() {
                              _tabDirection = -1;
                              _currentTab = MangrinTab.home;
                              _navVisible = true;
                              _lastBackPress = null;
                            }),
                          ),
                        ),
                        _SmoothTabSlot(
                          active: _currentTab == MangrinTab.you,
                          direction: _tabDirection,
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
                                    _tabDirection =
                                        tab.index > _currentTab.index ? 1 : -1;
                                    _currentTab = tab;
                                    _navVisible = true;
                                    _lastBackPress = null;
                                  });
                                },
                                onTabLongPressed: _handleTabLongPressed,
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
      ),
    );
  }
}

class _SmoothTabSlot extends StatefulWidget {
  const _SmoothTabSlot({
    required this.active,
    required this.direction,
    required this.child,
  });

  final bool active;
  final int direction;
  final Widget child;

  @override
  State<_SmoothTabSlot> createState() => _SmoothTabSlotState();
}

class _SmoothTabSlotState extends State<_SmoothTabSlot> {
  late bool _visible = widget.active;

  @override
  void didUpdateWidget(covariant _SmoothTabSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_visible) {
      _visible = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final dir = widget.direction >= 0 ? 1.0 : -1.0;
    final inactiveOffset = Offset(active ? 0 : -0.022 * dir, 0);
    return Offstage(
      offstage: !active && !_visible,
      child: IgnorePointer(
        ignoring: !active,
        child: RepaintBoundary(
          child: AnimatedOpacity(
            opacity: active ? 1.0 : 0.0,
            duration: MangrinSpecs.fastAnim,
            curve: MangrinCurves.expressive,
            onEnd: () {
              if (!widget.active && _visible && mounted) {
                setState(() => _visible = false);
              }
            },
            child: AnimatedSlide(
              offset: active ? Offset.zero : inactiveOffset,
              duration: const Duration(milliseconds: 260),
              curve: MangrinCurves.expressive,
              child: AnimatedScale(
                scale: active ? 1.0 : 0.982,
                duration: const Duration(milliseconds: 260),
                curve: MangrinCurves.expressive,
                child: TickerMode(
                  enabled: active,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
