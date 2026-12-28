import 'package:material_ui/material_ui.dart';

import '../../core/services/notification_service.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/services/anilist_auth_service.dart';

/// Shared bridge placed above `MaterialApp` so pushed routes and notification
/// taps can drive tab switches, Home search filters, Story viewer launches,
/// and the downloads queue without tightly coupling screens.
class HomeFilterBridge extends ChangeNotifier {
  String? pendingGenre;
  String? pendingTag;
  int? pendingTabIndex;
  bool pendingOpenDownloadsQueue = false;
  NotificationRoute? pendingNotification;

  void openHomeFilter({String? genre, String? tag}) {
    pendingGenre = genre;
    pendingTag = tag;
    notifyListeners();
  }

  void openTab(int tabIndex) {
    pendingTabIndex = tabIndex;
    notifyListeners();
  }

  void openDownloadsQueue() {
    pendingTabIndex = 1; // Stack tab
    pendingOpenDownloadsQueue = true;
    notifyListeners();
  }

  void enqueueNotificationRoute(NotificationRoute route) {
    pendingNotification = route;
    notifyListeners();
  }

  void clearPending() {
    pendingGenre = null;
    pendingTag = null;
    pendingTabIndex = null;
    pendingOpenDownloadsQueue = false;
    pendingNotification = null;
  }
}

class MangrinShellScope extends InheritedWidget {
  const MangrinShellScope({
    super.key,
    required this.onOpenHomeFilter,
    this.prefs,
    this.library,
    this.anilistAuth,
    this.metadata,
    required super.child,
  });

  final void Function({String? genre, String? tag}) onOpenHomeFilter;
  final AppPreferencesRepository? prefs;
  final LibraryRepository? library;
  final AniListAuthService? anilistAuth;
  final MetadataRepository? metadata;

  static MangrinShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MangrinShellScope>();
  }

  @override
  bool updateShouldNotify(MangrinShellScope oldWidget) => false;
}
