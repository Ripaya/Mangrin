import 'dart:async';
import 'dart:convert';

import 'package:dartotsu_extension_bridge/Extensions/ExtensionSettings.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import 'mangrin_bridge_network.dart';

/// Mihon / Aniyomi and Mangayomi repository & extension bridge service powered
/// by `DartotsuExtensionBridge`, with live Rx stream subscriptions, repo /
/// extension persistence, plugin bootstrap, uptime checks, and benchmarking.
class MihonExtensionService extends ChangeNotifier {
  MihonExtensionService({this._prefs});

  /// Shared singleton used across Extensions, Content View, Stack, and Chapters.
  static final MihonExtensionService shared = MihonExtensionService();

  static const String engineMihon = 'aniyomi';
  static const String engineMangayomi = 'mangayomi';
  static const List<String> _engines = [engineMihon, engineMangayomi];

  final MangrinBridgeNetwork _network = MangrinBridgeNetwork();
  SharedPreferences? _prefs;
  bool _initialized = false;

  /// Shared bridge network client (browser User-Agent + cookie jar) reused by
  /// the reader so protected Mihon/Mangayomi page images load reliably.
  MangrinBridgeNetwork get network => _network;
  bool _initializing = false;
  Future<void>? _initFuture;
  String? _lastError;
  String _activeEngine = engineMihon;

  final List<StreamSubscription<dynamic>> _rxSubs = [];
  final Map<String, String> _repoAliases = {};
  final Set<String> _pausedRepos = {};
  final Set<String> _disabledExtensionIds = {};
  final Map<String, String> _formatDefaults = {};
  final Map<String, String> _engineErrors = {};
  final Map<String, String> _repoErrors = {};
  String? _defaultExtensionId;
  bool _dohEnabled = true;
  bool _clearCookiesOnExit = false;

  bool get isInitialized => _initialized;
  bool get isInitializing => _initializing;
  String? get lastError => _lastError;
  String get activeEngine => _activeEngine;
  bool get isMangayomiEngine => _activeEngine == engineMangayomi;
  String? get defaultExtensionId => _defaultExtensionId;
  bool get dohEnabled => _dohEnabled;
  bool get clearCookiesOnExit => _clearCookiesOnExit;

  bool isRepoPaused(String url) => _pausedRepos.contains(url);
  String repoDisplayName(Repo repo) =>
      _repoAliases[repo.url] ??
      (repo.name?.trim().isNotEmpty == true ? repo.name! : repo.url);

  String? get activeEngineError => _engineErrors[_activeEngine];
  String? get activeRepoError => _repoErrors[_activeEngine];
  bool get isRepoLoading =>
      _mangaExtension?.state(ItemType.manga).loadingRepo.value ?? false;
  double? get repoLoadProgress =>
      _mangaExtension?.state(ItemType.manga).repoLoadProgress.value;
  bool get isLoadingAvailable =>
      _mangaExtension?.state(ItemType.manga).loadingAvailable.value ?? false;
  bool get isLoadingInstalled =>
      _mangaExtension?.state(ItemType.manga).loadingInstalled.value ?? false;

  String _qualifiedKey(String engineId, Source source) =>
      '$engineId:${source.id ?? source.name ?? ''}';

  /// Stable engine-qualified identity for a source.
  String extensionKey(Source source, {String? engineId}) {
    final eid = engineId ?? engineIdForSource(source) ?? _activeEngine;
    return _qualifiedKey(eid, source);
  }

  String? engineIdForSource(Source source) {
    final ordered = _activeEngine == engineMihon
        ? const [engineMihon, engineMangayomi]
        : const [engineMangayomi, engineMihon];
    // Prefer exact object identity across engines first.
    for (final eid in ordered) {
      final ext = _extensionFor(eid);
      if (ext == null) continue;
      final state = ext.state(ItemType.manga);
      for (final list in [
        state.installed.value,
        state.available.value,
        state.rawAvailable.value,
      ]) {
        if (list.any((s) => identical(s, source))) return eid;
      }
    }
    // Fall back to matching id + language + repo metadata.
    final sid = source.id ?? source.name;
    for (final eid in ordered) {
      final ext = _extensionFor(eid);
      if (ext == null) continue;
      final state = ext.state(ItemType.manga);
      for (final list in [
        state.installed.value,
        state.available.value,
        state.rawAvailable.value,
      ]) {
        for (final candidate in list) {
          if ((candidate.id ?? candidate.name) == sid &&
              (candidate.lang ?? '') == (source.lang ?? '') &&
              (candidate.repo ?? '') == (source.repo ?? '')) {
            return eid;
          }
        }
      }
    }
    return _extensionFor(_activeEngine) != null ? _activeEngine : null;
  }

  bool isExtensionDisabled(Source source) {
    final eid = engineIdForSource(source);
    if (eid != null && _disabledExtensionIds.contains(extensionKey(source, engineId: eid))) {
      return true;
    }
    final raw = source.id ?? source.name ?? '';
    return _disabledExtensionIds.contains(raw);
  }

  bool isDefaultExtension(Source source) {
    final eid = engineIdForSource(source);
    final key = extensionKey(source, engineId: eid);
    if (_defaultExtensionId == key) return true;
    final raw = source.id ?? source.name ?? '';
    return _defaultExtensionId == raw;
  }

  Future<void> initialize() {
    if (_initialized) return Future.value();
    final pending = _initFuture;
    if (pending != null) return pending;
    final future = _initializeInternal();
    _initFuture = future;
    return future.whenComplete(() {
      if (identical(_initFuture, future)) _initFuture = null;
    });
  }

  Future<void> _initializeInternal() async {
    _initializing = true;
    _lastError = null;
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.extensionSettingsKey);
      if (raw != null && raw.isNotEmpty) {
        try {
          final decodedRaw = jsonDecode(raw);
          if (decodedRaw is Map) {
            final decoded = Map<String, dynamic>.from(decodedRaw);
            final aliases = decoded['repoAliases'];
            if (aliases is Map) {
              _repoAliases.addAll(
                aliases.map((k, v) => MapEntry(k.toString(), v.toString())),
              );
            }
            final paused = decoded['pausedRepos'];
            if (paused is List) {
              _pausedRepos
                  .addAll(paused.map((e) => e.toString()));
            }
            final disabled = decoded['disabledExt'];
            if (disabled is List) {
              _disabledExtensionIds
                  .addAll(disabled.map((e) => e.toString()));
            }
            final formatDefaults = decoded['formatDefaults'];
            if (formatDefaults is Map) {
              _formatDefaults.addAll(
                formatDefaults.map((k, v) => MapEntry(k.toString(), v.toString())),
              );
            }
            _defaultExtensionId = decoded['defaultExtId'] as String?;
            _dohEnabled = decoded['doh'] as bool? ?? true;
            _clearCookiesOnExit = decoded['clearCookies'] as bool? ?? false;
            final savedEngine = decoded['activeEngine'] as String?;
            if (savedEngine == engineMihon || savedEngine == engineMangayomi) {
              _activeEngine = savedEngine!;
            }
          }
        } catch (_) {
          // Corrupt settings JSON should never prevent extensions from loading.
        }
      }

      await DartotsuExtensionBridge.init(
        network: _network,
      );
      _initialized = true;

      // Initialize both engines independently so if one fails (e.g. the
      // Aniyomi plugin is missing) the other still works cleanly.
      for (final eid in _engines) {
        await _initEngine(eid);
      }

      try {
        final switchError = await DartotsuExtensionBridge.extensions
            .switchManager(ItemType.manga, _activeEngine);
        if (switchError != null && switchError.isNotEmpty) {
          _engineErrors[_activeEngine] = switchError;
        }
      } catch (e) {
        _engineErrors[_activeEngine] = describeError(e);
      }
      _rebindAllEngineStreams();
    } catch (e) {
      _lastError = describeError(e);
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  Future<void> _initEngine(
    String engineId, {
    bool initializeAvailable = true,
  }) async {
    final ext = _extensionFor(engineId);
    if (ext == null) return;
    try {
      final plugin = ext.plugin;
      if (plugin != null) {
        try {
          final installed = await plugin.isInstalled();
          plugin.installed.value = installed;
        } catch (_) {}
        if (!plugin.installed.value) {
          _engineErrors[engineId] =
              'Install the Aniyomi plugin to run Mihon extensions.';
          return;
        }
      }

      final ready = await ext.ensureInitialized();
      if (!ready || ext.isFailed) {
        _engineErrors[engineId] =
            ext.initError ?? '${ext.name} failed to initialize.';
        return;
      }
      _engineErrors.remove(engineId);

      if (plugin != null) {
        unawaited(_checkPluginUpdateSilently(ext));
      }

      try {
        await ext.initializeInstalled(ItemType.manga);
        await ext.fetchInstalledMangaExtensions();
        final state = ext.state(ItemType.manga);
        // Deterministically await the installed load completion even when a
        // concurrent manager init kicked off another fetch.
        var attempts = 0;
        while (state.loadingInstalled.value && attempts < 100) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          attempts++;
        }
      } catch (e) {
        _lastError = describeError(e);
      }

      if (initializeAvailable) {
        final state = ext.state(ItemType.manga);
        final repos = ext.loadRepos(ItemType.manga);
        if (repos.isEmpty) {
          state.rawAvailable.value = const [];
          state.available.value = const [];
          state.loadingAvailable.value = false;
        } else {
          final active = ext.loadActiveRepo(ItemType.manga) ?? repos.first;
          final paused = isRepoPaused(active.url);
          if (!paused && !state.loadingAvailable.value) {
            if (!state.availableInitialized) {
              state.availableInitialized = true;
            }
            unawaited(_fetchAvailableSafely(ext, engineId));
          }
        }
      }
    } catch (e) {
      _engineErrors[engineId] = describeError(e);
      _lastError = describeError(e);
    }
  }

  Future<void> _fetchAvailableSafely(
    Extension ext,
    String engineId, {
    bool force = false,
  }) async {
    final state = ext.state(ItemType.manga);
    if (state.loadingAvailable.value && !force) return;
    state.availableInitialized = true;
    try {
      _repoErrors.remove(engineId);
      await ext.fetchExtension(ItemType.manga);
    } catch (e) {
      final message = describeError(e);
      _repoErrors[engineId] = message;
      _lastError = message;
      state.loadingAvailable.value = false;
    } finally {
      if (state.loadingAvailable.value) {
        state.loadingAvailable.value = false;
      }
      notifyListeners();
    }
  }

  Future<void> _checkPluginUpdateSilently(Extension ext) async {
    final plugin = ext.plugin;
    if (plugin == null) return;
    try {
      await plugin.checkForUpdate();
    } catch (_) {}
    notifyListeners();
  }

  Extension? _extensionFor(String engineId) {
    if (!_initialized && !_initializing) return null;
    try {
      for (final m in DartotsuExtensionBridge.extensions.managers) {
        if (m.id == engineId) return m;
      }
    } catch (_) {}
    return null;
  }

  void _rebindAllEngineStreams() {
    for (final sub in _rxSubs) {
      sub.cancel();
    }
    _rxSubs.clear();
    for (final engineId in _engines) {
      final ext = _extensionFor(engineId);
      if (ext == null) continue;
      final state = ext.state(ItemType.manga);
      _rxSubs.addAll([
        state.installed.listen((_) => notifyListeners()),
        state.available.listen((_) => notifyListeners()),
        state.rawAvailable.listen((_) => notifyListeners()),
        state.repos.listen((_) => notifyListeners()),
        state.activeRepo.listen((_) => notifyListeners()),
        state.loadingInstalled.listen((_) => notifyListeners()),
        state.loadingAvailable.listen((_) => notifyListeners()),
        state.loadingRepo.listen((_) => notifyListeners()),
        state.repoLoadProgress.listen((_) => notifyListeners()),
        state.installProgress.listen((_) => notifyListeners()),
      ]);
      final plugin = ext.plugin;
      if (plugin != null) {
        _rxSubs.addAll([
          plugin.installed.listen((_) => notifyListeners()),
          plugin.availableInRepo.listen((_) => notifyListeners()),
          plugin.updateAvailable.listen((_) => notifyListeners()),
          plugin.downloading.listen((_) => notifyListeners()),
          plugin.progress.listen((_) => notifyListeners()),
          plugin.error.listen((_) => notifyListeners()),
          plugin.indexError.listen((_) => notifyListeners()),
        ]);
      }
    }
  }

  Future<void> switchEngine(String engineId) async {
    if (engineId != engineMihon && engineId != engineMangayomi) return;
    if (_activeEngine == engineId && _initialized) return;
    _activeEngine = engineId;
    await _persistMeta();
    notifyListeners();
    if (!_initialized) {
      await initialize();
      return;
    }
    try {
      final error = await DartotsuExtensionBridge.extensions
          .switchManager(ItemType.manga, engineId);
      if (error != null && error.isNotEmpty) {
        _engineErrors[engineId] = error;
      }
      await _initEngine(engineId);
      _rebindAllEngineStreams();
    } catch (e) {
      _engineErrors[engineId] = describeError(e);
      _lastError = describeError(e);
    }
    notifyListeners();
  }

  Future<void> refreshInstalled() async {
    if (!_initialized) {
      await initialize();
      return;
    }
    for (final engineId in _engines) {
      final ext = _extensionFor(engineId);
      if (ext == null) continue;
      if (!ext.isReady) {
        await _initEngine(engineId);
        continue;
      }
      try {
        await ext.refreshInstalled();
        await ext.fetchInstalledMangaExtensions();
        _engineErrors.remove(engineId);
        final repos = ext.loadRepos(ItemType.manga);
        if (repos.isNotEmpty) {
          await _fetchAvailableSafely(ext, engineId, force: true);
        }
      } catch (e) {
        _lastError = describeError(e);
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final sub in _rxSubs) {
      sub.cancel();
    }
    _rxSubs.clear();
    super.dispose();
  }

  Extension? get _mangaExtension {
    if (!_initialized && !_initializing) return null;
    try {
      return _extensionFor(_activeEngine) ??
          DartotsuExtensionBridge.extensions[ItemType.manga];
    } catch (_) {
      return null;
    }
  }

  Extension? get activeExtension => _mangaExtension;

  List<Repo> get repos =>
      _mangaExtension?.loadRepos(ItemType.manga) ?? const [];

  Repo? get activeRepo =>
      _mangaExtension?.state(ItemType.manga).activeRepo.value;

  List<Source> get installedExtensions =>
      _mangaExtension?.state(ItemType.manga).installed.value ?? const [];

  Iterable<({String engineId, Source source})> _allInstalledWithEngine() sync* {
    final orderedEngines = _activeEngine == engineMihon
        ? const [engineMihon, engineMangayomi]
        : const [engineMangayomi, engineMihon];
    final seen = <String>{};
    for (final eid in orderedEngines) {
      final list =
          _extensionFor(eid)?.state(ItemType.manga).installed.value ?? const [];
      for (final s in list) {
        final key =
            '$eid:${s.id ?? s.name ?? ''}:${s.lang ?? ''}:${s.repo ?? ''}';
        if (seen.add(key)) yield (engineId: eid, source: s);
      }
    }
  }

  /// Combined installed extensions from both Mihon (`aniyomi`) and Mangayomi
  /// engines so readers & trackers can use either seamlessly.
  List<Source> get allInstalledExtensions =>
      [for (final item in _allInstalledWithEngine()) item.source];

  List<Source> get availableExtensions =>
      _mangaExtension?.state(ItemType.manga).available.value ?? const [];

  bool get isLoadingExtensions {
    for (final eid in _engines) {
      final st = _extensionFor(eid)?.state(ItemType.manga);
      if (st == null) continue;
      if (st.loadingInstalled.value ||
          st.loadingAvailable.value ||
          st.loadingRepo.value) {
        return true;
      }
    }
    return false;
  }

  double? installProgressFor(Source source) {
    final eid = engineIdForSource(source) ?? _activeEngine;
    final state = _extensionFor(eid)?.state(ItemType.manga);
    return state?.installProgress[source.id];
  }

  bool isSourceInstalled(Source source) {
    final eid = engineIdForSource(source) ?? _activeEngine;
    final list = _extensionFor(eid)?.state(ItemType.manga).installed.value ?? const [];
    return list.any((s) => (s.id ?? s.name) == (source.id ?? source.name));
  }

  Source? _defaultInstalledSource() {
    final installed = allInstalledExtensions.where((s) {
      return !s.isPlaceholder && !isExtensionDisabled(s);
    }).toList();
    if (installed.isEmpty) return null;
    if (_defaultExtensionId != null) {
      for (final s in installed) {
        final eid = engineIdForSource(s);
        final key = extensionKey(s, engineId: eid);
        if (_defaultExtensionId == key ||
            _defaultExtensionId == (s.id ?? s.name)) {
          return s;
        }
      }
    }
    return installed.first;
  }

  Source? get activeDefaultSource => _defaultInstalledSource();

  /// Best extension for a specific format if benchmarked, else the default.
  Source? sourceForFormat(MediaFormat format) {
    final key = _formatDefaults[format.name];
    if (key != null) {
      final found = sourceById(key);
      if (found != null && !isExtensionDisabled(found)) return found;
    }
    return activeDefaultSource;
  }

  Source? sourceById(String? id) {
    if (id == null || id.isEmpty) return activeDefaultSource;
    // Qualified key: <engineId>:<sourceId>.
    for (final engineId in _engines) {
      final prefix = '$engineId:';
      if (id.startsWith(prefix)) {
        final rawId = id.substring(prefix.length);
        final installed =
            _extensionFor(engineId)?.state(ItemType.manga).installed.value ??
                const [];
        for (final s in installed) {
          if ((s.id ?? s.name) == rawId) return s;
        }
        return activeDefaultSource;
      }
    }
    for (final s in allInstalledExtensions) {
      if ((s.id ?? s.name) == id) return s;
    }
    return activeDefaultSource;
  }

  Stream<double> addRepo(String repoUrl) {
    final ext = _mangaExtension;
    final engineId = _activeEngine;
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    final trimmed = repoUrl.trim();
    if (trimmed.isEmpty) {
      return Stream<double>.error(const RepoException('Enter a repository link.'));
    }
    return _trackRepoStream(
      engineId,
      ext.addRepo(trimmed, ItemType.manga),
    );
  }

  Stream<double> _trackRepoStream(String engineId, Stream<double> source) {
    final controller = StreamController<double>.broadcast();
    StreamSubscription<double>? sub;
    sub = source.listen(
      controller.add,
      onError: (Object error, StackTrace stack) {
        _repoErrors[engineId] = describeError(error);
        _lastError = describeError(error);
        notifyListeners();
        controller.addError(error, stack);
      },
      onDone: () {
        _repoErrors.remove(engineId);
        notifyListeners();
        controller.close();
      },
      cancelOnError: false,
    );
    controller.onCancel = () => sub?.cancel();
    return controller.stream;
  }

  Future<void> renameRepo(String url, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      _repoAliases.remove(url);
    } else {
      _repoAliases[url] = trimmed;
    }
    await _persistMeta();
    notifyListeners();
  }

  Future<void> togglePauseRepo(String url) async {
    if (!_pausedRepos.add(url)) {
      _pausedRepos.remove(url);
    }
    await _persistMeta();
    notifyListeners();
  }

  Future<bool> checkRepoHealth(String url) async {
    final trimmed = url.trim();
    final candidates = <String>[
      trimmed,
      if (!trimmed.endsWith('.json'))
        '${trimmed.endsWith('/') ? trimmed : '$trimmed/'}index.min.json',
      if (!trimmed.endsWith('.json'))
        '${trimmed.endsWith('/') ? trimmed : '$trimmed/'}index.json',
    ];
    for (final candidate in candidates) {
      try {
        final uri = Uri.tryParse(candidate);
        if (uri == null || !uri.hasScheme) continue;
        final resp = await http
            .get(
              uri,
              headers: const {'User-Agent': AppConstants.userAgent},
            )
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  Future<void> removeRepo(
    String repoUrl, {
    bool deleteExtensions = false,
  }) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    final engineId = _activeEngine;
    try {
      if (deleteExtensions) {
        for (final s in [...installedExtensions]) {
          if (s.repo == repoUrl) {
            try {
              await ext.uninstallSource(s);
            } catch (_) {}
          }
        }
      }
      await ext.removeRepo(repoUrl, ItemType.manga);
      _repoAliases.remove(repoUrl);
      _pausedRepos.remove(repoUrl);
      _repoErrors.remove(engineId);
      await _persistMeta();
      notifyListeners();
    } catch (e) {
      _lastError = describeError(e);
      _repoErrors[engineId] = _lastError!;
      notifyListeners();
    }
  }

  Future<void> selectRepo(Repo? repo) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    final engineId = _activeEngine;
    if (repo == null) {
      ext.state(ItemType.manga).activeRepo.value = null;
      notifyListeners();
      return;
    }
    try {
      _repoErrors.remove(engineId);
      await ext.selectRepo(repo, ItemType.manga);
    } catch (e) {
      _lastError = describeError(e);
      _repoErrors[engineId] = _lastError!;
      ext.state(ItemType.manga).loadingAvailable.value = false;
    }
    notifyListeners();
  }

  Extension? _extensionForSource(Source source) {
    final eid = engineIdForSource(source);
    if (eid == null) return null;
    return _extensionFor(eid) ?? _mangaExtension;
  }

  Stream<double> installExtension(Source source) {
    final ext = _extensionForSource(source);
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    return ext.installSource(source);
  }

  Stream<double> updateExtension(Source source) {
    final ext = _extensionForSource(source);
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    return ext.updateSource(source);
  }

  Stream<double> reinstallExtension(Source source) {
    final ext = _extensionForSource(source);
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    return ext.reinstallSource(source);
  }

  Future<void> uninstallExtension(Source source) async {
    final ext = _extensionForSource(source);
    if (ext == null) return;
    try {
      await ext.uninstallSource(source);
    } catch (e) {
      _lastError = describeError(e);
      notifyListeners();
      return;
    }
    final eid = engineIdForSource(source);
    final key = extensionKey(source, engineId: eid);
    final raw = source.id ?? source.name ?? '';
    _disabledExtensionIds.remove(key);
    _disabledExtensionIds.remove(raw);
    if (_defaultExtensionId == key || _defaultExtensionId == raw) {
      _defaultExtensionId = null;
    }
    await _persistMeta();
    notifyListeners();
  }

  Future<void> toggleExtensionDisabled(Source source) async {
    final eid = engineIdForSource(source);
    final key = extensionKey(source, engineId: eid);
    final raw = source.id ?? source.name ?? '';
    if (!_disabledExtensionIds.add(key)) {
      _disabledExtensionIds.remove(key);
      _disabledExtensionIds.remove(raw);
    }
    await _persistMeta();
    notifyListeners();
  }

  Future<void> setDefaultExtension(Source source) async {
    _defaultExtensionId = extensionKey(source);
    await _persistMeta();
    notifyListeners();
  }

  Future<void> setDohEnabled(bool value) async {
    _dohEnabled = value;
    await _persistMeta();
    notifyListeners();
  }

  Future<void> setClearCookiesOnExit(bool value) async {
    _clearCookiesOnExit = value;
    await _persistMeta();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Plugin bootstrap/status (Aniyomi runtime plugin)
  // ---------------------------------------------------------------------------

  bool get activeEngineHasPlugin => _mangaExtension?.plugin != null;
  bool get activePluginInstalled =>
      _mangaExtension?.plugin?.installed.value ?? true;
  bool get activePluginDownloading =>
      _mangaExtension?.plugin?.downloading.value ?? false;
  double get activePluginProgress =>
      _mangaExtension?.plugin?.progress.value ?? 0;
  bool get activePluginUpdateAvailable =>
      _mangaExtension?.plugin?.updateAvailable.value ?? false;
  bool get activePluginAvailableInRepo =>
      _mangaExtension?.plugin?.availableInRepo.value ?? false;
  String? get activePluginError {
    final plugin = _mangaExtension?.plugin;
    if (plugin == null) return null;
    return plugin.error.value ?? plugin.indexError.value;
  }

  String get activePluginDisplayName =>
      _mangaExtension?.plugin?.name ?? 'Aniyomi';

  Future<bool> installActivePlugin() async {
    final engineId = _activeEngine;
    final ext = _extensionFor(engineId);
    final plugin = ext?.plugin;
    if (ext == null || plugin == null) return false;
    _lastError = null;
    notifyListeners();
    try {
      final ok = await plugin.download();
      if (!ok) {
        _lastError = plugin.error.value ?? 'Plugin download failed.';
        notifyListeners();
        return false;
      }
      await _initEngine(engineId);
      notifyListeners();
      return _engineErrors[engineId] == null;
    } catch (e) {
      _lastError = describeError(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateActivePlugin() async {
    final engineId = _activeEngine;
    final ext = _extensionFor(engineId);
    final plugin = ext?.plugin;
    if (ext == null || plugin == null) return false;
    try {
      await plugin.update();
      if (ext.isReady) {
        await ext.refreshInstalled();
        await ext.fetchInstalledMangaExtensions();
      } else {
        await _initEngine(engineId);
      }
      notifyListeners();
      return plugin.error.value == null;
    } catch (e) {
      _lastError = describeError(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> checkActivePluginUpdate() async {
    final plugin = _mangaExtension?.plugin;
    if (plugin == null) return false;
    try {
      final hasUpdate = await plugin.checkForUpdate(forceRefresh: true);
      notifyListeners();
      return hasUpdate;
    } catch (e) {
      _lastError = describeError(e);
      notifyListeners();
      return false;
    }
  }

  List<ExtensionSetting> activeEngineSettings(BuildContext context) {
    final ext = _mangaExtension;
    if (ext == null || !ext.isReady) return const [];
    try {
      return ext.settings(context);
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Diagnostics & source calls
  // ---------------------------------------------------------------------------

  /// Checks uptime & latency (ms) for every installed extension.
  Future<Map<String, int?>> checkExtensionsUptime() async {
    final entries = _allInstalledWithEngine()
        .where(
          (item) =>
              !item.source.isPlaceholder &&
              !isExtensionDisabled(item.source) &&
              (item.source.baseUrl ?? '').trim().isNotEmpty,
        )
        .toList();
    final results = <String, int?>{};

    Future<void> checkOne(({String engineId, Source source}) item) async {
      final s = item.source;
      final key = s.name ?? s.id ?? 'Extension';
      final base = s.baseUrl!.trim();
      final uri = Uri.tryParse(base);
      if (uri == null || !uri.hasScheme) return;
      final sw = Stopwatch()..start();
      try {
        final resp = await http
            .head(uri)
            .timeout(const Duration(seconds: 6));
        sw.stop();
        results[key] = resp.statusCode < 500 ? sw.elapsedMilliseconds : null;
      } catch (_) {
        results[key] = null;
      }
    }

    await Future.wait(entries.map(checkOne));
    return results;
  }

  /// Benchmarks installed extensions per format and stores per-format defaults.
  Future<Map<MediaFormat, Source?>> benchmarkPerFormat() async {
    final sources = _allInstalledWithEngine()
        .map((e) => e.source)
        .where((s) => !s.isPlaceholder && !isExtensionDisabled(s))
        .toList();
    final bestPerFormat = <MediaFormat, Source?>{};
    final latencies = <Source, int>{};

    Future<int?> measure(Source source) async {
      final cached = latencies[source];
      if (cached != null) return cached;
      final sw = Stopwatch()..start();
      try {
        await source.methods
            .getPopular(1)
            .timeout(const Duration(seconds: 6));
        sw.stop();
        latencies[source] = sw.elapsedMilliseconds;
        return sw.elapsedMilliseconds;
      } catch (_) {
        return null;
      }
    }

    for (final format in MediaFormat.values) {
      Source? best;
      int? bestMs;
      for (final s in sources) {
        final ms = await measure(s);
        if (ms == null) continue;
        if (bestMs == null || ms < bestMs) {
          bestMs = ms;
          best = s;
        }
      }
      bestPerFormat[format] = best;
    }

    var changed = false;
    for (final entry in bestPerFormat.entries) {
      final best = entry.value;
      if (best == null) continue;
      final key = extensionKey(best);
      if (_formatDefaults[entry.key.name] != key) {
        _formatDefaults[entry.key.name] = key;
        changed = true;
      }
    }
    if (changed) {
      await _persistMeta();
      notifyListeners();
    }
    return bestPerFormat;
  }

  Future<Pages> searchManga(
    Source source,
    String query, {
    int page = 1,
  }) {
    return source.methods.search(query, page, const []);
  }

  Future<DMedia> getMangaDetail(Source source, DMedia media) {
    return source.methods.getDetail(media);
  }

  Future<List<PageUrl>> getChapterPages(Source source, DEpisode chapter) {
    return source.methods.getPageList(chapter);
  }

  Future<List<SourcePreference>> getSourcePreferences(Source source) {
    return source.methods.getPreference();
  }

  Future<bool> setSourcePreference(
    Source source,
    SourcePreference preference,
    dynamic value,
  ) {
    return source.methods.setPreference(preference, value);
  }

  Future<bool> openSourceNativeSettings(Source source) {
    return source.methods.openNativeSettings();
  }

  static final RegExp _langSuffixRe = RegExp(
    r'\s*[\(\[](?:[a-zA-Z]{2,3}(?:-[a-zA-Z]{2,4})?|all|multi)[\)\]]\s*$',
  );
  static final RegExp _multiSpaceRe = RegExp(r'\s+');

  /// Strips trailing language tags like `(EN)`, `[ES]`, `(All)` so multi-lang
  /// subextensions combine cleanly into a single group.
  static String normalizeBaseName(String rawName) {
    var cleaned = rawName.trim();
    cleaned = cleaned.replaceAll(_langSuffixRe, '');
    cleaned = cleaned.replaceAll(_multiSpaceRe, ' ').trim();
    return cleaned.isEmpty ? rawName.trim() : cleaned;
  }

  /// Groups extensions sharing the same normalized name (e.g. multi-language
  /// subextensions) while keeping installed and default entries first.
  /// Optimized with pre-compiled regexes and O(1) installed lookups so
  /// repositories with thousands of extensions stay responsive.
  List<ExtensionGroup> groupExtensions(
    List<Source> sources, {
    Set<String> installedKeys = const {},
    bool sortAlphabetically = false,
  }) {
    final buckets = <String, List<Source>>{};
    final displayNames = <String, String>{};
    // Build O(1) installed lookup set instead of calling isSourceInstalled per item.
    final installedIdSet = <String>{...installedKeys};
    for (final eid in _engines) {
      final list = _extensionFor(eid)?.state(ItemType.manga).installed.value;
      if (list == null) continue;
      for (final s in list) {
        installedIdSet.add('${s.id ?? s.name ?? ''}|${s.lang ?? ''}');
        installedIdSet.add(s.id ?? s.name ?? '');
      }
    }

    bool isInst(Source s) =>
        installedIdSet.contains('${s.id ?? s.name ?? ''}|${s.lang ?? ''}') ||
        installedIdSet.contains(s.id ?? s.name ?? '');

    for (final s in sources) {
      final rawName = (s.name ?? 'Extension').trim();
      final base = normalizeBaseName(rawName);
      final groupKey = '${base.toLowerCase()}|${s.itemType?.index ?? 0}';
      buckets.putIfAbsent(groupKey, () => []).add(s);
      displayNames.putIfAbsent(groupKey, () => base);
    }

    int langRank(String? lang) {
      final l = (lang ?? '').trim().toLowerCase();
      if (l == 'en' || l == 'eng') return 0;
      if (l == 'all' || l == 'multi') return 1;
      if (l.isEmpty) return 3;
      return 2;
    }

    final groups = <ExtensionGroup>[];
    for (final entry in buckets.entries) {
      final members = entry.value;
      if (members.length > 1) {
        members.sort((a, b) {
          final aKey = extensionKey(a);
          final bKey = extensionKey(b);
          final aDef = _defaultExtensionId == aKey ||
              _defaultExtensionId == (a.id ?? a.name);
          final bDef = _defaultExtensionId == bKey ||
              _defaultExtensionId == (b.id ?? b.name);
          if (aDef != bDef) return aDef ? -1 : 1;

          final aInst = isInst(a);
          final bInst = isInst(b);
          if (aInst != bInst) return aInst ? -1 : 1;

          final lr = langRank(a.lang).compareTo(langRank(b.lang));
          if (lr != 0) return lr;

          return (a.lang ?? '').compareTo(b.lang ?? '');
        });
      }

      var installedCount = 0;
      var hasUpdate = false;
      var allDisabled = true;
      for (final m in members) {
        if (isInst(m)) {
          installedCount++;
          if (m.hasUpdate == true) hasUpdate = true;
          if (!isExtensionDisabled(m)) allDisabled = false;
        }
      }
      if (installedCount == 0) allDisabled = false;

      groups.add(
        ExtensionGroup(
          key: entry.key,
          name: displayNames[entry.key] ?? 'Extension',
          sources: members,
          primary: members.first,
          installedCount: installedCount,
          hasUpdate: hasUpdate,
          allDisabled: allDisabled,
        ),
      );
    }

    if (sortAlphabetically) {
      groups.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return groups;
  }

  static String describeError(Object error) {
    try {
      return Extension.describeError(error);
    } catch (_) {
      return error.toString();
    }
  }

  Future<void> _persistMeta() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.extensionSettingsKey,
      jsonEncode({
        'activeEngine': _activeEngine,
        'repoAliases': _repoAliases,
        'pausedRepos': _pausedRepos.toList(),
        'disabledExt': _disabledExtensionIds.toList(),
        'defaultExtId': _defaultExtensionId,
        'formatDefaults': _formatDefaults,
        'doh': _dohEnabled,
        'clearCookies': _clearCookiesOnExit,
      }),
    );
  }
}

/// Smartly grouped extension entry combining subextensions (e.g. multiple
/// language variants of the same site) under one collapsible row.
class ExtensionGroup {
  const ExtensionGroup({
    required this.key,
    required this.name,
    required this.sources,
    required this.primary,
    required this.installedCount,
    required this.hasUpdate,
    required this.allDisabled,
  });

  final String key;
  final String name;
  final List<Source> sources;
  final Source primary;
  final int installedCount;
  final bool hasUpdate;
  final bool allDisabled;

  bool get isMulti => sources.length > 1;
  bool get hasInstalled => installedCount > 0;

  List<String> get langs {
    final seen = <String>{};
    final out = <String>[];
    for (final s in sources) {
      final l = (s.lang ?? '').trim().toUpperCase();
      if (l.isNotEmpty && seen.add(l)) out.add(l);
    }
    return out;
  }
}
