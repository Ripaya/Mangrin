import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/services/history_service.dart';
import 'package:mangrin/data/services/personalization_service.dart';
import 'package:mangrin/data/services/request_engine.dart';
import 'package:mangrin/data/sources/anilist_source.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/features/home/home_tab_view.dart';
import 'package:mangrin/features/home/widgets/for_you_feed_section.dart';
import 'package:mangrin/features/home/widgets/home_banner_carousel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async =>
      const [];
}

Map<String, dynamic> _aniNode({
  required int id,
  required String title,
  required List<String> genres,
  List<String> tags = const [],
  String country = 'JP',
  int score = 80,
}) =>
    {
      'id': id,
      'title': {'english': title, 'romaji': title},
      'format': 'MANGA',
      'countryOfOrigin': country,
      'status': 'RELEASING',
      'averageScore': score,
      'genres': genres,
      'tags': [
        for (final t in tags) {'name': t},
      ],
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'Home places For You directly below squircle strip, replaces Best, queries AniList with user genres, and personalizes carousel + search',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final capturedVariables = <Map<String, dynamic>>[];
    final generalCatalog = [
      _aniNode(
        id: 1,
        title: 'Generic Action Hit',
        genres: ['Action'],
        score: 94,
      ),
      _aniNode(
        id: 2,
        title: 'Generic SciFi Epic',
        genres: ['Sci-Fi'],
        score: 92,
      ),
      _aniNode(
        id: 3,
        title: 'Quiet Romance Pick',
        genres: ['Romance', 'Slice of Life'],
        tags: ['Slow Burn'],
        country: 'KR',
        score: 80,
      ),
      _aniNode(
        id: 4,
        title: 'Already Read Romance',
        genres: ['Romance', 'Slice of Life'],
        country: 'KR',
        score: 89,
      ),
    ];
    final targetedCatalog = [
      _aniNode(
        id: 10,
        title: 'Targeted Romance Gem',
        genres: ['Romance', 'Slice of Life'],
        tags: ['Slow Burn'],
        country: 'KR',
        score: 84,
      ),
    ];
    final searchCatalog = [
      _aniNode(
        id: 20,
        title: 'Star Mecha',
        genres: ['Sci-Fi'],
        score: 90,
      ),
      _aniNode(
        id: 21,
        title: 'Star Romance',
        genres: ['Romance', 'Slice of Life'],
        country: 'KR',
        score: 81,
      ),
    ];

    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final query = body['query'] as String;
      if (query.contains('GenreCollection')) {
        return http.Response(
          jsonEncode({
            'data': {
              'GenreCollection': ['Action', 'Romance', 'Slice of Life', 'Sci-Fi'],
              'MediaTagCollection': [
                {'name': 'Slow Burn', 'isAdult': false},
              ],
            },
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }
      final vars = Map<String, dynamic>.from(
        body['variables'] as Map<String, dynamic>? ?? const {},
      );
      capturedVariables.add(vars);
      List<Map<String, dynamic>> media;
      if (vars['search'] != null) {
        media = searchCatalog;
      } else if (vars['genreIn'] != null) {
        media = targetedCatalog;
      } else {
        media = generalCatalog;
      }
      return http.Response(
        jsonEncode({
          'data': {
            'Page': {'media': media},
          },
        }),
        200,
        headers: const {'content-type': 'application/json'},
      );
    });

    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    final personalization = PersonalizationService();
    final history = HistoryService();
    await Future.wait([
      library.load(),
      prefs.load(),
      personalization.load(),
      history.load(),
    ]);

    await library.trackMedia(
      const MediaItem(
        id: 'anilist:4',
        source: 'anilist',
        title: 'Already Read Romance',
        format: MediaFormat.manhwa,
        publishingStatus: PublishingStatus.releasing,
        genres: ['Romance', 'Slice of Life'],
        tags: ['Slow Burn'],
        averageScore: 8.9,
      ),
      status: ReadingStatus.completed,
      chaptersRead: 95,
    );
    await library.upsertEntry(library.entryFor('anilist:4')!.copyWith(rating: 9.5));

    final metadata = MetadataRepository(
      primarySource: AniListSource(
        client: client,
        engine: RequestEngine(
          maxConcurrent: 3,
          minSpacing: Duration.zero,
          maxRetries: 0,
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: HomeTabView(
            library: library,
            prefs: prefs,
            metadata: metadata,
            newsRepository: NewsRepository(source: _EmptyNewsSource()),
            personalization: personalization,
            history: history,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 120));

    // Layout: Two-layer For You section sits directly below the squircle strip and replaces legacy Best/shelves.
    expect(find.text('For You'), findsOneWidget);
    expect(find.text('Best'), findsNothing);
    expect(find.byKey(const ValueKey('home_pers_shelves')), findsNothing);
    final storiesBottom =
        tester.getBottomLeft(find.byKey(const ValueKey('home_stories'))).dy;
    final forYouTop =
        tester.getTopLeft(find.byKey(const ValueKey('home_for_you_feed'))).dy;
    final rankingsTop =
        tester.getTopLeft(find.byKey(const ValueKey('home_rankings'))).dy;
    expect(forYouTop, greaterThanOrEqualTo(storiesBottom));
    expect(rankingsTop, greaterThan(forYouTop));

    // Verify a targeted AniList query used the user's real genres.
    final genreQueries =
        capturedVariables.where((v) => v['genreIn'] != null).toList();
    expect(genreQueries, isNotEmpty);
    expect(
      genreQueries.first['genreIn'],
      containsAll(['Romance', 'Slice of Life']),
    );

    // Verify upper layer prioritizes targeted + matching romance titles and omits tracked title.
    final forYouWidget = tester.widget<ForYouFeedSection>(
      find.byKey(const ValueKey('home_for_you_feed')),
    );
    expect(
      forYouWidget.upperItems.map((e) => e.id),
      isNot(contains('anilist:4')),
    );
    expect(
      forYouWidget.upperItems.map((e) => e.id).take(2).toSet(),
      {'anilist:10', 'anilist:3'},
    );
    expect(
      forYouWidget.lowerItems.map((e) => e.id),
      isNot(contains('anilist:4')),
    );

    // Verify banner carousel is also personalized and excludes tracked title.
    final carouselWidget = tester.widget<HomeBannerCarousel>(
      find.byKey(const ValueKey('home_carousel')),
    );
    expect(carouselWidget.items.map((e) => e.id), isNot(contains('anilist:4')));
    expect(
      carouselWidget.items.first.id,
      anyOf('anilist:10', 'anilist:3'),
    );

    // Verify Home search re-ranks ambiguous results toward user taste.
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'star');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final starRomanceDy = tester.getTopLeft(find.text('Star Romance')).dy;
    final starMechaDy = tester.getTopLeft(find.text('Star Mecha')).dy;
    expect(starRomanceDy, lessThan(starMechaDy));
    expect(tester.takeException(), isNull);
  });
}
