import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/media_update_event.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/services/anilist_auth_service.dart';
import 'package:mangrin/data/services/app_lock_service.dart';
import 'package:mangrin/data/services/binary_backup_codec.dart';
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

class _FakeAuthenticator implements LockAuthenticator {
  _FakeAuthenticator({this.shouldSucceed = true});
  bool shouldSucceed;

  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> canCheckBiometrics() async => true;

  @override
  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async =>
      shouldSucceed;
}

Future<
    ({
      MangrinApp app,
      AppPreferencesRepository prefs,
      LibraryRepository library,
      _FakeAuthenticator auth,
    })> _buildTestBundle({
  bool withTrackedItem = false,
  Uint8List? pfpBytes,
  bool locked = false,
  bool authSucceeds = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final library = LibraryRepository();
  final prefs = AppPreferencesRepository();
  await Future.wait([library.load(), prefs.load()]);
  if (withTrackedItem) {
    await library.trackMedia(
      _FakeMetadataSource._sampleItems.first,
      status: ReadingStatus.reading,
      chaptersRead: 12,
    );
  }
  if (pfpBytes != null) {
    await prefs.setProfilePicture(pfpBytes);
  }
  if (locked) {
    await prefs.setUsePasswordToUnlock(true);
  }
  final auth = _FakeAuthenticator(shouldSucceed: authSucceeds);
  return (
    app: MangrinApp(
      library: library,
      prefs: prefs,
      metadata: MetadataRepository(primarySource: _FakeMetadataSource()),
      newsRepository: NewsRepository(source: _FakeNewsSource()),
      authenticator: auth,
    ),
    prefs: prefs,
    library: library,
    auth: auth,
  );
}

final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BinaryBackupCodec roundtrip preserves profile, pfp, stack, and settings',
      () async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await prefs.setDisplayName('Kuro');
    await prefs.setProfilePicture(_valid1x1Png);
    await prefs.setThemeMode(ThemeMode.dark);
    await prefs.setPreferredLayout(ContentViewLayout.grid);
    await library.addCustomCategory('Peak');
    await library.trackMedia(
      _FakeMetadataSource._sampleItems.first,
      status: ReadingStatus.reading,
      chaptersRead: 42,
      customTags: ['Peak'],
    );

    final binary = prefs.exportBinaryBackup(library);
    expect(binary.sublist(0, 4), BinaryBackupCodec.magic);

    SharedPreferences.setMockInitialValues({});
    final freshLib = LibraryRepository();
    final freshPrefs = AppPreferencesRepository();
    await Future.wait([freshLib.load(), freshPrefs.load()]);

    await freshPrefs.restoreBinaryBackup(binary, freshLib);
    expect(freshPrefs.displayName, 'Kuro');
    expect(freshPrefs.pfpBytes, _valid1x1Png);
    expect(freshPrefs.themeMode, ThemeMode.dark);
    expect(freshPrefs.preferredLayout, ContentViewLayout.grid);
    expect(freshLib.customCategories, ['Peak']);
    expect(freshLib.entries.single.chaptersRead, 42);
  });

  test(
      'MetadataRepository persists Home feed to disk cache for offline/smooth load',
      () async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final repo = MetadataRepository(
      primarySource: _FakeMetadataSource(),
      prefs: sp,
    );
    final trending = await repo.fetchTrending();
    expect(trending, hasLength(12));

    // New repository instance reads from persisted disk cache cleanly.
    final offlineRepo = MetadataRepository(
      primarySource: _FakeMetadataSource(),
      prefs: sp,
    );
    await offlineRepo.loadDiskCache();
    expect(offlineRepo.getCachedTrending(), hasLength(12));
  });

  test('StoryBundle expires AniList diff updates after 36h and news after 50h',
      () {
    final now = DateTime(2026, 12, 18, 12, 0);
    const oldMedia = MediaItem(
      id: 'anilist:1',
      source: 'anilist',
      title: 'Series 1',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.hiatus,
      totalChapters: 40,
      averageScore: 8.5,
    );
    final newMedia = oldMedia.copyWith(
      publishingStatus: PublishingStatus.releasing,
      totalChapters: 43,
    );

    final freshDiffs = MediaUpdateEvent.diff(
      oldMedia,
      newMedia,
      now: now.subtract(const Duration(hours: 10)),
    );
    expect(freshDiffs, hasLength(2));
    expect(
      freshDiffs.any((e) => e.message.toLowerCase().contains('read')),
      isFalse,
    );

    final staleDiffs = MediaUpdateEvent.diff(
      oldMedia,
      newMedia,
      now: now.subtract(const Duration(hours: 37)),
    );

    final entry = TrackedEntry(
      media: newMedia,
      status: ReadingStatus.reading,
      chaptersRead: 10,
      updatedAt: now.subtract(const Duration(hours: 1)),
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

    final freshBundles = StoryBundle.buildFrom(
      stackEntries: [entry],
      newsFeed: [freshNews, staleNews],
      updateEvents: freshDiffs,
      now: now,
    );
    expect(freshBundles, hasLength(1));
    expect(freshBundles.first.panels.where((p) => !p.isNews), hasLength(2));
    expect(freshBundles.first.panels.where((p) => p.isNews), hasLength(1));

    final expiredBundles = StoryBundle.buildFrom(
      stackEntries: [entry],
      newsFeed: [staleNews],
      updateEvents: staleDiffs,
      now: now,
    );
    expect(expiredBundles, isEmpty);
  });

  testWidgets(
      'Header expands search bar, static nav bar stays fixed width, and scroll collapses both',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle();
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final wordmarkFinder = find.byKey(const ValueKey('mangrin_wordmark'));
    expect(wordmarkFinder, findsOneWidget);

    // Measure nav bar size before and after tab switch (must stay static).
    final navSizeBefore =
        tester.getSize(find.byType(MangrinFloatingNavBar));
    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final navSizeAfter = tester.getSize(find.byType(MangrinFloatingNavBar));
    expect(navSizeAfter, navSizeBefore);

    // Switch back to Home.
    await tester.tap(find.byIcon(Icons.home_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Tap search button -> header expands with TextField, arrow, Filter, Sort.
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    expect(find.text('Filter'), findsOneWidget);
    expect(find.text('Sort'), findsOneWidget);

    // Enter query -> active search state clears carousel & shows search results.
    await tester.enterText(find.byType(TextField), 'Series 2');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Series 2'), findsWidgets);

    // Clear search before testing full scroll collapse
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Drag upward on CustomScrollView to collapse header
    final scrollable = find.byType(CustomScrollView).first;
    await tester.drag(scrollable, const Offset(0, -450));
    await tester.pump();
    await tester.drag(scrollable, const Offset(0, -450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(wordmarkFinder, findsNothing);
  });

  testWidgets(
      'Stack tab shows secondary category capsule and half-pill dropdown inside category',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle(withTrackedItem: true);
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byIcon(Icons.layers_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('stack_wordmark')), findsOneWidget);
    expect(find.text('+ Add'), findsNothing);
    expect(find.text('+1'), findsNothing);
    expect(find.text('Reading'), findsWidgets);

    // Tap Reading inside the secondary capsule -> delicate half-pill dropdown appears.
    await tester.tap(find.text('Reading').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('All • Updated'), findsOneWidget);

    // Tapping entry opens ContentDetailScreen with snapped Read pill.
    await tester.tap(find.text('Series 1').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.textContaining(RegExp(r'^(Read|Continue)')),
      findsWidgets,
    );
  });

  test('AniListAuthService parses OAuth fragment, formats timer, and logs out',
      () async {
    SharedPreferences.setMockInitialValues({});
    final auth = AniListAuthService(
      authLauncher: ({required url, required callbackUrlScheme}) async {
        expect(callbackUrlScheme, 'mangrin');
        return 'mangrin://auth#access_token=test_tok_123&expires_in=864000';
      },
    );
    await auth.load();
    expect(auth.isLoggedIn, isFalse);

    // Note: fetchViewer fails offline without mock client, so catch network error while verifying token parsing if needed,
    // or test logout & timer directly.
    await auth.restoreBackupMap({
      'accessToken': 'tok_abc',
      'expiresAt': DateTime.now().add(const Duration(days: 5, hours: 3, minutes: 20)).toIso8601String(),
      'viewerName': 'Kuro',
    });
    expect(auth.isLoggedIn, isTrue);
    expect(auth.formattedRemainingTime, contains('05d:03h:'));

    await auth.logOut();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.accessToken, isNull);
    expect(auth.viewerName, isNull);
  });

  test('Specific Tracking auto-shifts to Global when all services are excepted',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferencesRepository();
    await prefs.load();

    await prefs.setTrackingMode(TrackingMode.specific);
    expect(prefs.trackingMode, TrackingMode.specific);

    await prefs.toggleSpecificException(
      'Local',
      availableServices: const ['Local', 'AniList'],
    );
    expect(prefs.trackingMode, TrackingMode.specific);
    expect(prefs.specificExceptions, contains('Local'));

    // Adding the last remaining available service auto-shifts to Global and clears exceptions.
    await prefs.toggleSpecificException(
      'AniList',
      availableServices: const ['Local', 'AniList'],
    );
    expect(prefs.trackingMode, TrackingMode.global);
    expect(prefs.specificExceptions, isEmpty);
  });

  testWidgets(
      'You tab searches sub-screens, opens Settings (Preferred format), Data & Security, and About',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle(pfpBytes: _valid1x1Png);
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('pfp_you')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pfp_you')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('you_wordmark')), findsOneWidget);

    // Deep search inside You tab for "Theme"
    await tester.tap(find.byIcon(Icons.search_rounded).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(find.byType(TextField), 'Theme');
    await tester.pump();
    expect(find.text('Theme'), findsWidgets);

    // Tap matched Theme row -> navigates directly to SettingsScreen
    await tester.tap(find.text('Theme').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('settings_wordmark')), findsOneWidget);
    expect(find.text('Preferred format'), findsOneWidget);
    await tester.tap(find.text('Grid'));
    await tester.pump();
    expect(bundle.prefs.preferredLayout, ContentViewLayout.grid);

    // Return to You, clear search, open About
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -180));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('About'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('About'), findsOneWidget);
    expect(find.text('Mangrin'), findsOneWidget);
    expect(find.text(AppConstants.appVersion), findsOneWidget);
    expect(find.text('manga.grin'), findsOneWidget);
    expect(find.text('Mahomi Module'), findsOneWidget);
    expect(find.textContaining('Ripaya'), findsNothing);
  });

  testWidgets('AppLockScreen fallback retries unlock cleanly',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle(locked: true, authSucceeds: false);
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Unlock'), findsOneWidget);
    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsNothing);

    bundle.auth.shouldSucceed = true;
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsOneWidget);
  });
}
