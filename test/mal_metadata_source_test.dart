import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/sources/mal_metadata_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMetadataSource implements MetadataSource {
  _FakeMetadataSource({
    required this.sourceId,
    this.shouldFail = false,
    this.items = const [],
  });

  @override
  final String sourceId;
  final bool shouldFail;
  final List<MediaItem> items;

  @override
  bool get isConfigured => true;

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    if (shouldFail) throw Exception('$sourceId down');
    return items;
  }

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    if (shouldFail) throw Exception('$sourceId down');
    return items;
  }

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    if (shouldFail) throw Exception('$sourceId down');
    return items;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('parsePrefixSearchJson parses MAL search response and upscales covers',
      () {
    const raw = '''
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
              "image_url": "https://cdn.myanimelist.net/r/116x180/images/manga/3/249658.jpg?s=abc",
              "payload": {
                "media_type": "Manga",
                "score": "8.09",
                "status": "Finished"
              }
            },
            {
              "id": 121496,
              "type": "manga",
              "name": "Solo Leveling",
              "url": "https://myanimelist.net/manga/121496/Solo_Leveling",
              "image_url": "https://cdn.myanimelist.net/images/manga/3/222295.jpg",
              "payload": {
                "media_type": "Manhwa",
                "score": "8.65",
                "status": "Publishing"
              }
            }
          ]
        }
      ]
    }
    ''';

    final items = MalMetadataSource.parsePrefixSearchJson(raw);
    expect(items, hasLength(2));
    expect(items[0].id, 'mal:11');
    expect(items[0].idMal, 11);
    expect(items[0].source, 'mal');
    expect(items[0].title, 'Naruto');
    expect(items[0].coverUrl,
        'https://cdn.myanimelist.net/images/manga/3/249658.jpg');
    expect(items[0].averageScore, 8.09);
    expect(items[0].publishingStatus, PublishingStatus.finished);
    expect(items[1].format, MediaFormat.manhwa);
    expect(items[1].publishingStatus, PublishingStatus.releasing);
  });

  test('parseTopMangaHtml parses MAL mobile tile-unit cards', () {
    const html = '''
    <div class="tile-unit lazyload " data-bg="https://cdn.myanimelist.net/images/manga/1/157897.jpg">
      <span data-param='{&quot;id&quot;:&quot;2&quot;,&quot;series_status&quot;:&quot;1&quot;}'></span>
      <div class="information">
        <h2 class="title">Berserk</h2>
        <div class="misc">
          <span class="type di-ib mr4">Manga</span>
          <span class="score icon-score di-ib mr4 score-label score-9"><i class="fa-regular fa-star mr4"></i>9.46</span>
        </div>
      </div>
      <a href="https://myanimelist.net/manga/2/Berserk" class="thumb"></a>
    </div>
    ''';

    final items = MalMetadataSource.parseTopMangaHtml(html);
    expect(items, hasLength(1));
    expect(items.first.id, 'mal:2');
    expect(items.first.title, 'Berserk');
    expect(items.first.averageScore, 9.46);
    expect(items.first.publishingStatus, PublishingStatus.releasing);
    expect(items.first.coverUrl,
        'https://cdn.myanimelist.net/images/manga/1/157897.jpg');
  });

  test('MetadataRepository automatically falls back to MAL when AniList fails',
      () async {
    final malItem = const MediaItem(
      id: 'mal:2',
      source: 'mal',
      idMal: 2,
      title: 'Berserk',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      averageScore: 9.46,
    );
    final repo = MetadataRepository(
      primarySource: _FakeMetadataSource(sourceId: 'anilist', shouldFail: true),
      fallbackSource: _FakeMetadataSource(sourceId: 'mal', items: [malItem]),
    );

    final results = await repo.fetchTrending();
    expect(results, hasLength(1));
    expect(results.first.title, 'Berserk');
    expect(repo.lastUsedSourceId, 'mal');
    expect(repo.activeSourceLabel, 'MyAnimeList');
  });
}
