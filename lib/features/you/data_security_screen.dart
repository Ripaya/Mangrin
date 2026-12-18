import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/app_lock_service.dart';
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
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository library;
  final LockAuthenticator authenticator;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
    required LibraryRepository library,
    required LockAuthenticator authenticator,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DataSecurityScreen(
          prefs: prefs,
          library: library,
          authenticator: authenticator,
        ),
      ),
    );
  }

  @override
  State<DataSecurityScreen> createState() => _DataSecurityScreenState();
}

class _DataSecurityScreenState extends State<DataSecurityScreen> {
  late final HeaderSearchController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Data', 'Security'],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _backupData() async {
    final bytes = widget.prefs.exportBinaryBackup(widget.library);
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Backup Data',
      fileName: 'mangrin_backup_$stamp.mgb',
      bytes: bytes,
    );
    if (!mounted || uri == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Backup saved')),
    );
  }

  Future<void> _restoreData() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Restore Data',
      type: FileType.any,
    );
    if (files.isEmpty) return;
    try {
      final bytes = await files.first.readAsBytes();
      await widget.prefs.restoreBinaryBackup(bytes, widget.library);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Data restored')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _togglePasswordLock(bool enable) async {
    if (enable) {
      final supported = await widget.authenticator.isDeviceSupported();
      if (!supported) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Device lock unavailable')),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Biometrics unavailable')),
        );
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
        listenable: Listenable.merge([widget.prefs, _searchController]),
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
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                sliver: SliverList.separated(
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
    return Material(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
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
              Icon(Icons.chevron_right_rounded, color: colors.tertiary),
            ],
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
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(22),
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
              activeThumbColor: colors.primary,
              onChanged: enabled ? onChanged : null,
            ),
          ],
        ),
      ),
    );
  }
}
