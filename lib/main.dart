import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/crash/crash_guard.dart';
import 'core/theme/mangrin_theme.dart';
import 'data/repositories/app_preferences_repository.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/metadata_repository.dart';
import 'data/repositories/news_repository.dart';
import 'data/services/anilist_auth_service.dart';
import 'data/services/app_lock_service.dart';
import 'data/services/mahomi_service.dart';
import 'features/shell/mangrin_shell.dart';
import 'features/shell/mangrin_shell_scope.dart';
import 'features/you/app_lock_screen.dart';
import 'features/you/crash_fallback_screen.dart';

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      _installCrashHandlers();

      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      final anilistAuth = AniListAuthService();
      await Future.wait([library.load(), prefs.load(), anilistAuth.load()]);
      unawaited(MahomiService.shared.ensureBundleLoaded());
      runApp(
        MangrinApp(
          library: library,
          prefs: prefs,
          metadata: MetadataRepository(),
          newsRepository: NewsRepository(),
          authenticator: LocalAuthAuthenticator(),
          anilistAuth: anilistAuth,
        ),
      );
    },
    (error, stack) {
      CrashGuard.instance.recordCrash(
        error,
        stack,
        context: 'Uncaught async error',
      );
    },
  );
}

void _installCrashHandlers() {
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    if (details.silent) return;
    // Ignore non-fatal image loading failures (handled inline by errorBuilders)
    // so a single broken cover never hijacks the app into the crash screen.
    if (details.library == 'image resource service') return;
    CrashGuard.instance.recordCrash(
      details.exception,
      details.stack,
      context: details.context?.toDescription(),
    );
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    CrashGuard.instance.recordCrash(
      error,
      stack,
      context: 'Uncaught platform error',
    );
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails details) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      CrashGuard.instance.recordCrash(
        details.exception,
        details.stack,
        context: details.context?.toDescription() ?? 'Widget build error',
      );
    });
    return const SizedBox.shrink();
  };
}

class MangrinApp extends StatefulWidget {
  const MangrinApp({
    super.key,
    required this.library,
    required this.prefs,
    required this.metadata,
    required this.newsRepository,
    required this.authenticator,
    this.anilistAuth,
  });

  final LibraryRepository library;
  final AppPreferencesRepository prefs;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;
  final LockAuthenticator authenticator;
  final AniListAuthService? anilistAuth;

  @override
  State<MangrinApp> createState() => _MangrinAppState();
}

class _MangrinAppState extends State<MangrinApp> with WidgetsBindingObserver {
  late bool _unlocked;
  final HomeFilterBridge _filterBridge = HomeFilterBridge();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final CrashRouteObserver _crashObserver =
      CrashRouteObserver(CrashGuard.instance);
  late final AniListAuthService _anilistAuth =
      widget.anilistAuth ?? AniListAuthService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlocked = !widget.prefs.isLockEnabled;
  }

  @override
  void dispose() {
    _filterBridge.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.prefs.isLockEnabled) {
      setState(() => _unlocked = false);
    } else if (state == AppLifecycleState.resumed) {
      unawaited(MahomiService.shared.checkForBundleUpdateIfDue());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MangrinShellScope(
      onOpenHomeFilter: _filterBridge.openHomeFilter,
      prefs: widget.prefs,
      anilistAuth: _anilistAuth,
      child: ListenableBuilder(
        listenable: widget.prefs,
        builder: (context, _) {
          final showLock = widget.prefs.isLockEnabled && !_unlocked;
          return MaterialApp(
            navigatorKey: _navigatorKey,
            navigatorObservers: [_crashObserver],
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            themeMode: widget.prefs.themeMode,
            theme: MangrinTheme.light(),
            darkTheme: MangrinTheme.dark(),
            builder: (context, child) {
              return ListenableBuilder(
                listenable: CrashGuard.instance,
                builder: (context, _) {
                  final crash = CrashGuard.instance.activeCrash;
                  return Stack(
                    children: [
                      ?child,
                      if (crash != null)
                        Positioned.fill(
                          child: CrashFallbackScreen(
                            report: crash,
                            onClose: () => CrashGuard.instance.dismissCrash(
                              navigator: _navigatorKey.currentState,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
            home: showLock
                ? AppLockScreen(
                    prefs: widget.prefs,
                    authenticator: widget.authenticator,
                    onUnlocked: () => setState(() => _unlocked = true),
                  )
                : MangrinShell(
                    library: widget.library,
                    prefs: widget.prefs,
                    metadata: widget.metadata,
                    newsRepository: widget.newsRepository,
                    authenticator: widget.authenticator,
                    anilistAuth: _anilistAuth,
                    filterBridge: _filterBridge,
                  ),
          );
        },
      ),
    );
  }
}
