import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../data/models/reading_status.dart';
import '../../data/plugins/plugin_registry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/app_lock_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_glass.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_image.dart';
import '../shell/widgets/mangrin_motion.dart';
import '../shell/widgets/service_brand_icon.dart';
import '../history/history_screen.dart';
import 'about_screen.dart';
import 'accounts_screen.dart';
import 'data_security_screen.dart';
import 'mahomi_screen.dart';
import 'settings_screen.dart';

/// You tab featuring morphed "You" header, deep search across You & sub-screens,
/// local PFP & display name, Accounts, Mahomi, Settings, Data & Security, and About.
class YouTabView extends StatefulWidget {
  const YouTabView({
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

  @override
  State<YouTabView> createState() => _YouTabViewState();
}

class _YouTabViewState extends State<YouTabView> {
  late final HeaderSearchController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const [
        'All',
        'Accounts',
        'Plugins',
        'Mahomi',
        'History',
        'Settings',
        'Data & Security',
        'About',
      ],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openPfpOptions() {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasPfp = widget.prefs.pfpBytes != null;

    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
          blurSigma: 12,
          tintColor: isDark ? colors.surfaceElevated : colors.background,
          tintOpacity: isDark ? 0.84 : 0.88,
          rimWidth: 0.0,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.08),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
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
                  try {
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 512,
                      maxHeight: 512,
                      imageQuality: 85,
                    );
                    if (picked == null) return;
                    final bytes = await picked.readAsBytes();
                    await widget.prefs.setProfilePicture(bytes);
                  } catch (_) {
                    if (!mounted) return;
                    showMangrinSnackBar(
                      this.context,
                      'Could not load selected photo',
                      isError: true,
                    );
                  }
                },
              ),
              if (hasPfp)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: Icon(Icons.delete_outline_rounded,
                      color: colors.primary),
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
    );
  }

  Future<void> _editName() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(initialName: widget.prefs.displayName),
    );
    if (result != null) {
      await widget.prefs.setDisplayName(result);
    }
  }

  late final AniListAuthService _anilistAuth =
      widget.anilistAuth ?? AniListAuthService();

  List<_YouSearchItem> _deepSearchIndex() {
    void openAccounts() => AccountsScreen.open(
          context,
          prefs: widget.prefs,
          library: widget.library,
          anilistAuth: _anilistAuth,
        );
    void openSettings() => SettingsScreen.open(
          context,
          prefs: widget.prefs,
          library: widget.library,
        );
    void openDataSecurity() => DataSecurityScreen.open(
          context,
          prefs: widget.prefs,
          library: widget.library,
          authenticator: widget.authenticator,
          anilistAuth: _anilistAuth,
        );
    void openAbout() => AboutScreen.open(context, prefs: widget.prefs);

    return [
      _YouSearchItem(
        title: 'Accounts',
        section: 'Accounts',
        icon: Icons.manage_accounts_rounded,
        onTap: openAccounts,
      ),
      _YouSearchItem(
        title: 'AniList Account & Sync',
        section: 'Accounts',
        icon: Icons.auto_awesome_rounded,
        leadingWidget: const ServiceBrandIcon(
          brand: ServiceBrand.anilist,
          size: 22,
        ),
        onTap: openAccounts,
      ),
      _YouSearchItem(
        title: 'Plugins',
        section: 'Plugins',
        icon: Icons.extension_outlined,
        onTap: () => PluginsScreen.open(context, prefs: widget.prefs),
      ),
      _YouSearchItem(
        title: 'Aniyomi / Mihon Extensions',
        section: 'Plugins',
        icon: Icons.extension_rounded,
        onTap: () => PluginsScreen.open(context, prefs: widget.prefs),
      ),
      _YouSearchItem(
        title: 'Plugin Priority',
        section: 'Plugins',
        icon: Icons.low_priority_rounded,
        onTap: () => PluginsScreen.open(context, prefs: widget.prefs),
      ),
      _YouSearchItem(
        title: 'Repositories',
        section: 'Plugins',
        icon: Icons.source_rounded,
        onTap: () => PluginsScreen.open(context, prefs: widget.prefs),
      ),
      _YouSearchItem(
        title: 'History',
        section: 'History',
        icon: Icons.history_rounded,
        onTap: () => HistoryScreen.open(
          context,
          library: widget.library,
          prefs: widget.prefs,
          anilistAuth: _anilistAuth,
        ),
      ),
      _YouSearchItem(
        title: 'Settings',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Theme',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Preferred format',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Auto-complete on finish',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Auto-expire updates',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'MAL RSS news',
        section: 'Settings',
        icon: Icons.tune_rounded,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Download ahead',
        section: 'Settings',
        icon: Icons.download_for_offline_outlined,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Chapter notifications',
        section: 'Settings',
        icon: Icons.notifications_active_outlined,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Check frequency',
        section: 'Settings',
        icon: Icons.notifications_active_outlined,
        onTap: openSettings,
      ),
      _YouSearchItem(
        title: 'Data & Security',
        section: 'Data & Security',
        icon: Icons.shield_outlined,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'Backup Data',
        section: 'Data & Security',
        icon: Icons.upload_file_rounded,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'Restore Data',
        section: 'Data & Security',
        icon: Icons.download_rounded,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'Use password to Unlock',
        section: 'Data & Security',
        icon: Icons.lock_outline_rounded,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'Use biometrics to Unlock',
        section: 'Data & Security',
        icon: Icons.fingerprint_rounded,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'Delete All Data',
        section: 'Data & Security',
        icon: Icons.delete_forever_rounded,
        onTap: openDataSecurity,
      ),
      _YouSearchItem(
        title: 'About',
        section: 'About',
        icon: Icons.info_outline_rounded,
        onTap: openAbout,
      ),
      _YouSearchItem(
        title: 'Updates',
        section: 'About',
        icon: Icons.system_update_alt_rounded,
        onTap: openAbout,
      ),
      _YouSearchItem(
        title: '${PluginRegistry.shared.bundlePluginName} Beta',
        section: 'Plugins',
        icon: Icons.auto_awesome_mosaic_outlined,
        onTap: () => PluginsScreen.open(context, prefs: widget.prefs),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.prefs,
        widget.library,
        _searchController,
      ]),
      builder: (context, _) {
        final pfp = widget.prefs.pfpBytes;
        final stackEntries = widget.library.entries;
        final readingCount = stackEntries
            .where((e) => e.status == ReadingStatus.reading)
            .length;
        final completedCount = stackEntries
            .where((e) => e.status == ReadingStatus.completed)
            .length;
        final chaptersTotal = stackEntries.fold<double>(
          0,
          (sum, e) => sum + e.chaptersRead,
        );
        final searchMode = _searchController.isActive;
        final q = _searchController.query.trim().toLowerCase();
        final filter = _searchController.activeFilter;

        final searchResults = searchMode
            ? _deepSearchIndex().where((item) {
                if (filter != null &&
                    filter != 'All' &&
                    item.section != filter) {
                  return false;
                }
                if (q.isEmpty) return true;
                return item.title.toLowerCase().contains(q) ||
                    item.section.toLowerCase().contains(q);
              }).toList()
            : const <_YouSearchItem>[];

        if (_searchController.activeSort == 'A–Z') {
          searchResults.sort((a, b) => a.title.compareTo(b.title));
        }

        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            MangrinSliverHeader(
              searchController: _searchController,
              primaryPrefix: 'Yo',
              contrastSuffix: 'u',
              underlineFromPrefix: 'Yo',
              wordmarkKey: const ValueKey('you_wordmark'),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                100 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate(
                  searchMode
                      ? (searchResults.isEmpty
                          ? [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 48,
                                ),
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
                            ]
                          : searchResults
                              .map(
                                (r) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _YouMenuButton(
                                    colors: colors,
                                    icon: r.icon,
                                    leadingWidget: r.leadingWidget,
                                    title: r.title,
                                    trailingLabel: r.section,
                                    enabled: true,
                                    onTap: r.onTap,
                                  ),
                                ),
                              )
                              .toList())
                      : [
                          Center(
                            child: MangrinPressScale(
                              pressedScale: 0.93,
                              child: GestureDetector(
                                onTap: _openPfpOptions,
                                child: Container(
                                  width: 108,
                                  height: 108,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.surfaceElevated,
                                    border: Border.all(
                                      color: colors.tertiary
                                          .withValues(alpha: 0.45),
                                      width: 2,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: MangrinAvatar(
                                    bytes: pfp,
                                    size: 108,
                                    fallbackIconSize: 48,
                                  ),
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
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          MangrinEntrance(
                            delayIndex: 0,
                            child: _ReadingStatsRow(
                              colors: colors,
                              titles: stackEntries.length,
                              reading: readingCount,
                              completed: completedCount,
                              chapters: chaptersTotal.floor(),
                            ),
                          ),
                          const SizedBox(height: 20),
                          MangrinEntrance(
                            delayIndex: 1,
                            child: _YouMenuButton(
                              colors: colors,
                              icon: Icons.manage_accounts_rounded,
                              title: 'Accounts',
                              enabled: true,
                              onTap: () => AccountsScreen.open(
                                context,
                                prefs: widget.prefs,
                                library: widget.library,
                                anilistAuth: _anilistAuth,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          MangrinEntrance(
                            delayIndex: 2,
                            child: _YouMenuButton(
                              colors: colors,
                              icon: Icons.extension_outlined,
                              title: 'Plugins',
                              enabled: true,
                              onTap: () => PluginsScreen.open(
                                context,
                                prefs: widget.prefs,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          MangrinEntrance(
                            delayIndex: 3,
                            child: _YouMenuButton(
                              colors: colors,
                              icon: Icons.history_rounded,
                              title: 'History',
                              enabled: true,
                              onTap: () => HistoryScreen.open(
                                context,
                                library: widget.library,
                                prefs: widget.prefs,
                                anilistAuth: _anilistAuth,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          MangrinEntrance(
                            delayIndex: 4,
                            child: _YouMenuButton(
                              colors: colors,
                              icon: Icons.tune_rounded,
                              title: 'Settings',
                              enabled: true,
                              onTap: () => SettingsScreen.open(
                                context,
                                prefs: widget.prefs,
                                library: widget.library,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          MangrinEntrance(
                            delayIndex: 5,
                            child: _YouMenuButton(
                              colors: colors,
                              icon: Icons.shield_outlined,
                              title: 'Data & Security',
                              enabled: true,
                              onTap: () => DataSecurityScreen.open(
                                context,
                                prefs: widget.prefs,
                                library: widget.library,
                                authenticator: widget.authenticator,
                                anilistAuth: _anilistAuth,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _YouMenuButton(
                            colors: colors,
                            icon: Icons.info_outline_rounded,
                            title: 'About',
                            enabled: true,
                            onTap: () => AboutScreen.open(
                              context,
                              prefs: widget.prefs,
                            ),
                          ),
                        ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ReadingStatsRow extends StatelessWidget {
  const _ReadingStatsRow({
    required this.colors,
    required this.titles,
    required this.reading,
    required this.completed,
    required this.chapters,
  });

  final MangrinColors colors;
  final int titles;
  final int reading;
  final int completed;
  final int chapters;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget cell(String label, int value, {Color? accent}) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: colors.surfaceElevated.withValues(
              alpha: isDark ? 0.90 : 0.92,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.045),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: value.toDouble()),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text(
                  '${v.round()}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: accent ?? colors.onBackground,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: colors.mutedInk,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        cell('Titles', titles),
        const SizedBox(width: 8),
        cell('Reading', reading, accent: colors.primaryInk),
        const SizedBox(width: 8),
        cell('Done', completed, accent: colors.secondaryInk),
        const SizedBox(width: 8),
        cell('Chapters', chapters),
      ],
    );
  }
}

class _YouSearchItem {
  const _YouSearchItem({
    required this.title,
    required this.section,
    required this.icon,
    this.leadingWidget,
    required this.onTap,
  });

  final String title;
  final String section;
  final IconData icon;
  final Widget? leadingWidget;
  final VoidCallback onTap;
}

class _YouMenuButton extends StatelessWidget {
  const _YouMenuButton({
    required this.colors,
    required this.icon,
    required this.title,
    required this.enabled,
    this.leadingWidget,
    this.trailingLabel,
    this.onTap,
  });

  final MangrinColors colors;
  final IconData icon;
  final Widget? leadingWidget;
  final String title;
  final bool enabled;
  final String? trailingLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MangrinPressScale(
      enabled: enabled,
      pressedScale: 0.975,
      child: Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
        blurSigma: 0,
        tintColor: colors.surfaceElevated,
        tintOpacity: isDark ? 0.90 : 0.92,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              child: Row(
                children: [
                  leadingWidget ??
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
                  if (trailingLabel != null) ...[
                    Text(
                      trailingLabel!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: colors.mutedInk,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    enabled
                        ? Icons.chevron_right_rounded
                        : Icons.lock_outline_rounded,
                    size: 20,
                    color: colors.mutedInk,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.84 : 0.88,
        rimWidth: 0.0,
        padding: const EdgeInsets.all(20),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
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
              controller: _controller,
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
                    style: TextStyle(color: colors.mutedInk),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_controller.text),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
