import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/plugins/mangrin_mihon_plugin.dart';
import 'package:mangrin/features/you/widgets/mihon_store_plugin_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakeMihonPlugin extends MangrinMihonPlugin {
  @override
  Future<List<Map<String, dynamic>>> listRepos() async => [
        {
          'name': 'Example Repo',
          'url': 'https://example.org/index.min.json',
          'lastSyncedAtMs': 0,
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> listInstalledExtensions() async => [
        {
          'pkgName': 'eu.kanade.fake',
          'name': 'Fake Reader',
          'lang': 'en',
          'version': '1.0.0',
          'sources': [
            {'id': '42', 'name': 'Fake Reader', 'lang': 'en'},
          ],
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> listAvailableExtensions() async => [
        {
          'pkgName': 'eu.kanade.sample',
          'name': 'Sample Source',
          'lang': 'en',
          'version': '1.2.0',
        },
      ];
}

void main() {
  testWidgets('MihonStorePluginScreen switches cleanly across all 4 panes',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.dark(),
        home: MihonStorePluginScreen(plugin: _FakeMihonPlugin()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Example Repo'), findsOneWidget);

    await tester.tap(find.text('Installed (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Fake Reader (v1.0.0)'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Browse (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Source'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);

    await tester.tap(find.text('Catalog'));
    await tester.pumpAndSettle();
    expect(find.text('Popular'), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
  });
}
