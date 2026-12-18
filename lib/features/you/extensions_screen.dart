import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/services/mihon_extension_service.dart';
import '../../data/services/permission_control_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Extensions management screen with morphed "Extensions" header, Repo Store,
/// Extension List (installed + selected repo extensions, tags, WebView, 3-dot
/// controls), Extension Settings (benchmark/uptime/DoH), and Install permission prompt.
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
  bool _runningBenchmark = false;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Repos', 'Installed', 'Settings'],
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

  Future<void> _addRepo() async {
    final url = _repoUrlController.text.trim();
    if (url.isEmpty) return;
    try {
      await widget.service.addRepo(url).drain<void>();
      _repoUrlController.clear();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Repository added')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Repo error: $e')),
      );
    }
  }

  Future<void> _installSource(Source source) async {
    if (!_permissions.isGranted(MangrinPermissionType.installPackages)) {
      final granted =
          await _permissions.request(MangrinPermissionType.installPackages);
      if (!granted || !mounted) return;
    }
    try {
      await widget.service.installExtension(source).drain<void>();
      if (!mounted) return;
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Install failed: $e')),
      );
    }
  }

  Future<void> _openExtensionWebView(Source source) async {
    final raw = source.baseUrl?.trim();
    if (raw == null || raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No base URL for this extension')),
      );
      return;
    }
    final uri = Uri.tryParse(raw);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    }
  }

  Future<void> _showRenameRepoDialog(Repo repo) async {
    final ctrl = TextEditingController(
      text: widget.service.repoDisplayName(repo),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Repository'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'Repository name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              widget.service.renameRepo(repo.url, ctrl.text);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _showDeleteRepoDialog(Repo repo) async {
    var deleteExts = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Delete Repository'),
          content: CheckboxListTile(
            value: deleteExts,
            title: const Text('Also delete its installed extensions'),
            onChanged: (v) => setDialogState(() => deleteExts = v ?? false),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                if (_selectedRepo?.url == repo.url) {
                  setState(() => _selectedRepo = null);
                }
                widget.service.removeRepo(
                  repo.url,
                  deleteExtensions: deleteExts,
                );
              },
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runBenchmark() async {
    setState(() => _runningBenchmark = true);
    final results = await widget.service.benchmarkPerFormat();
    if (!mounted) return;
    setState(() => _runningBenchmark = false);
    final summary = results.entries
        .map((e) => '${e.key.label}: ${e.value?.name ?? 'None'}')
        .join('\n');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Best Extension by Format'),
        content: Text(summary),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _runUptimeCheck() async {
    setState(() => _runningBenchmark = true);
    final results = await widget.service.checkExtensionsUptime();
    if (!mounted) return;
    setState(() => _runningBenchmark = false);
    final summary = results.isEmpty
        ? 'No extensions installed'
        : results.entries
            .map((e) => '${e.key}: ${e.value != null ? '${e.value}ms (UP)' : 'DOWN'}')
            .join('\n');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Extension Uptime & Status'),
        content: Text(summary),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showSubExtensions(Source source) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${source.name ?? 'Extension'} Details'),
        content: Text(
          'Language: ${(source.lang ?? 'all').toUpperCase()}\n'
          'Version: ${source.version ?? '1.0'}\n'
          'Base URL: ${source.baseUrl ?? 'N/A'}\n'
          'Repo: ${source.repo ?? 'Local'}',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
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
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final repos = widget.service.repos;
          final installed = _selectedRepo == null
              ? widget.service.allInstalledExtensions
              : widget.service.installedExtensions;
          final available = _selectedRepo == null
              ? const <Source>[]
              : widget.service.availableExtensions;

          final combinedExtensions = <Source>[
            ...installed,
            for (final a in available)
              if (!installed.any((i) => (i.id ?? i.name) == (a.id ?? a.name)))
                a,
          ].where((s) {
            if (q.isEmpty) return true;
            return (s.name ?? '').toLowerCase().contains(q) ||
                (s.lang ?? '').toLowerCase().contains(q);
          }).toList();

          if (_searchController.activeSort == 'A–Z') {
            combinedExtensions
                .sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));
          }

          final showRepos = filter == null || filter == 'All' || filter == 'Repos';
          final showExts =
              filter == null || filter == 'All' || filter == 'Installed';
          final showSettings =
              filter == null || filter == 'All' || filter == 'Settings';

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
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.12),
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.install_mobile_rounded,
                                color: colors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Install permission needed for extensions',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.onBackground,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _permissions.request(
                                MangrinPermissionType.installPackages,
                              ),
                              child: const Text('Grant'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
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
                          const Spacer(),
                          SegmentedButton<String>(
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
                            selected: {widget.service.activeEngine},
                            onSelectionChanged: (sel) async {
                              if (sel.isEmpty) return;
                              setState(() => _selectedRepo = null);
                              await widget.service.switchEngine(sel.first);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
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
                              decoration: InputDecoration(
                                hintText: widget.service.isMangayomiEngine
                                    ? 'Paste Mangayomi index.json URL'
                                    : 'Paste Mihon index.min.json URL',
                              ),
                              onSubmitted: (_) => _addRepo(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _addRepo,
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                            ),
                            child: const Text('Add'),
                          ),
                        ],
                      ),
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
                              for (final repo in repos)
                                ListTile(
                                  selected: _selectedRepo?.url == repo.url,
                                  onTap: () {
                                    final next = _selectedRepo?.url == repo.url
                                        ? null
                                        : repo;
                                    setState(() => _selectedRepo = next);
                                    widget.service.selectRepo(next);
                                  },
                                  title: Text(
                                    widget.service.repoDisplayName(repo),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  subtitle: Text(
                                    widget.service.isRepoPaused(repo.url)
                                        ? 'Paused'
                                        : repo.url,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: PopupMenuButton<String>(
                                    onSelected: (action) async {
                                      if (action == 'pause') {
                                        await widget.service
                                            .togglePauseRepo(repo.url);
                                      } else if (action == 'check') {
                                        final ok = await widget.service
                                            .checkRepoHealth(repo.url);
                                        if (!mounted) return;
                                        ScaffoldMessenger.of(this.context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              ok
                                                  ? 'Repo reachable'
                                                  : 'Repo unreachable',
                                            ),
                                          ),
                                        );
                                      } else if (action == 'rename') {
                                        await _showRenameRepoDialog(repo);
                                      } else if (action == 'delete') {
                                        await _showDeleteRepoDialog(repo);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'pause',
                                        child: Text(
                                          widget.service.isRepoPaused(repo.url)
                                              ? 'Resume Repo'
                                              : 'Stop Repo',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'check',
                                        child: Text('Run Check'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'rename',
                                        child: Text('Rename Repo'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Delete Repo'),
                                      ),
                                    ],
                                  ),
                                ),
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
                              _selectedRepo == null
                                  ? 'Installed Extensions (${combinedExtensions.length})'
                                  : 'Extensions (${combinedExtensions.length})',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: colors.tertiary,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Scan installed extensions',
                            icon: Icon(
                              Icons.refresh_rounded,
                              color: colors.onBackground,
                              size: 20,
                            ),
                            onPressed: widget.service.refreshInstalled,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (combinedExtensions.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'No extensions yet. Add a Mihon repo above.',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: colors.tertiary,
                            ),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final ext in combinedExtensions)
                                _ExtensionRow(
                                  source: ext,
                                  installed: installed.any(
                                    (i) =>
                                        (i.id ?? i.name) ==
                                        (ext.id ?? ext.name),
                                  ),
                                  isDefault: widget.service.defaultExtensionId ==
                                      (ext.id ?? ext.name),
                                  disabled: widget.service.isExtensionDisabled(
                                    ext.id ?? ext.name ?? '',
                                  ),
                                  onInstall: () => _installSource(ext),
                                  onWebView: () => _openExtensionWebView(ext),
                                  onAction: (act) async {
                                    if (act == 'disable') {
                                      await widget.service
                                          .toggleExtensionDisabled(ext);
                                    } else if (act == 'sub') {
                                      _showSubExtensions(ext);
                                    } else if (act == 'default') {
                                      await widget.service
                                          .setDefaultExtension(ext);
                                    } else if (act == 'delete') {
                                      await widget.service
                                          .uninstallExtension(ext);
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 18),
                    ],
                    if (showSettings) ...[
                      Text(
                        'Extension Settings',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: colors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            ListTile(
                              title: const Text(
                                'Choose Best Extension (Benchmark)',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: _runningBenchmark
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : Icon(Icons.speed_rounded,
                                      color: colors.primary),
                              onTap: _runningBenchmark ? null : _runBenchmark,
                            ),
                            ListTile(
                              title: const Text(
                                'Check Status & Uptime',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              trailing: Icon(Icons.monitor_heart_outlined,
                                  color: colors.primary),
                              onTap: _runningBenchmark ? null : _runUptimeCheck,
                            ),
                            SwitchListTile.adaptive(
                              value: widget.service.dohEnabled,
                              activeThumbColor: colors.primary,
                              title: const Text(
                                'DNS-over-HTTPS (DoH)',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              onChanged: widget.service.setDohEnabled,
                            ),
                            SwitchListTile.adaptive(
                              value: widget.service.clearCookiesOnExit,
                              activeThumbColor: colors.primary,
                              title: const Text(
                                'Clear Extension Cookies on Exit',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              onChanged: widget.service.setClearCookiesOnExit,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ExtensionRow extends StatelessWidget {
  const _ExtensionRow({
    required this.source,
    required this.installed,
    required this.isDefault,
    required this.disabled,
    required this.onInstall,
    required this.onWebView,
    required this.onAction,
  });

  final Source source;
  final bool installed;
  final bool isDefault;
  final bool disabled;
  final VoidCallback onInstall;
  final VoidCallback onWebView;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final tags = <String>[
      if (isDefault) 'Default',
      if (disabled) 'Disabled',
      if (source.hasUpdate == true) 'Update',
      if (installed && source.repo == null) 'Orphaned',
    ];

    return ListTile(
      title: Text(
        source.name ?? 'Extension',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: colors.onBackground,
        ),
      ),
      subtitle: Text(
        [
          (source.lang ?? 'all').toUpperCase(),
          if (source.version != null) 'v${source.version}',
          ...tags,
        ].join(' • '),
        style: TextStyle(fontSize: 12, color: colors.tertiary),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.public_rounded, size: 20),
            tooltip: 'WebView Check',
            onPressed: onWebView,
          ),
          if (!installed || source.hasUpdate == true)
            IconButton(
              icon: Icon(
                source.hasUpdate == true
                    ? Icons.system_update_alt_rounded
                    : Icons.download_rounded,
                color: colors.primary,
                size: 20,
              ),
              onPressed: onInstall,
            ),
          if (installed)
            PopupMenuButton<String>(
              onSelected: onAction,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'disable',
                  child: Text(disabled ? 'Enable' : 'Disable'),
                ),
                const PopupMenuItem(
                  value: 'sub',
                  child: Text('View Sub-extensions'),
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
