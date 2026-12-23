import 'package:material_ui/material_ui.dart';

import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';

/// Shared bridge placed above `MaterialApp` so any pushed route (such as
/// `ContentDetailScreen`) can jump back to Home Search with a genre/tag applied
/// and access shared app services.
class HomeFilterBridge extends ChangeNotifier {
  String? pendingGenre;
  String? pendingTag;

  void openHomeFilter({String? genre, String? tag}) {
    pendingGenre = genre;
    pendingTag = tag;
    notifyListeners();
  }

  void clearPending() {
    pendingGenre = null;
    pendingTag = null;
  }
}

class MangrinShellScope extends InheritedWidget {
  const MangrinShellScope({
    super.key,
    required this.onOpenHomeFilter,
    this.prefs,
    this.library,
    this.anilistAuth,
    required super.child,
  });

  final void Function({String? genre, String? tag}) onOpenHomeFilter;
  final AppPreferencesRepository? prefs;
  final LibraryRepository? library;
  final AniListAuthService? anilistAuth;

  static MangrinShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MangrinShellScope>();
  }

  @override
  bool updateShouldNotify(MangrinShellScope oldWidget) => false;
}
