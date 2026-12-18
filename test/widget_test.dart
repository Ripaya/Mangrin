import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:mangrin/features/home/widgets/story_viewer_screen.dart';
import 'package:mangrin/features/shell/widgets/mangrin_floating_nav_bar.dart';
import 'package:mangrin/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMetadataSource implements MetadataSource {
  static final List<MediaItem> _sampleItems = List.generate(12, (i) {
    final idx = i + 1;
    return MediaItem(
      id: 'anilist:$idx',
      source: 'anilist',
      title: 'Series $idx',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      totalChapters: 50 + idx,
      averageScore: 8.5,
      synopsis:
          'An extended editorial synopsis for Series $idx that is long enough to trigger the show more popup dialog when tapped on the carousel.',
    );
  });

  @override
  String get sourceId => 'fake';

  @override
  bool get isConfigured => true;

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      _sampleItems;

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      _sampleItems;

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      _sampleItems
          .where((e) => e.title.toLowerCase().contains(query.toLowerCase()))
          .toList();
}

class _FakeNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async => [
        NewsItem(
          id: 'news-1',
          title: 'Series 1 Announces Special Chapter',
          summary: 'A brand new special chapter is releasing this week.',
          url: 'https://myanimelist.net/news/1',
          category: 'Manga & Print',
          sourceName: 'MAL News',
          publishedAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      ];
}

Future<MangrinApp> _buildTestApp({bool withTrackedItem = false}) async {
  SharedPreferences.setMockInitialValues({});
  final library = LibraryRepository();
  await library.load();
  if (withTrackedItem) {
    await library.trackMedia(
      _FakeMetadataSource._sampleItems.first,
      status: ReadingStatus.reading,
      chaptersRead: 12,
    );
  }
  return MangrinApp(
    library: library,
    metadata: MetadataRepository(primarySource: _FakeMetadataSource()),
    newsRepository: NewsRepository(source: _FakeNewsSource()),
  );
}

void main() {
  test('StoryBundle expires updates after 36h and news after 50h', () {
    final now = DateTime(2026, 12, 18, 12, 0);
    const media = MediaItem(
      id: 'anilist:1',
      source: 'anilist',
      title: 'Series 1',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      averageScore: 8.5,
    );

    final freshEntry = TrackedEntry(
      media: media,
      status: ReadingStatus.reading,
      chaptersRead: 10,
      updatedAt: now.subtract(const Duration(hours: 10)),
    );
    final staleEntry = TrackedEntry(
      media: media,
      status: ReadingStatus.reading,
      chaptersRead: 10,
      updatedAt: now.subtract(const Duration(hours: 37)),
    );
    final freshNews = NewsItem(
      id: 'n1',
      title: 'Series 1 Chapter',
      summary: 'Update',
      url: 'https://myanimelist.net/news/1',
      category: 'Manga & Print',
      sourceName: 'MAL News',
      publishedAt: now.subtract(const Duration(hours: 49)),
    );
    final staleNews = NewsItem(
      id: 'n2',
      title: 'Series 1 Old',
      summary: 'Old',
      url: 'https://myanimelist.net/news/2',
      category: 'Manga & Print',
      sourceName: 'MAL News',
      publishedAt: now.subtract(const Duration(hours: 51)),
    );

    // Fresh entry + fresh news -> both included
    final freshBundles = StoryBundle.buildFrom(
      stackEntries: [freshEntry],
      newsFeed: [freshNews, staleNews],
      now: now,
    );
    expect(freshBundles, hasLength(1));
    expect(freshBundles.first.panels.where((p) => p.isNews), hasLength(1));

    // Stale entry (>36h) + stale news (>50h) -> omitted completely
    final expiredBundles = StoryBundle.buildFrom(
      stackEntries: [staleEntry],
      newsFeed: [staleNews],
      now: now,
    );
    expect(expiredBundles, isEmpty);
  });

  testWidgets(
      'Header & floating nav bar dynamically collapse/hide on scroll',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final wordmarkFinder = find.byKey(const ValueKey('mangrin_wordmark'));
    expect(wordmarkFinder, findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);

    final richText = tester.widget<RichText>(
      find.descendant(of: wordmarkFinder, matching: find.byType(RichText)),
    );
    final rootSpan = richText.text as TextSpan;
    expect((rootSpan.children![0] as TextSpan).style?.color,
        MangrinColors.brandPrimary);
    expect((rootSpan.children![1] as TextSpan).style?.color,
        MangrinColors.brandDarkBackground);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -480));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(wordmarkFinder, findsNothing);
    final navOpacityAfter = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byType(MangrinFloatingNavBar),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(navOpacityAfter.opacity, 0.0);
  });

  testWidgets(
      'Home shows Updates & News empty prompt, Top 10, Famous, Best, New, and Stack tab works',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Scroll to Updates & News + Top 10
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Updates & News'), findsOneWidget);
    expect(find.text('You have nothing in your stack'), findsOneWidget);
    expect(find.text('Top 10'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -650));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Famous'), findsOneWidget);
    expect(find.text('Best'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('New'), findsOneWidget);

    // Scroll back slightly to reveal the floating nav bar, then switch to Stack tab
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 220));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Stack'), findsOneWidget);
    expect(find.text('Your Stack is empty'), findsOneWidget);
  });

  testWidgets('Stack tab displays tracked item and increments chapter via +1',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp(withTrackedItem: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Series 1'), findsOneWidget);
    expect(find.text('Ch. 12 / 51'), findsOneWidget);

    await tester.tap(find.text('+1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Ch. 13 / 51'), findsOneWidget);
  });
}
