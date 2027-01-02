import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/services/news_identity_verifier.dart';
import 'package:mangrin/features/home/widgets/story_viewer_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _media({
  required String id,
  required String title,
  int? idMal,
  String? siteUrl,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    idMal: idMal,
    siteUrl: siteUrl,
    format: MediaFormat.manga,
    publishingStatus: PublishingStatus.releasing,
  );
}

NewsItem _news({
  required String id,
  required String title,
  required String url,
  String summary = '',
  DateTime? publishedAt,
}) {
  return NewsItem(
    id: id,
    title: title,
    summary: summary,
    url: url,
    category: 'News',
    sourceName: 'MAL News',
    publishedAt: publishedAt ?? DateTime.now(),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('double-checks MAL manga ID via AniList ID and caches lookups', () async {
    var calls = 0;
    final verifier = NewsIdentityVerifier(
      resolveAniListIdForMalId: (malId) async {
        calls++;
        if (malId == 100) return 42;
        if (malId == 999) return 777;
        return null;
      },
    );

    final media = _media(id: 'anilist:42', title: 'Moonblade');
    final matchingNews = _news(
      id: 'n1',
      title: 'Moonblade Gets Movie',
      url: 'https://myanimelist.net/news/1',
      summary: 'See https://myanimelist.net/manga/100 for details.',
    );
    final wrongNews = _news(
      id: 'n2',
      title: 'Moonblade Spinoff Announced',
      url: 'https://myanimelist.net/news/2',
      summary: 'See https://myanimelist.net/manga/999 for details.',
    );

    expect(await verifier.verifyMatch(media, matchingNews), isTrue);
    expect(await verifier.verifyMatch(media, wrongNews), isFalse);
    expect(calls, 2);

    // Second call uses persistent/memory cache.
    expect(await verifier.verifyMatch(media, matchingNews), isTrue);
    expect(calls, 2);
  });

  test('StoryBundle rejects conflicting MAL/AniList IDs even when headline matches', () {
    final now = DateTime(2027, 1, 2, 12);
    final media = _media(
      id: 'anilist:42',
      title: 'Moonblade',
      idMal: 100,
    );
    final conflictMal = _news(
      id: 'n1',
      title: 'Moonblade Announces Side Story',
      url: 'https://myanimelist.net/news/10',
      summary: 'https://myanimelist.net/manga/555',
      publishedAt: now.subtract(const Duration(hours: 2)),
    );
    final conflictAni = _news(
      id: 'n2',
      title: 'Moonblade Final Arc',
      url: 'https://myanimelist.net/news/11',
      summary: 'https://anilist.co/manga/999',
      publishedAt: now.subtract(const Duration(hours: 3)),
    );
    final exactAni = _news(
      id: 'n3',
      title: 'Big Announcement',
      url: 'https://myanimelist.net/news/12',
      summary: 'https://anilist.co/manga/42',
      publishedAt: now.subtract(const Duration(hours: 1)),
    );

    expect(StoryBundle.matchesNewsItem(media, conflictMal), isFalse);
    expect(StoryBundle.matchesNewsItem(media, conflictAni), isFalse);
    expect(StoryBundle.matchesNewsItem(media, exactAni), isTrue);

    final bundles = StoryBundle.buildFrom(
      stackEntries: [
        TrackedEntry(
          media: media,
          status: ReadingStatus.reading,
          chaptersRead: 5,
          updatedAt: now,
        ),
      ],
      newsFeed: [conflictMal, conflictAni, exactAni],
      now: now,
    );
    expect(bundles, hasLength(1));
    expect(bundles.first.panels, hasLength(1));
    expect(bundles.first.panels.first.news?.id, 'n3');
  });
}
