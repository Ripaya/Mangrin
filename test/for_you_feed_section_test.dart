import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/personalization/for_you_feed_controller.dart';
import 'package:mangrin/core/personalization/on_device_personalization_engine.dart';
import 'package:mangrin/core/personalization/personalization_math.dart';
import 'package:mangrin/core/personalization/personalization_rulebook.dart';
import 'package:mangrin/core/personalization/personalization_store_models.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/services/anilist_auth_service.dart';
import 'package:mangrin/features/content/media_collection_view.dart';
import 'package:mangrin/features/home/widgets/expandable_media_section.dart';
import 'package:mangrin/features/home/widgets/for_you_feed_section.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePagingMetadata extends MetadataRepository {
  int byGenresCalls = 0;
  int sortedCalls = 0;

  @override
  Future<List<MediaItem>> fetchByGenres({
    required List<String> genres,
    List<String> sort = const ['POPULARITY_DESC', 'SCORE_DESC'],
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
    bool forceRefresh = false,
  }) async {
    byGenresCalls++;
    return [
      for (var i = 0; i < 8; i++)
        MediaItem(
          id: 'anilist:p${page}_${genres.join('_')}_$i',
          source: 'anilist',
          title: 'Paged ${genres.firstOrNull ?? 'Pick'} $page-$i',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
          genres: genres.isEmpty ? const ['Drama'] : genres,
          averageScore: 8.2,
        ),
    ];
  }

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    int page = 1,
    int perPage = 24,
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    sortedCalls++;
    return [
      for (var i = 0; i < 8; i++)
        MediaItem(
          id: 'anilist:s${page}_$i',
          source: 'anilist',
          title: 'Sorted Pick $page-$i',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
          genres: const ['Adventure'],
          averageScore: 8.4,
        ),
    ];
  }
}

MediaItem _item(
  String id,
  String title, {
  List<String> genres = const ['Action'],
  double score = 8.0,
}) =>
    MediaItem(
      id: id,
      source: 'anilist',
      title: title,
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      genres: genres,
      averageScore: score,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('resolveForYouSectionTitle prefers tracking service, then custom name, then For You', () async {
    final sp = await SharedPreferences.getInstance();
    final prefs = AppPreferencesRepository(prefs: sp);
    final auth = AniListAuthService(prefs: sp);
    await Future.wait([prefs.load(), auth.load()]);

    expect(resolveForYouSectionTitle(prefs: prefs, anilistAuth: auth), 'For You');

    await prefs.setDisplayName('Kuro');
    expect(resolveForYouSectionTitle(prefs: prefs, anilistAuth: auth), 'For Kuro');

    await auth.restoreBackupMap({
      'accessToken': 'tok_123',
      'expiresAt': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
      'viewerName': 'AniKuro',
    });
    expect(resolveForYouSectionTitle(prefs: prefs, anilistAuth: auth), 'For AniKuro');

    await auth.logOut();
    await prefs.setDisplayName('Reader');
    expect(resolveForYouSectionTitle(prefs: prefs, anilistAuth: auth), 'For You');
  });

  test('computeTwoLayerRecommendations keeps upper favorable, lower neutral untried, avoids disliked, and omits reasons', () {
    final nowMs = DateTime(2026, 12, 29).millisecondsSinceEpoch;
    final state = UserModelState.initial().copyWith(
      shortTermTagsJson: jsonEncode({'romance': 2.2, 'horror': -1.4}),
      longTermTagsJson: jsonEncode({'romance': 3.5, 'slice of life': 2.0, 'horror': -1.8}),
      totalEvents: 12,
    );

    final candidates = [
      CandidateItem.fromMediaItem(_item('anilist:1', 'Sweet Romance', genres: ['Romance', 'Slice of Life'], score: 8.6), source: 'anilist_edges', fetchedAtMs: nowMs),
      CandidateItem.fromMediaItem(_item('mal:1', 'Sweet Romance', genres: ['Romance', 'Slice of Life'], score: 8.6), source: 'jikan_mal', fetchedAtMs: nowMs),
      CandidateItem.fromMediaItem(_item('anilist:2', 'Quiet Library Mystery', genres: ['Mystery'], score: 8.5), source: 'anilist_edges', fetchedAtMs: nowMs),
      CandidateItem.fromMediaItem(_item('anilist:3', 'Track & Field Days', genres: ['Sports'], score: 8.2), source: 'anilist_edges', fetchedAtMs: nowMs),
      CandidateItem.fromMediaItem(_item('anilist:4', 'Bloody Manor', genres: ['Horror'], score: 9.0), source: 'anilist_edges', fetchedAtMs: nowMs),
      CandidateItem.fromMediaItem(_item('anilist:5', 'Warm Cafe Romance', genres: ['Romance'], score: 8.0), source: 'anilist_edges', fetchedAtMs: nowMs),
    ];

    final out = computeTwoLayerRecommendations(
      TwoLayerRecommendationInput(
        rulebook: PersonalizationRulebook.defaults,
        candidates: candidates,
        libraryRecords: const [],
        modelState: state,
        nowMs: nowMs,
        upperLimit: 2,
        lowerLimit: 2,
      ),
    );

    // Upper favors Romance and deduplicates cross-source duplicate titles.
    expect(out.upper.map((e) => e.titleId).toSet(), {'anilist:1', 'anilist:5'});
    expect(out.upper.every((e) => e.reason.isEmpty), isTrue);

    // Lower picks neutral untried genres (Mystery, Sports) and strictly avoids disliked Horror.
    final lowerIds = out.lower.map((e) => e.titleId).toSet();
    expect(lowerIds, containsAll(['anilist:2', 'anilist:3']));
    expect(lowerIds, isNot(contains('anilist:4')));
    expect(lowerIds.intersection(out.upper.map((e) => e.titleId).toSet()), isEmpty);
    expect(out.lower.every((e) => e.reason.isEmpty), isTrue);
  });

  test('ForYouFeedController persists locked slots until refresh and paginates tail endlessly', () async {
    final sp = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: sp);
    final engine = OnDevicePersonalizationEngine(prefs: sp);
    await Future.wait([library.load(), engine.load()]);
    await library.trackMedia(
      _item('anilist:seed', 'Seed Romance', genres: ['Romance']),
      status: ReadingStatus.completed,
      chaptersRead: 40,
    );

    final pool = [
      for (var i = 1; i <= 10; i++)
        _item('anilist:r$i', 'Romance $i', genres: ['Romance'], score: 8.0 + (i % 3) * 0.2),
      for (var i = 1; i <= 10; i++)
        _item('anilist:m$i', 'Mystery $i', genres: ['Mystery'], score: 8.1),
    ];

    final controller = ForYouFeedController(prefs: sp);
    await controller.load();
    await controller.seedIfEmpty(
      engine: engine,
      library: library,
      localSeedPool: pool,
      useIsolate: false,
    );

    final initialUpperIds = controller.upperItems.map((e) => e.id).toList();
    final initialLowerIds = controller.lowerItems.map((e) => e.id).toList();
    expect(initialUpperIds, isNotEmpty);
    expect(initialLowerIds, isNotEmpty);

    // Reload from disk -> exact slot order stays locked.
    final reloaded = ForYouFeedController(prefs: sp);
    await reloaded.load();
    await reloaded.seedIfEmpty(
      engine: engine,
      library: library,
      localSeedPool: [...pool, _item('anilist:new', 'New Arrival', genres: ['Romance'], score: 9.9)],
      useIsolate: false,
    );
    expect(reloaded.upperItems.map((e) => e.id).toList(), initialUpperIds);
    expect(reloaded.lowerItems.map((e) => e.id).toList(), initialLowerIds);

    // Pagination appends strictly to the tail without moving saved items.
    final pagingMeta = _FakePagingMetadata();
    await reloaded.loadMoreUpper(
      engine: engine,
      library: library,
      localSeedPool: pool,
      metadata: pagingMeta,
      useIsolate: false,
    );
    expect(
      reloaded.upperItems.take(initialUpperIds.length).map((e) => e.id).toList(),
      initialUpperIds,
    );
    expect(reloaded.upperItems.length, greaterThan(initialUpperIds.length));
    expect(pagingMeta.byGenresCalls, greaterThanOrEqualTo(1));

    await reloaded.loadMoreLower(
      engine: engine,
      library: library,
      localSeedPool: pool,
      metadata: pagingMeta,
      useIsolate: false,
    );
    expect(
      reloaded.lowerItems.take(initialLowerIds.length).map((e) => e.id).toList(),
      initialLowerIds,
    );
    expect(reloaded.lowerItems.length, greaterThan(initialLowerIds.length));

    // Refresh replaces snapshot with a new refresh seed.
    final beforeSeed = reloaded.refreshSeed;
    await reloaded.refresh(
      engine: engine,
      library: library,
      localSeedPool: pool,
      useIsolate: false,
    );
    expect(reloaded.refreshSeed, beforeSeed + 1);
  });

  testWidgets('ForYouFeedSection renders two horizontal layers matching Settings layout with no reasons', (tester) async {
    final library = LibraryRepository();
    var refreshed = 0;

    final upper = [for (var i = 1; i <= 5; i++) _item('anilist:u$i', 'Upper $i')];
    final lower = [for (var i = 1; i <= 5; i++) _item('anilist:l$i', 'Lower $i', genres: ['Sports'])];

    for (final layout in ContentViewLayout.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: ForYouFeedSection(
              title: 'For AniKuro',
              upperItems: upper,
              lowerItems: lower,
              layout: layout,
              library: library,
              onRefresh: () => refreshed++,
              onLoadMoreUpper: () {},
              onLoadMoreLower: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('For AniKuro'), findsOneWidget);
      expect(find.byKey(const ValueKey('for_you_upper_list')), findsOneWidget);
      expect(find.byKey(const ValueKey('for_you_lower_list')), findsOneWidget);
      expect(find.textContaining('Because you'), findsNothing);
      expect(find.textContaining('Matches your'), findsNothing);

      final upperBox = tester.getSize(find.byKey(const ValueKey('for_you_upper_list')));
      expect(upperBox.height, HorizontalMediaCard.heightFor(layout));
    }

    await tester.tap(find.byKey(const ValueKey('for_you_refresh_btn')));
    await tester.pump();
    expect(refreshed, 1);
  });

  testWidgets('ExpandableMediaSection compact mode shows fewer items initially without shrinking cards', (tester) async {
    final library = LibraryRepository();
    final items = [for (var i = 1; i <= 10; i++) _item('anilist:$i', 'Title $i')];

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpandableMediaSection(
              title: 'Famous',
              items: items,
              library: library,
              layout: ContentViewLayout.list,
              compact: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Title 3'), findsOneWidget);
    expect(find.text('Title 4'), findsNothing);
    expect(find.text('Show more'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpandableMediaSection(
              title: 'New',
              items: items,
              library: library,
              layout: ContentViewLayout.grid,
              gridColumns: 3,
              compact: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Title 3'), findsOneWidget);
    expect(find.text('Title 4'), findsNothing);
    expect(find.text('Show more'), findsOneWidget);
  });
}
