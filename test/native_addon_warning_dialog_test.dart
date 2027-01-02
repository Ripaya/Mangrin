import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/plugins/security/native_addon_warning_dialog.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      theme: MangrinTheme.dark(),
      home: Scaffold(body: child),
    );
  }

  testWidgets('shows full-access warning without raw hashes and handles cancel',
      (tester) async {
    NativeAddonConsentRecord? result;
    const sha =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await NativeAddonWarningDialog.requestConsent(
                context,
                addonId: NativeAddonPolicy.officialMihonAddonId,
                addonName: 'Mihon Runtime',
                version: '1.0.0',
                sha256Hex: sha,
                sourceLabel: 'mangrin/mangrin-mihon-runtime',
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Full-access add-on'), findsOneWidget);
    expect(find.textContaining('not limited by Mangrin\'s JavaScript'),
        findsOneWidget);
    expect(find.textContaining('Safe mode'), findsOneWidget);
    expect(find.textContaining(sha), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isNull);
  });

  testWidgets('accept returns consent record bound to exact version and hash',
      (tester) async {
    NativeAddonConsentRecord? result;
    const sha =
        'abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcd';

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await NativeAddonWarningDialog.requestConsent(
                context,
                addonId: NativeAddonPolicy.officialMihonAddonId,
                addonName: 'Mihon Runtime',
                version: '1.2.3',
                sha256Hex: sha,
                sourceLabel: 'mangrin/mangrin-mihon-runtime',
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allow full access'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(
      result!.matches(
        addonId: NativeAddonPolicy.officialMihonAddonId,
        version: '1.2.3',
        sha256Hex: sha,
      ),
      isTrue,
    );
  });
}
