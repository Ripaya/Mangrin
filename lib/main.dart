import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/crash/crash_guard.dart';
import 'core/navigation/trailer_route_observer.dart';
import 'core/personalization/on_device_personalization_engine.dart';
import 'core/services/native_platform_service.dart';
import 'core/services/notification_service.dart';
import 'core/theme/mangrin_theme.dart';
import 'core/utils/mangrin_snackbar.dart';
import 'data/repositories/app_preferences_repository.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/metadata_repository.dart';
import 'data/repositories/news_repository.dart';
import 'data/services/anilist_auth_service.dart';
import 'data/services/app_lock_service.dart';
import 'data/services/app_update_service.dart';
import 'data/services/chapter_download_service.dart';
import 'data/services/chapter_release_service.dart';
import 'data/services/history_service.dart';
import 'data/services/mahomi_service.dart';
import 'data/services/mihon_extension_service.dart';
import 'data/services/personalization_service.dart';
import 'data/services/update_events_service.dart';
import 'features/shell/mangrin_shell.dart';
import 'features/shell/mangrin_shell_scope.dart';
import 'features/you/app_lock_screen.dart';
import 'features/you/crash_fallback_screen.dart';

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Keep decoded cover art warm in memory to avoid thrashing during scroll.
      PaintingBinding.instance.imageCache.maximumSize = 250;
      PaintingBinding.instance.imageCache.maximumSizeBytes = 128 << 20;
      _installCrashHandlers();

      final library = LibraryRepository();
      final prefs = AppPreferencesRepository();
      final anilistAuth = AniListAuthService();
      await Future.wait([
        library.load(),
        prefs.load(),
        anilistAuth.load(),
        HistoryService.shared.load(),
        PersonalizationService.shared.load(),
        OnDevicePersonalizationEngine.shared.load(),
        UpdateEventsService.shared.load(),
        ChapterDownloadService.shared.restoreQueue(),
      ]);
      // Keep the on-device rulebook synced whenever Mahomi loads/refreshes a bundle.
      MahomiService.shared.addListener(() {
        OnDevicePersonalizationEngine.shared.applyBundle(
          MahomiService.shared.activeBundle,
        );
      });
      // Load cached Mahomi bundle immediately, then run due auto-update checks
      // (both Mangrin APK and Mahomi bundle) before checking new chapters.
      unawaited(
        () async {
          var checkedUpdates = false;
          try {
            if (prefs.mahomiEnabled) {
              await MahomiService.shared.ensureBundleLoaded();
              OnDevicePersonalizationEngine.shared.applyBundle(
                MahomiService.shared.activeBundle,
              );
            }
            if (prefs.aniyomiEnabled) {
              await MihonExtensionService.shared.ensureReady(
                allowDownload: false,
              );
            }
            if (prefs.autoUpdatesEnabled) {
              checkedUpdates = true;
              await AppUpdateService.shared.checkAll(
                prefs: prefs,
                respectInterval: true,
              );
            }
          } catch (_) {}
          final chapterRes = await ChapterReleaseService.shared.maybeRunDueCheck(
            library: library,
            prefs: prefs,
          );
          final failures = <({String key, String title, String message})>[
            if (checkedUpdates && AppUpdateService.shared.appCheckError != null)
              (
                key: 'app_update',
                title: 'App update check failed',
                message: AppUpdateService.shared.appCheckError!,
              ),
            if (checkedUpdates &&
                AppUpdateService.shared.mahomiCheckError != null)
              (
                key: 'mahomi_update',
                title: 'Mahomi update check failed',
                message: AppUpdateService.shared.mahomiCheckError!,
              ),
            if (chapterRes.hasError)
              (
                key: 'chapter:${chapterRes.failedTitles.join(',')}',
                title: chapterRes.failed == 1 &&
                        chapterRes.failedTitles.length == 1
                    ? 'Check failed: ${chapterRes.failedTitles.first}'
                    : 'Chapter check failed',
                message: chapterRes.error!,
              ),
          ];
          for (final failure in failures) {
            await NotificationService.shared.notifyUpdateCheckFailed(
              title: failure.title,
              message: failure.message,
              notificationKey: failure.key,
            );
          }
        }(),
      );
      // Foreground periodic checks while the app stays open.
      Timer.periodic(const Duration(minutes: 5), (_) {
        unawaited(
          ChapterReleaseService.shared.maybeRunDueCheck(
            library: library,
            prefs: prefs,
          ),
        );
      });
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
    if (details.library == 'image resource service') return;
    if (CrashGuard.isNonFatalError(details.exception)) return;
    CrashGuard.instance.recordCrash(
      details.exception,
      details.stack,
      context: details.context?.toDescription(),
    );
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (CrashGuard.isNonFatalError(error)) return true;
    CrashGuard.instance.recordCrash(
      error,
      stack,
      context: 'Uncaught platform error',
    );
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails details) {
    if (!CrashGuard.isNonFatalError(details.exception)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        CrashGuard.instance.recordCrash(
          details.exception,
          details.stack,
          context: details.context?.toDescription() ?? 'Widget build error',
        );
      });
    }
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
  StreamSubscription<String>? _notifSub;
  NotificationRoute? _queuedNotification;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlocked = !widget.prefs.isLockEnabled;
    _notifSub = NativePlatformService.instance.notificationTapEvents.listen(
      _onNotificationPayload,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        NativePlatformService.instance
            .consumeInitialNotificationPayload()
            .then(_onNotificationPayload),
      );
      unawaited(
        NativePlatformService.instance.consumeLastNativeCrash().then((trace) {
          if (trace == null || !mounted) return;
          CrashGuard.instance.recordCrash(
            StateError('Previous native crash captured'),
            StackTrace.fromString(trace),
            context: 'Native Android crash log',
          );
        }),
      );
    });
  }

  void _onNotificationPayload(String? raw) {
    final route = NotificationRoute.tryParse(raw);
    if (route == null || !mounted) return;
    if (widget.prefs.isLockEnabled && !_unlocked) {
      _queuedNotification = route;
      return;
    }
    _filterBridge.enqueueNotificationRoute(route);
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    _filterBridge.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _notifyCheckFailures({
    required ChapterReleaseCheckResult chapterResult,
    required bool checkedUpdates,
  }) async {
    final failures = <({String key, String title, String message})>[
      if (checkedUpdates && AppUpdateService.shared.appCheckError != null)
        (
          key: 'app_update',
          title: 'App update check failed',
          message: AppUpdateService.shared.appCheckError!,
        ),
      if (checkedUpdates && AppUpdateService.shared.mahomiCheckError != null)
        (
          key: 'mahomi_update',
          title: 'Mahomi update check failed',
          message: AppUpdateService.shared.mahomiCheckError!,
        ),
      if (chapterResult.hasError)
        (
          key: 'chapter:${chapterResult.failedTitles.join(',')}',
          title: chapterResult.failed == 1 &&
                  chapterResult.failedTitles.length == 1
              ? 'Check failed: ${chapterResult.failedTitles.first}'
              : 'Chapter check failed',
          message: chapterResult.error!,
        ),
    ];
    if (failures.isEmpty) return;

    final ctx = _navigatorKey.currentContext;
    if (mounted && ctx != null && ctx.mounted) {
      final combined = failures.map((f) => f.message).join(' ');
      showMangrinSnackBar(ctx, combined, isError: true);
    }
    for (final failure in failures) {
      await NotificationService.shared.notifyUpdateCheckFailed(
        title: failure.title,
        message: failure.message,
        notificationKey: failure.key,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.prefs.isLockEnabled) {
      setState(() => _unlocked = false);
    } else if (state == AppLifecycleState.resumed) {
      unawaited(
        () async {
          var checkedUpdates = false;
          try {
            if (widget.prefs.mahomiEnabled) {
              await MahomiService.shared.ensureBundleLoaded();
            }
            if (widget.prefs.aniyomiEnabled) {
              await MihonExtensionService.shared.ensureReady(
                allowDownload: false,
              );
            }
            if (widget.prefs.autoUpdatesEnabled) {
              checkedUpdates = true;
              await AppUpdateService.shared.checkAll(
                prefs: widget.prefs,
                respectInterval: true,
              );
            }
          } catch (_) {}
          final chapterRes = await ChapterReleaseService.shared.maybeRunDueCheck(
            library: widget.library,
            prefs: widget.prefs,
          );
          await _notifyCheckFailures(
            chapterResult: chapterRes,
            checkedUpdates: checkedUpdates,
          );
        }(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MangrinShellScope(
      onOpenHomeFilter: _filterBridge.openHomeFilter,
      prefs: widget.prefs,
      library: widget.library,
      anilistAuth: _anilistAuth,
      metadata: widget.metadata,
      child: ListenableBuilder(
        listenable: widget.prefs,
        builder: (context, _) {
          final showLock = widget.prefs.isLockEnabled && !_unlocked;
          final tertiaryOverride = widget.prefs.resolvedBackgroundColor;
          final translucent =
              widget.prefs.backgroundMode != AppBackgroundMode.staticColor;
          return MaterialApp(
            navigatorKey: _navigatorKey,
            navigatorObservers: [_crashObserver, trailerRouteObserver],
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            themeMode: widget.prefs.themeMode,
            theme: MangrinTheme.light(
              tertiaryOverride: tertiaryOverride,
              translucentScaffold: translucent,
            ),
            darkTheme: MangrinTheme.dark(
              tertiaryOverride: tertiaryOverride,
              translucentScaffold: translucent,
            ),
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
            home: Stack(
              fit: StackFit.expand,
              children: [
                Visibility(
                  visible: !showLock,
                  maintainState: true,
                  child: ExcludeFocus(
                    excluding: showLock,
                    child: IgnorePointer(
                      ignoring: showLock,
                      child: MangrinShell(
                        library: widget.library,
                        prefs: widget.prefs,
                        metadata: widget.metadata,
                        newsRepository: widget.newsRepository,
                        authenticator: widget.authenticator,
                        anilistAuth: _anilistAuth,
                        filterBridge: _filterBridge,
                      ),
                    ),
                  ),
                ),
                if (showLock)
                  Positioned.fill(
                    child: AppLockScreen(
                      prefs: widget.prefs,
                      authenticator: widget.authenticator,
                      onUnlocked: () {
                        setState(() => _unlocked = true);
                        final pending = _queuedNotification;
                        _queuedNotification = null;
                        if (pending != null) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              _filterBridge.enqueueNotificationRoute(pending);
                            }
                          });
                        }
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
