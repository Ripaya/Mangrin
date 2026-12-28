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
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_motion.dart';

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

          final allRows = <({String category, String title, Widget tile})>[
            (
              category: 'Data',
              title: 'Backup Data',
              tile: _ActionRow(
                colors: colors,
                icon: Icons.upload_file_rounded,
                title: 'Backup Data',
                subtitle: 'Export .mgb archive',
                onTap: _backupData,
              ),
            ),
            (
              category: 'Data',
              title: 'Restore Data',
              tile: _ActionRow(
                colors: colors,
                icon: Icons.download_rounded,
                title: 'Restore Data',
                subtitle: 'Import .mgb archive',
                onTap: _restoreData,
              ),
            ),
            (
              category: 'Data',
              title: 'Delete All Data',
              tile: _ActionRow(
                colors: colors,
                icon: Icons.delete_forever_rounded,
                title: 'Delete All Data',
                subtitle: 'Erase Stack, settings & saved keys',
                destructive: true,
                onTap: _deleteAllData,
              ),
            ),
            (
              category: 'Security',
              title: 'Use password to Unlock',
              tile: _SwitchRow(
                colors: colors,
                icon: Icons.lock_outline_rounded,
                title: 'Use password to Unlock',
                subtitle: 'Require device lock on launch',
                value: widget.prefs.usePasswordToUnlock,
                onChanged: _togglePasswordLock,
              ),
            ),
            (
              category: 'Security',
              title: 'Use biometrics to Unlock',
              tile: _SwitchRow(
                colors: colors,
                icon: Icons.fingerprint_rounded,
                title: 'Use biometrics to Unlock',
                subtitle: widget.prefs.usePasswordToUnlock
                    ? 'Unlock faster with fingerprint or face'
                    : 'Enable password unlock first',
                value: widget.prefs.useBiometricsToUnlock,
                enabled: widget.prefs.usePasswordToUnlock,
                onChanged: _toggleBiometricsLock,
              ),
            ),
            for (final perm in MangrinPermissionType.values)
              (
                category: 'Permissions',
                title: perm.label,
                tile: _SwitchRow(
                  colors: colors,
                  icon: switch (perm) {
                    MangrinPermissionType.notifications =>
                      Icons.notifications_outlined,
                    MangrinPermissionType.installPackages =>
                      Icons.extension_outlined,
                    MangrinPermissionType.storage => Icons.folder_open_rounded,
                  },
                  title: perm.label,
                  subtitle: switch (perm) {
                    MangrinPermissionType.notifications =>
                      'Chapter releases & update alerts',
                    MangrinPermissionType.installPackages =>
                      'Install app updates & extensions',
                    MangrinPermissionType.storage =>
                      'Offline chapters & backups',
                  },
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
              tile: _SwitchRow(
                colors: colors,
                icon: Icons.battery_charging_full_rounded,
                title: 'Unrestricted Battery Usage',
                subtitle: 'Keep background checks reliable',
                value: _ignoringBatteryOpt,
                onChanged: _toggleBatteryOpt,
              ),
            ),
          ];

          final filtered = allRows.where((r) {
            if (filter != null && filter != 'All' && r.category != filter) {
              return false;
            }
            if (q.isEmpty) return true;
            return r.title.toLowerCase().contains(q) ||
                r.category.toLowerCase().contains(q);
          }).toList();

          const sectionOrder = ['Data', 'Security', 'Permissions'];
          final sections = <({String category, List<Widget> tiles})>[];
          for (final category in sectionOrder) {
            final group = filtered
                .where((r) => r.category == category)
                .toList();
            if (group.isEmpty) continue;
            if (_searchController.activeSort == 'A–Z') {
              group.sort((a, b) => a.title.compareTo(b.title));
            }
            sections.add((
              category: category,
              tiles: [for (final r in group) r.tile],
            ));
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
                  10,
                  20,
                  40 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: sections.isEmpty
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
                    : SliverList.builder(
                        itemCount: sections.length,
                        itemBuilder: (context, i) {
                          final section = sections[i];
                          return Padding(
                            padding: EdgeInsets.only(top: i == 0 ? 4 : 20),
                            child: MangrinEntrance(
                              delayIndex: i,
                              offset: const Offset(0, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  MangrinSectionHeader(
                                    title: section.category,
                                    padding: const EdgeInsets.only(
                                      left: 4,
                                      bottom: 8,
                                    ),
                                  ),
                                  MangrinSectionCard(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      children: [
                                        for (var j = 0;
                                            j < section.tiles.length;
                                            j++) ...[
                                          if (j > 0)
                                            Divider(
                                              height: 1,
                                              thickness: 0.7,
                                              indent: 66,
                                              endIndent: 16,
                                              color: colors.borderSubtle
                                                  .withValues(alpha: 0.45),
                                            ),
                                          section.tiles[j],
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionIconBadge extends StatelessWidget {
  const _SectionIconBadge({
    required this.colors,
    required this.icon,
    this.destructive = false,
  });

  final MangrinColors colors;
  final IconData icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: destructive ? colors.primaryTint : colors.surfaceControl,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        color: destructive ? colors.primaryInk : colors.primary,
        size: 20,
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.colors,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final MangrinColors colors;
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _SectionIconBadge(
                colors: colors,
                icon: icon,
                destructive: destructive,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: destructive
                            ? colors.primaryInk
                            : colors.onBackground,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1.5),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w600,
                          color: colors.mutedInk,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: destructive ? colors.primaryInk : colors.mutedInk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.colors,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.enabled = true,
  });

  final MangrinColors colors;
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.48,
      duration: MangrinSpecs.fastAnim,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            _SectionIconBadge(colors: colors, icon: icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 1.5),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                        color: colors.mutedInk,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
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
