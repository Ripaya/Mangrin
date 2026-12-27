import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/app_lock_service.dart';
import '../../data/services/history_service.dart';
import '../../data/services/mahomi_response_cache.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/permission_control_service.dart';
import '../../data/services/personalization_service.dart';
import '../../data/services/stack_content_cache.dart';
import '../../data/services/voting/nostr_vote_service.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Data & Security screen with morphed "Data & Security" header, expandable
/// search/filter/sort, binary `.mgb` Backup/Restore, and lock controls.
class DataSecurityScreen extends StatefulWidget {
  const DataSecurityScreen({
    super.key,
    required this.prefs,
    required this.library,
    required this.authenticator,
    this.anilistAuth,
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository library;
  final LockAuthenticator authenticator;
  final AniListAuthService? anilistAuth;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
    required LibraryRepository library,
    required LockAuthenticator authenticator,
    AniListAuthService? anilistAuth,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => DataSecurityScreen(
          prefs: prefs,
          library: library,
          authenticator: authenticator,
          anilistAuth: anilistAuth,
        ),
      ),
    );
  }

  @override
  State<DataSecurityScreen> createState() => _DataSecurityScreenState();
}

class _DataSecurityScreenState extends State<DataSecurityScreen>
    with WidgetsBindingObserver {
  late final HeaderSearchController _searchController;
  final PermissionControlService _permissions = PermissionControlService();
  bool _ignoringBatteryOpt = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Data', 'Security', 'Permissions'],
      sortOptions: const ['Default', 'A–Z'],
    );
    _permissions.refreshStatuses();
    _refreshBatteryOptStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _permissions.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _permissions.refreshStatuses();
      _refreshBatteryOptStatus();
    }
  }

  Future<void> _refreshBatteryOptStatus() async {
    final ignoring =
        await NativePlatformService.instance.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _ignoringBatteryOpt = ignoring);
  }

  Future<void> _toggleBatteryOpt(bool enable) async {
    if (!enable && _ignoringBatteryOpt) {
      if (mounted) {
        showMangrinSnackBar(
          context,
          'Manage battery optimization in system settings',
        );
      }
      return;
    }
    await NativePlatformService.instance.requestIgnoreBatteryOptimizations();
    await _refreshBatteryOptStatus();
  }

  Future<BackupSelection?> _askSelection(String actionTitle) async {
    final colors = MangrinColors.of(context);
    var profile = true;
    var stack = true;
    var settings = true;
    var credentials = true;

    return showDialog<BackupSelection>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isEmpty = !profile && !stack && !settings && !credentials;
          return AlertDialog(
            title: Text(
              actionTitle,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: colors.onBackground,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    value: profile,
                    title: const Text('Profile & PFP'),
                    onChanged: (v) => setDialogState(() => profile = v ?? false),
                  ),
                  CheckboxListTile(
                    value: stack,
                    title: const Text('Stack & Progress'),
                    onChanged: (v) => setDialogState(() => stack = v ?? false),
                  ),
                  CheckboxListTile(
                    value: settings,
                    title: const Text('Settings'),
                    onChanged: (v) =>
                        setDialogState(() => settings = v ?? false),
                  ),
                  CheckboxListTile(
                    value: credentials,
                    title: const Text('Login Credentials'),
                    onChanged: (v) =>
                        setDialogState(() => credentials = v ?? false),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(
                          BackupSelection(
                            includeProfile: profile,
                            includeStack: stack,
                            includeSettings: settings,
                            includeCredentials: credentials,
                          ),
                        ),
                child: const Text('Continue'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _backupData() async {
    final auth = MangrinShellScope.maybeOf(context)?.anilistAuth ?? widget.anilistAuth;
    final selection = await _askSelection('Backup Data');
    if (selection == null || !mounted) return;
    try {
      final bytes = widget.prefs.exportBinaryBackup(
        widget.library,
        selection: selection,
        anilistAuth: auth,
      );
      final stamp = DateTime.now().toIso8601String().split('T').first;
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Backup Data',
        fileName: 'mangrin_backup_$stamp.mgb',
        bytes: bytes,
      );
      if (!mounted || uri == null) return;
      showMangrinSnackBar(context, 'Backup saved');
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not save backup. Please try again.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _restoreData() async {
    final auth = MangrinShellScope.maybeOf(context)?.anilistAuth ?? widget.anilistAuth;
    final selection = await _askSelection('Restore Data');
    if (selection == null || !mounted) return;
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Restore Data',
        type: FileType.any,
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      await widget.prefs.restoreBinaryBackup(
        bytes,
        widget.library,
        selection: selection,
        anilistAuth: auth,
      );
      if (!mounted) return;
      showMangrinSnackBar(context, 'Data restored');
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not restore backup. Please try again.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _deleteAllData() async {
    final colors = MangrinColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete All Data',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: colors.primaryInk,
          ),
        ),
        content: const Text(
          'This removes your Stack, PFP, settings, and saved login credentials, returning Mangrin to its initial state.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: colors.primary),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final auth = MangrinShellScope.maybeOf(context)?.anilistAuth ?? widget.anilistAuth;
    await widget.prefs.deleteAllData(
      widget.library,
      anilistAuth: auth,
    );
    await Future.wait([
      HistoryService.shared.clearAll().catchError((_) {}),
      PersonalizationService.shared.clearAll().catchError((_) {}),
      NostrVoteService.shared
          .clearLocalData(clearKeypair: true)
          .catchError((_) {}),
      StackContentCache.shared.clearAll().catchError((_) {}),
      MahomiResponseCache.shared.clear().catchError((_) {}),
      MahomiService.shared.clearGeneratedSourceKeys().catchError((_) {}),
    ]);
    if (!mounted) return;
    showMangrinSnackBar(context, 'All data deleted');
  }

  Future<void> _togglePasswordLock(bool enable) async {
    if (enable) {
      final supported = await widget.authenticator.isDeviceSupported();
      if (!supported) {
        if (!mounted) return;
        showMangrinSnackBar(context, 'Device lock unavailable', isError: true);
        return;
      }
      final ok = await widget.authenticator.authenticate(
        reason: 'Enable app lock',
        biometricOnly: false,
      );
      if (!ok) return;
    }
    await widget.prefs.setUsePasswordToUnlock(enable);
  }

  Future<void> _toggleBiometricsLock(bool enable) async {
    if (enable) {
      final canBio = await widget.authenticator.canCheckBiometrics();
      if (!canBio) {
        if (!mounted) return;
        showMangrinSnackBar(context, 'Biometrics unavailable', isError: true);
        return;
      }
      final ok = await widget.authenticator.authenticate(
        reason: 'Enable biometrics',
        biometricOnly: true,
      );
      if (!ok) return;
    }
    await widget.prefs.setUseBiometricsToUnlock(enable);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable:
            Listenable.merge([widget.prefs, _searchController, _permissions]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;

          final rows = <({String category, String title, Widget tile})>[
            (
              category: 'Data',
              title: 'Backup Data',
              tile: _ActionTile(
                colors: colors,
                icon: Icons.upload_file_rounded,
                title: 'Backup Data',
                onTap: _backupData,
              ),
            ),
            (
              category: 'Data',
              title: 'Restore Data',
              tile: _ActionTile(
                colors: colors,
                icon: Icons.download_rounded,
                title: 'Restore Data',
                onTap: _restoreData,
              ),
            ),
            (
              category: 'Security',
              title: 'Use password to Unlock',
              tile: _SwitchTile(
                colors: colors,
                icon: Icons.lock_outline_rounded,
                title: 'Use password to Unlock',
                value: widget.prefs.usePasswordToUnlock,
                onChanged: _togglePasswordLock,
              ),
            ),
            (
              category: 'Security',
              title: 'Use biometrics to Unlock',
              tile: _SwitchTile(
                colors: colors,
                icon: Icons.fingerprint_rounded,
                title: 'Use biometrics to Unlock',
                value: widget.prefs.useBiometricsToUnlock,
                enabled: widget.prefs.usePasswordToUnlock,
                onChanged: _toggleBiometricsLock,
              ),
            ),
            (
              category: 'Data',
              title: 'Delete All Data',
              tile: _ActionTile(
                colors: colors,
                icon: Icons.delete_forever_rounded,
                title: 'Delete All Data',
                onTap: _deleteAllData,
              ),
            ),
            for (final perm in MangrinPermissionType.values)
              (
                category: 'Permissions',
                title: perm.label,
                tile: _SwitchTile(
                  colors: colors,
                  icon: switch (perm) {
                    MangrinPermissionType.notifications =>
                      Icons.notifications_outlined,
                    MangrinPermissionType.installPackages =>
                      Icons.extension_outlined,
                    MangrinPermissionType.storage => Icons.folder_open_rounded,
                  },
                  title: perm.label,
                  value: _permissions.isGranted(perm),
                  onChanged: (enable) {
                    if (!enable && _permissions.isGranted(perm)) {
                      showMangrinSnackBar(
                        context,
                        'Revoke ${perm.label.toLowerCase()} in system settings',
                      );
                      return;
                    }
                    _permissions.request(perm);
                  },
                ),
              ),
            (
              category: 'Permissions',
              title: 'Unrestricted Battery Usage',
              tile: _SwitchTile(
                colors: colors,
                icon: Icons.battery_charging_full_rounded,
                title: 'Unrestricted Battery Usage',
                value: _ignoringBatteryOpt,
                onChanged: _toggleBatteryOpt,
              ),
            ),
          ].where((r) {
            if (filter != null && filter != 'All' && r.category != filter) {
              return false;
            }
            if (q.isEmpty) return true;
            return r.title.toLowerCase().contains(q) ||
                r.category.toLowerCase().contains(q);
          }).toList();

          if (_searchController.activeSort == 'A–Z') {
            rows.sort((a, b) => a.title.compareTo(b.title));
          }

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Data &',
                contrastSuffix: ' Security',
                underlineFromPrefix: 'Data ',
                wordmarkKey: const ValueKey('data_security_wordmark'),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  40 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: rows.isEmpty
                    ? SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              'No matching items',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: colors.mutedInk,
                              ),
                            ),
                          ),
                        ),
                      )
                    : SliverList.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, i) => rows[i].tile,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.colors,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final MangrinColors colors;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: [
              Icon(icon, color: colors.primary, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.mutedInk),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.colors,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final MangrinColors colors;
  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, color: colors.primary, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
            ),
            Switch(
              value: value,
              onChanged: enabled ? onChanged : null,
            ),
          ],
        ),
      ),
    );
  }
}
