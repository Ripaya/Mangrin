import 'package:material_ui/material_ui.dart';

import '../constants/app_constants.dart';

/// Immutable snapshot of an unexpected application crash.
class CrashReport {
  CrashReport({
    required this.error,
    required this.stackTrace,
    required this.timestamp,
    this.context,
    this.crashedRoute,
    this.lastStableRoute,
  });

  final Object error;
  final StackTrace? stackTrace;
  final DateTime timestamp;
  final String? context;
  final String? crashedRoute;
  final String? lastStableRoute;

  /// Formats the crash report as plain text suitable for clipboard copy.
  String toFormattedText() {
    final buf = StringBuffer()
      ..writeln('${AppConstants.appName} Crash Report')
      ..writeln('Version: ${AppConstants.appVersion} (${AppConstants.appId})')
      ..writeln('Time: ${timestamp.toIso8601String()}');
    if (crashedRoute != null && crashedRoute!.isNotEmpty) {
      buf.writeln('Screen: $crashedRoute');
    }
    if (lastStableRoute != null && lastStableRoute!.isNotEmpty) {
      buf.writeln('Previous Stable Screen: $lastStableRoute');
    }
    if (context != null && context!.isNotEmpty) {
      buf.writeln('Context: $context');
    }
    buf
      ..writeln()
      ..writeln('Error:')
      ..writeln(error.toString());
    if (stackTrace != null && stackTrace.toString().trim().isNotEmpty) {
      buf
        ..writeln()
        ..writeln('Stack Trace:')
        ..writeln(stackTrace.toString().trim());
    }
    return buf.toString().trimRight();
  }
}

/// Global crash state & route tracker that captures unexpected errors and
/// recovers the user to the most stable screen before the crash.
class CrashGuard extends ChangeNotifier {
  CrashGuard();

  static final CrashGuard instance = CrashGuard();

  CrashReport? _activeCrash;
  final List<String> _routeHistory = ['Home'];
  int _crashedRouteDepth = 0;

  CrashReport? get activeCrash => _activeCrash;
  bool get hasCrash => _activeCrash != null;

  String get currentRouteName =>
      _routeHistory.isEmpty ? 'Home' : _routeHistory.last;

  String get lastStableRouteName => _routeHistory.length >= 2
      ? _routeHistory[_routeHistory.length - 2]
      : 'Home';

  void _pushRoute(String? name) {
    final label = (name == null || name.trim().isEmpty) ? 'Screen' : name;
    _routeHistory.add(label);
  }

  void _popRoute() {
    if (_routeHistory.length > 1) {
      _routeHistory.removeLast();
    }
  }

  void _replaceRoute(String? name) {
    _popRoute();
    _pushRoute(name);
  }

  /// Records a crash unless one is already displayed (prevents cascading loops).
  void recordCrash(
    Object error,
    StackTrace? stackTrace, {
    String? context,
  }) {
    if (_activeCrash != null) return;
    _crashedRouteDepth = _routeHistory.length;
    _activeCrash = CrashReport(
      error: error,
      stackTrace: stackTrace,
      timestamp: DateTime.now(),
      context: context,
      crashedRoute: currentRouteName,
      lastStableRoute: lastStableRouteName,
    );
    notifyListeners();
  }

  /// Clears the crash screen and navigates back to the most stable screen
  /// before the crash (previous route if pushed above root, else root shell).
  void dismissCrash({NavigatorState? navigator}) {
    final wasAboveRoot = _crashedRouteDepth > 1;
    _activeCrash = null;
    _crashedRouteDepth = 0;
    notifyListeners();

    if (navigator == null || !navigator.mounted) return;
    if (wasAboveRoot && navigator.canPop()) {
      navigator.pop();
    } else if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  /// Clears state (useful in unit tests).
  void reset() {
    _activeCrash = null;
    _crashedRouteDepth = 0;
    _routeHistory
      ..clear()
      ..add('Home');
    notifyListeners();
  }
}

/// Observes Navigator transitions so [CrashGuard] knows the active and prior
/// stable screens when a crash happens.
class CrashRouteObserver extends NavigatorObserver {
  CrashRouteObserver(this.guard);

  final CrashGuard guard;

  String? _labelOf(Route<dynamic>? route) {
    if (route == null) return null;
    if (route.isFirst) return 'Home';
    final name = route.settings.name;
    if (name != null && name.trim().isNotEmpty) return name;
    return route.runtimeType.toString();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (!route.isFirst) {
      guard._pushRoute(_labelOf(route));
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    guard._popRoute();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    guard._replaceRoute(_labelOf(newRoute));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    guard._popRoute();
  }
}
