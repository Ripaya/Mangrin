import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/history_service.dart';
import 'package:mangrin/data/services/personalization_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _item({
  required String id,
  required String title,
  MediaFormat format = MediaFormat.manga,
  List<String> genres = const [],
  List<String> tags = const [],
  List<MediaStaffMember> staff = const [],
  double? averageScore = 8.0,
  String? bannerUrl,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: format,
    publishingStatus: PublishingStatus.releasing,
    genres: genres,
    tags: tags,
    staff: staff,
    averageScore: averageScore,
    bannerUrl: bannerUrl,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('cold-start profile is empty and falls back to quality ordering',
      () async {
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService();
    await service.load();

    final profile = service.buildProfile(library: library);
    expect(profile.isEmpty, isTrue);
    expect(service.buildTargetedQueries(profile), isEmpty);

    final low = _item(id: '1', title: 'Low', averageScore: 6.8, genres: ['Drama']);
    final high = _item(id: '2', title: 'High', averageScore: 9.2, genres: ['Action']);
    final recs = service.selectForYou(
      candidates: [low, high],
      library: library,
      limit: 2,
    );
    expect(recs.map((e) => e.id).toList(), ['2', '1']);
  });

  test('positive and negative library signals shape taste profile and tanh balances volume',
      () async {
    final now = DateTime(2026, 12, 27, 12);
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService(clock: () => now);
    await service.load();

    // Strong positive Romance/Slice of Life Manhwa with favorite author.
    await library.trackMedia(
      _item(
        id: 'fav1',
        title: 'Warm Days',
        format: MediaFormat.manhwa,
        genres: ['Romance', 'Slice of Life'],
        tags: ['Slow Burn', 'Found Family'],
        staff: [const MediaStaffMember(name: 'Hana Kim', role: 'Author')],
      ),
      status: ReadingStatus.completed,
      chaptersRead: 120,
    );
    final fav1 = library.entryFor('fav1')!;
    await library.upsertEntry(fav1.copyWith(rating: 9.5, rereads: 2));

    // Also several Action titles so we verify Romance isn't wiped out, and
    // verify secondary genres remain meaningfully weighted via tanh.
    for (var i = 0; i < 6; i++) {
      await library.trackMedia(
        _item(
          id: 'act$i',
          title: 'Action $i',
          genres: ['Action'],
          tags: ['Martial Arts'],
        ),
        status: ReadingStatus.reading,
        chaptersRead: 40,
      );
    }

    // Strongly negative dropped Horror title rated 2/10.
    await library.trackMedia(
      _item(
        id: 'drop1',
        title: 'Grim Night',
        genres: ['Horror'],
        tags: ['Gore'],
      ),
      status: ReadingStatus.dropped,
      chaptersRead: 2,
    );
    final drop1 = library.entryFor('drop1')!;
    await library.upsertEntry(drop1.copyWith(rating: 2.0));

    final profile = service.buildProfile(library: library);
    expect(profile.isEmpty, isFalse);
    expect(profile.genreAffinities['romance']!, greaterThan(0.7));
    expect(profile.genreAffinities['action']!, lessThanOrEqualTo(1.0));
    expect(profile.genreAffinities['horror']!, lessThan(-0.5));
    expect(profile.avoidedGenres, contains('Horror'));
    expect(profile.staffAffinities['hana kim']!, greaterThan(0.6));
    expect(profile.excludedIds, containsAll(['fav1', 'drop1']));

    // Higher-rated Horror series should still rank far below a matching Romance/SoL manhwa.
    final horrorHit = _item(
      id: 'c-horror',
      title: 'Famous Horror',
      genres: ['Horror'],
      tags: ['Gore'],
      averageScore: 9.4,
    );
    final matchHit = _item(
      id: 'c-match',
      title: 'New Romance Manhwa',
      format: MediaFormat.manhwa,
      genres: ['Romance', 'Slice of Life'],
      tags: ['Slow Burn'],
      staff: [const MediaStaffMember(name: 'Hana Kim', role: 'Author')],
      averageScore: 7.9,
    );
    final recs = service.selectForYou(
      candidates: [
        library.entryFor('fav1')!.media,
        library.entryFor('drop1')!.media,
        horrorHit,
        matchHit,
      ],
      library: library,
      limit: 5,
    );
    expect(recs.map((e) => e.id).toList(), ['c-match', 'c-horror']);
  });

  test('behavioral signals persist, decay, enforce cooldowns, incognito, and disabled',
      () async {
    var now = DateTime(2026, 12, 1, 10);
    final sp = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: sp);
    await library.load();
    final service = PersonalizationService(prefs: sp, clock: () => now);
    await service.load();

    final mystery = _item(
      id: 'm1',
      title: 'Midnight Clue',
      format: MediaFormat.novel,
      genres: ['Mystery', 'Psychological'],
      tags: ['Time Loop'],
      staff: [const MediaStaffMember(name: 'Sora Ito', role: 'Author')],
    );

    // Incognito and disabled must record nothing.
    await service.recordView(mystery, incognito: true);
    await service.recordRead(mystery, enabled: false);
    await service.recordSearch(
      query: 'mystery',
      genres: ['Mystery'],
      incognito: true,
    );
    expect(service.buildProfile(library: library).isEmpty, isTrue);

    // Real events record and persist across a fresh instance.
    await service.recordSearch(
      query: 'time loop',
      genres: ['Mystery'],
      tags: ['Time Loop'],
      formatFilter: MediaFormat.novel,
    );
    await service.recordRead(mystery);
    await service.recordCarouselTap(mystery);
    // Immediate repeat view should be ignored by cooldown.
    await service.recordView(mystery);
    await service.recordView(mystery);

    final reloaded = PersonalizationService(prefs: sp, clock: () => now);
    await reloaded.load();
    final freshProfile = reloaded.buildProfile(library: library);
    expect(freshProfile.topGenres, contains('Mystery'));
    expect(freshProfile.topTags, contains('Time Loop'));
    expect(freshProfile.topFormat, MediaFormat.novel);

    // Advance 60 days -> behavioral weights decay noticeably (2 half-lives = 25%).
    now = now.add(const Duration(days: 60));
    final decayedProfile = reloaded.buildProfile(library: library);
    expect(
      decayedProfile.genreAffinities['mystery']!,
      lessThan(freshProfile.genreAffinities['mystery']!),
    );

    await reloaded.clearAll();
    expect(reloaded.buildProfile(library: library).isEmpty, isTrue);
  });

  test('banner selection rotates on impression fatigue and prefers bannerUrl',
      () async {
    final now = DateTime(2026, 12, 27, 12);
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService(clock: () => now);
    await service.load();

    await library.trackMedia(
      _item(id: 'seed', title: 'Seed', genres: ['Fantasy']),
      status: ReadingStatus.completed,
      chaptersRead: 80,
    );

    final a = _item(
      id: 'a',
      title: 'Fantasy A',
      genres: ['Fantasy'],
      averageScore: 8.6,
      bannerUrl: 'https://example.com/a.jpg',
    );
    final b = _item(
      id: 'b',
      title: 'Fantasy B',
      genres: ['Fantasy'],
      averageScore: 8.5,
      bannerUrl: 'https://example.com/b.jpg',
    );

    final firstPick = service.selectBannerItems(
      candidates: [a, b],
      library: library,
      limit: 2,
    );
    expect(firstPick.first.id, 'a');

    // Simulate repeated resting impressions of 'a' without tapping.
    final sp = await SharedPreferences.getInstance();
    var latest = service;
    for (var i = 0; i < 4; i++) {
      latest = PersonalizationService(
        prefs: sp,
        clock: () => now.add(Duration(hours: 10 * i)),
      );
      await latest.load();
      await latest.recordCarouselImpression(a);
    }

    final rotatedPick = latest.selectBannerItems(
      candidates: [a, b],
      library: library,
      limit: 2,
    );
    expect(rotatedPick.first.id, 'b');
  });

  test('rankSearchResults keeps exact title first, personalizes broad/empty queries, and respects explicit sort',
      () async {
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService();
    await service.load();

    await library.trackMedia(
      _item(
        id: 'like',
        title: 'Love Story',
        format: MediaFormat.webtoon,
        genres: ['Romance', 'Comedy'],
        tags: ['School'],
      ),
      status: ReadingStatus.completed,
      chaptersRead: 90,
    );
    await library.trackMedia(
      _item(
        id: 'drop',
        title: 'Star Battle',
        genres: ['Sci-Fi', 'Mecha'],
      ),
      status: ReadingStatus.dropped,
      chaptersRead: 1,
    );

    final exactUnrelated = _item(
      id: 'exact',
      title: 'Star',
      genres: ['Sci-Fi'],
      averageScore: 7.0,
    );
    final broadSciFi = _item(
      id: 'broad-sci',
      title: 'Star Chronicles',
      genres: ['Sci-Fi', 'Mecha'],
      averageScore: 9.0,
    );
    final broadRomance = _item(
      id: 'broad-rom',
      title: 'Starlight Romance',
      format: MediaFormat.webtoon,
      genres: ['Romance', 'Comedy'],
      tags: ['School'],
      averageScore: 8.1,
    );

    final ranked = service.rankSearchResults(
      results: [broadSciFi, broadRomance, exactUnrelated],
      query: 'star',
      library: library,
    );
    expect(ranked.first.id, 'exact');
    expect(ranked[1].id, 'broad-rom');
    expect(ranked.last.id, 'broad-sci');

    // Empty query (filter-only) ranks purely by taste + quality.
    final filtered = service.rankSearchResults(
      results: [broadSciFi, broadRomance],
      query: '',
      library: library,
    );
    expect(filtered.first.id, 'broad-rom');

    // Explicit manual sort is left untouched.
    final explicitSorted = service.rankSearchResults(
      results: [broadSciFi, broadRomance],
      query: 'star',
      library: library,
      hasActiveSort: true,
    );
    expect(explicitSorted.map((e) => e.id).toList(), ['broad-sci', 'broad-rom']);

    // Disabled personalization leaves provider order untouched.
    final disabled = service.rankSearchResults(
      results: [broadSciFi, broadRomance],
      query: 'star',
      library: library,
      enabled: false,
    );
    expect(disabled.map((e) => e.id).toList(), ['broad-sci', 'broad-rom']);
  });

  test('buildTargetedQueries rotates from genre seed to tag seed on odd refresh',
      () async {
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService();
    await service.load();

    for (var i = 0; i < 3; i++) {
      await library.trackMedia(
        _item(
          id: 'w$i',
          title: 'Webtoon $i',
          format: MediaFormat.manhwa,
          genres: ['Fantasy', 'Adventure'],
          tags: ['Regression', 'System'],
        ),
        status: ReadingStatus.completed,
        chaptersRead: 100,
      );
    }

    final profile = service.buildProfile(library: library);
    final evenQuery = service.buildTargetedQueries(profile, rotationOffset: 0);
    expect(evenQuery, hasLength(1));
    expect(evenQuery.first.genres, containsAll(['Fantasy', 'Adventure']));
    expect(evenQuery.first.formatFilter, MediaFormat.manhwa);

    final oddQuery = service.buildTargetedQueries(profile, rotationOffset: 1);
    expect(oddQuery, hasLength(1));
    expect(oddQuery.first.tags, containsAll(['Regression', 'System']));
  });

  test('HistoryService contributes for un-tracked items and avoids double counting tracked items',
      () async {
    final library = LibraryRepository();
    final history = HistoryService();
    await Future.wait([library.load(), history.load()]);
    final service = PersonalizationService();
    await service.load();

    await history.recordRead(
      _item(id: 'h1', title: 'Hist', genres: ['Sports']),
      chapterNumber: 5,
    );
    final profile = service.buildProfile(library: library, history: history);
    expect(profile.genreAffinities['sports']!, greaterThan(0.15));

    // Tracking the same item shifts ownership to library state (even if dropped).
    await library.trackMedia(
      _item(id: 'h1', title: 'Hist', genres: ['Sports']),
      status: ReadingStatus.dropped,
      chaptersRead: 5,
    );
    final updated = service.buildProfile(library: library, history: history);
    expect(updated.genreAffinities['sports']!, lessThan(0.0));
  });

  test('personalizationEnabled persists and resets via deleteAllData', () async {
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    expect(prefs.personalizationEnabled, isTrue);
    await prefs.setPersonalizationEnabled(false);

    final reloaded = AppPreferencesRepository();
    await reloaded.load();
    expect(reloaded.personalizationEnabled, isFalse);

    await reloaded.deleteAllData(library);
    expect(reloaded.personalizationEnabled, isTrue);
  });

  test('genre-pair synergy favors learned combinations over mixed genres',
      () async {
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService();
    await service.load();

    // User loves Action+Fantasy AND Romance+Comedy (never Action+Romance).
    await library.trackMedia(
      _item(
        id: 'p1',
        title: 'Quest',
        genres: ['Action', 'Fantasy'],
      ),
      status: ReadingStatus.completed,
      chaptersRead: 90,
    );
    await library.trackMedia(
      _item(
        id: 'p2',
        title: 'RomCom',
        genres: ['Romance', 'Comedy'],
      ),
      status: ReadingStatus.completed,
      chaptersRead: 90,
    );

    final profile = service.buildProfile(library: library);
    expect(profile.pairAffinities['action+fantasy']!, greaterThan(0.5));
    expect(profile.pairAffinities['comedy+romance']!, greaterThan(0.5));
    expect(profile.pairAffinities['action+romance'], isNull);

    final matchedPair = _item(
      id: 'cand-pair',
      title: 'Action Fantasy Hit',
      genres: ['Action', 'Fantasy'],
      averageScore: 8.0,
    );
    final mixedPair = _item(
      id: 'cand-mix',
      title: 'Action Romance Mix',
      genres: ['Action', 'Romance'],
      averageScore: 8.0,
    );
    expect(
      service.affinityScore(matchedPair, profile),
      greaterThan(service.affinityScore(mixedPair, profile)),
    );
  });

  test('dismissItem suppresses and persists while boostItem restores and lifts',
      () async {
    final sp = await SharedPreferences.getInstance();
    final library = LibraryRepository(prefs: sp);
    await library.load();
    final service = PersonalizationService(prefs: sp);
    await service.load();

    final horror = _item(
      id: 'd1',
      title: 'Dark Maze',
      genres: ['Horror', 'Thriller'],
      tags: ['Survival'],
    );
    final similar = _item(
      id: 'd2',
      title: 'Bleak Corridor',
      genres: ['Horror', 'Thriller'],
      tags: ['Survival'],
    );

    await service.dismissItem(horror);
    expect(service.isDismissed('d1'), isTrue);

    final reloaded = PersonalizationService(prefs: sp);
    await reloaded.load();
    expect(reloaded.isDismissed('d1'), isTrue);
    final negProfile = reloaded.buildProfile(library: library);
    expect(negProfile.excludedIds, contains('d1'));
    expect(negProfile.genreAffinities['horror']!, lessThan(0.0));
    expect(
      reloaded.affinityScore(similar, negProfile),
      lessThan(0.0),
    );

    await reloaded.boostItem(horror);
    expect(reloaded.isDismissed('d1'), isFalse);
    final posProfile = reloaded.buildProfile(library: library);
    expect(posProfile.genreAffinities['horror']!, greaterThan(0.2));
    expect(posProfile.topTraits, isNotEmpty);
  });

  test('recent 14-day mood drift surfaces in recentTopGenres and targeted queries',
      () async {
    final now = DateTime(2026, 12, 27, 12);
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService(clock: () => now);
    await service.load();

    // Long-term Action favorite (older than 14 days).
    await library.trackMedia(
      _item(id: 'old-act', title: 'Old Action', genres: ['Action']),
      status: ReadingStatus.completed,
      chaptersRead: 100,
    );
    final oldEntry = library.entryFor('old-act')!;
    await library.replaceAllData(
      entries: [
        oldEntry.copyWith(
          updatedAt: now.subtract(const Duration(days: 60)),
          lastReadAt: now.subtract(const Duration(days: 60)),
        ),
      ],
      customCategories: const [],
    );

    // Recent Mystery binge inside 14-day window.
    await service.recordRead(
      _item(id: 'rec-mys', title: 'Recent Mystery', genres: ['Mystery']),
    );
    await service.recordSearch(query: 'mystery', genres: ['Mystery']);

    final profile = service.buildProfile(library: library);
    expect(profile.recentTopGenres, contains('Mystery'));
    final moodQuery = service.buildTargetedQueries(profile, rotationOffset: 2);
    expect(moodQuery, hasLength(1));
    expect(moodQuery.first.genres, contains('Mystery'));
  });

  test('ubiquity lift damping boosts distinctive genres over mainstream saturation',
      () async {
    final library = LibraryRepository();
    await library.load();
    final service = PersonalizationService();
    await service.load();

    await library.trackMedia(
      _item(id: 't1', title: 'Act', genres: ['Action']),
      status: ReadingStatus.completed,
      chaptersRead: 80,
    );
    await library.trackMedia(
      _item(id: 't2', title: 'Mys', genres: ['Mystery']),
      status: ReadingStatus.completed,
      chaptersRead: 80,
    );

    final profile = service.buildProfile(library: library);
    final corpus = [
      for (var i = 0; i < 8; i++)
        _item(id: 'act-$i', title: 'Action $i', genres: ['Action']),
      _item(id: 'mys-1', title: 'Mystery 1', genres: ['Mystery']),
    ];

    final recs = service.selectForYou(
      candidates: corpus,
      library: library,
      limit: 3,
    );
    expect(recs.first.id, 'mys-1');
    expect(profile.topTraits, isNotEmpty);
  });
}
