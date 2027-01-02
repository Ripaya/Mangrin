import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' as deb;
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/core/utils/mangrin_snackbar.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/services/mihon_extension_service.dart';
import 'package:mangrin/data/services/source_router.dart';
import 'package:mangrin/features/you/mahomi_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('aniyomiEnabled defaults to false and bridge stays lazy', () async {
    final prefs = AppPreferencesRepository();
    await prefs.load();

    expect(prefs.mahomiEnabled, isFalse);
    expect(prefs.aniyomiEnabled, isFalse);

    final svc = MihonExtensionService();
    expect(svc.isInitialized, isFalse);
    expect(svc.isPluginInstalled, isFalse);
    expect(svc.isPluginDownloading, isFalse);

    await prefs.setAniyomiEnabled(true);
    expect(prefs.aniyomiEnabled, isTrue);

    final reloaded = AppPreferencesRepository();
    await reloaded.load();
    expect(reloaded.aniyomiEnabled, isTrue);
  });

  test('groups multi-language extensions under one main extension and picks right language', () {
    final raw = [
      deb.Source(id: '101', name: 'MangaDex (ES)', lang: 'es', version: '1.4.2'),
      deb.Source(id: '102', name: 'MangaDex (EN)', lang: 'en', version: '1.4.2'),
      deb.Source(id: '103', name: 'MangaDex (FR)', lang: 'fr', version: '1.4.2'),
      deb.Source(id: '104', name: 'MangaDex (PT-BR)', lang: 'pt-br', version: '1.4.2'),
      deb.Source(id: '201', name: 'Asura Scans (EN)', lang: 'en', version: '1.2.0'),
    ];

    final groups = MihonExtensionService.groupSources(raw, preferredLanguage: 'en');
    expect(groups.length, 2);

    final asura = groups[0];
    final md = groups[1];
    expect(asura.displayName, 'Asura Scans');
    expect(md.displayName, 'MangaDex');
    expect(md.isMultiLanguage, isTrue);
    expect(md.languages, containsAll(['en', 'es', 'fr', 'pt-br']));
    expect(md.primarySource.id, '102');

    // Exact language resolution
    expect(md.sourceForLanguage('es')?.id, '101');
    expect(md.sourceForLanguage('fr')?.id, '103');
    expect(md.sourceForLanguage('pt')?.id, '104');
    expect(md.sourceForLanguage('pt-br')?.id, '104');
    expect(md.sourceForLanguage('en', disabledIds: {'102'})?.id, isNot('102'));
    expect(
      md.sourceForLanguage('de', strictLanguage: true),
      isNull,
    );
  });

  test('SourceRouter preserves aniyomi: prefix and strips mahomi:', () {
    expect(SourceRouter.isAniyomiSourceId('aniyomi:1234'), isTrue);
    expect(SourceRouter.isAniyomiSourceId('mahomi:mangadex'), isFalse);
    expect(
      SourceRouter.rawSourceIdFromExtension('aniyomi:1234'),
      'aniyomi:1234',
    );
    expect(
      SourceRouter.rawSourceIdFromExtension('mahomi:mangadex'),
      'mangadex',
    );
    expect(
      SourceRouter.extensionIdFromSourceId('aniyomi:1234'),
      'aniyomi:1234',
    );
    expect(
      SourceRouter.extensionIdFromSourceId('mangadex'),
      'mahomi:mangadex',
    );
  });

  testWidgets('SourcesScreen hides Mahomi and Aniyomi settings when off', (
    tester,
  ) async {
    final prefs = AppPreferencesRepository();
    await prefs.load();

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.dark(),
        home: SourcesScreen(prefs: prefs),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Aniyomi / Mihon'), findsOneWidget);
    expect(find.text('Mahomi (Optional)'), findsOneWidget);
    expect(find.text('OFF'), findsOneWidget);

    expect(find.text('Source Selection'), findsNothing);
    expect(find.text('Sources & Health'), findsNothing);
    expect(find.text('Bundle'), findsNothing);
    expect(find.text('Repositories'), findsNothing);
    expect(find.text('Installed Extensions'), findsNothing);
    expect(find.text('Default Chapter Language'), findsNothing);

    await prefs.setMahomiEnabled(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Source Selection'), findsOneWidget);
    expect(find.text('Sources & Health'), findsOneWidget);
    expect(find.text('Bundle'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Default Chapter Language'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Default Chapter Language'), findsOneWidget);
    expect(find.text('Repositories'), findsNothing);
    expect(find.text('Installed Extensions'), findsNothing);
  });

  testWidgets('redesigned toast morphs cleanly across rapid updates and tones', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () => showMangrinSnackBar(
                    context,
                    'Repository added',
                    tone: MangrinToastTone.success,
                  ),
                  child: const Text('ShowOk'),
                ),
                ElevatedButton(
                  onPressed: () => showMangrinSnackBar(
                    context,
                    'Install failed',
                    isError: true,
                  ),
                  child: const Text('ShowErr'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ShowOk'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text('Repository added'), findsOneWidget);

    // Rapid replacement swaps cleanly inside the single host overlay.
    await tester.tap(find.text('ShowErr'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('Install failed'), findsOneWidget);
  });
}
