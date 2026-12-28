import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/anilist_auth_service.dart';
import 'package:mangrin/features/shell/widgets/service_brand_icon.dart';
import 'package:mangrin/features/you/accounts_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ServiceBrand.tryParse recognizes major services by site or URL', () {
    expect(ServiceBrand.tryParse(site: 'AniList'), ServiceBrand.anilist);
    expect(
      ServiceBrand.tryParse(url: 'https://myanimelist.net/manga/2'),
      ServiceBrand.mal,
    );
    expect(ServiceBrand.tryParse(site: 'MAL News'), ServiceBrand.mal);
    expect(ServiceBrand.tryParse(site: 'Kitsu'), ServiceBrand.kitsu);
    expect(ServiceBrand.tryParse(site: 'Google'), ServiceBrand.google);
    expect(
      ServiceBrand.tryParse(url: 'https://drive.google.com/file/d/abc'),
      ServiceBrand.googleDrive,
    );
    expect(ServiceBrand.tryParse(site: 'GitHub'), ServiceBrand.github);
    expect(ServiceBrand.tryParse(site: 'MangaDex'), ServiceBrand.mangadex);
    expect(
      ServiceBrand.tryParse(url: 'https://www.mangaupdates.com/series/abc'),
      ServiceBrand.mangaupdates,
    );
    expect(ServiceBrand.tryParse(site: 'WEBTOON'), ServiceBrand.webtoon);
    expect(ServiceBrand.tryParse(site: 'MANGA Plus'), ServiceBrand.mangaPlus);
    expect(ServiceBrand.tryParse(site: 'Reddit'), ServiceBrand.reddit);
    expect(ServiceBrand.tryParse(url: 'https://x.com/mangrin'), ServiceBrand.x);
    expect(ServiceBrand.tryParse(site: 'Twitter'), ServiceBrand.x);
    expect(ServiceBrand.tryParse(site: 'Discord'), ServiceBrand.discord);
    expect(ServiceBrand.tryParse(site: 'Wikipedia'), ServiceBrand.wikipedia);
    expect(
      ServiceBrand.tryParse(site: 'Unknown Publisher', url: 'https://example.org'),
      isNull,
    );
  });

  testWidgets('every ServiceBrandIcon paints cleanly in light and dark themes',
      (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: brightness == Brightness.light
              ? MangrinTheme.light()
              : MangrinTheme.dark(),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final brand in ServiceBrand.values)
                  ServiceBrandIcon(brand: brand, size: 28),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ServiceBrandIcon), findsNWidgets(ServiceBrand.values.length));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('AccountsScreen renders official brand icons for all services',
      (tester) async {
    final prefs = AppPreferencesRepository();
    final library = LibraryRepository();
    final auth = AniListAuthService();
    await Future.wait([prefs.load(), library.load(), auth.load()]);

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: AccountsScreen(
          prefs: prefs,
          library: library,
          anilistAuth: auth,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ServiceBrandIcon), findsNWidgets(5));
    expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);
    expect(find.byIcon(Icons.bookmark_added_outlined), findsNothing);
    expect(find.byIcon(Icons.pets_rounded), findsNothing);
    expect(find.byIcon(Icons.cloud_sync_outlined), findsNothing);
    expect(find.byIcon(Icons.code_rounded), findsNothing);
  });

  test('every built-in official SVG path parses with finite non-empty bounds', () {
    final paths = ServiceBrandIcon.debugSvgPaths;
    expect(paths, isNotEmpty);
    for (final entry in paths.entries) {
      final parsed = ServiceBrandIcon.parseSvgPath(entry.value);
      final bounds = parsed.getBounds();
      expect(bounds.isEmpty, isFalse, reason: '${entry.key} bounds empty');
      expect(bounds.left.isFinite, isTrue, reason: '${entry.key} left NaN/Inf');
      expect(bounds.top.isFinite, isTrue, reason: '${entry.key} top NaN/Inf');
      expect(bounds.right.isFinite, isTrue, reason: '${entry.key} right NaN/Inf');
      expect(
        bounds.bottom.isFinite,
        isTrue,
        reason: '${entry.key} bottom NaN/Inf',
      );
      expect(
        parsed.computeMetrics().isNotEmpty,
        isTrue,
        reason: '${entry.key} has no metrics',
      );
    }
  });
}
