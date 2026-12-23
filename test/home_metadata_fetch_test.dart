import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/services/request_engine.dart';
import 'package:mangrin/data/sources/anilist_source.dart';
import 'package:mangrin/data/sources/mal_metadata_source.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/mangrin_custom_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/features/home/home_tab_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _media({
  required String id,
  required String title,
  MediaFormat format = MediaFormat.manga,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: format,
    publishingStatus: PublishingStatus.releasing,
    averageScore: 8.4,
  );
}

class _FakeMetadataSource implements MetadataSource {
  _FakeMetadataSource({
    required this.sourceId,
    this.items = const [],
    this.shouldFail = false,
  });

  @override
  final String sourceId;
  List<MediaItem> items;
  bool shouldFail;
  int fetchSortedCalls = 0;
  int searchCalls = 0;
  List<String>? lastSort;

  @override
  bool get isConfigured => true;

  void _check() {
    if (shouldFail) throw Exception('$sourceId offline');
  }

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    fetchSortedCalls++;
    lastSort = sort;
    _check();
    return items;
  }

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    _check();
    return items;
  }

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    searchCalls++;
    _check();
    return items;
  }
}

class _MutableNewsSource implements NewsSource {
  _MutableNewsSource({required this.items, this.shouldFail = false});

  List<NewsItem> items;
  bool shouldFail;
  int calls = 0;

  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async {
    calls++;
    if (shouldFail) throw Exception('offline');
    return items;
  }
}

class _CountingCustomSource extends MangrinCustomSource {
  _CountingCustomSource({this.onSearch})
    : super(baseUrl: 'https://example.invalid');

  final void Function()? onSearch;

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) {
    onSearch?.call();
    return super.search(
      query,
      formatFilter: formatFilter,
      page: page,
      perPage: perPage,
    );
  }
}

class _FakeNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async =>
      const [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'RequestEngine deduplicates concurrent in-flight work without hanging',
    () async {
      final engine = RequestEngine(
        maxConcurrent: 2,
        minSpacing: Duration.zero,
        maxRetries: 0,
      );
      final gate = Completer<int>();
      var calls = 0;

      Future<int> run() => engine.schedule<int>(
        dedupeKey: 'same-key',
        task: () {
          calls++;
          return gate.future;
        },
      );

      final first = run();
      final second = run();
      gate.complete(42);

      final values = await Future.wait([first, second])
          .timeout(const Duration(seconds: 2));
      expect(values, [42, 42]);
      expect(calls, 1);

      final third = await engine
          .schedule<int>(
            dedupeKey: 'same-key',
            task: () async {
              calls++;
              return 7;
            },
          )
          .timeout(const Duration(seconds: 2));
      expect(third, 7);
      expect(calls, 2);
    },
  );

  test(
    'MetadataRepository falls back to MAL when AniList returns empty',
    () async {
      final repo = MetadataRepository(
        primarySource: _FakeMetadataSource(sourceId: 'anilist'),
        fallbackSource: _FakeMetadataSource(
          sourceId: 'mal',
          items: [_media(id: 'mal:2', title: 'Berserk')],
        ),
      );

      final results = await repo.fetchTrending();
      expect(results.single.title, 'Berserk');
      expect(repo.lastUsedSourceId, 'mal');
      expect(repo.activeSourceLabel, 'MyAnimeList');
    },
  );

  test(
    'MetadataRepository returns empty when a source answers with zero items',
    () async {
      final repo = MetadataRepository(
        primarySource: _FakeMetadataSource(sourceId: 'anilist'),
        fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
      );

      expect(await repo.search('unmatched title'), isEmpty);
    },
  );

  test(
    'MetadataRepository skips MAL fallback for genre/tag searches',
    () async {
      final mal = _FakeMetadataSource(
        sourceId: 'mal',
        items: [_media(id: 'mal:2', title: 'Berserk')],
      );
      final repo = MetadataRepository(
        primarySource: AniListSource(
          client: MockClient((_) async => http.Response('unavailable', 503)),
          engine: RequestEngine(
            maxConcurrent: 2,
            minSpacing: Duration.zero,
            maxRetries: 0,
          ),
        ),
        fallbackSource: mal,
      );

      await expectLater(
        repo.search('', genres: const ['Action']),
        throwsA(isA<AniListException>()),
      );
      expect(mal.searchCalls, 0);
    },
  );

  test(
    'MetadataRepository forwards filtered search and sort to AniList',
    () async {
      Map<String, dynamic>? captured;
      final client = MockClient((request) async {
        captured = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'data': {
              'Page': {
                'media': [
                  {
                    'id': 105398,
                    'title': {
                      'english': 'Solo Leveling',
                      'romaji': 'Solo Leveling',
                    },
                    'format': 'MANGA',
                    'countryOfOrigin': 'KR',
                    'status': 'RELEASING',
                    'averageScore': 84,
                    'genres': ['Action'],
                  },
                ],
              },
            },
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      });
      final repo = MetadataRepository(
        primarySource: AniListSource(
          client: client,
          engine: RequestEngine(minSpacing: Duration.zero, maxRetries: 0),
        ),
        fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
      );

      final results = await repo.search(
        'solo',
        formatFilter: MediaFormat.manhwa,
        genres: const ['Action'],
        tags: const ['Isekai'],
        sort: const ['SCORE_DESC'],
      );

      expect(results, hasLength(1));
      expect(results.single.format, MediaFormat.manhwa);
      final variables = captured!['variables'] as Map<String, dynamic>;
      expect(variables['search'], 'solo');
      expect(variables['genreIn'], ['Action']);
      expect(variables['tagIn'], ['Isekai']);
      expect(variables['sort'], ['SCORE_DESC']);
      expect(variables['country'], 'KR');
    },
  );

  test('MalMetadataSource applies strict format filtering on search', () async {
    const body = '''
    {
      "categories": [
        {
          "type": "manga",
          "items": [
            {
              "id": 11,
              "type": "manga",
              "name": "Naruto",
              "url": "https://myanimelist.net/manga/11/Naruto",
              "image_url": "https://cdn.myanimelist.net/images/manga/3/249658.jpg",
              "payload": {"media_type": "Manga", "score": "8.09", "status": "Finished"}
            },
            {
              "id": 121496,
              "type": "manga",
              "name": "Solo Leveling",
              "url": "https://myanimelist.net/manga/121496/Solo_Leveling",
              "image_url": "https://cdn.myanimelist.net/images/manga/3/222295.jpg",
              "payload": {"media_type": "Manhwa", "score": "8.65", "status": "Publishing"}
            }
          ]
        }
      ]
    }
    ''';
    final source = MalMetadataSource(
      client: MockClient(
        (_) async => http.Response(
          body,
          200,
          headers: const {'content-type': 'application/json'},
        ),
      ),
      engine: RequestEngine(
        maxConcurrent: 2,
        minSpacing: Duration.zero,
        maxRetries: 0,
      ),
    );

    final manhwa = await source.search(
      'solo',
      formatFilter: MediaFormat.manhwa,
    );
    expect(manhwa.map((e) => e.title), ['Solo Leveling']);

    // Previously returned unfiltered items when no result matched the format.
    final webtoons = await source.search(
      'solo',
      formatFilter: MediaFormat.webtoon,
    );
    expect(webtoons, isEmpty);
  });

  testWidgets('Home shows load error and recovers after Retry', (
    WidgetTester tester,
  ) async {
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    final primary = _FakeMetadataSource(sourceId: 'anilist', shouldFail: true);
    final metadata = MetadataRepository(
      primarySource: primary,
      fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: HomeTabView(
            library: library,
            prefs: prefs,
            metadata: metadata,
            newsRepository: NewsRepository(source: _FakeNewsSource()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('anilist offline'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    primary
      ..shouldFail = false
      ..items = [_media(id: 'anilist:1', title: 'Recovered Series')];
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('anilist offline'), findsNothing);
    expect(find.text('Recovered Series'), findsWidgets);
  });

  test(
    'MalMetadataSource rejects newest sorting and comic filtering',
    () async {
      var calls = 0;
      final source = MalMetadataSource(
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
        engine: RequestEngine(
          maxConcurrent: 2,
          minSpacing: Duration.zero,
          maxRetries: 0,
        ),
      );

      await expectLater(
        source.fetchSorted(sort: const ['START_DATE_DESC', 'POPULARITY_DESC']),
        throwsA(isA<MalMetadataException>()),
      );
      await expectLater(
        source.fetchSorted(
          sort: const ['TRENDING_DESC'],
          formatFilter: MediaFormat.comic,
        ),
        throwsA(isA<MalMetadataException>()),
      );
      await expectLater(
        source.search('invincible', formatFilter: MediaFormat.comic),
        throwsA(isA<MalMetadataException>()),
      );
      expect(calls, 0);
    },
  );

  test('AniList bulk feeds use the lite query with tags', () async {
    Map<String, dynamic>? captured;
    final client = MockClient((request) async {
      captured = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'data': {
            'Page': {
              'media': [
                {
                  'id': 105398,
                  'title': {
                    'english': 'Solo Leveling',
                    'romaji': 'Solo Leveling',
                  },
                  'format': 'MANGA',
                  'countryOfOrigin': 'KR',
                  'status': 'FINISHED',
                  'averageScore': 86,
                  'genres': ['Action'],
                  'tags': [
                    {'name': 'Isekai'},
                    {'name': 'Full Color'},
                  ],
                },
              ],
            },
          },
        }),
        200,
        headers: const {'content-type': 'application/json'},
      );
    });
    final source = AniListSource(
      client: client,
      engine: RequestEngine(minSpacing: Duration.zero, maxRetries: 0),
    );

    final items = await source.fetchSorted(
      sort: const ['TRENDING_DESC', 'POPULARITY_DESC'],
    );
    expect(items, hasLength(1));
    expect(items.single.tags, ['Isekai', 'Full Color']);
    final query = captured!['query'] as String;
    expect(query, contains('DiscoverMangaLite'));
    expect(query, contains('tags {'));
    expect(query, isNot(contains('staff(')));
  });

  test(
    'daily rotation preserves last good pool when refresh returns empty',
    () async {
      final source = _FakeMetadataSource(
        sourceId: 'anilist',
        items: [
          _media(id: 'anilist:1', title: 'One'),
          _media(id: 'anilist:2', title: 'Two'),
        ],
      );
      final repo = MetadataRepository(
        primarySource: source,
        fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
      );

      final first = await repo.fetchDailyRotated(
        sort: const ['SCORE_DESC'],
        perPage: 10,
      );
      final firstIds = first.map((e) => e.id).toList();
      expect(firstIds.toSet(), {'anilist:1', 'anilist:2'});

      source.items = const [];
      final refreshed = await repo.fetchDailyRotated(
        sort: const ['SCORE_DESC'],
        perPage: 10,
        forceRefresh: true,
      );
      expect(refreshed.map((e) => e.id), firstIds);
    },
  );

  testWidgets('Home feed is not blocked by a slow genres/tags request', (
    WidgetTester tester,
  ) async {
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    final genreGate = Completer<http.Response>();
    final client = MockClient((request) async {
      final body = request.body;
      if (body.contains('GenreCollection')) {
        return genreGate.future;
      }
      return http.Response(
        jsonEncode({
          'data': {
            'Page': {
              'media': [
                {
                  'id': 1,
                  'title': {'english': 'Fast Feed Series'},
                  'format': 'MANGA',
                  'countryOfOrigin': 'JP',
                  'status': 'RELEASING',
                  'averageScore': 84,
                  'genres': ['Action'],
                  'tags': [
                    {'name': 'Isekai'},
                  ],
                },
              ],
            },
          },
        }),
        200,
        headers: const {'content-type': 'application/json'},
      );
    });
    final metadata = MetadataRepository(
      primarySource: AniListSource(
        client: client,
        engine: RequestEngine(
          maxConcurrent: 2,
          minSpacing: Duration.zero,
          maxRetries: 0,
        ),
      ),
      fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: HomeTabView(
            library: library,
            prefs: prefs,
            metadata: metadata,
            newsRepository: NewsRepository(source: _FakeNewsSource()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Fast Feed Series'), findsWidgets);

    genreGate.complete(
      http.Response(
        jsonEncode({
          'data': {
            'GenreCollection': ['Action'],
            'MediaTagCollection': [
              {'name': 'Isekai', 'isAdult': false},
            ],
          },
        }),
        200,
        headers: const {'content-type': 'application/json'},
      ),
    );
    await tester.pump();
  });

  testWidgets('Home search shows an explicit empty state', (
    WidgetTester tester,
  ) async {
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    final primary = _FakeMetadataSource(
      sourceId: 'anilist',
      items: [_media(id: 'anilist:1', title: 'First Series')],
    );
    final metadata = MetadataRepository(
      primarySource: primary,
      fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: HomeTabView(
            library: library,
            prefs: prefs,
            metadata: metadata,
            newsRepository: NewsRepository(source: _FakeNewsSource()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('First Series'), findsWidgets);

    primary.items = const [];
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'nothing matched');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(find.text('No matching titles'), findsOneWidget);
  });

  test(
    'NewsRepository refreshes stale cache and preserves it on failure',
    () async {
      final now = DateTime(2026, 12, 23, 12);
      final stale = NewsItem(
        id: 'old',
        title: 'Old cached story',
        summary: 'Cached summary',
        url: 'https://myanimelist.net/news/old',
        category: 'News',
        sourceName: 'MAL News',
        publishedAt: now.subtract(const Duration(hours: 3)),
      );
      final fresh = NewsItem(
        id: 'fresh',
        title: 'Fresh story',
        summary: 'Fresh summary',
        url: 'https://myanimelist.net/news/fresh',
        category: 'News',
        sourceName: 'MAL News',
        publishedAt: now,
      );

      SharedPreferences.setMockInitialValues({
        AppConstants.newsCacheStorageKey: jsonEncode([stale.toJson()]),
        AppConstants.newsCacheUpdatedAtKey: now
            .subtract(const Duration(hours: 2))
            .millisecondsSinceEpoch,
      });
      final sp = await SharedPreferences.getInstance();
      final source = _MutableNewsSource(items: [fresh]);
      final repo = NewsRepository(source: source, prefs: sp, clock: () => now);

      final refreshed = await repo.fetchNews();
      expect(source.calls, 1);
      expect(refreshed.map((e) => e.id), ['fresh']);

      // Fresh cache is served without another network call.
      final cached = await repo.fetchNews();
      expect(source.calls, 1);
      expect(cached.map((e) => e.id), ['fresh']);

      // Stale cache falls back to last good items when the network fails.
      SharedPreferences.setMockInitialValues({
        AppConstants.newsCacheStorageKey: jsonEncode([stale.toJson()]),
        AppConstants.newsCacheUpdatedAtKey: now
            .subtract(const Duration(hours: 2))
            .millisecondsSinceEpoch,
      });
      final sp2 = await SharedPreferences.getInstance();
      final failing = _MutableNewsSource(items: const [], shouldFail: true);
      final offlineRepo = NewsRepository(
        source: failing,
        prefs: sp2,
        clock: () => now,
      );
      final fallback = await offlineRepo.fetchNews();
      expect(failing.calls, 1);
      expect(fallback.map((e) => e.id), ['old']);
    },
  );

  test(
    'filtered search bypasses configured unfiltered custom source',
    () async {
      var customCalls = 0;
      final custom = _CountingCustomSource(onSearch: () => customCalls++);
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'data': {
              'Page': {
                'media': [
                  {
                    'id': 7,
                    'title': {'english': 'Filtered Result'},
                    'format': 'MANGA',
                    'countryOfOrigin': 'JP',
                    'status': 'RELEASING',
                    'genres': ['Action'],
                  },
                ],
              },
            },
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      });
      final repo = MetadataRepository(
        primarySource: AniListSource(
          client: client,
          engine: RequestEngine(minSpacing: Duration.zero, maxRetries: 0),
        ),
        customSource: custom,
        fallbackSource: _FakeMetadataSource(sourceId: 'mal', shouldFail: true),
      );
      final items = await repo.search('', genres: const ['Action']);
      expect(items.single.title, 'Filtered Result');
      expect(customCalls, 0);
    },
  );
}
