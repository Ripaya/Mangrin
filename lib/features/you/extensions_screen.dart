import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/services/mihon_extension_service.dart';
import '../../data/services/permission_control_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import 'extension_settings_screen.dart';

/// Minimal Extensions screen: engine switch, plugin install, repository
/// management, and extension install / update / delete controls.
class ExtensionsScreen extends StatefulWidget {
  const ExtensionsScreen({
    super.key,
    required this.service,
  });

  final MihonExtensionService service;

  static Future<void> open(
    BuildContext context, {
    required MihonExtensionService service,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ExtensionsScreen(service: service),
      ),
    );
  }

  @override
  State<ExtensionsScreen> createState() => _ExtensionsScreenState();
}

class _ExtensionsScreenState extends State<ExtensionsScreen> {
  late final HeaderSearchController _searchController;
  final PermissionControlService _permissions = PermissionControlService();
  final TextEditingController _repoUrlController = TextEditingController();

  Repo? _selectedRepo;
  bool _addingRepo = false;
  bool _switchingEngine = false;
  final Set<String> _busySources = {};
  final Map<String, double> _sourceProgress = {};
  final Set<String> _expandedGroups = {};
  bool _combineSubextensions = true;

  // Lightweight memoization so thousands of extensions aren't re-grouped/sorted
  // on every unrelated tick or expand/collapse tap.
  String? _cacheKey;
  List<Source> _cachedCombined = const [];
  List<ExtensionGroup> _cachedGroups = const [];

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Repos', 'Installed'],
      sortOptions: const ['Default', 'A–Z'],
    );
    widget.service.initialize();
    _permissions.refreshStatuses();
  }

  @override
  void dispose() {
    _repoUrlController.dispose();
    _permissions.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _showActionError(String prefix, Object error) {
    _showMessage('$prefix: ${MihonExtensionService.describeError(error)}');
  }

  Future<void> _addRepo() async {
    if (_addingRepo || widget.service.isRepoLoading) return;
    final url = _repoUrlController.text.trim();
    if (url.isEmpty) {
      _showMessage('Enter a repository link first.');
      return;
    }
    setState(() => _addingRepo = true);
    try {
      await widget.service.addRepo(url).drain<void>();
      if (!mounted) return;
      _repoUrlController.clear();
      final added = widget.service.repos;
      if (added.isNotEmpty) {
        setState(() => _selectedRepo = added.last);
      }
      _showMessage('Repository added');
    } catch (e) {
      _showActionError('Repo error', e);
    } finally {
      if (mounted) setState(() => _addingRepo = false);
    }
  }

  Future<void> _switchEngine(String engineId) async {
    if (_switchingEngine || widget.service.activeEngine == engineId) return;
    setState(() {
      _switchingEngine = true;
      _selectedRepo = null;
      _sourceProgress.clear();
      _busySources.clear();
    });
    try {
      await widget.service.switchEngine(engineId);
    } catch (e) {
      _showActionError('Unable to switch engine', e);
    } finally {
      if (mounted) setState(() => _switchingEngine = false);
    }
  }

  Future<void> _selectRepo(Repo? repo) async {
    if (repo == null) {
      setState(() => _selectedRepo = null);
      return;
    }
    setState(() => _selectedRepo = repo);
    try {
      await widget.service.selectRepo(repo);
    } catch (e) {
      _showActionError('Unable to load repository', e);
    }
    if (mounted) setState(() {});
  }

  Future<bool> _ensureInstallPermission() async {
    if (_permissions.isGranted(MangrinPermissionType.installPackages)) {
      return true;
    }
    final granted =
        await _permissions.request(MangrinPermissionType.installPackages);
    return granted;
  }

  Future<void> _runProgressStream(Stream<double> stream, String key) async {
    setState(() => _sourceProgress[key] = 0.0);
    await for (final progress in stream) {
      if (!mounted) continue;
      final clamped = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
      setState(() => _sourceProgress[key] = clamped);
    }
  }

  Future<void> _handleInstallOrUpdate(Source source) async {
    final service = widget.service;
    final key = service.extensionKey(source);
    if (_busySources.contains(key)) return;
    final installed = service.isSourceInstalled(source);
    final isUpdate = installed && source.hasUpdate == true;

    final granted = await _ensureInstallPermission();
    if (!granted || !mounted) return;

    setState(() => _busySources.add(key));
    try {
      final stream = isUpdate
          ? service.updateExtension(source)
          : service.installExtension(source);
      await _runProgressStream(stream, key);
      if (!mounted) return;
      _showMessage(isUpdate ? 'Extension updated' : 'Extension installed');
      setState(() {});
    } on ExtensionUpdateConflict {
      if (!mounted) return;
      final shouldReinstall = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reinstall Extension'),
          content: Text(source.name ?? 'Extension'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Reinstall'),
            ),
          ],
        ),
      );
      if (shouldReinstall != true || !mounted) return;
      try {
        await _runProgressStream(
          service.reinstallExtension(source),
          key,
        );
        if (!mounted) return;
        _showMessage('Extension reinstalled');
        setState(() {});
      } catch (e) {
        _showActionError('Reinstall failed', e);
      }
    } catch (e) {
      _showActionError(isUpdate ? 'Update failed' : 'Install failed', e);
    } finally {
      if (mounted) {
        setState(() {
          _busySources.remove(key);
          _sourceProgress.remove(key);
        });
      }
    }
  }

  Future<void> _uninstallSource(Source source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Extension'),
        content: Text(source.name ?? 'Extension'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.service.uninstallExtension(source);
      if (!mounted) return;
      final error = widget.service.lastError;
      if (error != null && error.isNotEmpty) {
        _showMessage('Delete failed: $error');
      }
      setState(() {});
    } catch (e) {
      _showActionError('Delete failed', e);
    }
  }

  Future<void> _showDeleteRepoDialog(Repo repo) async {
    var deleteExts = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Delete Repository'),
          content: CheckboxListTile(
            value: deleteExts,
            contentPadding: EdgeInsets.zero,
            title: const Text('Delete installed extensions'),
            onChanged: (v) => setDialogState(() => deleteExts = v ?? false),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_selectedRepo?.url == repo.url) {
      setState(() => _selectedRepo = null);
    }
    await widget.service.removeRepo(repo.url, deleteExtensions: deleteExts);
    if (!mounted) return;
    final error = widget.service.activeRepoError;
    if (error != null && error.isNotEmpty) {
      _showMessage('Repo error: $error');
    }
    setState(() {});
  }

  Future<void> _handlePluginAction(String action) async {
    try {
      final ok = action == 'update'
          ? await widget.service.updateActivePlugin()
          : await widget.service.installActivePlugin();
      if (!mounted) return;
      if (!ok) {
        final error =
            widget.service.lastError ?? widget.service.activePluginError;
        _showMessage(
          '${action == 'update' ? 'Plugin update' : 'Plugin install'} failed'
          '${error != null && error.isNotEmpty ? ': $error' : ''}',
        );
      } else {
        _showMessage(
          action == 'update' ? 'Plugin updated' : 'Plugin installed',
        );
      }
      setState(() {});
    } catch (e) {
      _showActionError('Plugin action failed', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.service,
          _permissions,
          _searchController,
        ]),
        builder: (context, _) {
          final service = widget.service;
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final repos = service.repos;
          final activeRepo = service.activeRepo;
          if (_selectedRepo != null &&
              !repos.any((r) => r.url == _selectedRepo!.url)) {
            _selectedRepo = null;
          }
          final selectedRepo = _selectedRepo;
          final installedRaw = selectedRepo == null
              ? service.allInstalledExtensions
              : service.installedExtensions;
          final availableRaw =
              selectedRepo == null ? const <Source>[] : service.availableExtensions;

          final installed = installedRaw
              .where((s) => !s.isPlaceholder)
              .toList(growable: false);
          final installedKeys = installed
              .map((s) => '${s.id ?? s.name ?? ''}|${s.lang ?? ''}')
              .toSet();

          final sortMode = _searchController.activeSort;
          final nextCacheKey =
              '${service.activeEngine}|${selectedRepo?.url ?? ''}|'
              '${installed.length}|${availableRaw.length}|'
              '${service.defaultExtensionId ?? ''}|$q|$sortMode';
          final List<Source> combinedExtensions;
          final List<ExtensionGroup> groups;
          if (_cacheKey == nextCacheKey) {
            combinedExtensions = _cachedCombined;
            groups = _cachedGroups;
          } else {
            combinedExtensions = <Source>[
              ...installed,
              for (final a in availableRaw)
                if (!a.isPlaceholder &&
                    !installedKeys.contains(
                      '${a.id ?? a.name ?? ''}|${a.lang ?? ''}',
                    ))
                  a,
            ].where((s) {
              if (q.isEmpty) return true;
              return (s.name ?? '').toLowerCase().contains(q) ||
                  (s.id ?? '').toLowerCase().contains(q);
            }).toList();

            if (sortMode == 'A–Z') {
              combinedExtensions
                  .sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
            }

            groups = service.groupExtensions(
              combinedExtensions,
              installedKeys: installedKeys,
              sortAlphabetically: sortMode == 'A–Z',
            );
            _cacheKey = nextCacheKey;
            _cachedCombined = combinedExtensions;
            _cachedGroups = groups;
          }

          final showRepos =
              filter == null || filter == 'All' || filter == 'Repos';
          final showExts =
              filter == null || filter == 'All' || filter == 'Installed';

          final engineError = service.activeEngineError;
          final repoError = service.activeRepoError;
          final pluginError = service.activePluginError;
          final pluginDownloading = service.activePluginDownloading;
          final pluginProgress = service.activePluginProgress;
          final pluginInstalled = service.activePluginInstalled;
          final pluginHasUpdate = service.activePluginUpdateAvailable;
          final pluginHas = service.activeEngineHasPlugin;
          final initializing = !service.isInitialized || service.isInitializing;
          final repoLoading = service.isRepoLoading;
          final repoProgress = service.repoLoadProgress;
          final loadingAvailable = service.isLoadingAvailable;
          final loadingInstalled = service.isLoadingInstalled;
          final placeholdersLoading = installedRaw.any((s) => s.isPlaceholder);

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Ext',
                contrastSuffix: 'ensions',
                underlineFromPrefix: 'Ex',
                wordmarkKey: const ValueKey('extensions_wordmark'),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 44),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (!_permissions
                        .isGranted(MangrinPermissionType.installPackages)) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () => _permissions.request(
                            MangrinPermissionType.installPackages,
                          ),
                          icon: const Icon(Icons.install_mobile_rounded),
                          label: const Text('Grant install permission'),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (initializing) ...[
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (service.lastError != null &&
                        service.lastError!.isNotEmpty &&
                        engineError == null &&
                        repoError == null) ...[
                      _InlineErrorCard(
                        message: service.lastError!,
                        colors: colors,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (engineError != null &&
                        engineError.isNotEmpty &&
                        !(pluginHas && !pluginInstalled)) ...[
                      _InlineErrorCard(message: engineError, colors: colors),
                      const SizedBox(height: 12),
                    ],
                    if (repoError != null && repoError.isNotEmpty) ...[
                      _InlineErrorCard(
                        message: repoError,
                        colors: colors,
                        onRetry: (selectedRepo ?? activeRepo) != null
                            ? () => _selectRepo(selectedRepo ?? activeRepo)
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (showRepos) ...[
                      Row(
                        children: [
                          Text(
                            'Engine',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: colors.tertiary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: SegmentedButton<String>(
                                showSelectedIcon: false,
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 12),
                                  ),
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: MihonExtensionService.engineMihon,
                                    label: Text('Mihon'),
                                  ),
                                  ButtonSegment(
                                    value: MihonExtensionService.engineMangayomi,
                                    label: Text('Mangayomi'),
                                  ),
                                ],
                                selected: {service.activeEngine},
                                onSelectionChanged: _switchingEngine
                                    ? null
                                    : (sel) async {
                                        if (sel.isEmpty) return;
                                        await _switchEngine(sel.first);
                                      },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (pluginHas) ...[
                        Text(
                          '${service.activePluginDisplayName} Plugin',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: colors.tertiary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                            border: Border.all(
                              color: colors.tertiary.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    pluginInstalled
                                        ? Icons.extension_rounded
                                        : Icons.extension_off_rounded,
                                    color: pluginInstalled
                                        ? colors.primary
                                        : colors.tertiary,
                                  ),
                                  const SizedBox(width: 10),
                                  if (pluginDownloading)
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(99),
                                        child: LinearProgressIndicator(
                                          minHeight: 5,
                                          value: pluginProgress > 0 &&
                                                  pluginProgress < 1
                                              ? pluginProgress
                                              : null,
                                          color: colors.primary,
                                          backgroundColor: colors.tertiary
                                              .withValues(alpha: 0.18),
                                        ),
                                      ),
                                    )
                                  else
                                    const Spacer(),
                                  if (!pluginInstalled) ...[
                                    const SizedBox(width: 10),
                                    FilledButton(
                                      onPressed: pluginDownloading
                                          ? null
                                          : () => _handlePluginAction('install'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: colors.primary,
                                      ),
                                      child: const Text('Install'),
                                    ),
                                  ] else if (pluginHasUpdate) ...[
                                    const SizedBox(width: 10),
                                    FilledButton(
                                      onPressed: pluginDownloading
                                          ? null
                                          : () => _handlePluginAction('update'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: colors.primary,
                                      ),
                                      child: const Text('Update'),
                                    ),
                                  ],
                                ],
                              ),
                              if (pluginError != null &&
                                  pluginError.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  pluginError,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      Text(
                        'Repo Store',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: colors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _repoUrlController,
                              enabled: !_addingRepo && !repoLoading,
                              decoration: const InputDecoration(
                                hintText: 'Repository URL',
                              ),
                              onSubmitted: (_) => _addRepo(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed:
                                _addingRepo || repoLoading ? null : _addRepo,
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                            ),
                            child: _addingRepo || repoLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('Add'),
                          ),
                        ],
                      ),
                      if (repoLoading) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            minHeight: 4,
                            value: repoProgress != null &&
                                    repoProgress > 0 &&
                                    repoProgress < 1
                                ? repoProgress
                                : null,
                            color: colors.primary,
                            backgroundColor:
                                colors.tertiary.withValues(alpha: 0.18),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (repos.isNotEmpty)
                        Container(
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (var i = 0; i < repos.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color:
                                        colors.tertiary.withValues(alpha: 0.14),
                                  ),
                                ListTile(
                                  selected: selectedRepo?.url == repos[i].url,
                                  selectedTileColor:
                                      colors.primary.withValues(alpha: 0.08),
                                  onTap: () => _selectRepo(
                                    selectedRepo?.url == repos[i].url
                                        ? null
                                        : repos[i],
                                  ),
                                  title: Text(
                                    service.repoDisplayName(repos[i]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  subtitle: Text(
                                    service.isRepoPaused(repos[i].url)
                                        ? 'Paused'
                                        : repos[i].url,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.tertiary,
                                    ),
                                  ),
                                  trailing: PopupMenuButton<String>(
                                    onSelected: (action) async {
                                      final repo = repos[i];
                                      if (action == 'pause') {
                                        await service.togglePauseRepo(repo.url);
                                      } else if (action == 'check') {
                                        final ok = await service
                                            .checkRepoHealth(repo.url);
                                        _showMessage(
                                          ok
                                              ? 'Repo reachable'
                                              : 'Repo unreachable',
                                        );
                                      } else if (action == 'delete') {
                                        await _showDeleteRepoDialog(repo);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'pause',
                                        child: Text(
                                          service.isRepoPaused(repos[i].url)
                                              ? 'Resume Repo'
                                              : 'Stop Repo',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'check',
                                        child: Text('Run Check'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Delete Repo'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 18),
                    ],
                    if (showExts) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              selectedRepo == null
                                  ? 'Installed Extensions (${installed.length})'
                                  : '${service.repoDisplayName(selectedRepo)} '
                                      '(${combinedExtensions.length})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: colors.tertiary,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: _combineSubextensions
                                ? 'Show subextensions separately'
                                : 'Combine subextensions',
                            icon: Icon(
                              _combineSubextensions
                                  ? Icons.layers_rounded
                                  : Icons.layers_outlined,
                              color: _combineSubextensions
                                  ? colors.primary
                                  : colors.onBackground,
                              size: 20,
                            ),
                            onPressed: () => setState(
                              () => _combineSubextensions =
                                  !_combineSubextensions,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh',
                            icon: Icon(
                              Icons.refresh_rounded,
                              color: colors.onBackground,
                              size: 20,
                            ),
                            onPressed: () async {
                              await service.refreshInstalled();
                              if (mounted) setState(() {});
                            },
                          ),
                        ],
                      ),
                      if (loadingInstalled ||
                          placeholdersLoading ||
                          (selectedRepo != null && loadingAvailable)) ...[
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            minHeight: 4,
                            color: colors.secondary,
                            backgroundColor:
                                colors.tertiary.withValues(alpha: 0.18),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ] else
                        const SizedBox(height: 4),
                      if (combinedExtensions.isEmpty &&
                          !loadingInstalled &&
                          !placeholdersLoading &&
                          !(selectedRepo != null && loadingAvailable))
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 22,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                          ),
                          child: Text(
                            selectedRepo == null
                                ? 'No extensions installed yet.'
                                : 'No extensions found in this repository.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.tertiary,
                            ),
                          ),
                        ),
                    ],
                  ]),
                ),
              ),
              if (showExts && combinedExtensions.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 44),
                  sliver: SliverList.builder(
                    itemCount: _combineSubextensions
                        ? groups.length
                        : combinedExtensions.length,
                    itemBuilder: (context, i) {
                      final total = _combineSubextensions
                          ? groups.length
                          : combinedExtensions.length;
                      final isFirst = i == 0;
                      final isLast = i == total - 1;
                      final radius = BorderRadius.vertical(
                        top: isFirst
                            ? const Radius.circular(MangrinSpecs.cardRadius)
                            : Radius.zero,
                        bottom: isLast
                            ? const Radius.circular(MangrinSpecs.cardRadius)
                            : Radius.zero,
                      );
                      return Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: radius,
                        ),
                        clipBehavior:
                            isFirst || isLast ? Clip.antiAlias : Clip.none,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: colors.tertiary.withValues(alpha: 0.14),
                              ),
                            if (_combineSubextensions)
                              (!groups[i].isMulti
                                  ? _buildSingleRow(
                                      groups[i].primary,
                                      service,
                                      installedKeys,
                                    )
                                  : _buildGroupRow(
                                      groups[i],
                                      service,
                                      installedKeys,
                                      colors,
                                    ))
                            else
                              _buildSingleRow(
                                combinedExtensions[i],
                                service,
                                installedKeys,
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                )
              else
                const SliverToBoxAdapter(child: SizedBox(height: 36)),
            ],
          );
        },
      ),
    );
  }
  Widget _buildSingleRow(
    Source ext,
    MihonExtensionService service,
    Set<String> installedKeys, {
    bool indent = false,
  }) {
    final key = service.extensionKey(ext);
    final extInstalled =
        installedKeys.contains('${ext.id ?? ext.name ?? ''}|${ext.lang ?? ''}') ||
            service.isSourceInstalled(ext);
    final busy = _busySources.contains(key);
    final progress = _sourceProgress[key] ?? service.installProgressFor(ext);
    final isDefault = service.defaultExtensionId == key ||
        service.defaultExtensionId == (ext.id ?? ext.name);
    return _ExtensionRow(
      source: ext,
      installed: extInstalled,
      disabled: service.isExtensionDisabled(ext),
      isDefault: isDefault,
      hasUpdate: extInstalled && ext.hasUpdate == true,
      busy: busy || progress != null,
      progress: progress,
      indent: indent,
      onInstallOrUpdate: () => _handleInstallOrUpdate(ext),
      onSettings: () => ExtensionSettingsScreen.open(
        context,
        source: ext,
        service: service,
      ),
      onAction: (act) async {
        if (act == 'settings') {
          await ExtensionSettingsScreen.open(
            context,
            source: ext,
            service: service,
          );
        } else if (act == 'disable') {
          await service.toggleExtensionDisabled(ext);
          if (mounted) setState(() {});
        } else if (act == 'default') {
          await service.setDefaultExtension(ext);
          if (mounted) setState(() {});
        } else if (act == 'delete') {
          await _uninstallSource(ext);
        }
      },
    );
  }

  Widget _buildGroupRow(
    ExtensionGroup group,
    MihonExtensionService service,
    Set<String> installedKeys,
    MangrinColors colors,
  ) {
    final expanded = _expandedGroups.contains(group.key);
    final langs = group.langs;
    final langPreview = langs.length <= 3
        ? langs.join(', ')
        : '${langs.take(3).join(', ')} +${langs.length - 3}';
    final summary = <String>[
      if (langPreview.isNotEmpty) langPreview,
      if (group.hasInstalled) '${group.installedCount}/${group.sources.length} installed'
      else '${group.sources.length} sources',
    ].join(' · ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          onTap: () => setState(() {
            if (!_expandedGroups.add(group.key)) {
              _expandedGroups.remove(group.key);
            }
          }),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground.withValues(
                      alpha: group.allDisabled ? 0.45 : 1,
                    ),
                  ),
                ),
              ),
              if (group.hasUpdate) ...[
                const SizedBox(width: 6),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),
          subtitle: Text(
            summary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.tertiary),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: group.hasInstalled
                      ? colors.secondary.withValues(alpha: 0.25)
                      : colors.tertiary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${group.sources.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  Icons.expand_more_rounded,
                  color: colors.tertiary,
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: expanded
              ? Column(
                  children: [
                    for (final sub in group.sources) ...[
                      Divider(
                        height: 1,
                        indent: 28,
                        color: colors.tertiary.withValues(alpha: 0.10),
                      ),
                      _buildSingleRow(sub, service, installedKeys, indent: true),
                    ],
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _InlineErrorCard extends StatelessWidget {
  const _InlineErrorCard({
    required this.message,
    required this.colors,
    this.onRetry,
  });

  final String message;
  final MangrinColors colors;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.onBackground,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _ExtensionRow extends StatelessWidget {
  const _ExtensionRow({
    required this.source,
    required this.installed,
    required this.disabled,
    required this.isDefault,
    required this.hasUpdate,
    required this.busy,
    required this.progress,
    required this.onInstallOrUpdate,
    required this.onSettings,
    required this.onAction,
    this.indent = false,
  });

  final Source source;
  final bool installed;
  final bool disabled;
  final bool isDefault;
  final bool hasUpdate;
  final bool busy;
  final double? progress;
  final VoidCallback onInstallOrUpdate;
  final VoidCallback onSettings;
  final ValueChanged<String> onAction;
  final bool indent;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final meta = <String>[
      if (source.lang != null && source.lang!.trim().isNotEmpty)
        source.lang!.trim().toUpperCase(),
      if (source.version != null && source.version!.trim().isNotEmpty)
        'v${source.version!.trim()}',
      if (disabled) 'Disabled',
    ].join(' · ');

    return ListTile(
      contentPadding: EdgeInsets.only(left: indent ? 28 : 16, right: 8),
      title: Row(
        children: [
          Flexible(
            child: Text(
              source.name ?? 'Extension',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: colors.onBackground.withValues(alpha: disabled ? 0.45 : 1),
              ),
            ),
          ),
          if (isDefault && installed) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colors.secondary.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Default',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: meta.isEmpty
          ? null
          : Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colors.tertiary,
              ),
            ),
      trailing: busy
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: progress != null && progress! > 0 && progress! < 1
                    ? progress
                    : null,
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!installed || hasUpdate)
                  IconButton(
                    icon: Icon(
                      hasUpdate
                          ? Icons.system_update_alt_rounded
                          : Icons.download_rounded,
                      color: colors.primary,
                      size: 20,
                    ),
                    tooltip: hasUpdate ? 'Update' : 'Install',
                    onPressed: onInstallOrUpdate,
                  ),
                if (installed)
                  IconButton(
                    icon: Icon(
                      Icons.tune_rounded,
                      color: colors.onBackground.withValues(alpha: 0.78),
                      size: 19,
                    ),
                    tooltip: 'Extension Settings',
                    onPressed: onSettings,
                  ),
                if (installed)
                  PopupMenuButton<String>(
                    onSelected: onAction,
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'settings',
                        child: Text('Extension Settings'),
                      ),
                      PopupMenuItem(
                        value: 'disable',
                        child: Text(disabled ? 'Enable' : 'Disable'),
                      ),
                      const PopupMenuItem(
                        value: 'default',
                        child: Text('Set as Default'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Extension'),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}
