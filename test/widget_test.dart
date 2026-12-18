import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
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

// 1x1 transparent PNG bytes
final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  test('BinaryBackupCodec roundtrip preserves profile, pfp, stack, and settings',
      () async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await prefs.setDisplayName('Kuro');
    await prefs.setProfilePicture(_valid1x1Png);
    await prefs.setThemeMode(ThemeMode.dark);
    await library.addCustomCategory('Peak');
    await library.trackMedia(
      _FakeMetadataSource._sampleItems.first,
      status: ReadingStatus.reading,
      chaptersRead: 42,
      customTags: ['Peak'],
    );

    final binary = prefs.exportBinaryBackup(library);
    expect(binary.sublist(0, 4), BinaryBackupCodec.magic);

    // Restore into clean repositories
    SharedPreferences.setMockInitialValues({});
    final freshLib = LibraryRepository();
    final freshPrefs = AppPreferencesRepository();
    await Future.wait([freshLib.load(), freshPrefs.load()]);

    await freshPrefs.restoreBinaryBackup(binary, freshLib);
    expect(freshPrefs.displayName, 'Kuro');
    expect(freshPrefs.pfpBytes, _valid1x1Png);
    expect(freshPrefs.themeMode, ThemeMode.dark);
    expect(freshLib.customCategories, ['Peak']);
    expect(freshLib.entries.single.chaptersRead, 42);
  });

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

    final freshBundles = StoryBundle.buildFrom(
      stackEntries: [freshEntry],
      newsFeed: [freshNews, staleNews],
      now: now,
    );
    expect(freshBundles, hasLength(1));
    expect(freshBundles.first.panels.where((p) => p.isNews), hasLength(1));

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
    final bundle = await _buildTestBundle();
    await tester.pumpWidget(bundle.app);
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
      'You tab replaces nav bar icon with PFP, opens Settings and Data & Security',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle(pfpBytes: _valid1x1Png);
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // When PFP is set and You is inactive, nav bar shows PFP instead of person icon.
    expect(find.byKey(const ValueKey('pfp_you')), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pfp_you')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('you_wordmark')), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Data & Security'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);

    // Open Settings and change theme to Dark
    await tester.tap(find.text('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('settings_wordmark')), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(bundle.prefs.themeMode, ThemeMode.dark);

    // Navigate back to You and open Data & Security
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -160));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Data & Security'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('data_security_wordmark')), findsOneWidget);
    expect(find.text('Backup Data'), findsOneWidget);
    expect(find.text('Restore Data'), findsOneWidget);
    expect(find.text('Use password to Unlock'), findsOneWidget);
    expect(find.text('Use biometrics to Unlock'), findsOneWidget);
  });

  testWidgets('AppLockScreen fallback retries unlock cleanly',
      (WidgetTester tester) async {
    final bundle = await _buildTestBundle(locked: true, authSucceeds: false);
    await tester.pumpWidget(bundle.app);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Auth failed initially -> stays on AppLockScreen fallback
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsNothing);

    // Now allow auth to succeed and tap Unlock retry
    bundle.auth.shouldSucceed = true;
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsOneWidget);
  });
}
