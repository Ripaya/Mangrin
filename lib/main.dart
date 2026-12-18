import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/mangrin_theme.dart';
import 'data/repositories/app_preferences_repository.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/metadata_repository.dart';
import 'data/repositories/news_repository.dart';
import 'data/services/anilist_auth_service.dart';
import 'data/services/app_lock_service.dart';
import 'features/shell/mangrin_shell.dart';
import 'features/you/app_lock_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final library = LibraryRepository();
  final prefs = AppPreferencesRepository();
  final anilistAuth = AniListAuthService();
  await Future.wait([library.load(), prefs.load(), anilistAuth.load()]);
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlocked = !widget.prefs.isLockEnabled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && widget.prefs.isLockEnabled) {
      setState(() => _unlocked = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.prefs,
      builder: (context, _) {
        final showLock = widget.prefs.isLockEnabled && !_unlocked;
        return MaterialApp(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          themeMode: widget.prefs.themeMode,
          theme: MangrinTheme.light(),
          darkTheme: MangrinTheme.dark(),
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
                  anilistAuth: widget.anilistAuth,
                ),
        );
      },
    );
  }
}
