import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/mangrin_theme.dart';
import 'features/shell/mangrin_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MangrinApp());
}

class MangrinApp extends StatelessWidget {
  const MangrinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: MangrinTheme.light(),
      darkTheme: MangrinTheme.dark(),
      home: const MangrinShell(),
    );
  }
}
