import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

enum MangrinPermissionType {
  notifications('Notifications'),
  installPackages('Extension & Update Installs'),
  storage('Storage & Auto-Backup');

  const MangrinPermissionType(this.label);
  final String label;
}

/// Manages explicit user-triggered permission checks & requests strictly from
/// Data & Security (never prompts automatically on startup).
class PermissionControlService extends ChangeNotifier {
  PermissionControlService();

  final Map<MangrinPermissionType, bool> _granted = {
    for (final t in MangrinPermissionType.values) t: false,
  };
  bool _disposed = false;

  bool isGranted(MangrinPermissionType type) => _granted[type] ?? false;

  void _notifyIfActive() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Permission _platformPermission(MangrinPermissionType type) {
    return switch (type) {
      MangrinPermissionType.notifications => Permission.notification,
      MangrinPermissionType.installPackages => Permission.requestInstallPackages,
      MangrinPermissionType.storage => Permission.manageExternalStorage,
    };
  }

  /// Checks current statuses silently without prompting the user.
  Future<void> refreshStatuses() async {
    for (final type in MangrinPermissionType.values) {
      try {
        final perm = _platformPermission(type);
        var granted = await perm.isGranted;
        if (!granted && type == MangrinPermissionType.storage) {
          granted = await Permission.storage.isGranted;
        }
        _granted[type] = granted;
      } catch (_) {}
    }
    _notifyIfActive();
  }

  /// Requests [type] ONLY when the user explicitly taps it in Data & Security.
  Future<bool> request(MangrinPermissionType type) async {
    try {
      final perm = _platformPermission(type);
      var status = await perm.request();
      if (!status.isGranted && type == MangrinPermissionType.storage) {
        status = await Permission.storage.request();
      }
      if (status.isPermanentlyDenied) {
        await openAppSettings();
      }
      final ok = status.isGranted;
      _granted[type] = ok;
      _notifyIfActive();
      return ok;
    } catch (_) {
      return false;
    }
  }
}
