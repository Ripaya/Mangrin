import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/features/home/widgets/story_viewer_screen.dart';

void main() {
  const chainsawMan = MediaItem(
    id: 'anilist:105778',
    title: 'Chainsaw Man',
    subtitle: 'Chenso Man',
    synonyms: ['CSM'],
    format: MediaFormat.manga,
    publishingStatus: PublishingStatus.releasing,
    source: 'anilist',
    idMal: 116778,
  );

  test('matches real Chainsaw Man news headline', () {
    final news = NewsItem(
      id: '1',
      title: "'Chainsaw Man' Manga Announces Part 2 Update",
      summary: 'New chapter info revealed.',
      url: 'https://myanimelist.net/news/12345',
      category: 'News',
      sourceName: 'MAL',
      publishedAt: DateTime.now(),
    );
    expect(StoryBundle.matchesNewsItem(chainsawMan, news), isTrue);
  });

  test('rejects Jujutsu Kaisen news that only mentions Chainsaw Man in summary',
      () {
    final jjkNews = NewsItem(
      id: '2',
      title: "'Jujutsu Kaisen' Reveals Final Volume Cover Art",
      summary:
          'MAPPA, known for Chainsaw Man, previously adapted the series.',
      url: 'https://myanimelist.net/news/67890',
      category: 'News',
      sourceName: 'MAL',
      publishedAt: DateTime.now(),
    );
    expect(StoryBundle.matchesNewsItem(chainsawMan, jjkNews), isFalse);
  });

  test('matches news via exact MAL ID in URL', () {
    final news = NewsItem(
      id: '3',
      title: 'Upcoming Release Announcement',
      summary: 'Details inside.',
      url: 'https://myanimelist.net/manga/116778/Chainsaw_Man',
      category: 'News',
      sourceName: 'MAL',
      publishedAt: DateTime.now(),
    );
    expect(StoryBundle.matchesNewsItem(chainsawMan, news), isTrue);
  });

  test('ignores short acronym synonym CSM and loose word-bag matches', () {
    final unrelated = NewsItem(
      id: '4',
      title: 'New CSM Conference for Shonen Manga',
      summary: 'Industry event with many chainsaw references.',
      url: 'https://myanimelist.net/news/99999',
      category: 'News',
      sourceName: 'MAL',
      publishedAt: DateTime.now(),
    );
    expect(StoryBundle.matchesNewsItem(chainsawMan, unrelated), isFalse);
  });
}
