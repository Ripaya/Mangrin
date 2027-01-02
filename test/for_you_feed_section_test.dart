import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/banner_curator.dart';
import 'package:mangrin/features/home/for_you_feed_controller.dart';
import 'package:mangrin/features/home/widgets/for_you_feed_section.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _item(
  String id,
  String title, {
  PublishingStatus status = PublishingStatus.releasing,
  List<String> genres = const [],
  List<String> tags = const [],
  double? averageScore = 8.0,
  int? popularity = 25000,
  int? endYear,
  int? endMonth,
  String? bannerUrl = 'https://example.com/banner.jpg',
  String? coverUrl = 'https://example.com/cover.jpg',
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: MediaFormat.manga,
    publishingStatus: status,
    genres: genres,
    tags: tags,
    averageScore: averageScore,
    popularity: popularity,
    endYear: endYear,
    endMonth: endMonth,
    bannerUrl: bannerUrl,
    coverUrl: coverUrl,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ForYouFeedController picks random content with gentle stack-tag boost and pins slots', () async {
    final library = LibraryRepository();
    await library.load();
    await library.trackMedia(
      _item(
        'stack:1',
        'Tracked Fantasy',
        genres: const ['Fantasy', 'Adventure'],
        tags: const ['Magic', 'Dungeon'],
      ),
    );

    final pool = [
      for (var i = 0; i < 20; i++)
        _item(
          'tag:$i',
          'Shared Tag Title $i',
          genres: const ['Fantasy', 'Adventure'],
          tags: const ['Magic'],
        ),
      for (var i = 0; i < 20; i++)
        _item(
          'rand:$i',
          'Unrelated Title $i',
          genres: const ['Sports', 'Comedy'],
          tags: const ['School'],
        ),
    ];

    final ctrl = ForYouFeedController();
    await ctrl.load();
    await ctrl.seedIfEmpty(library: library, localSeedPool: pool);

    final initialUpper = ctrl.upperItems.map((e) => e.id).toList();
    final initialLower = ctrl.lowerItems.map((e) => e.id).toList();
    expect(initialUpper.length, ForYouFeedController.initialPerLayer);
    expect(initialLower.length, ForYouFeedController.initialPerLayer);
    // Tracked item must never show up in suggestions.
    expect(initialUpper, isNot(contains('stack:1')));
    expect(initialLower, isNot(contains('stack:1')));
    // No overlap between upper and lower rows.
    expect(initialUpper.toSet().intersection(initialLower.toSet()), isEmpty);

    // Calling seedIfEmpty again keeps slots pinned.
    await ctrl.seedIfEmpty(library: library, localSeedPool: pool);
    expect(ctrl.upperItems.map((e) => e.id).toList(), equals(initialUpper));

    // Across many seeds, shared-tag items appear somewhat more often while
    // unrelated random titles are still well represented.
    final stackTags = ForYouFeedController.extractStackTags(library);
    var sharedCount = 0;
    var randomCount = 0;
    for (var seed = 1; seed <= 40; seed++) {
      final pick = ForYouFeedController.pickWeightedRandom(
        candidates: pool,
        stackTags: stackTags,
        excludedIds: const {'stack:1'},
        excludedTitles: const {},
        limit: 10,
        seed: seed * 1337,
      );
      for (final m in pick) {
        if (m.id.startsWith('tag:')) {
          sharedCount++;
        } else {
          randomCount++;
        }
      }
    }
    expect(sharedCount, greaterThan(randomCount));
    expect(randomCount, greaterThan(50));

    // Explicit refresh produces a fresh snapshot.
    await ctrl.refresh(library: library, localSeedPool: pool);
    expect(ctrl.refreshSeed, 1);
  });

  test('BannerCurator only includes ongoing, recently finished popular+reputable, or big news', () {
    final now = DateTime(2027, 1, 2);

    final ongoing = _item(
      'ongoing:1',
      'Ongoing Hit',
      status: PublishingStatus.releasing,
      averageScore: 7.8,
      popularity: 20000,
    );
    final recentGood = _item(
      'finished:recent_good',
      'Recent Acclaimed',
      status: PublishingStatus.finished,
      averageScore: 8.6,
      popularity: 60000,
      endYear: 2026,
      endMonth: 8,
    );
    final oldFinished = _item(
      'finished:old',
      'Old Classic',
      status: PublishingStatus.finished,
      averageScore: 9.2,
      popularity: 200000,
      endYear: 2015,
      endMonth: 4,
    );
    final recentLowRep = _item(
      'finished:low_rep',
      'Recent Mediocre',
      status: PublishingStatus.finished,
      averageScore: 5.9,
      popularity: 40000,
      endYear: 2026,
      endMonth: 11,
    );
    final recentLowPop = _item(
      'finished:low_pop',
      'Recent Niche',
      status: PublishingStatus.finished,
      averageScore: 8.3,
      popularity: 2500,
      endYear: 2026,
      endMonth: 11,
    );
    final bigNewsOld = _item(
      'news:1',
      'Astral Blade',
      status: PublishingStatus.finished,
      averageScore: 7.0,
      popularity: 8000,
      endYear: 2019,
      endMonth: 2,
    );
    final news = [
      NewsItem(
        id: 'n1',
        title: 'Astral Blade Manga Gets Anime Adaptation Announcement',
        summary: 'A new TV anime adaptation of Astral Blade was announced.',
        url: 'https://myanimelist.net/news/1',
        category: 'News',
        sourceName: 'MAL',
        publishedAt: DateTime(2026, 12, 30),
      ),
    ];

    final picked = BannerCurator.selectBannerItems(
      candidates: [
        ongoing,
        recentGood,
        oldFinished,
        recentLowRep,
        recentLowPop,
        bigNewsOld,
      ],
      newsFeed: news,
      now: now,
    );
    final ids = picked.map((e) => e.id).toSet();

    expect(ids, contains('ongoing:1'));
    expect(ids, contains('finished:recent_good'));
    expect(ids, contains('news:1'));
    expect(ids, isNot(contains('finished:old')));
    expect(ids, isNot(contains('finished:low_rep')));
    expect(ids, isNot(contains('finished:low_pop')));
  });

  testWidgets('ForYouFeedSection renders title, refresh button, and both layers', (
    tester,
  ) async {
    final library = LibraryRepository();
    var refreshed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.dark(),
        home: Scaffold(
          body: ForYouFeedSection(
            title: 'For You',
            upperItems: [_item('u1', 'Upper One')],
            lowerItems: [_item('l1', 'Lower One')],
            layout: ContentViewLayout.cards,
            library: library,
            onRefresh: () => refreshed = true,
            onLoadMoreUpper: () {},
            onLoadMoreLower: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('for_you_section_title')), findsOneWidget);
    expect(find.text('Upper One'), findsOneWidget);
    expect(find.text('Lower One'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('for_you_refresh_btn')));
    expect(refreshed, isTrue);
  });
}
