import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/personalization/for_you_feed_controller.dart';
import '../../core/personalization/on_device_personalization_engine.dart';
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
import '../../data/services/history_service.dart';
import '../../data/services/personalization_service.dart';
import '../../data/services/update_events_service.dart';
import '../../data/sources/anilist_source.dart';
import '../content/content_detail_screen.dart';
import '../content/media_collection_view.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_motion.dart';
import 'widgets/expandable_media_section.dart';
import 'widgets/for_you_feed_section.dart';
import 'widgets/home_banner_carousel.dart';
import 'widgets/rankings_strip.dart';
import 'widgets/story_updates_strip.dart';
import 'widgets/story_viewer_screen.dart';

/// Home tab with disk-cached feeds, expandable Universal Search header,
/// recommendation carousel, `Updates & News` squircle strip, personalized
/// two-layer `For You` section, `Top 10` strip, and compact `Famous` and `New` lists.
class HomeTabView extends StatefulWidget {
  const HomeTabView({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
    this.prefs,
    this.anilistAuth,
    this.externalSearchController,
    this.personalization,
    this.personalizationEngine,
    this.forYouController,
    this.history,
  });

  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final HeaderSearchController? externalSearchController;
  final PersonalizationService? personalization;
  final OnDevicePersonalizationEngine? personalizationEngine;
  final ForYouFeedController? forYouController;
  final HistoryService? history;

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
  List<MediaItem> _personalizedPool = const [];
  List<MediaItem> _newItems = const [];
  List<NewsItem> _newsFeed = const [];
  int _refreshCycle = 0;
  int _loadGeneration = 0;
  int _carouselSeed = 0;
  String? _fetchedProfileSignature;
  int _lastPersonalizedFetchMs = 0;
  bool _personalizationEnabledCache = true;
  Timer? _profileRefreshDebounce;
  Timer? _idleCandidateRefreshTimer;
  final UpdateEventsService _updateEvents = UpdateEventsService.shared;
  late final ForYouFeedController _forYouFeed =
      widget.forYouController ?? ForYouFeedController();

  PersonalizationService get _personalization =>
      widget.personalization ?? PersonalizationService.shared;
  OnDevicePersonalizationEngine get _engine =>
      widget.personalizationEngine ?? OnDevicePersonalizationEngine.shared;
  HistoryService get _history => widget.history ?? HistoryService.shared;
  bool get _personalizationEnabled =>
      widget.prefs?.personalizationEnabled ?? true;

  List<MediaItem> _mergedCandidatePool({
    List<MediaItem>? seasonal,
    List<MediaItem>? personalized,
    List<MediaItem>? top50,
    List<MediaItem>? famous,
    List<MediaItem>? newItems,
  }) {
    final seen = <String>{};
    final out = <MediaItem>[];
    for (final list in [
      seasonal ?? _seasonalBest,
      personalized ?? _personalizedPool,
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

  void _recomputePersonalizedFeeds({
    bool updateCarousel = true,
    List<MediaItem>? seasonalPool,
    List<MediaItem>? personalizedPool,
    List<MediaItem>? top50,
    List<MediaItem>? famous,
    List<MediaItem>? newItems,
  }) {
    final activeSeasonal = seasonalPool ?? _seasonalBest;
    final candidates = _mergedCandidatePool(
      seasonal: activeSeasonal,
      personalized: personalizedPool,
      top50: top50,
      famous: famous,
      newItems: newItems,
    );
    if (candidates.isEmpty) {
      if (updateCarousel) _carouselItems = const [];
      return;
    }
    final enabled = _personalizationEnabled;
    if (updateCarousel) {
      _carouselItems = _personalization.selectBannerItems(
        candidates: candidates,
        library: widget.library,
        history: _history,
        enabled: enabled,
        limit: 8,
        rotationSeed: _carouselSeed,
        seasonalIds: {for (final item in activeSeasonal) item.id},
      );
    }
  }

  void _onTasteInputsChanged() {
    if (!mounted) return;
    setState(() {
      // Keep the visible carousel stable during in-session taps and tracking
      // so the `+` button can smoothly morph into `✓` instead of evicting the
      // card under the user's finger. Newly dismissed items are dropped right
      // away (and refilled if too few remain).
      _recomputePersonalizedFeeds(updateCarousel: _carouselItems.isEmpty);
      if (_carouselItems.isNotEmpty) {
        final filtered = _carouselItems
            .where((item) => !_personalization.isDismissed(item.id))
            .toList(growable: false);
        if (filtered.length != _carouselItems.length) {
          if (filtered.length >= 4) {
            _carouselItems = filtered;
          } else {
            _recomputePersonalizedFeeds(updateCarousel: true);
          }
        }
      }
    });
    _scheduleTargetedRefreshIfShifted();
  }

  void _onPrefsChanged() {
    if (!mounted) return;
    final enabled = _personalizationEnabled;
    if (enabled != _personalizationEnabledCache) {
      _personalizationEnabledCache = enabled;
      setState(() {
        _recomputePersonalizedFeeds(updateCarousel: true);
      });
      if (enabled) _scheduleTargetedRefreshIfShifted();
    }
  }

  void _scheduleTargetedRefreshIfShifted() {
    if (!_personalizationEnabled || !_hasMediaContent) return;
    final profile = _personalization.buildProfile(
      library: widget.library,
      history: _history,
    );
    if (profile.isEmpty || profile.signature == _fetchedProfileSignature) {
      return;
    }
    _profileRefreshDebounce?.cancel();
    _profileRefreshDebounce = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || !_personalizationEnabled) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastPersonalizedFetchMs <
          const Duration(seconds: 30).inMilliseconds) {
        return;
      }
      unawaited(_refreshPersonalizedPool(forceRefresh: false));
    });
  }

  Future<void> _refreshPersonalizedPool({bool forceRefresh = false}) async {
    if (!_personalizationEnabled) return;
    final profile = _personalization.buildProfile(
      library: widget.library,
      history: _history,
    );
    final queries = _personalization.buildTargetedQueries(
      profile,
      rotationOffset: _refreshCycle,
    );
    if (queries.isEmpty) return;
    _lastPersonalizedFetchMs = DateTime.now().millisecondsSinceEpoch;
    final fetched = await widget.metadata
        .fetchPersonalizedPool(
          query: queries.first,
          profileSignature: profile.signature,
          forceRefresh: forceRefresh,
        )
        .catchError((_) => _personalizedPool);
    if (!mounted) return;
    _fetchedProfileSignature = profile.signature;
    if (fetched.isNotEmpty) {
      setState(() {
        _personalizedPool = fetched;
        _recomputePersonalizedFeeds(updateCarousel: true);
      });
      _collectMetadataDiffs(fetched);
    }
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
      if (pub == null) continue;
      final age = now.difference(pub);
      if (age > StoryBundle.newsExpiry ||
          age < -const Duration(hours: 12)) {
        continue;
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
    _personalizationEnabledCache = _personalizationEnabled;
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
    widget.library.addListener(_onTasteInputsChanged);
    _personalization.addListener(_onTasteInputsChanged);
    _history.addListener(_onTasteInputsChanged);
    _engine.addListener(_onEngineChanged);
    widget.prefs?.addListener(_onPrefsChanged);
    _bootstrapAndLoad();
  }

  void _onEngineChanged() {
    if (!mounted) return;
    _forYouFeed.syncEngineState(
      _engine,
      library: widget.library,
      localSeedPool: _mergedCandidatePool(),
      enabled: _personalizationEnabled,
    );
  }

  @override
  void didUpdateWidget(covariant HomeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.library != widget.library) {
      oldWidget.library.removeListener(_onTasteInputsChanged);
      widget.library.addListener(_onTasteInputsChanged);
    }
    final oldPers = oldWidget.personalization ?? PersonalizationService.shared;
    if (oldPers != _personalization) {
      oldPers.removeListener(_onTasteInputsChanged);
      _personalization.addListener(_onTasteInputsChanged);
    }
    final oldHist = oldWidget.history ?? HistoryService.shared;
    if (oldHist != _history) {
      oldHist.removeListener(_onTasteInputsChanged);
      _history.addListener(_onTasteInputsChanged);
    }
    final oldEngine =
        oldWidget.personalizationEngine ?? OnDevicePersonalizationEngine.shared;
    if (oldEngine != _engine) {
      oldEngine.removeListener(_onEngineChanged);
      _engine.addListener(_onEngineChanged);
    }
    if (oldWidget.prefs != widget.prefs) {
      oldWidget.prefs?.removeListener(_onPrefsChanged);
      widget.prefs?.addListener(_onPrefsChanged);
      _personalizationEnabledCache = _personalizationEnabled;
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _profileRefreshDebounce?.cancel();
    _idleCandidateRefreshTimer?.cancel();
    _searchController.removeListener(_onSearchStateChanged);
    widget.library.removeListener(_onTasteInputsChanged);
    _personalization.removeListener(_onTasteInputsChanged);
    _history.removeListener(_onTasteInputsChanged);
    _engine.removeListener(_onEngineChanged);
    widget.prefs?.removeListener(_onPrefsChanged);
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
    final hasExplicitSort = sortOption != null && sortOption != 'Default';
    final personalize = _personalizationEnabled;
    final incognito = widget.prefs?.incognitoMode ?? false;

    unawaited(
      _personalization.recordSearch(
        query: query,
        genres: selectedGenres,
        tags: selectedTags,
        formatFilter: formatFilter,
        knownGenres: widget.metadata.genres,
        knownTags: widget.metadata.tags,
        enabled: personalize,
        incognito: incognito,
      ),
    );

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
      } else {
        results = _personalization.rankSearchResults(
          results: results,
          query: query,
          library: widget.library,
          history: _history,
          enabled: personalize,
          hasActiveSort: hasExplicitSort,
        );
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
      var fallback = localPool.values.where((item) {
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
      } else {
        fallback = _personalization.rankSearchResults(
          results: fallback,
          query: query,
          library: widget.library,
          history: _history,
          enabled: personalize,
          hasActiveSort: hasExplicitSort,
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
      _personalization.load(),
      _engine.load(),
      _forYouFeed.load(),
      widget.metadata.loadDiskCache(),
      widget.newsRepository.loadDiskCache(),
    ]);

    // Populate immediately from disk cache if available (zero flicker / offline ready).
    final profile = _personalization.buildProfile(
      library: widget.library,
      history: _history,
    );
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
    final cachedPersonalized = widget.metadata.getCachedPersonalizedPool(
          profile.signature,
        ) ??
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
        cachedPersonalized != null ||
        cachedNew != null;
    if (mounted && (hasCachedMedia || cachedNews != null)) {
      setState(() {
        if (cachedSeasonal != null) _seasonalBest = cachedSeasonal;
        if (cachedTop50 != null) _top50 = cachedTop50;
        if (cachedFamous != null) _famous = cachedFamous;
        if (cachedPersonalized != null) {
          _personalizedPool = cachedPersonalized;
        }
        if (cachedNew != null) _newItems = cachedNew;
        if (cachedNews != null) _newsFeed = cachedNews;
        _recomputePersonalizedFeeds(
          updateCarousel: true,
          seasonalPool: cachedSeasonal ?? _seasonalBest,
          personalizedPool: _personalizedPool,
          top50: cachedTrending ?? cachedTop50,
          famous: cachedFamous,
          newItems: cachedNew,
        );
        if (hasCachedMedia) _loading = false;
      });
      unawaited(
        _forYouFeed.seedIfEmpty(
          engine: _engine,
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
    bool refreshPersonalizedCandidates = false,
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
      _recomputePersonalizedFeeds(
        updateCarousel: _carouselItems.isEmpty || forceRefresh,
        seasonalPool: seasonalBest.isNotEmpty ? seasonalBest : _seasonalBest,
        top50: top50.isNotEmpty ? top50 : _top50,
      );
      _loading = false;
      _error = loadError;
    });
    if (top50.isNotEmpty || seasonalBest.isNotEmpty) {
      _collectMetadataDiffs([...seasonalBest, ...top50]);
    }
    if (loadError != null) return;
    _dispatchMatchingNewsNotifications(
      _newsFeed,
      isInitialSeed: wasNewsEmpty,
    );

    final profile = _personalization.buildProfile(
      library: widget.library,
      history: _history,
    );
    final targetedQueries = _personalizationEnabled
        ? _personalization.buildTargetedQueries(
            profile,
            rotationOffset: _refreshCycle,
          )
        : const <PersonalizedQuery>[];

    // Wave 2 replaces the legacy Best SCORE_DESC slot with a real targeted
    // personalized AniList query when the user has a taste profile.
    final personalizedFuture = targetedQueries.isNotEmpty
        ? widget.metadata
            .fetchPersonalizedPool(
              query: targetedQueries.first,
              profileSignature: profile.signature,
              forceRefresh: forceRefresh,
            )
            .catchError((_) => _personalizedPool)
        : widget.metadata
            .fetchDailyRotated(
              sort: const ['SCORE_DESC'],
              perPage: 20,
              rotationOffset: _refreshCycle,
              forceRefresh: forceRefresh,
            )
            .catchError((_) => _personalizedPool);
    if (targetedQueries.isNotEmpty) {
      _lastPersonalizedFetchMs = DateTime.now().millisecondsSinceEpoch;
    }

    final wave2 = await Future.wait([
      widget.metadata
          .fetchDailyRotated(
            sort: const ['POPULARITY_DESC'],
            perPage: 20,
            rotationOffset: _refreshCycle,
            forceRefresh: forceRefresh,
          )
          .catchError((_) => _famous),
      personalizedFuture,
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
    if (targetedQueries.isNotEmpty) {
      _fetchedProfileSignature = profile.signature;
    }
    setState(() {
      _famous = wave2[0];
      _personalizedPool = wave2[1];
      _newItems = wave2[2];
      _recomputePersonalizedFeeds(updateCarousel: true);
    });
    _collectMetadataDiffs([..._famous, ..._personalizedPool, ..._newItems]);
    // Seed local candidate pool immediately and schedule cooldown-aware idle
    // discovery so startup stays 60fps and never opens eager sockets.
    final localCandidates = _mergedCandidatePool();
    if (localCandidates.isNotEmpty) {
      if (forceRefresh) {
        unawaited(
          _forYouFeed.refresh(
            engine: _engine,
            library: widget.library,
            localSeedPool: localCandidates,
            metadata: widget.metadata,
            fetchRemote: false,
          ),
        );
      } else {
        unawaited(
          _forYouFeed.seedIfEmpty(
            engine: _engine,
            library: widget.library,
            localSeedPool: localCandidates,
          ),
        );
      }
    }
    if (_personalizationEnabled && !(widget.prefs?.incognitoMode ?? false)) {
      if (localCandidates.isNotEmpty) {
        unawaited(
          _engine.upsertCandidatesFromMedia(
            localCandidates,
            library: widget.library,
            recompute: _engine.rankedShelves.isEmpty || forceRefresh,
          ),
        );
      }
      _idleCandidateRefreshTimer?.cancel();
      if (refreshPersonalizedCandidates) {
        unawaited(
          _engine.refreshCandidatesAndRank(
            library: widget.library,
            forceRefresh: true,
          ),
        );
      } else {
        _idleCandidateRefreshTimer = Timer(const Duration(seconds: 5), () {
          if (!mounted ||
              !_personalizationEnabled ||
              (widget.prefs?.incognitoMode ?? false)) {
            return;
          }
          unawaited(
            _engine.refreshCandidatesAndRank(
              library: widget.library,
              forceRefresh: false,
            ),
          );
        });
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
        _engine,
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
          onRefresh: () => _loadHomeData(
            forceRefresh: true,
            refreshPersonalizedCandidates: true,
          ),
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
                        personalization: _personalization,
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
                            engine: _engine,
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                            fetchRemote: true,
                          ),
                        ),
                        onLoadMoreUpper: () => unawaited(
                          _forYouFeed.loadMoreUpper(
                            engine: _engine,
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                          ),
                        ),
                        onLoadMoreLower: () => unawaited(
                          _forYouFeed.loadMoreLower(
                            engine: _engine,
                            library: widget.library,
                            localSeedPool: _mergedCandidatePool(),
                            metadata: widget.metadata,
                          ),
                        ),
                        onTapItem: (item) => unawaited(
                          _engine.recordDetailTap(
                            item,
                            enabled: _personalizationEnabled,
                            incognito: widget.prefs?.incognitoMode ?? false,
                            library: widget.library,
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
