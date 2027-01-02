import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/services/personalization_service.dart';
import 'package:mangrin/data/services/request_engine.dart';
import 'package:mangrin/data/services/trailer_service.dart';
import 'package:mangrin/data/sources/anilist_source.dart';
import 'package:mangrin/data/sources/mal_metadata_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _item({
  required String id,
  required String title,
  MediaFormat format = MediaFormat.manga,
  List<String> genres = const ['Action'],
  double? score = 8.5,
  String? bannerUrl,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: format,
    publishingStatus: PublishingStatus.releasing,
    genres: genres,
    averageScore: score,
    bannerUrl: bannerUrl ?? 'https://example.com/$id.jpg',
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Metadata accuracy fixes', () {
    test('MediaFormat.fromAniList keeps JP Full Color manga as Manga', () {
      expect(
        MediaFormat.fromAniList(
          format: 'MANGA',
          countryOfOrigin: 'JP',
          tags: const ['Full Color', 'Adventure'],
        ),
        MediaFormat.manga,
      );
      expect(
        MediaFormat.fromAniList(
          format: 'MANGA',
          countryOfOrigin: 'KR',
          tags: const ['Full Color'],
        ),
        MediaFormat.manhwa,
      );
      expect(
        MediaFormat.fromAniList(
          format: 'MANGA',
          countryOfOrigin: 'JP',
          tags: const ['Webtoon'],
        ),
        MediaFormat.webtoon,
      );
      expect(
        MediaFormat.fromAniList(
          format: 'MANGA',
          countryOfOrigin: 'CN',
        ),
        MediaFormat.webtoon,
      );
    });

    test('PublishingStatus maps CANCELLED and DISCONTINUED to finished', () {
      expect(PublishingStatus.fromKey('CANCELLED'), PublishingStatus.finished);
      expect(
        PublishingStatus.fromKey('DISCONTINUED'),
        PublishingStatus.finished,
      );
    });

    test(
      'MediaItem.fromAniListJson filters spoiler/adult tags, sorts by rank, and normalizes zero score/chapters',
      () {
        final item = MediaItem.fromAniListJson({
          'id': 42,
          'title': {'english': 'Test Series', 'romaji': 'Test Series'},
          'format': 'MANGA',
          'countryOfOrigin': 'JP',
          'status': 'CANCELLED',
          'chapters': 0,
          'averageScore': 0,
          'tags': [
            {'name': 'Low Rank', 'rank': 40},
            {'name': 'Secret Twist', 'rank': 95, 'isMediaSpoiler': true},
            {'name': 'General Spoiler', 'rank': 90, 'isGeneralSpoiler': true},
            {'name': 'Adult Only', 'rank': 99, 'isAdult': true},
            {'name': 'High Rank', 'rank': 88},
          ],
        });

        expect(item.publishingStatus, PublishingStatus.finished);
        expect(item.totalChapters, isNull);
        expect(item.averageScore, isNull);
        expect(item.tags, ['High Rank', 'Low Rank']);
      },
    );

    test(
      'TrailerService uses word boundaries so Ghost/Lost/Frost/Discovery are not rejected',
      () {
        String ytHtml(String videoTitle, String channel) {
          final payload = jsonEncode({
            'contents': {
              'videoRenderer': {
                'videoId': 'abc123DEF45',
                'title': {'simpleText': videoTitle},
                'ownerText': {
                  'runs': [
                    {'text': channel},
                  ],
                },
              },
            },
          });
          return '<html><script>var ytInitialData = $payload;</script></html>';
        }

        expect(
          TrailerService.parseYoutubeSearchHtml(
            ytHtml('Ghost Hunt Official Trailer', 'Viz Media'),
            'Ghost Hunt',
          )?.videoId,
          'abc123DEF45',
        );
        expect(
          TrailerService.parseYoutubeSearchHtml(
            ytHtml('Frost Kingdom Official Trailer', 'Kodansha'),
            'Frost Kingdom',
          )?.videoId,
          'abc123DEF45',
        );
        expect(
          TrailerService.parseYoutubeSearchHtml(
            ytHtml('Discovery Mode Official Trailer', 'Shueisha'),
            'Discovery Mode',
          )?.videoId,
          'abc123DEF45',
        );
        // Genuine noise still rejected.
        expect(
          TrailerService.parseYoutubeSearchHtml(
            ytHtml('Ghost Hunt Official Trailer Reaction', 'Viz Media'),
            'Ghost Hunt',
          ),
          isNull,
        );
        expect(
          TrailerService.parseYoutubeSearchHtml(
            ytHtml('Ghost Hunt OST Trailer', 'Viz Media'),
            'Ghost Hunt',
          ),
          isNull,
        );
      },
    );
  });

  group('AniList seasonal & MAL-ID fetch', () {
    test('currentSeasonWindow returns accurate 3-month + fallback bounds', () {
      final w = AniListSource.currentSeasonWindow(DateTime(2027, 1, 2));
      expect(w.label, 'Winter 2027');
      expect(w.key, '2027-winter');
      expect(w.startFuzzy, 20270100);
      expect(w.expandedStartFuzzy, 20261000);
      expect(w.endFuzzy, 20270332);

      final fall = AniListSource.currentSeasonWindow(DateTime(2026, 11, 15));
      expect(fall.label, 'Fall 2026');
      expect(fall.startFuzzy, 20261000);
      expect(fall.expandedStartFuzzy, 20260700);
      expect(fall.endFuzzy, 20261232);
    });

    test('fetchSeasonalBest widens early in a new season when strict is sparse', () async {
      final requests = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final vars = Map<String, dynamic>.from(body['variables'] as Map);
        requests.add(vars);
        final start = vars['startDateGreater'] as int;
        final items = start == 20270100
            ? [
                {
                  'id': 1001,
                  'title': {'english': 'Brand New Winter Hit'},
                  'format': 'MANGA',
                  'countryOfOrigin': 'JP',
                  'status': 'RELEASING',
                  'averageScore': 88,
                  'genres': ['Action'],
                },
              ]
            : List.generate(
                14,
                (i) => {
                  'id': 1001 + i,
                  'title': {'english': 'Recent Season Hit $i'},
                  'format': 'MANGA',
                  'countryOfOrigin': i.isEven ? 'JP' : 'KR',
                  'status': 'RELEASING',
                  'averageScore': 86 - (i % 5),
                  'genres': ['Fantasy'],
                },
              );
        return http.Response(
          jsonEncode({
            'data': {
              'Page': {'media': items},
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
      final results = await source.fetchSeasonalBest(
        now: DateTime(2027, 1, 2),
        perPage: 20,
      );

      expect(requests, hasLength(2));
      expect(requests[0]['startDateGreater'], 20270100);
      expect(requests[1]['startDateGreater'], 20261000);
      expect(results.first.id, 'anilist:1001');
      expect(results, hasLength(14));
    });

    test('refreshMedia resolves MAL ID via AniList and preserves existing id & rich fields', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['query'], contains('idMal:'));
        return http.Response(
          jsonEncode({
            'data': {
              'Media': {
                'id': 55555,
                'idMal': 1234,
                'title': {'english': 'Rich Title', 'romaji': 'Rich Title'},
                'format': 'MANGA',
                'countryOfOrigin': 'JP',
                'status': 'RELEASING',
                'averageScore': 89,
                'genres': ['Drama'],
                'chapters': 42,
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
        fallbackSource: MalMetadataSource(
          client: MockClient((_) async => http.Response('', 500)),
        ),
      );

      const existing = MediaItem(
        id: 'mal:1234',
        source: 'mal',
        idMal: 1234,
        title: 'Old Title',
        format: MediaFormat.manga,
        publishingStatus: PublishingStatus.unknown,
        bannerUrl: 'https://example.com/keep-banner.jpg',
        staff: [MediaStaffMember(name: 'Author A', role: 'Story')],
      );

      final refreshed = await repo.refreshMedia(existing);
      expect(refreshed, isNotNull);
      expect(refreshed!.id, 'mal:1234');
      expect(refreshed.source, 'mal');
      expect(refreshed.title, 'Rich Title');
      expect(refreshed.totalChapters, 42);
      expect(refreshed.averageScore, 8.9);
      expect(refreshed.publishingStatus, PublishingStatus.releasing);
      expect(refreshed.bannerUrl, 'https://example.com/keep-banner.jpg');
      expect(refreshed.staff.single.name, 'Author A');
    });
  });

  group('Non-repetitive seasonal banner selection', () {
    test('prefers current season and avoids repeating recently shown banners even with personalization off', () async {
      final now = DateTime.utc(2027, 1, 2, 12);
      final library = LibraryRepository();
      await library.load();
      final sp = await SharedPreferences.getInstance();
      final pers = PersonalizationService(prefs: sp, clock: () => now);
      await pers.load();

      final seasonal = [
        for (var i = 1; i <= 6; i++)
          _item(
            id: 's$i',
            title: 'Season $i',
            genres: [i.isEven ? 'Fantasy' : 'Drama'],
            format: i.isEven ? MediaFormat.manhwa : MediaFormat.manga,
            score: 8.8 - (i * 0.05),
          ),
      ];
      final olderClassic = [
        _item(id: 'c1', title: 'Classic 1', score: 9.6),
        _item(id: 'c2', title: 'Classic 2', score: 9.5),
      ];
      final all = [...olderClassic, ...seasonal];
      final seasonIds = {for (final e in seasonal) e.id};

      final first = pers.selectBannerItems(
        candidates: all,
        library: library,
        enabled: false,
        limit: 3,
        seasonalIds: seasonIds,
      );
      expect(first.map((e) => e.id).every(seasonIds.contains), isTrue);

      // Record impressions for the first batch (personalization OFF still tracks rotation).
      for (final item in first) {
        await pers.recordCarouselImpression(item, enabled: false);
      }

      final second = pers.selectBannerItems(
        candidates: all,
        library: library,
        enabled: false,
        limit: 3,
        seasonalIds: seasonIds,
      );
      expect(
        second.map((e) => e.id).toSet().intersection(first.map((e) => e.id).toSet()),
        isEmpty,
      );
      expect(second.map((e) => e.id).every(seasonIds.contains), isTrue);
    });
  });
}
