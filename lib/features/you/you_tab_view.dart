import 'dart:ui';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/app_lock_service.dart';
import '../shell/widgets/mangrin_header.dart';
import 'data_security_screen.dart';
import 'settings_screen.dart';

/// You tab featuring morphed "You" header, local PFP & display name, and
/// Accounts (disabled), Settings, Data & Security, and About (disabled).
class YouTabView extends StatefulWidget {
  const YouTabView({
    super.key,
    required this.prefs,
    required this.library,
    required this.authenticator,
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository library;
  final LockAuthenticator authenticator;

  @override
  State<YouTabView> createState() => _YouTabViewState();
}

class _YouTabViewState extends State<YouTabView> {
  String _searchQuery = '';

  void _openYouSearch() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.30),
                  ),
                ),
                child: TextField(
                  autofocus: true,
                  controller: TextEditingController(text: _searchQuery)
                    ..selection = TextSelection.collapsed(
                      offset: _searchQuery.length,
                    ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon:
                        Icon(Icons.search_rounded, color: colors.primary),
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(() => _searchQuery = '');
                        Navigator.of(context).pop();
                      },
                      icon: Icon(Icons.close_rounded, color: colors.tertiary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openPfpOptions() {
    final colors = MangrinColors.of(context);
    final hasPfp = widget.prefs.pfpBytes != null;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.28),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: Icon(Icons.photo_library_rounded,
                        color: colors.primary),
                    title: Text(
                      'Change Photo',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      final picked = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        maxWidth: 512,
                        maxHeight: 512,
                        imageQuality: 85,
                      );
                      if (picked == null) return;
                      final bytes = await picked.readAsBytes();
                      await widget.prefs.setProfilePicture(bytes);
                    },
                  ),
                  if (hasPfp)
                    ListTile(
                      leading:
                          Icon(Icons.delete_outline_rounded, color: colors.primary),
                      title: Text(
                        'Remove Photo',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                      onTap: () async {
                        Navigator.of(context).pop();
                        await widget.prefs.setProfilePicture(null);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editName() async {
    final colors = MangrinColors.of(context);
    final controller = TextEditingController(text: widget.prefs.displayName);

    final result = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.28),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Name',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    onSubmitted: (v) => Navigator.of(context).pop(v),
                    decoration: const InputDecoration(hintText: 'Name'),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          'Cancel',
                          style: TextStyle(color: colors.tertiary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(context).pop(controller.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    controller.dispose();
    if (result != null) {
      await widget.prefs.setDisplayName(result);
    }
  }

  bool _matches(String label) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return label.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return ListenableBuilder(
      listenable: widget.prefs,
      builder: (context, _) {
        final pfp = widget.prefs.pfpBytes;

        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            MangrinSliverHeader(
              primaryPrefix: 'Yo',
              contrastSuffix: 'u',
              underlineFromPrefix: 'Yo',
              wordmarkKey: const ValueKey('you_wordmark'),
              onSearchTap: _openYouSearch,
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 112),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (_searchQuery.trim().isEmpty) ...[
                    Center(
                      child: GestureDetector(
                        onTap: _openPfpOptions,
                        child: Container(
                          width: 108,
                          height: 108,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.surfaceElevated,
                            border: Border.all(
                              color: colors.tertiary.withValues(alpha: 0.45),
                              width: 2,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: pfp != null
                              ? Image.memory(pfp, fit: BoxFit.cover)
                              : Icon(
                                  Icons.person_rounded,
                                  size: 48,
                                  color: colors.tertiary,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: GestureDetector(
                        onTap: _editName,
                        child: Text(
                          widget.prefs.displayName,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                  ],
                  if (_matches('Accounts')) ...[
                    _YouMenuButton(
                      colors: colors,
                      icon: Icons.manage_accounts_rounded,
                      title: 'Accounts',
                      enabled: false,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_matches('Settings')) ...[
                    _YouMenuButton(
                      colors: colors,
                      icon: Icons.tune_rounded,
                      title: 'Settings',
                      enabled: true,
                      onTap: () =>
                          SettingsScreen.open(context, prefs: widget.prefs),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_matches('Data & Security')) ...[
                    _YouMenuButton(
                      colors: colors,
                      icon: Icons.shield_outlined,
                      title: 'Data & Security',
                      enabled: true,
                      onTap: () => DataSecurityScreen.open(
                        context,
                        prefs: widget.prefs,
                        library: widget.library,
                        authenticator: widget.authenticator,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_matches('About'))
                    _YouMenuButton(
                      colors: colors,
                      icon: Icons.info_outline_rounded,
                      title: 'About',
                      enabled: false,
                    ),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _YouMenuButton extends StatelessWidget {
  const _YouMenuButton({
    required this.colors,
    required this.icon,
    required this.title,
    required this.enabled,
    this.onTap,
  });

  final MangrinColors colors;
  final IconData icon;
  final String title;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: enabled ? colors.primary : colors.tertiary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                ),
                Icon(
                  enabled
                      ? Icons.chevron_right_rounded
                      : Icons.lock_outline_rounded,
                  size: 20,
                  color: colors.tertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
