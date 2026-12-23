import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/core/crash/crash_guard.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/features/you/crash_fallback_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('CrashGuard records crash, prevents loops, and formats report', () {
    final guard = CrashGuard();
    guard.recordCrash(
      StateError('Boom'),
      StackTrace.current,
      context: 'During test',
    );
    expect(guard.hasCrash, true);

    // Second cascading crash should be ignored.
    guard.recordCrash(ArgumentError('Second'), null);
    expect(guard.activeCrash!.error, isA<StateError>());

    final text = guard.activeCrash!.toFormattedText();
    expect(text, contains(AppConstants.appVersion));
    expect(text, contains('Boom'));
    expect(text, contains('During test'));

    guard.dismissCrash();
    expect(guard.hasCrash, false);
  });

  testWidgets('CrashFallbackScreen shows disabled Report and pops on Close',
      (tester) async {
    final guard = CrashGuard();
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        navigatorObservers: [CrashRouteObserver(guard)],
        theme: MangrinTheme.light(),
        builder: (context, child) {
          return ListenableBuilder(
            listenable: guard,
            builder: (context, _) {
              final crash = guard.activeCrash;
              return Stack(
                children: [
                  ?child,
                  if (crash != null)
                    Positioned.fill(
                      child: CrashFallbackScreen(
                        report: crash,
                        onClose: () => guard.dismissCrash(
                          navigator: navKey.currentState,
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
        home: const Scaffold(body: Text('Stable Home')),
      ),
    );

    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'BrokenScreen'),
        builder: (_) => const Scaffold(body: Text('Broken Screen')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Broken Screen'), findsOneWidget);

    guard.recordCrash(StateError('Crash!'), null);
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);

    final reportButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Report'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(reportButton.onPressed, isNull);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong'), findsNothing);
    expect(find.text('Stable Home'), findsOneWidget);
    expect(find.text('Broken Screen'), findsNothing);
  });
}
