import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_item.dart';
import '../../data/models/news_item.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../shell/widgets/mangrin_header.dart';
import 'widgets/expandable_media_section.dart';
import 'widgets/home_banner_carousel.dart';
import 'widgets/rankings_strip.dart';
import 'widgets/story_updates_strip.dart';
import 'widgets/story_viewer_screen.dart';

/// Home tab combining the inverted-curve header, recommendation carousel,
/// Instagram-style Stack story strip, Netflix-style Top 50 strip, and
/// expandable exposure lists (Famous, Best, New).
class HomeTabView extends StatefulWidget {
  const HomeTabView({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
    required this.onSearchTap,
    this.prefs,
  });

  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final VoidCallback onSearchTap;

  @override
  State<HomeTabView> createState() => _HomeTabViewState();
}

class _HomeTabViewState extends State<HomeTabView> {
  bool _loading = true;
  String? _error;

  List<MediaItem> _carouselItems = const [];
  List<MediaItem> _top50 = const [];
  List<MediaItem> _famous = const [];
  List<MediaItem> _best = const [];
  List<MediaItem> _newItems = const [];
  List<NewsItem> _newsFeed = const [];

  @override
  void initState() {
    super.initState();
    _loadHomeData();
  }

  Future<void> _loadHomeData({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        widget.metadata.fetchTrending(forceRefresh: forceRefresh),
        widget.metadata.fetchSorted(
          sort: const ['TRENDING_DESC', 'SCORE_DESC'],
          perPage: 50,
          forceRefresh: forceRefresh,
        ),
        widget.metadata.fetchSorted(
          sort: const ['POPULARITY_DESC'],
          perPage: 12,
          forceRefresh: forceRefresh,
        ),
        widget.metadata.fetchSorted(
          sort: const ['SCORE_DESC'],
          perPage: 12,
          forceRefresh: forceRefresh,
        ),
        widget.metadata.fetchSorted(
          sort: const ['START_DATE_DESC', 'POPULARITY_DESC'],
          perPage: 12,
          forceRefresh: forceRefresh,
        ),
        widget.newsRepository
            .fetchNews(forceRefresh: forceRefresh)
            .catchError((_) => <NewsItem>[]),
      ]);

      if (!mounted) return;

      final trending = [...(results[0] as List<MediaItem>)];
      trending.shuffle(math.Random());

      setState(() {
        _carouselItems = trending.take(8).toList();
        _top50 = results[1] as List<MediaItem>;
        _famous = results[2] as List<MediaItem>;
        _best = results[3] as List<MediaItem>;
        _newItems = results[4] as List<MediaItem>;
        _newsFeed = results[5] as List<NewsItem>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return RefreshIndicator(
      color: colors.primary,
      onRefresh: () => _loadHomeData(forceRefresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          MangrinSliverHeader(onSearchTap: widget.onSearchTap),
          if (_loading && _carouselItems.isEmpty)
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
                ),
                ListenableBuilder(
                  listenable: Listenable.merge([
                    widget.library,
                    ?widget.prefs,
                  ]),
                  builder: (context, _) {
                    final enableNews = widget.prefs?.enableMalNews ?? true;
                    final expireUpdates =
                        widget.prefs?.autoExpireUpdates ?? true;
                    final bundles = StoryBundle.buildFrom(
                      stackEntries: widget.library.entries,
                      newsFeed: enableNews ? _newsFeed : const [],
                      expireUpdates: expireUpdates,
                    );
                    return Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: StoryUpdatesStrip(
                        bundles: bundles,
                        hasStackContent: widget.library.entries.isNotEmpty,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 22),
                RankingsStrip(
                  top50: _top50,
                  library: widget.library,
                ),
                const SizedBox(height: 24),
                ExpandableMediaSection(
                  title: 'Famous',
                  items: _famous,
                  library: widget.library,
                ),
                const SizedBox(height: 18),
                ExpandableMediaSection(
                  title: 'Best',
                  items: _best,
                  library: widget.library,
                ),
                const SizedBox(height: 18),
                ExpandableMediaSection(
                  title: 'New',
                  items: _newItems,
                  library: widget.library,
                ),
                const SizedBox(height: 112),
              ]),
            ),
        ],
      ),
    );
  }
}
