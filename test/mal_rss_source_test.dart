import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';

void main() {
  test('MalRssSource.parseRssXml parses MAL items and classifies manga news', () {
    const sampleXml = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
  <channel>
    <title>News - MyAnimeList</title>
    <item>
      <guid>https://myanimelist.net/news/75063822?_location=rss</guid>
      <title>Manga &#039;Hoshi Tabi Shounen&#039; Gets TV Anime in 2027</title>
      <description>Adaptation of Sakatsuki&amp;#039;s manga serialization.</description>
      <media:thumbnail>https://cdn.myanimelist.net/images/thumb.jpg</media:thumbnail>
      <pubDate>Thu, 17 Dec 2026 01:43:37 -0800</pubDate>
      <link>https://myanimelist.net/news/75063822?_location=rss</link>
    </item>
    <item>
      <guid>https://myanimelist.net/news/75054200?_location=rss</guid>
      <title>Rock Band Announces Tour</title>
      <description>Live tour dates announced for spring.</description>
      <pubDate>Sun, 13 Dec 2026 19:25:59 -0800</pubDate>
      <link>https://myanimelist.net/news/75054200?_location=rss</link>
    </item>
  </channel>
</rss>''';

    final items = MalRssSource.parseRssXml(sampleXml);
    expect(items, hasLength(2));

    expect(items[0].title, "Manga 'Hoshi Tabi Shounen' Gets TV Anime in 2027");
    expect(items[0].summary, "Adaptation of Sakatsuki's manga serialization.");
    expect(items[0].imageUrl, 'https://cdn.myanimelist.net/images/thumb.jpg');
    expect(items[0].category, 'Manga & Print');
    expect(items[0].publishedAt, isNotNull);

    expect(items[1].category, 'News');
    expect(items[1].imageUrl, isNull);
  });
}
