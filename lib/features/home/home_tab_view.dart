import 'dart:async';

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
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/banner_curator.dart';
import '../../data/services/news_identity_verifier.dart';
import '../../data/services/update_events_service.dart';
import '../../data/sources/anilist_source.dart';
import '../content/content_detail_screen.dart';
import '../content/media_collection_view.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_motion.dart';
import 'for_you_feed_controller.dart';
import 'widgets/expandable_media_section.dart';
import 'widgets/for_you_feed_section.dart';
import 'widgets/home_banner_carousel.dart';
import 'widgets/rankings_strip.dart';
import 'widgets/story_updates_strip.dart';
import 'widgets/story_viewer_screen.dart';

/// Home tab with disk-cached feeds, expandable Universal Search header,
/// curated banner carousel, `Updates & News` squircle strip, tag-weighted
/// random two-layer `For You` section, `Top 10` strip, and compact `Famous` and `New` lists.
class HomeTabView extends StatefulWidget {
  const HomeTabView({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
    this.prefs,
    this.anilistAuth,
    this.externalSearchController,
    this.forYouController,
  });

  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final HeaderSearchController? externalSearchController;
  final ForYouFeedController? forYouController;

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
  List<MediaItem> _seasonalBest = const [];
  List<MediaItem> _top50 = const [];
  List<MediaItem> _famous = const [];
  List<MediaItem> _featuredScorePool = const [];
  List<MediaItem> _newItems = const [];
  List<NewsItem> _newsFeed = const [];
  Map<String, bool> _verifiedNewsMatches = const {};
  int _refreshCycle = 0;
  int _loadGeneration = 0;
  int _carouselSeed = 0;
  final UpdateEventsService _updateEvents = UpdateEventsService.shared;
  late final ForYouFeedController _forYouFeed =
      widget.forYouController ?? ForYouFeedController();

  List<MediaItem> _mergedCandidatePool({
    List<MediaItem>? seasonal,
    List<MediaItem>? featured,
    List<MediaItem>? top50,
    List<MediaItem>? famous,
    List<MediaItem>? newItems,
  }) {
    final seen = <String>{};
    final out = <MediaItem>[];
    for (final list in [
      seasonal ?? _seasonalBest,
      featured ?? _featuredScorePool,
      top50 ?? _top50,
      famous ?? _famous,
      newItems ?? _newItems,
    ]) {
      for (final item in list) {
        if (item.id.isNotEmpty && seen.add(item.id)) {
          out.add(item);
        }
      }
    }
    return out;
  }

  void _recomputeBannerItems({
    bool updateCarousel = true,
    List<MediaItem>? seasonalPool,
    List<MediaItem>? featuredPool,
    List<MediaItem>? top50,
    List<MediaItem>? famous,
    List<MediaItem>? newItems,
    List<NewsItem>? newsFeed,
  }) {
    final activeSeasonal = seasonalPool ?? _seasonalBest;
    final candidates = _mergedCandidatePool(
      seasonal: activeSeasonal,
      featured: featuredPool,
      top50: top50,
      famous: famous,
      newItems: newItems,
    );
    if (candidates.isEmpty) {
      if (updateCarousel) _carouselItems = const [];
      return;
    }
    if (updateCarousel) {
      _carouselItems = BannerCurator.selectBannerItems(
        candidates: candidates,
        library: widget.library,
        newsFeed: newsFeed ?? _newsFeed,
        seasonalIds: {for (final item in activeSeasonal) item.id},
        limit: 8,
        rotationSeed: _carouselSeed,
      );
    }
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    setState(() {
      if (_carouselItems.isEmpty) {
        _recomputeBannerItems(updateCarousel: true);
      }
    });
  }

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

  Future<void> _verifyAndDispatchNews(
    List<NewsItem> newsFeed, {
    required bool isInitialSeed,
  }) async {
    if (!(widget.prefs?.enableMalNews ?? true) || newsFeed.isEmpty) return;
    final stack = widget.library.entries;
    if (stack.isEmpty) return;
    final verified = await NewsIdentityVerifier.shared.verifyFeedForMedia(
      mediaItems: [for (final e in stack) e.media],
      newsFeed: newsFeed,
    );
    if (!mounted) return;
    if (verified.isNotEmpty) {
      setState(() => _verifiedNewsMatches = verified);
    }
    _dispatchMatchingNewsNotifications(
      newsFeed,
      isInitialSeed: isInitialSeed,
      verifiedMatches: verified,
    );
  }

  void _dispatchMatchingNewsNotifications(
    List<NewsItem> newsFeed, {
    required bool isInitialSeed,
    Map<String, bool> verifiedMatches = const {},
  }) {
    if (!(widget.prefs?.enableMalNews ?? true) || newsFeed.isEmpty) return;
    final stack = widget.library.entries;
    if (stack.isEmpty) return;
    final matched = <NewsItem>[];
    final mediaIdByNewsKey = <String, String>{};
    final now = DateTime.now();
    for (final item in newsFeed) {
      final pub = item.publishedAt;
      if (pub == null) continue;
      final age = now.difference(pub);
      if (age > StoryBundle.newsExpiry ||
          age < -const Duration(hours: 12)) {
        continue;
      }
      for (final entry in stack) {
        final vKey = NewsIdentityVerifier.matchKey(entry.media.id, item);
        final isMatch = verifiedMatches.containsKey(vKey)
            ? verifiedMatches[vKey]!
            : StoryBundle.matchesNewsItem(entry.media, item);
        if (isMatch) {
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
    widget.library.addListener(_onLibraryChanged);
    _bootstrapAndLoad();
  }

  @override
  void didUpdateWidget(covariant HomeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.library != widget.library) {
      oldWidget.library.removeListener(_onLibraryChanged);
      widget.library.addListener(_onLibraryChanged);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.removeListener(_onSearchStateChanged);
    widget.library.removeListener(_onLibraryChanged);
    _scrollController.dispose();
    if (widget.forYouController == null) {
      _forYouFeed.dispose();
    }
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
      for (final item in _mergedCandidatePool()) {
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
            item.genres.any((g) => g.toLowerCase().contains(q)) ||
            item.tags.any((t) => t.toLowerCase().contains(q));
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
      _forYouFeed.load(),
      widget.metadata.loadDiskCache(),
      widget.newsRepository.loadDiskCache(),
    ]);

    // Populate immediately from disk cache if available (zero flicker / offline ready).
    final cachedSeasonal = widget.metadata.getCachedSeasonalBest();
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
    final cachedFeatured =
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
        cachedSeasonal != null ||
        cachedTrending != null ||
        cachedTop50 != null ||
        cachedFamous != null ||
        cachedFeatured != null ||
        cachedNew != null;
    if (mounted && (hasCachedMedia || cachedNews != null)) {
      setState(() {
        if (cachedSeasonal != null) _seasonalBest = cachedSeasonal;
        if (cachedTop50 != null) _top50 = cachedTop50;
        if (cachedFamous != null) _famous = cachedFamous;
        if (cachedFeatured != null) {
          _featuredScorePool = cachedFeatured;
        }
        if (cachedNew != null) _newItems = cachedNew;
        if (cachedNews != null) _newsFeed = cachedNews;
        _recomputeBannerItems(
          updateCarousel: true,
          seasonalPool: cachedSeasonal ?? _seasonalBest,
          featuredPool: _featuredScorePool,
          top50: cachedTrending ?? cachedTop50,
          famous: cachedFamous,
          newItems: cachedNew,
          newsFeed: cachedNews ?? _newsFeed,
        );
        if (hasCachedMedia) _loading = false;
      });
      unawaited(
        _forYouFeed.seedIfEmpty(
          library: widget.library,
          localSeedPool: _mergedCandidatePool(),
        ),
      );
    }

    if (!mounted) return;
    await _loadHomeData(forceRefresh: false);
  }

  bool get _hasMediaContent =>
      _carouselItems.isNotEmpty ||
      _top50.isNotEmpty ||
      _famous.isNotEmpty ||
      _forYouFeed.hasItems ||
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

  Future<void> _loadHomeData({
    bool forceRefresh = false,
  }) async {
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
    final seasonFuture = widget.metadata
        .fetchSeasonalBest(perPage: 30, forceRefresh: forceRefresh)
        .catchError((_) => _seasonalBest);
    final newsFuture = widget.newsRepository
        .fetchNews(forceRefresh: forceRefresh)
        .catchError((_) => _newsFeed);
    final wave1 = await Future.wait([topFuture, seasonFuture, newsFuture]);
    if (!mounted || loadGen != _loadGeneration) return;

    final top50 = wave1[0] as List<MediaItem>;
    final seasonalBest = wave1[1] as List<MediaItem>;
    final newsFeed = wave1[2] as List<NewsItem>;
    if (forceRefresh) {
      _refreshCycle++;
      _carouselSeed++;
    }

    final wasNewsEmpty = _newsFeed.isEmpty;
    final hasMedia =
        top50.isNotEmpty || seasonalBest.isNotEmpty || _hasMediaContent;
    final loadError = hasMedia ? null : _formatLoadError(topError);
    setState(() {
      if (seasonalBest.isNotEmpty) {
        _seasonalBest = seasonalBest;
      }
      if (top50.isNotEmpty) {
        _top50 = top50;
      }
      if (newsFeed.isNotEmpty) {
        _newsFeed = newsFeed;
      }
      _recomputeBannerItems(
        updateCarousel: _carouselItems.isEmpty || forceRefresh,
        seasonalPool: seasonalBest.isNotEmpty ? seasonalBest : _seasonalBest,
        top50: top50.isNotEmpty ? top50 : _top50,
        newsFeed: newsFeed.isNotEmpty ? newsFeed : _newsFeed,
      );
      _loading = false;
      _error = loadError;
    });
    if (top50.isNotEmpty || seasonalBest.isNotEmpty) {
      _collectMetadataDiffs([...seasonalBest, ...top50]);
    }
    if (loadError != null) return;
    unawaited(
      _verifyAndDispatchNews(
        _newsFeed,
        isInitialSeed: wasNewsEmpty,
      ),
    );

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
          .catchError((_) => _featuredScorePool),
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
      _featuredScorePool = wave2[1];
      _newItems = wave2[2];
      _recomputeBannerItems(updateCarousel: true);
    });
    _collectMetadataDiffs([..._famous, ..._featuredScorePool, ..._newItems]);
    final localCandidates = _mergedCandidatePool();
    if (localCandidates.isNotEmpty) {
      if (forceRefresh) {
        unawaited(
          _forYouFeed.refresh(
            library: widget.library,
            localSeedPool: localCandidates,
            metadata: widget.metadata,
            fetchRemote: false,
          ),
        );
      } else {
        unawaited(
          _forYouFeed.seedIfEmpty(
            library: widget.library,
            localSeedPool: localCandidates,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final anilistAuth =
        widget.anilistAuth ?? MangrinShellScope.maybeOf(context)?.anilistAuth;

    return ListenableBuilder(
      listenable: Listenable.merge([
        _searchController,
        widget.library,
        _updateEvents,
        _forYouFeed,
        ?widget.prefs,
        ?anilistAuth,
      ]),
      builder: (context, _) {
        final searchMode = _searchController.isActive;
        final layout = widget.prefs?.preferredLayout ?? ContentViewLayout.list;
        final gridColumns = widget.prefs?.gridColumns ?? 3;
        final enableNews = widget.prefs?.enableMalNews ?? true;
        final expireUpdates = widget.prefs?.autoExpireUpdates ?? true;
        final navBottomPad = 96 + MediaQuery.paddingOf(context).bottom;
        final forYouTitle = resolveForYouSectionTitle(
          prefs: widget.prefs,
          anilistAuth: anilistAuth,
        );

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
                    const SizedBox(key: ValueKey('home_top_gap'), height: 10),
                    MangrinEntrance(
                      key: const ValueKey('home_carousel_entrance'),
                      delayIndex: 0,
                      offset: const Offset(0, 12),
                      child: HomeBannerCarousel(
                        key: const ValueKey('home_carousel'),
                        items: _carouselItems,
                        library: widget.library,
                        seasonalIds: {for (final item in _seasonalBest) item.id},
                        seasonLabel: AniListSource.currentSeasonWindow().label,
                      ),
                    ),
                    Padding(
                      key: const ValueKey('home_stories'),
                      padding: const EdgeInsets.only(top: 22),
                      child: MangrinEntrance(
                        delayIndex: 1,
                        offset: const Offset(0, 14),
                        child: StoryUpdatesStrip(
                          bundles: StoryBundle.buildFrom(
                            stackEntries: widget.library.entries,
                            newsFeed: enableNews ? _newsFeed : const [],
                            updateEvents: _updateEvents.events,
                            verifiedMatches: _verifiedNewsMatches,
                            expireUpdates: expireUpdates,
                          ),
                          hasStackContent: widget.library.entries.isNotEmpty,
                          prefs: widget.prefs,
                        ),
                      ),
                    ),
                    if (_forYouFeed.hasItems) ...[
                      const SizedBox(
                        key: ValueKey('home_for_you_gap'),
                        height: 22,
                      ),
                      MangrinEntrance(
                        delayIndex: 2,
                        offset: const Offset(0, 14),
                        child: ForYouFeedSection(
                          key: const ValueKey('home_for_you_feed'),
                        title: forYouTitle,
                        upperItems: _forYouFeed.upperItems,
                        lowerItems: _forYouFeed.lowerItems,
                        layout: layout,
                        library: widget.library,
                        refreshing: _forYouFeed.isRefreshing,
                        loadingMoreUpper: _forYouFeed.isLoadingMoreUpper,
                        loadingMoreLower: _forYouFeed.isLoadingMoreLower,
                        refreshSeed: _forYouFeed.refreshSeed,
                        onRefresh: () => unawaited(
                          _forYouFeed.refresh(
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                            fetchRemote: true,
                          ),
                        ),
                        onLoadMoreUpper: () => unawaited(
                          _forYouFeed.loadMoreUpper(
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                          ),
                        ),
                        onLoadMoreLower: () => unawaited(
                          _forYouFeed.loadMoreLower(
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                          ),
                        ),
                      ),
                      ),
                    ],
                    if (_top50.isNotEmpty) ...[
                      const SizedBox(key: ValueKey('home_rank_gap'), height: 22),
                      MangrinEntrance(
                        delayIndex: 3,
                        offset: const Offset(0, 14),
                        child: RankingsStrip(
                          key: const ValueKey('home_rankings'),
                          top50: _top50,
                          library: widget.library,
                          prefs: widget.prefs,
                        ),
                      ),
                    ],
                    if (_famous.isNotEmpty) ...[
                      const SizedBox(
                        key: ValueKey('home_famous_gap'),
                        height: 22,
                      ),
                      MangrinEntrance(
                        delayIndex: 4,
                        offset: const Offset(0, 14),
                        child: ExpandableMediaSection(
                          key: const ValueKey('home_famous'),
                          title: 'Famous',
                          items: _famous,
                          library: widget.library,
                          layout: layout,
                          gridColumns: gridColumns,
                          compact: true,
                        ),
                      ),
                    ],
                    if (_newItems.isNotEmpty) ...[
                      const SizedBox(key: ValueKey('home_new_gap'), height: 16),
                      MangrinEntrance(
                        delayIndex: 5,
                        offset: const Offset(0, 14),
                        child: ExpandableMediaSection(
                          key: const ValueKey('home_new'),
                          title: 'New',
                          items: _newItems,
                          library: widget.library,
                          layout: layout,
                          gridColumns: gridColumns,
                          compact: true,
                        ),
                      ),
                    ],
                    SizedBox(
                      key: const ValueKey('home_bottom_gap'),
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
