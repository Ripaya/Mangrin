import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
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
          publishedAt: DateTime(2026, 12, 18),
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
  testWidgets(
      'Header & floating nav bar dynamically collapse/hide on scroll',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final wordmarkFinder = find.byKey(const ValueKey('mangrin_wordmark'));
    expect(wordmarkFinder, findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);

    // Verify "mang" is primary (#E00001) and "rin" contrasts light background (#000000).
    final richText = tester.widget<RichText>(
      find.descendant(of: wordmarkFinder, matching: find.byType(RichText)),
    );
    final rootSpan = richText.text as TextSpan;
    expect((rootSpan.children![0] as TextSpan).style?.color,
        MangrinColors.brandPrimary);
    expect((rootSpan.children![1] as TextSpan).style?.color,
        MangrinColors.brandDarkBackground);

    // Nav bar initially visible
    final navOpacityBefore = tester.widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byType(MangrinFloatingNavBar),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(navOpacityBefore.opacity, 1.0);

    // Scroll down to view lower contents -> header collapses and nav bar hides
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
      'Floating capsule nav bar shows only active tab label and switches smoothly',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Stack'), findsNothing);
    expect(find.text('You'), findsNothing);
    expect(find.byIcon(Icons.layers_rounded), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Home'), findsNothing);
    expect(find.text('Stack'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.person_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('You'), findsOneWidget);
    expect(find.text('Stack'), findsNothing);
  });

  testWidgets(
      'Home renders Story strip, Top 10 rankings, and expandable Famous/Best/New',
      (WidgetTester tester) async {
    await tester.pumpWidget(await _buildTestApp(withTrackedItem: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Scroll slightly to bring Top 10 into the 600px test viewport.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Top 10'), findsOneWidget);

    // Scroll further to reveal Famous, Best, New
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -650));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Famous'), findsOneWidget);
    expect(find.text('Best'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('New'), findsOneWidget);
  });
}
