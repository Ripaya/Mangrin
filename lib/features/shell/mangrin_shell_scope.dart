import 'package:material_ui/material_ui.dart';

import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/mihon_extension_service.dart';

/// Inherited bridge allowing child screens (such as Content View and Chapters)
/// to access shared services and redirect to Home search with genres/tags applied.
class MangrinShellScope extends InheritedWidget {
  const MangrinShellScope({
    super.key,
    required this.onOpenHomeFilter,
    this.prefs,
    this.anilistAuth,
    this.extensions,
    required super.child,
  });

  final void Function({String? genre, String? tag}) onOpenHomeFilter;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final MihonExtensionService? extensions;

  static MangrinShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MangrinShellScope>();
  }

  @override
  bool updateShouldNotify(MangrinShellScope oldWidget) => false;
}
