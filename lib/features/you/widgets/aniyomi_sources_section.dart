import 'dart:io';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' as deb;
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/services/mihon_extension_service.dart';
import '../../shell/widgets/mangrin_controls.dart';
import '../../shell/widgets/mangrin_motion.dart';
import 'extension_settings_sheet.dart';

/// Sleek, toggle-gated Aniyomi / Mihon panel inside `SourcesScreen`.
///
/// The Aniyomi runtime plugin is installed lazily only when the user switches
/// this toggle ON. All repository and extension cards collapse cleanly when OFF.
/// Multi-language extensions are grouped under one main extension entry with
/// expandable per-language controls and in-app extension settings.
class AniyomiSourcesSection extends StatefulWidget {
  const AniyomiSourcesSection({
    super.key,
    required this.prefs,
    required this.service,
    required this.searchQuery,
    required this.showExtensionCards,
  });

  final AppPreferencesRepository prefs;
  final MihonExtensionService service;
  final String searchQuery;
  final bool showExtensionCards;

  @override
  State<AniyomiSourcesSection> createState() => _AniyomiSourcesSectionState();
}

class _AniyomiSourcesSectionState extends State<AniyomiSourcesSection> {
  final TextEditingController _repoUrlCtrl = TextEditingController();
  final TextEditingController _extFilterCtrl = TextEditingController();
  final Set<String> _expandedGroups = {};
  bool _addingRepo = false;
  bool _refreshing = false;
  String _extFilter = '';

  @override
  void dispose() {
    _repoUrlCtrl.dispose();
    _extFilterCtrl.dispose();
    super.dispose();
  }

  Future<void> _onToggle(bool value) async {
    await widget.prefs.setAniyomiEnabled(value);
    if (!mounted) return;
    if (!value) {
      showMangrinSnackBar(
        context,
        'Aniyomi / Mihon disabled',
        tone: MangrinToastTone.info,
      );
      return;
    }
    final ok = await widget.service.enableAndInstallPlugin();
    if (!mounted) return;
    if (ok) {
      showMangrinSnackBar(
        context,
        'Aniyomi / Mihon ready',
        tone: MangrinToastTone.success,
      );
    } else {
      final err = widget.service.pluginError ??
          widget.service.lastError ??
          'Could not set up Aniyomi / Mihon plugin.';
      showMangrinSnackBar(context, err, isError: true);
    }
  }

  Future<void> _retrySetup() async {
    final ok = await widget.service.enableAndInstallPlugin();
    if (!mounted) return;
    if (ok) {
      showMangrinSnackBar(
        context,
        'Aniyomi / Mihon ready',
        tone: MangrinToastTone.success,
      );
    } else {
      showMangrinSnackBar(
        context,
        widget.service.pluginError ??
            widget.service.lastError ??
            'Plugin install failed',
        isError: true,
      );
    }
  }

  Future<void> _addRepo() async {
    final url = _repoUrlCtrl.text.trim();
    if (url.isEmpty || _addingRepo) return;
    setState(() => _addingRepo = true);
    try {
      await widget.service.addRepo(url);
      if (!mounted) return;
      _repoUrlCtrl.clear();
      showMangrinSnackBar(
        context,
        'Repository added',
        tone: MangrinToastTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _addingRepo = false);
    }
  }

  Future<void> _removeRepo(deb.Repo repo) async {
    await widget.service.removeRepo(repo);
    if (!mounted) return;
    showMangrinSnackBar(context, 'Repository removed');
  }

  Future<void> _refreshRepos() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.service.refreshRepos();
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Extensions refreshed',
        tone: MangrinToastTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _installExtension(deb.Source src, String label) async {
    try {
      await widget.service.installExtension(src);
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Installed $label',
        tone: MangrinToastTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    }
  }

  Future<void> _updateExtension(deb.Source src, String label) async {
    try {
      await widget.service.updateExtension(src);
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Updated $label',
        tone: MangrinToastTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    }
  }

  Future<void> _uninstallExtension(deb.Source src, String label) async {
    try {
      await widget.service.uninstallExtension(src);
      if (!mounted) return;
      showMangrinSnackBar(context, 'Removed $label');
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    }
  }

  void _openSettings(AniyomiExtensionGroup group, deb.Source source) {
    ExtensionSettingsSheet.show(
      context,
      group: group,
      initialSource: source,
      service: widget.service,
    );
  }

  void _toggleExpanded(String groupKey) {
    setState(() {
      if (!_expandedGroups.remove(groupKey)) {
        _expandedGroups.add(groupKey);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final enabled = widget.prefs.aniyomiEnabled;
    final svc = widget.service;
    final q = widget.searchQuery;
    final targetLang = MihonExtensionService.resolveTargetLanguage(
      prefs: widget.prefs,
    );

    bool matches(String text) => q.isEmpty || text.toLowerCase().contains(q);

    final showToggle = matches('aniyomi mihon tachiyomi extension repo plugin');
    final showBody = enabled && widget.showExtensionCards;
    final showRepos =
        showBody && matches('repositories repo index url add refresh');
    final showInstalled =
        showBody && matches('installed extensions enable disable default');
    final showAvailable =
        showBody && matches('available extensions browse install search');

    final installedGroups = svc.installedGroups(prefs: widget.prefs);
    final allAvailableGroups = svc.availableGroups(prefs: widget.prefs);

    final localFilter = _extFilter.trim().toLowerCase();
    final filteredAvailable = allAvailableGroups.where((g) {
      if (localFilter.isEmpty) return true;
      final hay = [
        g.displayName,
        g.pkgName ?? '',
        ...g.languages,
      ].join(' ').toLowerCase();
      return hay.contains(localFilter);
    }).toList(growable: false);
    final visibleAvailable = filteredAvailable.take(40).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showToggle) ...[
          MangrinSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Aniyomi / Mihon',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ),
                              if (enabled &&
                                  (svc.isPluginDownloading ||
                                      svc.isInitializing)) ...[
                                const SizedBox(width: 8),
                                MangrinBadge(
                                  label: svc.isPluginDownloading
                                      ? 'INSTALLING'
                                      : 'STARTING',
                                  tone: MangrinTone.primary,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            enabled
                                ? 'Active language: ${targetLang.toUpperCase()} • Grouped by extension.'
                                : 'Off by default. Plugin installs only when enabled.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      key: const ValueKey('aniyomi_toggle'),
                      value: enabled,
                      onChanged: _onToggle,
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: MangrinSpecs.normalAnim,
                  curve: MangrinCurves.expressive,
                  alignment: Alignment.topCenter,
                  child: !enabled
                      ? const SizedBox.shrink()
                      : (svc.isPluginDownloading || svc.isInitializing)
                          ? Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      minHeight: 6,
                                      value: svc.isPluginDownloading &&
                                              svc.pluginProgress > 0
                                          ? svc.pluginProgress.clamp(0.0, 1.0)
                                          : null,
                                      color: colors.primary,
                                      backgroundColor: colors.tertiary
                                          .withValues(alpha: 0.14),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    svc.isPluginDownloading
                                        ? 'Installing Aniyomi plugin${svc.pluginProgress > 0 ? ' (${(svc.pluginProgress * 100).round()}%)' : '...'}'
                                        : 'Initializing extension runtime...',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : (svc.pluginError != null ||
                                  (svc.lastError != null &&
                                      !svc.isPluginInstalled))
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          svc.pluginError ??
                                              svc.lastError ??
                                              'Plugin unavailable',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: colors.primaryInk,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      MangrinPillButton(
                                        label: 'Retry',
                                        size: MangrinButtonSize.compact,
                                        icon: Icons.refresh_rounded,
                                        onPressed: _retrySetup,
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        AnimatedSize(
          duration: MangrinSpecs.normalAnim,
          curve: MangrinCurves.expressive,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: MangrinSpecs.fastAnim,
            switchInCurve: MangrinCurves.expressive,
            switchOutCurve: MangrinCurves.exit,
            child: !showBody
                ? const SizedBox.shrink(key: ValueKey('aniyomi_hidden'))
                : Column(
                    key: const ValueKey('aniyomi_body'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showRepos) ...[
                        MangrinSectionCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Repositories',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Refresh repositories',
                                    onPressed: _refreshing || svc.isLoadingRepo
                                        ? null
                                        : _refreshRepos,
                                    icon: _refreshing || svc.isLoadingRepo
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: colors.primary,
                                            ),
                                          )
                                        : Icon(
                                            Icons.refresh_rounded,
                                            size: 20,
                                            color: colors.primary,
                                          ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _repoUrlCtrl,
                                      keyboardType: TextInputType.url,
                                      textInputAction: TextInputAction.done,
                                      onSubmitted: (_) => _addRepo(),
                                      decoration: const InputDecoration(
                                        hintText:
                                            'https://.../index.min.json',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  MangrinPillButton(
                                    label: _addingRepo ? 'Adding' : 'Add',
                                    size: MangrinButtonSize.compact,
                                    onPressed: _addingRepo ? null : _addRepo,
                                  ),
                                ],
                              ),
                              if (svc.repos.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                for (var i = 0; i < svc.repos.length; i++) ...[
                                  _RepoRow(
                                    repo: svc.repos[i],
                                    active: svc.activeRepo?.url ==
                                        svc.repos[i].url,
                                    colors: colors,
                                    onSelect: () =>
                                        svc.selectRepo(svc.repos[i]),
                                    onRemove: () => _removeRepo(svc.repos[i]),
                                  ),
                                  if (i < svc.repos.length - 1)
                                    Divider(
                                      height: 12,
                                      color: colors.tertiary
                                          .withValues(alpha: 0.14),
                                    ),
                                ],
                              ] else ...[
                                const SizedBox(height: 10),
                                Text(
                                  'No repositories added yet.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.mutedInk,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (showInstalled) ...[
                        MangrinSectionCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Installed Extensions',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                  ),
                                  if (svc.isLoadingInstalled)
                                    SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.primary,
                                      ),
                                    )
                                  else
                                    MangrinBadge(
                                      label: '${installedGroups.length}',
                                      tone: MangrinTone.neutral,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (installedGroups.isEmpty)
                                Text(
                                  'No extensions installed yet.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.mutedInk,
                                  ),
                                )
                              else
                                for (var i = 0;
                                    i < installedGroups.length;
                                    i++) ...[
                                  _InstalledGroupRow(
                                    group: installedGroups[i],
                                    preferredLang: targetLang,
                                    expanded: _expandedGroups
                                        .contains(installedGroups[i].groupKey),
                                    service: svc,
                                    colors: colors,
                                    onToggleExpand: () => _toggleExpanded(
                                      installedGroups[i].groupKey,
                                    ),
                                    onOpenSettings: (src) => _openSettings(
                                      installedGroups[i],
                                      src,
                                    ),
                                    onUpdate: (src) => _updateExtension(
                                      src,
                                      installedGroups[i].displayName,
                                    ),
                                    onUninstall: (src) => _uninstallExtension(
                                      src,
                                      installedGroups[i].displayName,
                                    ),
                                  ),
                                  if (i < installedGroups.length - 1)
                                    Divider(
                                      height: 14,
                                      color: colors.tertiary
                                          .withValues(alpha: 0.14),
                                    ),
                                ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (showAvailable &&
                          (svc.repos.isNotEmpty ||
                              allAvailableGroups.isNotEmpty)) ...[
                        MangrinSectionCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Available Extensions',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                  ),
                                  if (svc.isLoadingAvailable)
                                    SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.primary,
                                      ),
                                    )
                                  else
                                    MangrinBadge(
                                      label: '${filteredAvailable.length}',
                                      tone: MangrinTone.neutral,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _extFilterCtrl,
                                onChanged: (v) =>
                                    setState(() => _extFilter = v),
                                decoration: const InputDecoration(
                                  hintText: 'Filter extensions or language...',
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    size: 18,
                                  ),
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (visibleAvailable.isEmpty)
                                Text(
                                  svc.isLoadingAvailable
                                      ? 'Loading repository index...'
                                      : 'No extensions match your filter.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.mutedInk,
                                  ),
                                )
                              else ...[
                                for (var i = 0;
                                    i < visibleAvailable.length;
                                    i++) ...[
                                  _AvailableGroupRow(
                                    group: visibleAvailable[i],
                                    preferredLang: targetLang,
                                    progress: svc.installProgressOf(
                                      visibleAvailable[i].primarySource.id,
                                    ),
                                    colors: colors,
                                    onInstall: () => _installExtension(
                                      visibleAvailable[i].sourceForLanguage(
                                            targetLang,
                                          ) ??
                                          visibleAvailable[i].primarySource,
                                      visibleAvailable[i].displayName,
                                    ),
                                  ),
                                  if (i < visibleAvailable.length - 1)
                                    Divider(
                                      height: 12,
                                      color: colors.tertiary
                                          .withValues(alpha: 0.14),
                                    ),
                                ],
                                if (filteredAvailable.length >
                                    visibleAvailable.length) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'Showing ${visibleAvailable.length} of ${filteredAvailable.length}. Filter to narrow results.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _RepoRow extends StatelessWidget {
  const _RepoRow({
    required this.repo,
    required this.active,
    required this.colors,
    required this.onSelect,
    required this.onRemove,
  });

  final deb.Repo repo;
  final bool active;
  final MangrinColors colors;
  final VoidCallback onSelect;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = (repo.name?.trim().isNotEmpty == true)
        ? repo.name!.trim()
        : repo.url;
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(
              active ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 18,
              color: active ? colors.primary : colors.mutedInk,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  Text(
                    [
                      if (repo.extensions != null &&
                          repo.extensions!.isNotEmpty)
                        '${repo.extensions} extensions',
                      repo.url,
                    ].join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.mutedInk,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove repository',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: colors.mutedInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InstalledGroupRow extends StatelessWidget {
  const _InstalledGroupRow({
    required this.group,
    required this.preferredLang,
    required this.expanded,
    required this.service,
    required this.colors,
    required this.onToggleExpand,
    required this.onOpenSettings,
    required this.onUpdate,
    required this.onUninstall,
  });

  final AniyomiExtensionGroup group;
  final String preferredLang;
  final bool expanded;
  final MihonExtensionService service;
  final MangrinColors colors;
  final VoidCallback onToggleExpand;
  final ValueChanged<deb.Source> onOpenSettings;
  final ValueChanged<deb.Source> onUpdate;
  final ValueChanged<deb.Source> onUninstall;

  @override
  Widget build(BuildContext context) {
    final activeSource =
        group.sourceForLanguage(preferredLang) ?? group.primarySource;
    final disabled = service.isGroupDisabled(group);
    final isDefault = service.isDefaultGroup(group);

    final subtitleParts = <String>[
      if (group.isMultiLanguage)
        '${group.languages.length} langs'
      else if (group.languages.isNotEmpty)
        group.languages.first.toUpperCase(),
      if ((group.version ?? '').isNotEmpty) 'v${group.version}',
      if (isDefault) 'DEFAULT',
      if (disabled) 'DISABLED',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: group.isMultiLanguage ? onToggleExpand : null,
          child: Row(
            children: [
              _ExtensionAvatar(
                name: group.displayName,
                iconUrl: group.iconUrl,
                colors: colors,
                muted: disabled,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            group.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: disabled
                                  ? colors.mutedInk
                                  : colors.onBackground,
                            ),
                          ),
                        ),
                        if (group.isMultiLanguage) ...[
                          const SizedBox(width: 4),
                          Icon(
                            expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: colors.mutedInk,
                          ),
                        ],
                      ],
                    ),
                    Text(
                      subtitleParts.join(' • '),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDefault ? colors.secondaryInk : colors.mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
              if (group.hasUpdate)
                IconButton(
                  tooltip: 'Update extension',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onUpdate(activeSource),
                  icon: Icon(
                    Icons.system_update_alt_rounded,
                    size: 19,
                    color: colors.primary,
                  ),
                ),
              IconButton(
                tooltip: isDefault ? 'Unset default' : 'Set as default',
                visualDensity: VisualDensity.compact,
                onPressed: (activeSource.id ?? '').isEmpty
                    ? null
                    : () => service.setDefaultExtension(activeSource.id),
                icon: Icon(
                  isDefault ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 19,
                  color: isDefault ? colors.secondary : colors.mutedInk,
                ),
              ),
              IconButton(
                tooltip: 'Extension settings',
                visualDensity: VisualDensity.compact,
                onPressed: () => onOpenSettings(activeSource),
                icon: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: colors.tertiary,
                ),
              ),
              IconButton(
                tooltip: disabled ? 'Enable extension' : 'Disable extension',
                visualDensity: VisualDensity.compact,
                onPressed: () => service.toggleGroupDisabled(group),
                icon: Icon(
                  disabled
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: disabled ? colors.mutedInk : colors.onBackground,
                ),
              ),
              IconButton(
                tooltip: 'Uninstall extension',
                visualDensity: VisualDensity.compact,
                onPressed: () => onUninstall(activeSource),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: colors.primaryInk,
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: MangrinSpecs.normalAnim,
          curve: MangrinCurves.expressive,
          alignment: Alignment.topCenter,
          child: !group.isMultiLanguage || !expanded
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(44, 8, 4, 2),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final src in group.sources)
                        _LanguageVariantChip(
                          source: src,
                          disabled: service.isExtensionDisabled(src.id),
                          isPreferred:
                              MihonExtensionService.normalizeLangCode(src.lang) ==
                                  MihonExtensionService.normalizeLangCode(
                                    preferredLang,
                                  ),
                          onTap: () {
                            if ((src.id ?? '').isNotEmpty) {
                              service.toggleExtensionDisabled(src.id!);
                            }
                          },
                          onLongPress: () => onOpenSettings(src),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _LanguageVariantChip extends StatelessWidget {
  const _LanguageVariantChip({
    required this.source,
    required this.disabled,
    required this.isPreferred,
    required this.onTap,
    required this.onLongPress,
  });

  final deb.Source source;
  final bool disabled;
  final bool isPreferred;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final label = (source.lang ?? 'all').toUpperCase();
    return GestureDetector(
      onLongPress: onLongPress,
      child: MangrinSelectChip(
        label: isPreferred ? '$label ★' : label,
        dense: true,
        selected: !disabled,
        onTap: onTap,
      ),
    );
  }
}

class _AvailableGroupRow extends StatelessWidget {
  const _AvailableGroupRow({
    required this.group,
    required this.preferredLang,
    required this.progress,
    required this.colors,
    required this.onInstall,
  });

  final AniyomiExtensionGroup group;
  final String preferredLang;
  final double? progress;
  final MangrinColors colors;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final installing = progress != null;
    final langLabel = group.isMultiLanguage
        ? '${group.languages.length} langs (${group.languages.take(3).map((l) => l.toUpperCase()).join(', ')}${group.languages.length > 3 ? '…' : ''})'
        : (group.languages.isNotEmpty
            ? group.languages.first.toUpperCase()
            : '');
    return Row(
      children: [
        _ExtensionAvatar(
          name: group.displayName,
          iconUrl: group.iconUrl,
          colors: colors,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              Text(
                [
                  if (langLabel.isNotEmpty) langLabel,
                  if ((group.version ?? '').isNotEmpty) 'v${group.version}',
                  if (group.isNsfw) '18+',
                ].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: group.isNsfw ? colors.primaryInk : colors.mutedInk,
                ),
              ),
            ],
          ),
        ),
        if (installing)
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              value: progress! > 0 && progress! < 1 ? progress : null,
              color: colors.primary,
            ),
          )
        else
          MangrinPillButton(
            label: 'Install',
            size: MangrinButtonSize.compact,
            onPressed: onInstall,
          ),
      ],
    );
  }
}

class _ExtensionAvatar extends StatelessWidget {
  const _ExtensionAvatar({
    required this.name,
    required this.colors,
    this.iconUrl,
    this.muted = false,
  });

  final String name;
  final String? iconUrl;
  final MangrinColors colors;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final ch = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
    final fallback = Center(
      child: Text(
        ch,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w900,
          color: muted ? colors.mutedInk : colors.primaryInk,
        ),
      ),
    );
    final raw = iconUrl?.trim();
    Widget child = fallback;
    if (raw != null && raw.isNotEmpty) {
      if (raw.startsWith('http://') || raw.startsWith('https://')) {
        child = Image.network(
          raw,
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      } else if (File(raw).existsSync()) {
        child = Image.file(
          File(raw),
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      }
    }
    return Opacity(
      opacity: muted ? 0.55 : 1.0,
      child: Container(
        width: 36,
        height: 36,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: muted
              ? colors.tertiary.withValues(alpha: 0.12)
              : colors.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(11),
        ),
        child: child,
      ),
    );
  }
}
