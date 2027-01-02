import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/mangrin_page_route.dart';
import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/models/media_format.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/publishing_status.dart';
import '../../../data/models/source_models.dart';
import '../../../data/plugins/mangrin_mihon_plugin.dart';
import '../../../data/plugins/store/plugin_store_service.dart';

/// Management screen for the verified official `mangrin_mihon` store plugin.
///
/// Separate from the legacy preloaded `Aniyomi / Mihon` (`DartotsuExtensionBridge`)
/// UI so both stay independent and never conflict.
///
/// Never displays raw hashes, signatures, contact details, or review notes.
class MihonStorePluginScreen extends StatefulWidget {
  const MihonStorePluginScreen({
    super.key,
    this._plugin,
    this._store,
  });

  final MangrinMihonPlugin? _plugin;
  final PluginStoreService? _store;

  static Future<void> open(
    BuildContext context, {
    MangrinMihonPlugin? plugin,
    PluginStoreService? store,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => MihonStorePluginScreen(plugin: plugin, store: store),
      ),
    );
  }

  @override
  State<MihonStorePluginScreen> createState() => _MihonStorePluginScreenState();
}

enum _MihonPane { repos, installed, available, catalog }

class _MihonStorePluginScreenState extends State<MihonStorePluginScreen> {
  late final PluginStoreService _store =
      widget._store ?? PluginStoreService.shared;
  late final MangrinMihonPlugin _plugin =
      widget._plugin ?? MangrinMihonPlugin(store: _store);

  final TextEditingController _repoUrlController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  _MihonPane _pane = _MihonPane.repos;
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> _repos = const [];
  List<Map<String, dynamic>> _installed = const [];
  List<Map<String, dynamic>> _available = const [];
  List<Map<String, dynamic>> _catalogItems = const [];
  String? _selectedSourceId;
  String _catalogMode = 'popular';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _repoUrlController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repos = await _plugin.listRepos();
      final installed = await _plugin.listInstalledExtensions();
      final available = await _plugin.listAvailableExtensions();
      if (!mounted) return;
      String? picked = _selectedSourceId;
      if (picked == null) {
        for (final ext in installed) {
          final sources = ext['sources'];
          if (sources is List && sources.isNotEmpty && sources.first is Map) {
            picked = (sources.first as Map)['id']?.toString();
            break;
          }
        }
      }
      setState(() {
        _repos = repos;
        _installed = installed;
        _available = available;
        _selectedSourceId = picked;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAction(Future<void> Function() action, String okMsg) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      showMangrinSnackBar(context, okMsg, tone: MangrinToastTone.success);
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, e.toString(), isError: true);
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings(String sourceId, String sourceName) async {
    List<Map<String, dynamic>> prefs;
    try {
      prefs = await _plugin.getExtensionSettings(sourceId);
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, e.toString(), isError: true);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _ExtensionSettingsModal(
        sourceName: sourceName,
        initialPrefs: prefs,
        onSave: (key, value) => _plugin.setExtensionSetting(sourceId, key, value),
      ),
    );
  }

  Future<void> _loadCatalog() async {
    final sourceId = _selectedSourceId;
    if (sourceId == null || sourceId.isEmpty) {
      showMangrinSnackBar(context, 'Install an extension first.', isError: true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final List<Map<String, dynamic>> items;
      if (_catalogMode == 'popular') {
        final res = await _plugin.popular(sourceId);
        items = _asMapList(res['items']);
      } else if (_catalogMode == 'latest') {
        final res = await _plugin.latest(sourceId);
        items = _asMapList(res['items']);
      } else {
        items = await _plugin.search(
          _searchController.text.trim(),
          sourceId: sourceId,
        );
      }
      if (!mounted) return;
      setState(() => _catalogItems = items);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    final sourceId =
        item['sourceId']?.toString() ?? _selectedSourceId ?? '';
    final url = item['url']?.toString() ?? '';
    final title = item['title']?.toString() ?? 'Title';
    if (sourceId.isEmpty || url.isEmpty) return;

    Map<String, dynamic> details = const {};
    List<DEpisode> chapters = const [];
    try {
      details = await _plugin.details(sourceId, url, title: title);
      final loaded = await _plugin.loadChaptersForMedia(
        MediaItem(
          id: url,
          title: title,
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.unknown,
          source: 'mangrin_mihon',
        ),
        forcedSourceId: _plugin.formatExtensionId(sourceId),
        forcedMatchedUrl: url,
        forcedMatchedTitle: title,
      );
      chapters = loaded.chapters;
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, e.toString(), isError: true);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              if ((details['author']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(details['author'].toString()),
              ],
              if ((details['description']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  details['description'].toString(),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Chapters (${chapters.length})',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              for (final ch in chapters)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ch.name ?? 'Chapter ${ch.episodeNumber}'),
                  subtitle: Text(ch.scanlator ?? ''),
                  trailing: const Icon(Icons.menu_book_rounded, size: 18),
                  onTap: () => _openPages(sourceId, ch),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPages(String sourceId, DEpisode chapter) async {
    List<PageUrl> pages;
    try {
      pages = await _plugin.getChapterPages(
        chapter,
        sourceId: _plugin.formatExtensionId(sourceId),
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, e.toString(), isError: true);
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(chapter.name ?? 'Chapter ${chapter.episodeNumber}')),
          body: pages.isEmpty
              ? const Center(child: Text('No pages returned.'))
              : ListView.builder(
                  itemCount: pages.length,
                  itemBuilder: (_, idx) {
                    final page = pages[idx];
                    return Image.network(
                      page.url,
                      headers: page.headers,
                      fit: BoxFit.fitWidth,
                      errorBuilder: (_, _, _) => Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Could not load page ${idx + 1}.'),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  static List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final sourceChoices = <({String id, String label})>[];
    for (final ext in _installed) {
      final list = ext['sources'];
      if (list is List) {
        for (final s in list) {
          if (s is Map) {
            final id = s['id']?.toString() ?? '';
            final name = s['name']?.toString() ?? id;
            final lang = s['lang']?.toString() ?? '';
            if (id.isNotEmpty) {
              sourceChoices.add((
                id: id,
                label: lang.isEmpty ? name : '$name (${lang.toUpperCase()})',
              ));
            }
          }
        }
      }
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Mihon Compatibility (Store)'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _loadAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text('Repos (${_repos.length})'),
                selected: _pane == _MihonPane.repos,
                onSelected: (_) => setState(() => _pane = _MihonPane.repos),
              ),
              ChoiceChip(
                label: Text('Installed (${_installed.length})'),
                selected: _pane == _MihonPane.installed,
                onSelected: (_) => setState(() => _pane = _MihonPane.installed),
              ),
              ChoiceChip(
                label: Text('Browse (${_available.length})'),
                selected: _pane == _MihonPane.available,
                onSelected: (_) => setState(() => _pane = _MihonPane.available),
              ),
              ChoiceChip(
                label: const Text('Catalog'),
                selected: _pane == _MihonPane.catalog,
                onSelected: (_) => setState(() => _pane = _MihonPane.catalog),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: colors.primaryInk, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 12),
          if (_pane == _MihonPane.repos) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _repoUrlController,
                    decoration: const InputDecoration(
                      hintText: 'https://.../index.min.json',
                      labelText: 'Repository URL (HTTPS)',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          final url = _repoUrlController.text.trim();
                          if (url.isEmpty) return;
                          _runAction(
                            () async {
                              await _plugin.addRepo(url);
                              _repoUrlController.clear();
                            },
                            'Repository added',
                          );
                        },
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _runAction(
                        () async => _plugin.refreshRepos(),
                        'Repositories refreshed',
                      ),
              icon: const Icon(Icons.sync_rounded, size: 16),
              label: const Text('Refresh all repositories'),
            ),
            const SizedBox(height: 10),
            for (final repo in _repos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(repo['name']?.toString() ?? 'Repository'),
                subtitle: Text(
                  repo['url']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Remove repository',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: _busy
                      ? null
                      : () => _runAction(
                            () async =>
                                _plugin.removeRepo(repo['url'].toString()),
                            'Repository removed',
                          ),
                ),
              ),
          ],
          if (_pane == _MihonPane.installed) ...[
            if (_installed.isEmpty)
              Text(
                'No extensions installed yet.',
                style: TextStyle(color: colors.mutedInk),
              )
            else
              for (final ext in _installed)
                Card(
                  color: colors.surfaceElevated,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${ext['name'] ?? ext['pkgName']} (v${ext['version'] ?? '?'})',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          ext['lang']?.toString().toUpperCase() ?? '',
                          style: TextStyle(fontSize: 12, color: colors.mutedInk),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (ext['sources'] is List &&
                                (ext['sources'] as List).isNotEmpty)
                              OutlinedButton(
                                onPressed: () {
                                  final first =
                                      (ext['sources'] as List).first as Map;
                                  _openSettings(
                                    first['id'].toString(),
                                    first['name']?.toString() ?? 'Extension',
                                  );
                                },
                                child: const Text('Settings'),
                              ),
                            OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _runAction(
                                        () async => _plugin.updateExtension(
                                          ext['pkgName'].toString(),
                                        ),
                                        'Extension updated',
                                      ),
                              child: const Text('Update'),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _runAction(
                                        () async => _plugin.uninstallExtension(
                                          ext['pkgName'].toString(),
                                        ),
                                        'Extension removed',
                                      ),
                              child: const Text('Uninstall'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
          ],
          if (_pane == _MihonPane.available) ...[
            if (_available.isEmpty)
              Text(
                'Add and refresh a repository to browse extensions.',
                style: TextStyle(color: colors.mutedInk),
              )
            else
              for (final ext in _available)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ext['name']?.toString() ?? ''),
                  subtitle: Text(
                    'v${ext['version'] ?? '?'} • ${(ext['lang'] ?? 'all').toString().toUpperCase()}',
                  ),
                  trailing: FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _runAction(
                              () async => _plugin.installExtension(
                                ext['pkgName'].toString(),
                              ),
                              'Extension installed',
                            ),
                    child: const Text('Install'),
                  ),
                ),
          ],
          if (_pane == _MihonPane.catalog) ...[
            if (sourceChoices.isEmpty)
              Text(
                'Install an extension to browse its catalog.',
                style: TextStyle(color: colors.mutedInk),
              )
            else ...[
              DropdownButtonFormField<String>(
                initialValue: sourceChoices.any((c) => c.id == _selectedSourceId)
                    ? _selectedSourceId
                    : sourceChoices.first.id,
                decoration: const InputDecoration(labelText: 'Source'),
                items: [
                  for (final c in sourceChoices)
                    DropdownMenuItem(value: c.id, child: Text(c.label)),
                ],
                onChanged: (v) => setState(() => _selectedSourceId = v),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Popular'),
                    selected: _catalogMode == 'popular',
                    onSelected: (_) => setState(() => _catalogMode = 'popular'),
                  ),
                  ChoiceChip(
                    label: const Text('Latest'),
                    selected: _catalogMode == 'latest',
                    onSelected: (_) => setState(() => _catalogMode = 'latest'),
                  ),
                  ChoiceChip(
                    label: const Text('Search'),
                    selected: _catalogMode == 'search',
                    onSelected: (_) => setState(() => _catalogMode = 'search'),
                  ),
                ],
              ),
              if (_catalogMode == 'search') ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    labelText: 'Search query',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _busy ? null : _loadCatalog,
                child: const Text('Load'),
              ),
              const SizedBox(height: 10),
              for (final item in _catalogItems)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item['title']?.toString() ?? ''),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _openItem(item),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ExtensionSettingsModal extends StatefulWidget {
  const _ExtensionSettingsModal({
    required this.sourceName,
    required this.initialPrefs,
    required this.onSave,
  });

  final String sourceName;
  final List<Map<String, dynamic>> initialPrefs;
  final Future<bool> Function(String key, Object? value) onSave;

  @override
  State<_ExtensionSettingsModal> createState() =>
      _ExtensionSettingsModalState();
}

class _ExtensionSettingsModalState extends State<_ExtensionSettingsModal> {
  late final List<Map<String, dynamic>> _prefs = [
    for (final p in widget.initialPrefs) Map<String, dynamic>.from(p),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.sourceName} settings',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (_prefs.isEmpty)
              const Text('No configurable settings exposed by this extension.')
            else
              for (final pref in _prefs) _buildPrefTile(pref),
          ],
        ),
      ),
    );
  }

  Widget _buildPrefTile(Map<String, dynamic> pref) {
    final key = pref['key']?.toString() ?? '';
    final title = pref['title']?.toString() ?? key;
    final summary = pref['summary']?.toString() ?? '';
    final type = pref['type']?.toString() ?? 'unknown';
    final value = pref['value'];

    if (type == 'switch' || type == 'checkbox') {
      return SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: summary.isEmpty ? null : Text(summary),
        value: value == true,
        onChanged: (next) async {
          setState(() => pref['value'] = next);
          await widget.onSave(key, next);
        },
      );
    }
    if (type == 'list') {
      final entries = (pref['entries'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
      final values = (pref['entryValues'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
      final current = value?.toString();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DropdownButtonFormField<String>(
          initialValue: values.contains(current) ? current : (values.isNotEmpty ? values.first : null),
          decoration: InputDecoration(labelText: title),
          items: [
            for (var i = 0; i < values.length; i++)
              DropdownMenuItem(
                value: values[i],
                child: Text(i < entries.length ? entries[i] : values[i]),
              ),
          ],
          onChanged: (next) async {
            setState(() => pref['value'] = next);
            await widget.onSave(key, next);
          },
        ),
      );
    }
    if (type == 'text') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: TextFormField(
          initialValue: value?.toString() ?? '',
          decoration: InputDecoration(labelText: title),
          onFieldSubmitted: (next) => widget.onSave(key, next),
        ),
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(summary),
    );
  }
}
