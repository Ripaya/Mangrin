import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/models/media_item.dart';
import '../../data/models/media_update_event.dart';
import '../../data/models/news_item.dart';
import '../../data/models/promo_banner.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../../data/services/mahomi_service.dart';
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
  Timer? _searchDebounce;

  bool _loading = true;
  String? _error;

  List<MediaItem> _carouselItems = const [];
  List<PromoBanner> _promoBanners = const [];
  List<MediaItem> _top50 = const [];
  List<MediaItem> _famous = const [];
  List<MediaItem> _best = const [];
  List<MediaItem> _newItems = const [];
  List<NewsItem> _newsFeed = const [];
  int _refreshCycle = 0;
  final List<MediaUpdateEvent> _updateEvents = [];

  void _collectMetadataDiffs(List<MediaItem> fetchedItems) {
    if (widget.library.entries.isEmpty || fetchedItems.isEmpty) return;
    final byId = {for (final item in fetchedItems) item.id: item};
    var added = false;
    for (final entry in widget.library.entries) {
      final latest = byId[entry.media.id];
      if (latest == null) continue;
      final diffs = MediaUpdateEvent.diff(entry.media, latest);
      for (final d in diffs) {
        final exists = _updateEvents.any(
          (e) => e.mediaId == d.mediaId && e.message == d.message,
        );
        if (!exists) {
          _updateEvents.add(d);
          added = true;
        }
      }
    }
    if (added) {
      unawaited(_persistUpdateEvents());
    }
  }

  Future<void> _loadPersistedUpdateEvents() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(AppConstants.updateEventsStorageKey);
      if (raw == null || raw.isEmpty) return;
      final now = DateTime.now();
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(MediaUpdateEvent.fromJson)
          .where((e) => now.difference(e.detectedAt) <= const Duration(hours: 36))
          .toList();
      _updateEvents
        ..clear()
        ..addAll(list);
    } catch (_) {}
  }

  Future<void> _persistUpdateEvents() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final fresh = _updateEvents
          .where((e) => now.difference(e.detectedAt) <= const Duration(hours: 36))
          .map((e) => e.toJson())
          .toList();
      await sp.setString(
        AppConstants.updateEventsStorageKey,
        jsonEncode(fresh),
      );
    } catch (_) {}
  }

  bool _searching = false;
  List<MediaItem> _searchResults = const [];

  @override
  void initState() {
    super.initState();
    _searchController = widget.externalSearchController ??
        HeaderSearchController(
          filterOptions: const ['All', 'Manga', 'Manhwa', 'Webtoon', 'Novel'],
          sortOptions: const [
            'Default',
            'Trending',
            'Score',
            'Popular',
            'Newest'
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
    if (widget.externalSearchController == null) {
      _searchController.dispose();
    }
    super.dispose();
  }

  void _onSearchStateChanged() {
    if (!_searchController.isActive) {
      if (_searchResults.isNotEmpty || _searching) {
        setState(() {
          _searchResults = const [];
          _searching = false;
        });
      }
      return;
    }

    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 280),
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

  Future<void> _executeHomeSearch() async {
    if (!_searchController.isActive) return;
    setState(() => _searching = true);

    final query = _searchController.query.trim();
    final formatFilter = _formatFromFilter(_searchController.activeFilter);
    final selectedGenres = _searchController.selectedGenres.toList();
    final selectedTags = _searchController.selectedTags.toList();
    final sortOption = _searchController.activeSort;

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
        );
      } else {
        final sortList = switch (sortOption) {
          'Score' => const ['SCORE_DESC'],
          'Popular' => const ['POPULARITY_DESC'],
          'Newest' => const ['START_DATE_DESC', 'POPULARITY_DESC'],
          _ => const ['TRENDING_DESC', 'POPULARITY_DESC'],
        };
        results = await widget.metadata.fetchSorted(
          sort: sortList,
          formatFilter: formatFilter,
          perPage: 24,
        );
      }

      if (query.isNotEmpty && sortOption != null && sortOption != 'Default') {
        results = [...results];
        if (sortOption == 'Score') {
          results.sort(
            (a, b) => (b.averageScore ?? 0).compareTo(a.averageScore ?? 0),
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _searching = false;
      });
    } catch (_) {
      // Fallback gracefully to local cached pool when offline.
      final localPool = <String, MediaItem>{};
      for (final item in [..._top50, ..._famous, ..._best, ..._newItems]) {
        localPool[item.id] = item;
      }
      final fallback = localPool.values.where((item) {
        if (formatFilter != null && item.format != formatFilter) return false;
        if (query.isEmpty) return true;
        return item.title.toLowerCase().contains(query.toLowerCase());
      }).toList();
      if (!mounted) return;
      setState(() {
        _searchResults = fallback;
        _searching = false;
      });
    }
  }

  Future<void> _bootstrapAndLoad() async {
    await Future.wait([
      _loadPersistedUpdateEvents(),
      widget.metadata.loadDiskCache(),
      widget.newsRepository.loadDiskCache(),
      widget.metadata.loadGenresAndTags().then((_) {
        if (mounted) {
          _searchController.setAvailableGenresAndTags(
            genres: widget.metadata.genres,
            tags: widget.metadata.tags,
          );
        }
      }),
    ]);

    // Populate immediately from disk cache if available (zero flicker / offline ready).
    final cachedTrending = widget.metadata.getCachedTrending();
    final cachedTop50 = widget.metadata.getCachedSorted(
      sort: const ['TRENDING_DESC', 'SCORE_DESC'],
      perPage: 50,
    );
    final cachedFamous = widget.metadata.getCachedSorted(
      sort: const ['POPULARITY_DESC'],
      perPage: 12,
    );
    final cachedBest = widget.metadata.getCachedSorted(
      sort: const ['SCORE_DESC'],
      perPage: 12,
    );
    final cachedNew = widget.metadata.getCachedSorted(
      sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
      perPage: 12,
    );
    final cachedNews = widget.newsRepository.cachedItems;

    if (mounted &&
        (cachedTrending != null ||
            cachedTop50 != null ||
            cachedFamous != null)) {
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
        _loading = false;
      });
    }

    await _loadHomeData(forceRefresh: false);
  }

  Future<void> _loadHomeData({bool forceRefresh = false}) async {
    if (_carouselItems.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      // Gentle two-wave loading avoids AniList burst rate-limits while keeping data smooth.
      final wave1 = await Future.wait([
        widget.metadata.fetchTrending(forceRefresh: forceRefresh),
        widget.metadata.fetchSorted(
          sort: const ['TRENDING_DESC', 'SCORE_DESC'],
          perPage: 50,
          forceRefresh: forceRefresh,
        ),
        widget.newsRepository
            .fetchNews(forceRefresh: forceRefresh)
            .catchError((_) => _newsFeed),
      ]);

      if (!mounted) return;
      final trending = [...(wave1[0] as List<MediaItem>)];
      if (_carouselItems.isEmpty || forceRefresh) {
        trending.shuffle(math.Random());
      }

      setState(() {
        _carouselItems = trending.take(8).toList();
        _top50 = wave1[1] as List<MediaItem>;
        _newsFeed = wave1[2] as List<NewsItem>;
        _collectMetadataDiffs([...trending, ..._top50]);
        _loading = false;
      });

      if (forceRefresh) _refreshCycle++;
      final wave2 = await Future.wait([
        widget.metadata
            .fetchDailyRotated(
              sort: const ['POPULARITY_DESC'],
              perPage: 12,
              rotationOffset: _refreshCycle,
              forceRefresh: forceRefresh,
            )
            .catchError((_) => _famous),
        widget.metadata
            .fetchDailyRotated(
              sort: const ['SCORE_DESC'],
              perPage: 12,
              rotationOffset: _refreshCycle,
              forceRefresh: forceRefresh,
            )
            .catchError((_) => _best),
        widget.metadata
            .fetchDailyRotated(
              sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
              perPage: 12,
              rotationOffset: _refreshCycle,
              forceRefresh: forceRefresh,
            )
            .catchError((_) => _newItems),
      ]);

      final promos = await MahomiService.shared
          .fetchCustomBanners()
          .catchError((_) => const <PromoBanner>[]);

      if (!mounted) return;
      setState(() {
        _famous = wave2[0];
        _best = wave2[1];
        _newItems = wave2[2];
        if (promos.isNotEmpty) _promoBanners = promos;
        _collectMetadataDiffs([..._famous, ..._best, ..._newItems]);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_carouselItems.isEmpty) {
          _error = e.toString();
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        _searchController,
        widget.library,
        ?widget.prefs,
      ]),
      builder: (context, _) {
        final searchMode = _searchController.isActive;
        final layout = widget.prefs?.preferredLayout ?? ContentViewLayout.list;
        final gridColumns = widget.prefs?.gridColumns ?? 3;
        final enableNews = widget.prefs?.enableMalNews ?? true;
        final expireUpdates = widget.prefs?.autoExpireUpdates ?? true;

        return RefreshIndicator(
          color: colors.primary,
          onRefresh: () => _loadHomeData(forceRefresh: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                onSubmitSearch: (_) => _executeHomeSearch(),
              ),
              if (searchMode)
                if (_searching)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: CircularProgressIndicator(color: colors.primary),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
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
              else if (_loading && _carouselItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: colors.primary),
                  ),
                )
              else if (_error != null && _carouselItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 36,
                            color: colors.tertiary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.tertiary),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () => _loadHomeData(forceRefresh: true),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                            ),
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
                      promoBanners: _promoBanners,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: StoryUpdatesStrip(
                        bundles: StoryBundle.buildFrom(
                          stackEntries: widget.library.entries,
                          newsFeed: enableNews ? _newsFeed : const [],
                          updateEvents: _updateEvents,
                          expireUpdates: expireUpdates,
                        ),
                        hasStackContent: widget.library.entries.isNotEmpty,
                        prefs: widget.prefs,
                      ),
                    ),
                    const SizedBox(height: 22),
                    RankingsStrip(
                      top50: _top50,
                      library: widget.library,
                      prefs: widget.prefs,
                    ),
                    const SizedBox(height: 24),
                    ExpandableMediaSection(
                      title: 'Famous',
                      items: _famous,
                      library: widget.library,
                      layout: layout,
                      gridColumns: gridColumns,
                    ),
                    const SizedBox(height: 18),
                    ExpandableMediaSection(
                      title: 'Best',
                      items: _best,
                      library: widget.library,
                      layout: layout,
                      gridColumns: gridColumns,
                    ),
                    const SizedBox(height: 18),
                    ExpandableMediaSection(
                      title: 'New',
                      items: _newItems,
                      library: widget.library,
                      layout: layout,
                      gridColumns: gridColumns,
                    ),
                    const SizedBox(height: 112),
                  ]),
                ),
            ],
          ),
        );
      },
    );
  }
}
