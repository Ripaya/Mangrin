import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/services/app_lock_service.dart';
import 'package:mangrin/data/services/history_service.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:mangrin/features/home/widgets/rankings_screen.dart';
import 'package:mangrin/features/you/data_security_screen.dart';
import 'package:mangrin/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubMetadataSource implements MetadataSource {
  static const items = [
    MediaItem(
      id: 'anilist:101',
      source: 'anilist',
      title: 'Stub Series 1',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      totalChapters: 24,
      averageScore: 8.8,
    ),
  ];

  @override
  String get sourceId => 'stub';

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

class _StubNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async =>
      const [];
}

class _StubAuth implements LockAuthenticator {
  @override
  Future<bool> isDeviceSupported() async => true;

  @override
  Future<bool> canCheckBiometrics() async => true;

  @override
  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async =>
      true;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await HistoryService.shared.load();
  });

  testWidgets('DataSecurityScreen organizes controls into Data, Security, and Permissions sections',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: DataSecurityScreen(
          prefs: prefs,
          library: library,
          authenticator: _StubAuth(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Data'), findsOneWidget);
    expect(find.text('Backup Data'), findsOneWidget);
    expect(find.text('Restore Data'), findsOneWidget);
    expect(find.text('Delete All Data'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Permissions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RankingsScreen omits header back button to match subscreens',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: RankingsScreen(
          top50: _StubMetadataSource.items,
          library: library,
          prefs: prefs,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Root shell Back returns non-Home tabs to Home and double-back exits on Home',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    final prefs = AppPreferencesRepository();
    await Future.wait([library.load(), prefs.load()]);

    var systemPopCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') {
        systemPopCalls += 1;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      MangrinApp(
        library: library,
        prefs: prefs,
        metadata: MetadataRepository(primarySource: _StubMetadataSource()),
        newsRepository: NewsRepository(source: _StubNewsSource()),
        authenticator: _StubAuth(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Stack tab, press Back -> returns to Home without exiting.
    await tester.tap(find.bySemanticsLabel('Stack'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('stack_wordmark')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(systemPopCalls, 0);
    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsOneWidget);

    // Switch to You tab, press Back -> returns to Home without exiting.
    await tester.tap(find.bySemanticsLabel('You'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('you_wordmark')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(systemPopCalls, 0);
    expect(find.byKey(const ValueKey('mangrin_wordmark')), findsOneWidget);

    // First Back on Home shows exit prompt without popping.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(systemPopCalls, 0);
    expect(find.text('Press back again to exit'), findsOneWidget);

    // Second Back within 2s invokes SystemNavigator.pop.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(systemPopCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
