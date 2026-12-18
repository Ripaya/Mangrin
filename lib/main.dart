import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/mangrin_theme.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/metadata_repository.dart';
import 'data/repositories/news_repository.dart';
import 'features/shell/mangrin_shell.dart';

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
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: MangrinTheme.light(),
      darkTheme: MangrinTheme.dark(),
      home: MangrinShell(
        library: library,
        metadata: metadata,
        newsRepository: newsRepository,
      ),
    );
  }
}
