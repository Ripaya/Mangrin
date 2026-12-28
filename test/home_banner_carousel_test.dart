import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/services/app_lock_service.dart';
import 'package:mangrin/data/services/voting/nostr_vote_service.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:mangrin/features/content/content_detail_screen.dart';
import 'package:mangrin/features/content/stack_category_sheet.dart';
import 'package:mangrin/features/content/widgets/trailer_banner_player.dart';
import 'package:mangrin/features/home/widgets/home_banner_carousel.dart';
import 'package:mangrin/features/shell/widgets/mangrin_glass.dart';
import 'package:mangrin/features/shell/widgets/mangrin_motion.dart';
import 'package:mangrin/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

class _FakeMetadataSource implements MetadataSource {
  static final items = List.generate(8, (i) {
    final idx = i + 1;
    return MediaItem(
      id: 'anilist:$idx',
      source: 'anilist',
      title: 'Banner Series $idx',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      totalChapters: 50 + idx,
      averageScore: 8.5,
      synopsis:
          'A long enough synopsis for Banner Series $idx so that Show more appears on the carousel card for interaction testing.',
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
      items;

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      items;

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      items;
}

class _FakeNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async =>
      const [];
}

class _FakeAuth implements LockAuthenticator {
  @override
  Future<bool> isDeviceSupported() async => false;

  @override
  Future<bool> canCheckBiometrics() async => false;

  @override
  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async =>
      true;
}

void main() {
  setUp(() {
    NostrVoteService.setSharedForTesting(
      NostrVoteService(transport: const InertVoteRelayTransport()),
    );
  });

  tearDown(() {
    NostrVoteService.setSharedForTesting(null);
  });

  testWidgets(
      'HomeBannerCarousel keeps card state alive during drag and interactions',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await tester.pumpWidget(
      MangrinApp(
        library: library,
        prefs: prefs,
        metadata: MetadataRepository(primarySource: _FakeMetadataSource()),
        newsRepository: NewsRepository(source: _FakeNewsSource()),
        authenticator: _FakeAuth(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final carousel = find.byType(HomeBannerCarousel);
    expect(carousel, findsOneWidget);

    final trailerBefore = tester.state(
      find
          .descendant(
            of: carousel,
            matching: find.byType(TrailerBannerOverlay),
          )
          .first,
    );
    final pressBefore = tester.state(
      find
          .descendant(
            of: carousel,
            matching: find.byType(MangrinPressScale),
          )
          .first,
    );

    // Drag horizontally past the resting delta threshold and release.
    final center = tester.getCenter(carousel);
    final gesture = await tester.startGesture(center);
    await tester.pump();
    await gesture.moveBy(const Offset(-24, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();

    final trailerMidDrag = tester.state(
      find
          .descendant(
            of: carousel,
            matching: find.byType(TrailerBannerOverlay),
          )
          .first,
    );
    final pressMidDrag = tester.state(
      find
          .descendant(
            of: carousel,
            matching: find.byType(MangrinPressScale),
          )
          .first,
    );

    expect(identical(trailerBefore, trailerMidDrag), isTrue);
    expect(identical(pressBefore, pressMidDrag), isTrue);

    await gesture.moveBy(const Offset(-260, 0));
    await gesture.up();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);

    // Settle onto the active card and verify Show more enlarges the banner in
    // place over a blurred background (no popup Dialog), exposes Read and Save
    // in Stack, saves on tap, and opens ContentDetailScreen on body tap.
    final activeShowMore = find.descendant(
      of: carousel,
      matching: find.text('Show more'),
    );
    final showMoreTarget = activeShowMore.evaluate().firstWhere(
          (element) =>
              tester.getCenter(find.byWidget(element.widget)).dx > 0 &&
              tester.getCenter(find.byWidget(element.widget)).dx <
                  tester.view.physicalSize.width /
                      tester.view.devicePixelRatio,
        );
    await tester.tap(find.byWidget(showMoreTarget.widget));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('Save in Stack'), findsOneWidget);
    expect(find.text('Open Title'), findsNothing);
    expect(find.text('Collapse'), findsNothing);

    // Tapping Save in Stack saves instantly and morphs to In Stack.
    await tester.tap(find.byKey(const ValueKey('expanded_banner_save_stack')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('In Stack'), findsOneWidget);

    // Tapping the expanded banner body opens ContentDetailScreen.
    await tester.tap(find.byKey(const ValueKey('expanded_banner_body_tap')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.byType(ContentDetailScreen), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Re-open expanded banner and verify close button collapses cleanly.
    final activeShowMoreAgain = find.descendant(
      of: carousel,
      matching: find.text('Show more'),
    );
    final showMoreAgainTarget = activeShowMoreAgain.evaluate().firstWhere(
          (element) =>
              tester.getCenter(find.byWidget(element.widget)).dx > 0 &&
              tester.getCenter(find.byWidget(element.widget)).dx <
                  tester.view.physicalSize.width /
                      tester.view.devicePixelRatio,
        );
    await tester.tap(find.byWidget(showMoreAgainTarget.widget));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('Read'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('expanded_banner_close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('expanded_banner_read')), findsNothing);

    // Verify top-right edit/check button opens StackCategorySheet.
    final stackIcons = find.descendant(
      of: carousel,
      matching: find.byIcon(Icons.check_rounded),
    );
    final visibleStackBtn = stackIcons.evaluate().firstWhere(
          (element) =>
              tester.getCenter(find.byWidget(element.widget)).dx > 0 &&
              tester.getCenter(find.byWidget(element.widget)).dx <
                  tester.view.physicalSize.width /
                      tester.view.devicePixelRatio,
        );
    await tester.tap(find.byWidget(visibleStackBtn.widget));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(StackCategorySheet), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify long-press opens the frosted taste feedback sheet.
    await tester.longPress(find.byType(HomeBannerCarousel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('More like this'), findsOneWidget);
    expect(find.text('Not interested'), findsOneWidget);
    await tester.tap(find.text('Not interested'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify tapping the active card opens ContentDetailScreen.
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ContentDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MangrinPressScale ignores pointer up after unmount',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MangrinPressScale(
            child: SizedBox(width: 120, height: 80),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(const Offset(60, 40));
    await tester.pump();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox.shrink()),
      ),
    );
    await tester.pump();

    await gesture.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MangrinGlassSurface defaults to borderless and carousel handles tracking and large text cleanly',
      (tester) async {
    const surface = MangrinGlassSurface(child: SizedBox.shrink());
    expect(surface.rimWidth, 0.0);

    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 740),
          textScaler: TextScaler.linear(1.6),
        ),
        child: MangrinApp(
          library: library,
          prefs: prefs,
          metadata: MetadataRepository(primarySource: _FakeMetadataSource()),
          newsRepository: NewsRepository(source: _FakeNewsSource()),
          authenticator: _FakeAuth(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    final carousel = find.byType(HomeBannerCarousel);
    final beforeItems = tester.widget<HomeBannerCarousel>(carousel).items;
    final firstId = beforeItems.first.id;

    // Tracking the visible banner keeps it mounted so '+' morphs to checkmark.
    await library.trackMedia(
      beforeItems.first,
      status: ReadingStatus.reading,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final afterItems = tester.widget<HomeBannerCarousel>(carousel).items;
    expect(afterItems.first.id, firstId);
    expect(
      find.descendant(
        of: carousel,
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });
}
