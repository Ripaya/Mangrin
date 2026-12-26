import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/services/notification_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/models/media_item.dart';
import '../../data/models/media_update_event.dart';
import '../../data/models/news_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../../data/services/update_events_service.dart';
import '../content/content_detail_screen.dart';
import '../content/media_collection_view.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import 'widgets/expandable_media_section.dart';
import 'widgets/home_banner_carousel.dart';
import 'widgets/rankings_strip.dart';
import 'widgets/story_updates_strip.dart';
import 'widgets/story_viewer_screen.dart';

/// Home tab with disk-cached feeds, expandable Universal Search header,
/// recommendation carousel, `Updates & News` squircle strip, `Top 10` strip,
/// and layout-aware `Famous`, `Best`, `New` lists.
class HomeTabView extends StatefulWidget {
  const HomeTabView({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
    this.prefs,
    this.externalSearchController,
  });

  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final HeaderSearchController? externalSearchController;

  @override
  State<HomeTabView> createState() => _HomeTabViewState();
}

class _HomeTabViewState extends State<HomeTabView> {
  late final HeaderSearchController _searchController;
  final ScrollController _scrollController = ScrollController();
  Timer? _searchDebounce;

  bool _loading = true;
  String? _error;

  List<MediaItem> _carouselItems = const [];
  List<MediaItem> _top50 = const [];
  List<MediaItem> _famous = const [];
  List<MediaItem> _best = const [];
  List<MediaItem> _newItems = const [];
  List<NewsItem> _newsFeed = const [];
  int _refreshCycle = 0;
  int _loadGeneration = 0;
  final UpdateEventsService _updateEvents = UpdateEventsService.shared;

  void _collectMetadataDiffs(List<MediaItem> fetchedItems) {
    if (widget.library.entries.isEmpty || fetchedItems.isEmpty) return;
    final byId = {for (final item in fetchedItems) item.id: item};
    final candidateEvents = <MediaUpdateEvent>[];
    final toSyncMeta = <MediaItem>[];
    for (final entry in widget.library.entries) {
      final latest = byId[entry.media.id];
      if (latest == null) continue;
      final diffs = MediaUpdateEvent.diff(entry.media, latest);
      if (diffs.isNotEmpty) {
        toSyncMeta.add(latest);
        candidateEvents.addAll(diffs);
      }
    }
    // Persist the updated AniList snapshot silently (without bumping updatedAt)
    // so the same diff alert does not re-fire every 36 hours.
    for (final latest in toSyncMeta) {
      unawaited(widget.library.updateMediaMetadata(latest));
    }
    if (candidateEvents.isNotEmpty) {
      final titlesById = {for (final item in fetchedItems) item.id: item.title};
      unawaited(() async {
        final added = await _updateEvents.addEvents(candidateEvents);
        if (added.isNotEmpty) {
          await NotificationService.shared.notifyUpdates(
            added,
            titlesById: titlesById,
          );
        }
      }());
    }
  }

  void _dispatchMatchingNewsNotifications(
    List<NewsItem> newsFeed, {
    required bool isInitialSeed,
  }) {
    if (!(widget.prefs?.enableMalNews ?? true) || newsFeed.isEmpty) return;
    final stack = widget.library.entries;
    if (stack.isEmpty) return;
    final matched = <NewsItem>[];
    final mediaIdByNewsKey = <String, String>{};
    final now = DateTime.now();
    for (final item in newsFeed) {
      final pub = item.publishedAt;
      if (pub != null) {
        final age = now.difference(pub);
        if (age > StoryBundle.newsExpiry ||
            age < -const Duration(hours: 12)) {
          continue;
        }
      }
      for (final entry in stack) {
        if (StoryBundle.matchesNewsItem(entry.media, item)) {
          final key = item.url.isNotEmpty ? item.url : item.title;
          matched.add(item);
          mediaIdByNewsKey[key] = entry.media.id;
          break;
        }
      }
    }
    if (matched.isNotEmpty) {
      unawaited(
        NotificationService.shared.notifyNews(
          matched,
          isInitialSeed: isInitialSeed,
          mediaIdByNewsKey: mediaIdByNewsKey,
        ),
      );
    }
  }

  bool _searching = false;
  bool _searchCompleted = false;
  int _searchGeneration = 0;
  String? _scheduledSearchSignature;
  List<MediaItem> _searchResults = const [];

  @override
  void initState() {
    super.initState();
    _searchController =
        widget.externalSearchController ??
        HeaderSearchController(
          filterOptions: const ['All', 'Manga', 'Manhwa', 'Webtoon', 'Novel'],
          sortOptions: const [
            'Default',
            'Trending',
            'Score',
            'Popular',
            'Newest',
          ],
        );
    _searchController.setAvailableGenresAndTags(
      genres: widget.metadata.genres,
      tags: widget.metadata.tags,
    );
    _searchController.addListener(_onSearchStateChanged);
    _bootstrapAndLoad();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.removeListener(_onSearchStateChanged);
    _scrollController.dispose();
    if (widget.externalSearchController == null) {
      _searchController.dispose();
    }
    super.dispose();
  }

  String _searchSignature() {
    final genres = _searchController.selectedGenres.toList()..sort();
    final tags = _searchController.selectedTags.toList()..sort();
    return [
      _searchController.query.trim(),
      _searchController.activeFilter ?? '',
      _searchController.activeSort ?? '',
      genres.join(','),
      tags.join(','),
    ].join('\u0000');
  }

  void _onSearchStateChanged() {
    if (!_searchController.isActive) {
      _searchDebounce?.cancel();
      _scheduledSearchSignature = null;
      _searchGeneration++;
      final hadSearchState =
          _searchResults.isNotEmpty || _searching || _searchCompleted;
      if (hadSearchState) {
        setState(() {
          _searchResults = const [];
          _searching = false;
          _searchCompleted = false;
        });
      } else {
        _searchCompleted = false;
      }
      return;
    }

    final signature = _searchSignature();
    if (signature == _scheduledSearchSignature) return;
    _scheduledSearchSignature = signature;
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: MangrinSpecs.fastAnim,
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _searchDebounce?.cancel();
    _searchGeneration++;
    if (!_searching) {
      setState(() => _searching = true);
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 400),
      () => _executeHomeSearch(),
    );
  }

  MediaFormat? _formatFromFilter(String? filter) {
    return switch (filter) {
      'Manga' => MediaFormat.manga,
      'Manhwa' => MediaFormat.manhwa,
      'Webtoon' => MediaFormat.webtoon,
      'Novel' => MediaFormat.novel,
      _ => null,
    };
  }

  List<String>? _sortListForOption(String? option) {
    return switch (option) {
      'Trending' => const ['TRENDING_DESC', 'POPULARITY_DESC'],
      'Score' => const ['SCORE_DESC'],
      'Popular' => const ['POPULARITY_DESC'],
      'Newest' => const ['START_DATE_DESC', 'POPULARITY_DESC'],
      _ => null,
    };
  }

  Future<void> _executeHomeSearch() async {
    if (!mounted || !_searchController.isActive) return;
    _searchDebounce?.cancel();
    final gen = ++_searchGeneration;
    setState(() => _searching = true);

    final query = _searchController.query.trim();
    final formatFilter = _formatFromFilter(_searchController.activeFilter);
    final selectedGenres = _searchController.selectedGenres.toList();
    final selectedTags = _searchController.selectedTags.toList();
    final sortOption = _searchController.activeSort;
    final sortList = _sortListForOption(sortOption);

    try {
      List<MediaItem> results;
      if (query.isNotEmpty ||
          selectedGenres.isNotEmpty ||
          selectedTags.isNotEmpty) {
        results = await widget.metadata.search(
          query,
          formatFilter: formatFilter,
          genres: selectedGenres,
          tags: selectedTags,
          sort: sortList,
        );
      } else {
        results = await widget.metadata.fetchSorted(
          sort: sortList ?? const ['TRENDING_DESC', 'POPULARITY_DESC'],
          formatFilter: formatFilter,
          perPage: 24,
        );
      }

      if (sortOption == 'Score') {
        results = [
          ...results,
        ]..sort((a, b) => (b.averageScore ?? 0).compareTo(a.averageScore ?? 0));
      }

      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _searchResults = results;
        _searching = false;
        _searchCompleted = true;
      });
    } catch (_) {
      // Fallback gracefully to local cached pool when offline.
      final localPool = <String, MediaItem>{};
      for (final item in [..._top50, ..._famous, ..._best, ..._newItems]) {
        localPool[item.id] = item;
      }
      final q = query.toLowerCase();
      final fallback = localPool.values.where((item) {
        if (formatFilter != null && item.format != formatFilter) return false;
        if (selectedGenres.isNotEmpty &&
            !selectedGenres.every((g) => item.genres.contains(g))) {
          return false;
        }
        if (selectedTags.isNotEmpty &&
            !selectedTags.every((t) => item.tags.contains(t))) {
          return false;
        }
        if (q.isEmpty) return true;
        return item.title.toLowerCase().contains(q) ||
            (item.subtitle?.toLowerCase().contains(q) ?? false) ||
            item.synonyms.any((s) => s.toLowerCase().contains(q)) ||
            item.genres.any((g) => g.toLowerCase().contains(q));
      }).toList();
      if (sortOption == 'Score') {
        fallback.sort(
          (a, b) => (b.averageScore ?? 0).compareTo(a.averageScore ?? 0),
        );
      }
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _searchResults = fallback;
        _searching = false;
        _searchCompleted = true;
      });
    }
  }

  Future<void> _bootstrapAndLoad() async {
    // Genres/tags are nice-to-have search metadata; never block the Home feed
    // on a slow or offline AniList taxonomy request.
    unawaited(
      widget.metadata.loadGenresAndTags().then((_) {
        if (mounted) {
          _searchController.setAvailableGenresAndTags(
            genres: widget.metadata.genres,
            tags: widget.metadata.tags,
          );
        }
      }),
    );

    await Future.wait([
      _updateEvents.load(),
      widget.metadata.loadDiskCache(),
      widget.newsRepository.loadDiskCache(),
    ]);

    // Populate immediately from disk cache if available (zero flicker / offline ready).
    final cachedTop50 = widget.metadata.getCachedSorted(
      sort: const ['TRENDING_DESC', 'SCORE_DESC'],
      perPage: 50,
    );
    final cachedTrending = widget.metadata.getCachedTrending() ?? cachedTop50;
    final cachedFamous =
        widget.metadata.getCachedDaily(
          sort: const ['POPULARITY_DESC'],
          perPage: 20,
        ) ??
        widget.metadata.getCachedSorted(
          sort: const ['POPULARITY_DESC'],
          perPage: 12,
        );
    final cachedBest =
        widget.metadata.getCachedDaily(
          sort: const ['SCORE_DESC'],
          perPage: 20,
        ) ??
        widget.metadata.getCachedSorted(
          sort: const ['SCORE_DESC'],
          perPage: 12,
        );
    final cachedNew =
        widget.metadata.getCachedDaily(
          sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
          perPage: 20,
        ) ??
        widget.metadata.getCachedSorted(
          sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
          perPage: 12,
        );
    final cachedNews = widget.newsRepository.cachedItems;

    final hasCachedMedia =
        cachedTrending != null ||
        cachedTop50 != null ||
        cachedFamous != null ||
        cachedBest != null ||
        cachedNew != null;
    if (mounted && (hasCachedMedia || cachedNews != null)) {
      setState(() {
        if (cachedTrending != null) {
          final copy = [...cachedTrending]..shuffle(math.Random());
          _carouselItems = copy.take(8).toList();
        }
        if (cachedTop50 != null) _top50 = cachedTop50;
        if (cachedFamous != null) _famous = cachedFamous;
        if (cachedBest != null) _best = cachedBest;
        if (cachedNew != null) _newItems = cachedNew;
        if (cachedNews != null) _newsFeed = cachedNews;
        if (hasCachedMedia) _loading = false;
      });
    }

    if (!mounted) return;
    await _loadHomeData(forceRefresh: false);
  }

  bool get _hasMediaContent =>
      _carouselItems.isNotEmpty ||
      _top50.isNotEmpty ||
      _famous.isNotEmpty ||
      _best.isNotEmpty ||
      _newItems.isNotEmpty;

  String _formatLoadError(Object? error) {
    final raw = error
        ?.toString()
        .replaceFirst(
          RegExp(
            r'^(Exception|AniListException|AniListRateLimitException|MalMetadataException|MalRssException):\s*',
          ),
          '',
        )
        .trim();
    if (raw == null || raw.isEmpty) {
      return 'Could not load metadata. Check your connection and tap Retry.';
    }
    return raw;
  }

  Future<void> _loadHomeData({bool forceRefresh = false}) async {
    if (!mounted) return;
    final loadGen = ++_loadGeneration;
    if (!_hasMediaContent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (forceRefresh || _error != null) {
      setState(() => _error = null);
    }

    Object? topError;
    // Single trending+score query powers both the carousel and Top 50,
    // cutting an entire AniList GraphQL request on every load.
    final topFuture = widget.metadata
        .fetchSorted(
          sort: const ['TRENDING_DESC', 'SCORE_DESC'],
          perPage: 50,
          forceRefresh: forceRefresh,
        )
        .then<List<MediaItem>>(
          (items) => items,
          onError: (Object error, StackTrace _) {
            topError = error;
            return _top50;
          },
        );
    final newsFuture = widget.newsRepository
        .fetchNews(forceRefresh: forceRefresh)
        .catchError((_) => _newsFeed);
    final wave1 = await Future.wait([topFuture, newsFuture]);
    if (!mounted || loadGen != _loadGeneration) return;

    final top50 = wave1[0] as List<MediaItem>;
    final newsFeed = wave1[1] as List<NewsItem>;
    final trending = [...top50.take(24)];
    if (_carouselItems.isEmpty || forceRefresh) {
      trending.shuffle(math.Random());
    }

    final wasNewsEmpty = _newsFeed.isEmpty;
    final hasMedia = top50.isNotEmpty || _hasMediaContent;
    final loadError = hasMedia ? null : _formatLoadError(topError);
    setState(() {
      if (trending.isNotEmpty && (_carouselItems.isEmpty || forceRefresh)) {
        _carouselItems = trending.take(8).toList();
      }
      if (top50.isNotEmpty) {
        _top50 = top50;
      }
      if (newsFeed.isNotEmpty) {
        _newsFeed = newsFeed;
      }
      _loading = false;
      _error = loadError;
    });
    if (top50.isNotEmpty) {
      _collectMetadataDiffs(top50);
    }
    if (loadError != null) return;
    _dispatchMatchingNewsNotifications(
      _newsFeed,
      isInitialSeed: wasNewsEmpty,
    );

    if (forceRefresh) _refreshCycle++;
    final wave2 = await Future.wait([
      widget.metadata
          .fetchDailyRotated(
            sort: const ['POPULARITY_DESC'],
            perPage: 20,
            rotationOffset: _refreshCycle,
            forceRefresh: forceRefresh,
          )
          .catchError((_) => _famous),
      widget.metadata
          .fetchDailyRotated(
            sort: const ['SCORE_DESC'],
            perPage: 20,
            rotationOffset: _refreshCycle,
            forceRefresh: forceRefresh,
          )
          .catchError((_) => _best),
      widget.metadata
          .fetchDailyRotated(
            sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
            perPage: 20,
            rotationOffset: _refreshCycle,
            forceRefresh: forceRefresh,
          )
          .catchError((_) => _newItems),
    ]);

    if (!mounted || loadGen != _loadGeneration) return;
    setState(() {
      _famous = wave2[0];
      _best = wave2[1];
      _newItems = wave2[2];
    });
    _collectMetadataDiffs([..._famous, ..._best, ..._newItems]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        _searchController,
        widget.library,
        _updateEvents,
        ?widget.prefs,
      ]),
      builder: (context, _) {
        final searchMode = _searchController.isActive;
        final layout = widget.prefs?.preferredLayout ?? ContentViewLayout.list;
        final gridColumns = widget.prefs?.gridColumns ?? 3;
        final enableNews = widget.prefs?.enableMalNews ?? true;
        final expireUpdates = widget.prefs?.autoExpireUpdates ?? true;
        final navBottomPad = 96 + MediaQuery.paddingOf(context).bottom;

        return RefreshIndicator(
          color: colors.primary,
          onRefresh: () => _loadHomeData(forceRefresh: true),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                onSubmitSearch: (_) => _executeHomeSearch(),
              ),
              if (searchMode)
                if (_searching || (!_searchCompleted && _searchResults.isEmpty))
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: navBottomPad),
                      child: Center(
                        child: CircularProgressIndicator(color: colors.primary),
                      ),
                    ),
                  )
                else if (_searchResults.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: navBottomPad),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 44,
                              color: colors.mutedInk,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No matching titles',
                              style: TextStyle(
                                color: colors.onBackground,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      navBottomPad,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: MediaCollectionView(
                        items: _searchResults,
                        layout: layout,
                        gridColumns: gridColumns,
                        onTapItem: (item) => ContentDetailScreen.open(
                          context,
                          media: item,
                          library: widget.library,
                        ),
                      ),
                    ),
                  )
              else if (_loading && !_hasMediaContent)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: navBottomPad),
                    child: Center(
                      child: CircularProgressIndicator(color: colors.primary),
                    ),
                  ),
                )
              else if (_error != null && !_hasMediaContent)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 24, 24, navBottomPad),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 36,
                            color: colors.mutedInk,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.mutedInk),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () => _loadHomeData(forceRefresh: true),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildListDelegate([
                    const SizedBox(height: 10),
                    HomeBannerCarousel(
                      items: _carouselItems,
                      library: widget.library,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: StoryUpdatesStrip(
                        bundles: StoryBundle.buildFrom(
                          stackEntries: widget.library.entries,
                          newsFeed: enableNews ? _newsFeed : const [],
                          updateEvents: _updateEvents.events,
                          expireUpdates: expireUpdates,
                        ),
                        hasStackContent: widget.library.entries.isNotEmpty,
                        prefs: widget.prefs,
                      ),
                    ),
                    if (_top50.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      RankingsStrip(
                        top50: _top50,
                        library: widget.library,
                        prefs: widget.prefs,
                      ),
                    ],
                    if (_famous.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      ExpandableMediaSection(
                        title: 'Famous',
                        items: _famous,
                        library: widget.library,
                        layout: layout,
                        gridColumns: gridColumns,
                      ),
                    ],
                    if (_best.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      ExpandableMediaSection(
                        title: 'Best',
                        items: _best,
                        library: widget.library,
                        layout: layout,
                        gridColumns: gridColumns,
                      ),
                    ],
                    if (_newItems.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      ExpandableMediaSection(
                        title: 'New',
                        items: _newItems,
                        library: widget.library,
                        layout: layout,
                        gridColumns: gridColumns,
                      ),
                    ],
                    SizedBox(
                      height: 96 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ]),
                ),
            ],
          ),
        );
      },
    );
  }
}
