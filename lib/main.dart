import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/mangrin_theme.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/metadata_repository.dart';
import 'data/repositories/news_repository.dart';
import 'features/discover/discover_screen.dart';
import 'features/library/library_screen.dart';
import 'features/news/news_screen.dart';
import 'features/updates/updates_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final library = LibraryRepository();
  await library.load();
  runApp(
    MangrinApp(
      library: library,
      metadata: MetadataRepository(),
      newsRepository: NewsRepository(),
    ),
  );
}

class MangrinApp extends StatelessWidget {
  const MangrinApp({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
  });

  final LibraryRepository library;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        return MaterialApp(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          themeMode: library.themeMode,
          theme: MangrinTheme.light(),
          darkTheme: MangrinTheme.dark(),
          home: MangrinShell(
            library: library,
            metadata: metadata,
            newsRepository: newsRepository,
          ),
        );
      },
    );
  }
}

class MangrinShell extends StatefulWidget {
  const MangrinShell({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
  });

  final LibraryRepository library;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;

  @override
  State<MangrinShell> createState() => _MangrinShellState();
}

class _MangrinShellState extends State<MangrinShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          LibraryScreen(
            library: widget.library,
            onOpenDiscover: () => setState(() => _tabIndex = 2),
          ),
          UpdatesScreen(
            library: widget.library,
            onOpenDiscover: () => setState(() => _tabIndex = 2),
            onOpenNews: () => setState(() => _tabIndex = 3),
          ),
          DiscoverScreen(
            metadata: widget.metadata,
            library: widget.library,
          ),
          NewsScreen(newsRepository: widget.newsRepository),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outlineVariant, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (index) => setState(() => _tabIndex = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.bookmarks_outlined),
              selectedIcon: Icon(Icons.bookmarks),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.bolt_outlined),
              selectedIcon: Icon(Icons.bolt),
              label: 'Updates',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore),
              label: 'Discover',
            ),
            NavigationDestination(
              icon: Icon(Icons.article_outlined),
              selectedIcon: Icon(Icons.article),
              label: 'News',
            ),
          ],
        ),
      ),
    );
  }
}
