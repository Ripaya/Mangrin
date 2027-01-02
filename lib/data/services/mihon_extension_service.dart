import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' as deb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import 'cookie_store.dart';
import 'mahomi/mahomi_models.dart';
import 'mangrin_bridge_network.dart';

/// Adapts Mangrin's shared HTTP client, User-Agent, and persisted [CookieStore]
/// to `DartotsuExtensionBridge`'s [deb.BridgeNetwork].
class _MangrinBridgeNetworkAdapter extends deb.BridgeNetwork {
  _MangrinBridgeNetworkAdapter(this._network, this._cookieStore);

  final MangrinBridgeNetwork _network;
  final CookieStore _cookieStore;

  @override
  http.Client get httpClient => _network.httpClient;

  @override
  String? get userAgent => _network.userAgent;

  @override
  Future<String?> getCookies(String url) async {
    await _cookieStore.load();
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final map = _cookieStore.cookiesForHost(url);
    if (map.isEmpty || host.isEmpty) return null;
    final isSecure = url.trim().toLowerCase().startsWith('https://');
    return jsonEncode([
      for (final entry in map.entries)
        {
          'name': entry.key,
          'value': entry.value,
          'domain': host,
          'hostOnly': true,
          'path': '/',
          'expires': null,
          'secure': isSecure,
          'httpOnly': false,
        },
    ]);
  }

  @override
  Future<void> setCookies(String url, List<String> cookies) async {
    await _cookieStore.load();
    await _cookieStore.setResponseCookies(url, cookies);
  }
}

/// Groups language-split Mihon / Aniyomi [deb.Source] entries under one main
/// extension (for example, all `MangaDex (EN)`, `MangaDex (ES)`, `MangaDex (FR)`
/// sources under a single `MangaDex` group).
class AniyomiExtensionGroup {
  const AniyomiExtensionGroup({
    required this.groupKey,
    required this.displayName,
    required this.sources,
    required this.languages,
    this.version,
    this.hasUpdate = false,
    this.isNsfw = false,
    this.iconUrl,
    this.pkgName,
  });

  final String groupKey;
  final String displayName;
  final List<deb.Source> sources;
  final List<String> languages;
  final String? version;
  final bool hasUpdate;
  final bool isNsfw;
  final String? iconUrl;
  final String? pkgName;

  bool get isMultiLanguage => languages.length > 1;
  deb.Source get primarySource => sources.first;

  /// Selects the best matching [deb.Source] for [targetLang] inside this group.
  ///
  /// Resolution priority:
  /// 1. Exact lowercase match (e.g. `en` == `en`, `pt-br` == `pt-br`)
  /// 2. Base/prefix match (e.g. `en` matches `en-us`, `pt-br` matches `pt`)
  /// 3. Multi-language / `all` source
  /// 4. Optional fallback to first candidate (when [strictLanguage] is false)
  deb.Source? sourceForLanguage(
    String targetLang, {
    Set<String> disabledIds = const {},
    bool strictLanguage = false,
  }) {
    final norm = MihonExtensionService.normalizeLangCode(targetLang);
    final base = norm.split('-').first;
    final candidates = sources.where((s) {
      final id = s.id;
      return id != null &&
          id.isNotEmpty &&
          !s.isPlaceholder &&
          !disabledIds.contains(id);
    }).toList(growable: false);
    if (candidates.isEmpty) return null;

    // 1. Exact match
    for (final s in candidates) {
      if (MihonExtensionService.normalizeLangCode(s.lang) == norm) return s;
    }
    // 2. Prefix / base match
    for (final s in candidates) {
      final lang = MihonExtensionService.normalizeLangCode(s.lang);
      if (lang.isNotEmpty &&
          (lang.startsWith('$norm-') ||
              norm.startsWith('$lang-') ||
              lang.split('-').first == base)) {
        return s;
      }
    }
    // 3. All / multi
    for (final s in candidates) {
      final lang = MihonExtensionService.normalizeLangCode(s.lang);
      if (lang == 'all' || lang == 'multi') return s;
    }
    return strictLanguage ? null : candidates.first;
  }

  /// Convenience check for whether this group contains a specific source ID.
  bool containsSourceId(String? rawId) {
    if (rawId == null || rawId.isEmpty) return false;
    return sources.any((s) => s.id == rawId);
  }
}

/// Optional Mihon / Aniyomi extension & repository bridge powered by
/// `dartotsu_extension_bridge`.
///
/// Strictly lazy: while `aniyomiEnabled` is off (the default), this service
/// never initializes Isar, never registers Rx listeners, and never downloads
/// the Aniyomi runtime plugin. Initialization and plugin installation happen
/// only when [enableAndInstallPlugin] is invoked.
class MihonExtensionService extends ChangeNotifier {
  MihonExtensionService({
    this._prefs,
    MangrinBridgeNetwork? network,
    CookieStore? cookieStore,
  })  : _network = network ?? MangrinBridgeNetwork.shared,
        _cookieStore = cookieStore ?? CookieStore.shared;

  static final MihonExtensionService shared = MihonExtensionService();

  static const String sourcePrefix = 'aniyomi:';
  static const String engineId = 'aniyomi';

  static final RegExp _trailingLangParenRe = RegExp(
    r'\s*\((?:[a-z]{2,3}(?:[-_][a-z]{2,4})?|all|multi|other|zh[-_](?:hans|hant))\)\s*$',
    caseSensitive: false,
  );
  static final RegExp _trailingLangDashRe = RegExp(
    r'\s+-\s+(?:all|multi|[a-z]{2}(?:[-_][a-z]{2})?)\s*$',
    caseSensitive: false,
  );
  static final RegExp _multiSpaceRe = RegExp(r'\s+');
  static final RegExp _normRe = RegExp(r'[^a-z0-9]+');

  static bool isAniyomiSourceId(String? sourceId) {
    if (sourceId == null) return false;
    return sourceId.trim().toLowerCase().startsWith(sourcePrefix);
  }

  static String qualifiedSourceId(String extensionId) {
    final trimmed = extensionId.trim();
    if (trimmed.toLowerCase().startsWith(sourcePrefix)) return trimmed;
    return '$sourcePrefix$trimmed';
  }

  static String? rawExtensionId(String? sourceId) {
    if (sourceId == null) return null;
    final trimmed = sourceId.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toLowerCase().startsWith(sourcePrefix)) {
      final raw = trimmed.substring(sourcePrefix.length).trim();
      return raw.isEmpty ? null : raw;
    }
    return trimmed;
  }

  static String normalizeLangCode(String? raw) {
    if (raw == null) return '';
    return raw.trim().toLowerCase().replaceAll('_', '-');
  }

  /// Strips trailing language tags like `(EN)`, `(PT-BR)`, `(All)`, `- EN`
  /// so language-split variants collapse cleanly under one main extension.
  static String normalizeExtensionBaseName(String rawName) {
    var name = rawName.trim();
    if (name.isEmpty) return 'Extension';
    name = name.replaceFirst(_trailingLangParenRe, '');
    name = name.replaceFirst(_trailingLangDashRe, '');
    name = name.replaceAll(_multiSpaceRe, ' ').trim();
    return name.isEmpty ? rawName.trim() : name;
  }

  /// Extracts `pkgName` from an `ASource`/JSON-serializable `deb.Source` when
  /// available, without importing Android-only Dartotsu classes directly.
  static String? packageNameOf(deb.Source source) {
    try {
      final map = source.toJson();
      final pkg = map['pkgName']?.toString().trim();
      if (pkg != null && pkg.isNotEmpty) return pkg.toLowerCase();
    } catch (_) {}
    return null;
  }

  /// Resolves the target language code from explicit override → user preference
  /// → device locale → `'en'`.
  static String resolveTargetLanguage({
    String? overrideLanguage,
    AppPreferencesRepository? prefs,
  }) {
    final over = normalizeLangCode(overrideLanguage);
    if (over.isNotEmpty && over != 'system') return over;

    final pref = normalizeLangCode(prefs?.defaultChapterLanguage);
    if (pref.isNotEmpty && pref != 'system') return pref;

    try {
      final sys = normalizeLangCode(Platform.localeName);
      if (sys.isNotEmpty) return sys.split('-').first;
    } catch (_) {}
    return 'en';
  }

  /// Groups a flat list of [deb.Source] entries under their main extension.
  static List<AniyomiExtensionGroup> groupSources(
    List<deb.Source> rawSources, {
    String preferredLanguage = 'en',
  }) {
    final buckets = <String, List<deb.Source>>{};
    final displayNames = <String, String>{};
    final pkgNames = <String, String?>{};

    for (final src in rawSources) {
      final id = src.id;
      if (id == null || id.isEmpty || src.isPlaceholder) continue;
      final pkg = packageNameOf(src);
      final baseName = normalizeExtensionBaseName(src.name ?? id);
      final key = (pkg != null && pkg.isNotEmpty)
          ? 'pkg:$pkg'
          : 'name:${baseName.toLowerCase().replaceAll(_normRe, ' ').trim()}';
      buckets.putIfAbsent(key, () => []).add(src);
      displayNames.putIfAbsent(key, () => baseName);
      pkgNames.putIfAbsent(key, () => pkg);
    }

    final prefNorm = normalizeLangCode(preferredLanguage);
    final prefBase = prefNorm.split('-').first;

    int langRank(String lang) {
      final l = normalizeLangCode(lang);
      if (l == prefNorm) return 0;
      if (prefBase.isNotEmpty && l.split('-').first == prefBase) return 1;
      if (l == 'en') return 2;
      if (l == 'all' || l == 'multi') return 3;
      return 4;
    }

    final groups = <AniyomiExtensionGroup>[];
    for (final entry in buckets.entries) {
      final list = List<deb.Source>.from(entry.value)
        ..sort((a, b) {
          final ra = langRank(a.lang ?? '');
          final rb = langRank(b.lang ?? '');
          if (ra != rb) return ra.compareTo(rb);
          return normalizeLangCode(a.lang)
              .compareTo(normalizeLangCode(b.lang));
        });
      final langs = <String>[];
      String? version;
      String? iconUrl;
      var hasUpdate = false;
      var isNsfw = false;
      for (final s in list) {
        final l = normalizeLangCode(s.lang);
        if (l.isNotEmpty && !langs.contains(l)) langs.add(l);
        if ((version == null || version.isEmpty) &&
            (s.version?.trim().isNotEmpty == true)) {
          version = s.version!.trim();
        }
        if ((iconUrl == null || iconUrl.isEmpty) &&
            (s.iconUrl?.trim().isNotEmpty == true)) {
          iconUrl = s.iconUrl!.trim();
        }
        if (s.hasUpdate == true) hasUpdate = true;
        if (s.isNsfw == true) isNsfw = true;
      }
      groups.add(
        AniyomiExtensionGroup(
          groupKey: entry.key,
          displayName: displayNames[entry.key] ?? 'Extension',
          sources: List.unmodifiable(list),
          languages: List.unmodifiable(langs),
          version: version,
          hasUpdate: hasUpdate,
          isNsfw: isNsfw,
          iconUrl: iconUrl,
          pkgName: pkgNames[entry.key],
        ),
      );
    }

    groups.sort(
      (a, b) =>
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
    );
    return List.unmodifiable(groups);
  }

  final MangrinBridgeNetwork _network;
  final CookieStore _cookieStore;
  SharedPreferences? _prefs;
  bool _metaLoaded = false;
  bool _disposed = false;

  bool _bridgeInitialized = false;
  bool _initializing = false;
  Future<bool>? _enableFuture;

  bool _pluginInstalled = false;
  bool _pluginDownloading = false;
  double _pluginProgress = 0.0;
  String? _pluginError;
  String? _lastError;

  deb.Extension? _ext;
  final List<StreamSubscription<dynamic>> _rxSubs = [];

  List<deb.Repo> _repos = const [];
  deb.Repo? _activeRepo;
  List<deb.Source> _installed = const [];
  List<deb.Source> _available = const [];
  Map<String, double> _installProgress = const {};
  bool _loadingRepo = false;
  double? _repoLoadProgress;
  bool _loadingAvailable = false;
  bool _loadingInstalled = false;

  final Set<String> _disabledExtensionIds = {};
  String? _defaultExtensionId;

  // Performance caches: skip redundant search() round-trips, dedupe
  // concurrent chapter fetches, and make flipping between recent chapters
  // instantaneous.
  final Map<String, ({deb.DMedia media, DateTime cachedAt})> _matchCache = {};
  final Map<String, Future<MahomiLoadResult>> _inFlightLoads = {};
  final Map<String, ({List<PageUrl> pages, DateTime cachedAt})> _pageListCache =
      {};
  static const Duration _matchCacheTtl = Duration(hours: 24);
  static const Duration _pageCacheTtl = Duration(minutes: 5);
  static const int _maxPageCacheEntries = 24;

  // Exposed read-only state
  bool get isInitialized => _bridgeInitialized;
  bool get isInitializing => _initializing;
  bool get isSupportedPlatform => Platform.isAndroid;
  bool get isPluginInstalled => _pluginInstalled;
  bool get isPluginDownloading => _pluginDownloading;
  double get pluginProgress => _pluginProgress;
  String? get pluginError => _pluginError;
  String? get lastError => _lastError;

  List<deb.Repo> get repos => _repos;
  deb.Repo? get activeRepo => _activeRepo;
  List<deb.Source> get installedExtensions => _installed;
  List<deb.Source> get availableExtensions => _available;
  bool get isLoadingRepo => _loadingRepo;
  double? get repoLoadProgress => _repoLoadProgress;
  bool get isLoadingAvailable => _loadingAvailable;
  bool get isLoadingInstalled => _loadingInstalled;
  String? get defaultExtensionId => _defaultExtensionId;

  List<AniyomiExtensionGroup> installedGroups({
    AppPreferencesRepository? prefs,
  }) =>
      groupSources(
        _installed,
        preferredLanguage: resolveTargetLanguage(prefs: prefs),
      );

  List<AniyomiExtensionGroup> availableGroups({
    AppPreferencesRepository? prefs,
  }) =>
      groupSources(
        _available,
        preferredLanguage: resolveTargetLanguage(prefs: prefs),
      );

  AniyomiExtensionGroup? findGroupForSourceId(
    String? sourceId, {
    AppPreferencesRepository? prefs,
  }) {
    final raw = rawExtensionId(sourceId);
    if (raw == null) return null;
    for (final g in installedGroups(prefs: prefs)) {
      if (g.containsSourceId(raw)) return g;
    }
    return null;
  }

  double? installProgressOf(String? id) =>
      id == null ? null : _installProgress[id];

  bool isExtensionDisabled(String? id) {
    final raw = rawExtensionId(id);
    if (raw == null) return false;
    return _disabledExtensionIds.contains(raw);
  }

  bool isGroupDisabled(AniyomiExtensionGroup group) {
    final ids = group.sources.map((s) => s.id).whereType<String>().toList();
    if (ids.isEmpty) return false;
    return ids.every(_disabledExtensionIds.contains);
  }

  bool isDefaultExtension(String? id) {
    final raw = rawExtensionId(id);
    if (raw == null || _defaultExtensionId == null) return false;
    return _defaultExtensionId == raw;
  }

  bool isDefaultGroup(AniyomiExtensionGroup group) {
    if (_defaultExtensionId == null) return false;
    return group.containsSourceId(_defaultExtensionId);
  }

  List<deb.Source> get enabledInstalledExtensions {
    return _installed.where((s) {
      final id = s.id;
      if (id == null || id.isEmpty || s.isPlaceholder) return false;
      return !_disabledExtensionIds.contains(id);
    }).toList(growable: false);
  }

  /// Exposes one clean status entry per main installed extension group so
  /// pickers (`ContentSourceSheet`, manual match picker) aren't flooded with
  /// 30+ duplicate rows for multi-language extensions like MangaDex.
  List<MahomiSourceStatus> sourceStatusesFor({
    AppPreferencesRepository? prefs,
    String? preferredLanguage,
  }) {
    final targetLang = resolveTargetLanguage(
      overrideLanguage: preferredLanguage,
      prefs: prefs,
    );
    final groups = installedGroups(prefs: prefs);
    final out = <MahomiSourceStatus>[];
    for (final g in groups) {
      final picked = g.sourceForLanguage(
            targetLang,
            disabledIds: _disabledExtensionIds,
          ) ??
          g.primarySource;
      final sid = picked.id;
      if (sid == null || sid.isEmpty) continue;
      out.add(
        MahomiSourceStatus(
          id: qualifiedSourceId(sid),
          name: g.displayName,
          origin: picked.baseUrl ?? '',
          version: g.version,
          capabilities: const {'search', 'chapters', 'pages'},
          disabled: isGroupDisabled(g),
        ),
      );
    }
    return out;
  }

  List<MahomiSourceStatus> get sourceStatuses => sourceStatusesFor();

  String displayNameForSource(String sourceId) {
    final raw = rawExtensionId(sourceId);
    if (raw == null) return 'Aniyomi Extension';
    for (final s in _installed) {
      if (s.id == raw) {
        final base = normalizeExtensionBaseName(s.name ?? raw);
        return base;
      }
    }
    for (final s in _available) {
      if (s.id == raw) {
        return normalizeExtensionBaseName(s.name ?? raw);
      }
    }
    return raw;
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> _loadMeta() async {
    if (_metaLoaded) return;
    _metaLoaded = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.extensionSettingsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final disabled = decoded['disabledExtensions'];
      if (disabled is List) {
        _disabledExtensionIds
          ..clear()
          ..addAll(disabled.map((e) => e.toString()).where((s) => s.isNotEmpty));
      }
      final def = decoded['defaultExtensionId']?.toString().trim();
      _defaultExtensionId = (def == null || def.isEmpty) ? null : def;
    } catch (_) {}
  }

  Future<void> _persistMeta() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'disabledExtensions': _disabledExtensionIds.toList()..sort(),
        'defaultExtensionId': _defaultExtensionId,
      });
      await _prefs!.setString(AppConstants.extensionSettingsKey, payload);
    } catch (_) {}
  }

  /// Lazily initializes `DartotsuExtensionBridge` and downloads/installs the
  /// Aniyomi plugin ONLY when not yet installed.
  Future<bool> enableAndInstallPlugin({bool allowDownload = true}) {
    final pending = _enableFuture;
    if (pending != null) return pending;
    final future = _enableAndInstallImpl(allowDownload: allowDownload);
    _enableFuture = future.whenComplete(() => _enableFuture = null);
    return _enableFuture!;
  }

  Future<bool> _enableAndInstallImpl({required bool allowDownload}) async {
    await _loadMeta();
    if (!Platform.isAndroid) {
      _lastError =
          'Aniyomi / Mihon runtime extensions are only supported on Android.';
      _pluginError = _lastError;
      _safeNotify();
      return false;
    }

    _initializing = true;
    _lastError = null;
    _pluginError = null;
    _safeNotify();

    try {
      if (!_bridgeInitialized) {
        await deb.DartotsuExtensionBridge.init(
          network: _MangrinBridgeNetworkAdapter(_network, _cookieStore),
        );
        _bridgeInitialized = true;
      }

      final manager = deb.DartotsuExtensionBridge.extensions;
      final ext = manager.managers.cast<deb.Extension?>().firstWhere(
            (m) => m?.id == engineId,
            orElse: () => null,
          );
      if (ext == null) {
        _lastError = 'Aniyomi extension backend is unavailable in this build.';
        _pluginError = _lastError;
        return false;
      }
      _ext = ext;
      _bindExtensionStreams(ext);

      final plugin = ext.plugin;
      if (plugin != null) {
        final alreadyInstalled = await plugin.isInstalled();
        _pluginInstalled = alreadyInstalled;
        plugin.installed.value = alreadyInstalled;

        if (!alreadyInstalled) {
          if (!allowDownload) return false;
          _pluginDownloading = true;
          _pluginProgress = 0.0;
          _safeNotify();

          final ok = await plugin.download();
          _pluginDownloading = false;
          if (!ok) {
            _pluginInstalled = await plugin.isInstalled();
            _pluginError = plugin.error.value ??
                'Could not download the Aniyomi extension plugin.';
            _lastError = _pluginError;
            return false;
          }
          _pluginInstalled = true;
          _pluginProgress = 1.0;
        }
      } else {
        _pluginInstalled = true;
      }

      final ready = await ext.ensureInitialized();
      if (!ready) {
        _lastError = ext.initError ?? 'Failed to initialize Aniyomi runtime.';
        return false;
      }

      await ext.initializeInstalled(deb.ItemType.manga);
      await ext.initializeAvailable(deb.ItemType.manga);
      _syncFromState(ext);
      return true;
    } catch (e) {
      _pluginDownloading = false;
      _lastError = describeError(e);
      _pluginError = _lastError;
      return false;
    } finally {
      _initializing = false;
      _safeNotify();
    }
  }

  Future<bool> ensureReady({bool allowDownload = false}) async {
    if (_bridgeInitialized &&
        _ext != null &&
        _ext!.isReady &&
        _pluginInstalled) {
      if (!_metaLoaded) await _loadMeta();
      return true;
    }
    return enableAndInstallPlugin(allowDownload: allowDownload);
  }

  void _bindExtensionStreams(deb.Extension ext) {
    _cancelRxSubs();
    final state = ext.state(deb.ItemType.manga);

    void watch(dynamic rx, void Function() onUpdate) {
      try {
        final sub = rx.listen((dynamic _) {
          if (_disposed) return;
          try {
            onUpdate();
            _safeNotify();
          } catch (_) {}
        });
        if (sub is StreamSubscription<dynamic>) {
          _rxSubs.add(sub);
        }
      } catch (_) {}
    }

    watch(state.repos, () => _repos = List.unmodifiable(state.repos.value));
    watch(state.activeRepo, () => _activeRepo = state.activeRepo.value);
    watch(
      state.installed,
      () => _installed = List.unmodifiable(
        state.installed.value.where((s) => !s.isPlaceholder),
      ),
    );
    watch(
      state.available,
      () => _available = List.unmodifiable(
        state.available.value.where((s) => !s.isPlaceholder),
      ),
    );
    watch(state.loadingRepo, () => _loadingRepo = state.loadingRepo.value);
    watch(
      state.repoLoadProgress,
      () => _repoLoadProgress = state.repoLoadProgress.value,
    );
    watch(
      state.loadingAvailable,
      () => _loadingAvailable = state.loadingAvailable.value,
    );
    watch(
      state.loadingInstalled,
      () => _loadingInstalled = state.loadingInstalled.value,
    );
    watch(
      state.installProgress,
      () => _installProgress = Map.unmodifiable(state.installProgress),
    );

    final plugin = ext.plugin;
    if (plugin != null) {
      watch(plugin.installed, () => _pluginInstalled = plugin.installed.value);
      watch(
        plugin.downloading,
        () => _pluginDownloading = plugin.downloading.value,
      );
      watch(plugin.progress, () => _pluginProgress = plugin.progress.value);
      watch(plugin.error, () => _pluginError = plugin.error.value);
    }

    _syncFromState(ext);
  }

  void _syncFromState(deb.Extension ext) {
    final state = ext.state(deb.ItemType.manga);
    _repos = List.unmodifiable(state.repos.value);
    _activeRepo = state.activeRepo.value;
    _installed = List.unmodifiable(
      state.installed.value.where((s) => !s.isPlaceholder),
    );
    _available = List.unmodifiable(
      state.available.value.where((s) => !s.isPlaceholder),
    );
    _loadingRepo = state.loadingRepo.value;
    _repoLoadProgress = state.repoLoadProgress.value;
    _loadingAvailable = state.loadingAvailable.value;
    _loadingInstalled = state.loadingInstalled.value;
    _installProgress = Map.unmodifiable(state.installProgress);
  }

  void _cancelRxSubs() {
    for (final sub in _rxSubs) {
      unawaited(sub.cancel());
    }
    _rxSubs.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRxSubs();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Repositories
  // ---------------------------------------------------------------------------

  Future<void> addRepo(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw const deb.RepoException('Enter a valid repository URL.');
    }
    final ok = await ensureReady(allowDownload: true);
    if (!ok || _ext == null) {
      throw StateError(_lastError ?? 'Enable Aniyomi / Mihon first.');
    }
    _lastError = null;
    _safeNotify();
    try {
      await _ext!.addRepo(trimmed, deb.ItemType.manga).drain<void>();
      _syncFromState(_ext!);
      _safeNotify();
    } catch (e) {
      _lastError = describeError(e);
      _safeNotify();
      rethrow;
    }
  }

  Future<void> removeRepo(deb.Repo repo) async {
    if (_ext == null) return;
    await _ext!.removeRepo(repo.url, deb.ItemType.manga);
    _syncFromState(_ext!);
    _safeNotify();
  }

  Future<void> selectRepo(deb.Repo repo) async {
    if (_ext == null) return;
    await _ext!.selectRepo(repo, deb.ItemType.manga);
    _syncFromState(_ext!);
    _safeNotify();
  }

  Future<void> refreshRepos() async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok || _ext == null) return;
    await _ext!.fetchMangaExtensions();
    await _ext!.fetchInstalledMangaExtensions();
    _syncFromState(_ext!);
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Extensions
  // ---------------------------------------------------------------------------

  Future<void> installExtension(deb.Source source) async {
    final ok = await ensureReady(allowDownload: true);
    if (!ok || _ext == null) {
      throw StateError(_lastError ?? 'Aniyomi runtime is not ready.');
    }
    await _ext!.installSource(source).drain<void>();
    await _ext!.fetchInstalledMangaExtensions();
    await _ext!.fetchMangaExtensions();
    _syncFromState(_ext!);
    _safeNotify();
  }

  Future<void> updateExtension(deb.Source source) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok || _ext == null) return;
    try {
      await _ext!.updateSource(source).drain<void>();
    } on deb.ExtensionUpdateConflict {
      await _ext!.reinstallSource(source).drain<void>();
    }
    await _ext!.fetchInstalledMangaExtensions();
    await _ext!.fetchMangaExtensions();
    _syncFromState(_ext!);
    _safeNotify();
  }

  Future<void> uninstallExtension(deb.Source source) async {
    if (_ext == null) return;
    await _ext!.uninstallSource(source);
    final rawId = source.id;
    if (rawId != null) {
      _disabledExtensionIds.remove(rawId);
      if (_defaultExtensionId == rawId) _defaultExtensionId = null;
      await _persistMeta();
    }
    await _ext!.fetchInstalledMangaExtensions();
    await _ext!.fetchMangaExtensions();
    _syncFromState(_ext!);
    _safeNotify();
  }

  Future<void> toggleExtensionDisabled(String extensionId) async {
    await _loadMeta();
    final raw = rawExtensionId(extensionId);
    if (raw == null) return;
    if (!_disabledExtensionIds.remove(raw)) {
      _disabledExtensionIds.add(raw);
    }
    await _persistMeta();
    _safeNotify();
  }

  Future<void> toggleGroupDisabled(AniyomiExtensionGroup group) async {
    await _loadMeta();
    final ids = group.sources.map((s) => s.id).whereType<String>().toList();
    if (ids.isEmpty) return;
    final currentlyDisabled = ids.every(_disabledExtensionIds.contains);
    if (currentlyDisabled) {
      _disabledExtensionIds.removeAll(ids);
    } else {
      _disabledExtensionIds.addAll(ids);
    }
    await _persistMeta();
    _safeNotify();
  }

  Future<void> setDefaultExtension(String? extensionId) async {
    await _loadMeta();
    final raw = rawExtensionId(extensionId);
    _defaultExtensionId = (_defaultExtensionId == raw) ? null : raw;
    await _persistMeta();
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Extension Settings / Preferences
  // ---------------------------------------------------------------------------

  Future<List<deb.SourcePreference>> getSourcePreferences(
    deb.Source source,
  ) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok || _ext == null) {
      throw StateError(_lastError ?? 'Aniyomi runtime is not ready.');
    }
    try {
      final prefs = await source.methods
          .getPreference()
          .timeout(const Duration(seconds: 12));
      return prefs
          .where((p) => (p.key ?? '').isNotEmpty && p.type != null)
          .toList(growable: false);
    } catch (e) {
      throw StateError(describeError(e));
    }
  }

  Future<bool> setSourcePreference(
    deb.Source source,
    deb.SourcePreference pref,
    dynamic value,
  ) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok || _ext == null) return false;
    try {
      return await source.methods
          .setPreference(pref, value)
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      return false;
    }
  }

  Future<bool> openExtensionSettings(deb.Source source) async {
    if (_ext == null || !_ext!.isReady) return false;
    try {
      return await source.methods.openNativeSettings();
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Language-Aware Content Fetching
  // ---------------------------------------------------------------------------

  /// Returns one best-language [deb.Source] per enabled main extension group
  /// for [targetLang]. If [forcedSourceId] points at ANY variant inside a
  /// multi-language extension group (e.g. `MangaDex (EN)`), switches to the
  /// exact [targetLang] variant under that same main extension (e.g. `MangaDex (ES)`)!
  List<({AniyomiExtensionGroup group, deb.Source source})>
      _orderedGroupSources({
    required String targetLang,
    String? forcedSourceId,
    AppPreferencesRepository? prefs,
  }) {
    final groups = installedGroups(prefs: prefs);
    if (groups.isEmpty) return const [];

    final forcedRaw = rawExtensionId(forcedSourceId);
    if (forcedRaw != null) {
      // Find the group containing forcedRaw so language switching picks the
      // right language variant under the SAME main extension.
      for (final g in groups) {
        if (g.containsSourceId(forcedRaw)) {
          final byLang = g.sourceForLanguage(
            targetLang,
            disabledIds: _disabledExtensionIds,
          );
          if (byLang != null) {
            return [(group: g, source: byLang)];
          }
          final exact = g.sources.cast<deb.Source?>().firstWhere(
                (s) => s?.id == forcedRaw,
                orElse: () => null,
              );
          if (exact != null && !_disabledExtensionIds.contains(exact.id)) {
            return [(group: g, source: exact)];
          }
          return const [];
        }
      }
      return const [];
    }

    final pairs = <({AniyomiExtensionGroup group, deb.Source source})>[];
    for (final g in groups) {
      if (isGroupDisabled(g)) continue;
      final picked = g.sourceForLanguage(
        targetLang,
        disabledIds: _disabledExtensionIds,
      );
      if (picked != null) {
        pairs.add((group: g, source: picked));
      }
    }

    pairs.sort((a, b) {
      final aDef = isDefaultGroup(a.group) ? 0 : 1;
      final bDef = isDefaultGroup(b.group) ? 0 : 1;
      if (aDef != bDef) return aDef.compareTo(bDef);
      // Prefer exact language match over fallback inside auto selection.
      final norm = normalizeLangCode(targetLang);
      final aExact = normalizeLangCode(a.source.lang) == norm ? 0 : 1;
      final bExact = normalizeLangCode(b.source.lang) == norm ? 0 : 1;
      if (aExact != bExact) return aExact.compareTo(bExact);
      return a.group.displayName
          .toLowerCase()
          .compareTo(b.group.displayName.toLowerCase());
    });
    return pairs;
  }

  deb.Source? _findInstalledSource(String? sourceId) {
    final raw = rawExtensionId(sourceId);
    if (raw == null) return null;
    for (final s in _installed) {
      if (s.id == raw) return s;
    }
    return null;
  }

  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    String? overrideLanguage,
    bool searchAllSources = false,
    AppPreferencesRepository? prefs,
  }) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok) {
      throw StateError(_lastError ?? 'Enable Aniyomi / Mihon in You → Plugins.');
    }

    final targetLang = resolveTargetLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );
    final targets = _orderedGroupSources(
      targetLang: targetLang,
      forcedSourceId: searchAllSources ? null : forcedSourceId,
      prefs: prefs,
    );
    if (targets.isEmpty) {
      throw StateError(
        forcedSourceId != null
            ? 'Selected Aniyomi / Mihon extension is not installed or is disabled.'
            : 'No Aniyomi / Mihon extensions installed. Add a repo in You → Plugins.',
      );
    }

    final query = (customQuery?.trim().isNotEmpty == true)
        ? customQuery!.trim()
        : media.title;
    final candidates = <MahomiSearchCandidate>[];
    final pool = searchAllSources || forcedSourceId != null
        ? targets
        : targets.take(4).toList();

    // Run searches concurrently so multi-extension lookups finish in ~1 RTT
    // instead of summing every extension's latency sequentially.
    final perSource = await Future.wait<List<MahomiSearchCandidate>>(
      pool.map((entry) async {
        final src = entry.source;
        final srcId = src.id ?? '';
        final out = <MahomiSearchCandidate>[];
        try {
          final pages = await src.methods
              .search(query, 1, const [])
              .timeout(const Duration(seconds: 15));
          for (final item in pages.list) {
            final title = item.title?.trim() ?? '';
            final url = item.url?.trim() ?? '';
            if (title.isEmpty || url.isEmpty) continue;
            final score = _scoreTitleMatch(media, title);
            if (score >= 70 && srcId.isNotEmpty) {
              _matchCache['$srcId|${_norm(media.title)}'] = (
                media: item,
                cachedAt: DateTime.now(),
              );
            }
            out.add(
              MahomiSearchCandidate(
                id: url,
                title: title,
                score: score,
                sourceId: qualifiedSourceId(srcId),
                url: url,
                posterUrl: item.cover,
              ),
            );
          }
        } catch (_) {
          // One slow/failing extension must not block the rest.
        }
        return out;
      }),
    );

    for (final list in perSource) {
      candidates.addAll(list);
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates;
  }

  Future<MahomiLoadResult> loadChaptersForMedia(
    MediaItem media, {
    String? forcedSourceId,
    bool strictSource = false,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedTitle,
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    AppPreferencesRepository? prefs,
  }) async {
    final targetLang = resolveTargetLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );
    final inflightKey = [
      media.id,
      forcedSourceId ?? 'auto',
      targetLang,
      forcedMatchedId ?? '',
      forcedMatchedUrl ?? '',
      preferredScanlator ?? '',
      stickToScanlator ? '1' : '0',
    ].join('|');
    final existing = _inFlightLoads[inflightKey];
    if (existing != null) return existing;

    final future = _loadChaptersForMediaImpl(
      media,
      targetLang: targetLang,
      forcedSourceId: forcedSourceId,
      strictSource: strictSource,
      forcedMatchedId: forcedMatchedId,
      forcedMatchedUrl: forcedMatchedUrl,
      forcedMatchedTitle: forcedMatchedTitle,
      preferredScanlator: preferredScanlator,
      stickToScanlator: stickToScanlator,
      prefs: prefs,
    );
    _inFlightLoads[inflightKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightLoads[inflightKey], future)) {
        _inFlightLoads.remove(inflightKey);
      }
    }
  }

  Future<MahomiLoadResult> _loadChaptersForMediaImpl(
    MediaItem media, {
    required String targetLang,
    String? forcedSourceId,
    bool strictSource = false,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedTitle,
    String? preferredScanlator,
    bool stickToScanlator = false,
    AppPreferencesRepository? prefs,
  }) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok) {
      throw StateError(_lastError ?? 'Enable Aniyomi / Mihon in You → Plugins.');
    }

    final targets = _orderedGroupSources(
      targetLang: targetLang,
      forcedSourceId: forcedSourceId,
      prefs: prefs,
    );
    if (targets.isEmpty) {
      throw StateError(
        forcedSourceId != null
            ? 'Selected Aniyomi / Mihon extension is not installed or is disabled.'
            : 'No Aniyomi / Mihon extensions installed. Add a repo in You → Plugins.',
      );
    }

    Object? lastErr;
    for (final entry in targets) {
      final group = entry.group;
      final src = entry.source;
      try {
        final forcedRaw = rawExtensionId(forcedSourceId);
        // Only reuse a saved match URL if it belongs to the exact same source ID
        // (switching languages under the same extension may use different URLs/IDs).
        final sameVariant = forcedRaw == null || src.id == forcedRaw;
        String? matchUrl = sameVariant ? (forcedMatchedUrl ?? forcedMatchedId) : null;
        String? matchTitle = sameVariant ? forcedMatchedTitle : null;
        deb.DMedia? matchedMedia;

        if (matchUrl == null || matchUrl.isEmpty) {
          final cacheKey = '${src.id ?? ''}|${_norm(media.title)}';
          final cachedMatch = _matchCache[cacheKey];
          if (cachedMatch != null &&
              DateTime.now().difference(cachedMatch.cachedAt) <=
                  _matchCacheTtl &&
              (cachedMatch.media.url?.trim().isNotEmpty == true)) {
            matchedMedia = cachedMatch.media;
            matchUrl = matchedMedia.url!.trim();
            matchTitle = matchedMedia.title?.trim() ?? media.title;
          } else {
            final pages = await src.methods
                .search(media.title, 1, const [])
                .timeout(const Duration(seconds: 20));
            final ranked = pages.list
                .where(
                  (d) =>
                      (d.url?.trim().isNotEmpty == true) &&
                      (d.title?.trim().isNotEmpty == true),
                )
                .map((d) => (media: d, score: _scoreTitleMatch(media, d.title!)))
                .toList()
              ..sort((a, b) => b.score.compareTo(a.score));
            if (ranked.isEmpty) {
              throw StateError(
                'No results on ${group.displayName} (${(src.lang ?? targetLang).toUpperCase()}) for "${media.title}".',
              );
            }
            matchedMedia = ranked.first.media;
            matchUrl = matchedMedia.url!.trim();
            matchTitle = matchedMedia.title!.trim();
            if ((src.id ?? '').isNotEmpty) {
              _matchCache[cacheKey] = (
                media: matchedMedia,
                cachedAt: DateTime.now(),
              );
            }
          }
        }

        final detailInput = matchedMedia ??
            deb.DMedia(
              title: (matchTitle?.trim().isNotEmpty == true)
                  ? matchTitle!.trim()
                  : media.title,
              url: matchUrl,
              cover: media.coverUrl,
            );
        final detail = await src.methods
            .getDetail(detailInput)
            .timeout(const Duration(seconds: 25));
        final rawEps = detail.episodes ?? const <deb.DEpisode>[];
        if (rawEps.isEmpty) {
          throw StateError(
            'No chapters returned by ${group.displayName} (${(src.lang ?? targetLang).toUpperCase()}).',
          );
        }

        final activeLang = normalizeLangCode(src.lang).isNotEmpty
            ? normalizeLangCode(src.lang)
            : targetLang;
        final availableLanguages = <String>{
          activeLang,
          ...group.languages,
        }.toList(growable: false);

        final scanCounts = <String, int>{};
        final chapters = <DEpisode>[];
        for (final ep in rawEps) {
          final epUrl = ep.url?.trim();
          if (epUrl == null || epUrl.isEmpty) continue;
          final scan = ep.scanlator?.trim();
          if (scan != null && scan.isNotEmpty) {
            scanCounts[scan] = (scanCounts[scan] ?? 0) + 1;
          }
          chapters.add(
            DEpisode(
              episodeNumber: ep.episodeNumber,
              name: ep.name,
              url: epUrl,
              scanlator: scan,
              language: activeLang,
              dateUpload: ep.dateUpload,
            ),
          );
        }
        if (chapters.isEmpty) {
          throw StateError(
            'No readable chapters returned by ${group.displayName} (${activeLang.toUpperCase()}).',
          );
        }

        final filteredChapters = (stickToScanlator &&
                preferredScanlator != null &&
                preferredScanlator.trim().isNotEmpty)
            ? chapters
                .where((c) => c.scanlator == preferredScanlator.trim())
                .toList(growable: false)
            : chapters;

        final effectiveChapters =
            filteredChapters.isNotEmpty ? filteredChapters : chapters;

        final scanlators = scanCounts.keys.toList()..sort();
        String? primaryScanlator;
        if (preferredScanlator != null &&
            scanCounts.containsKey(preferredScanlator)) {
          primaryScanlator = preferredScanlator;
        } else if (scanCounts.isNotEmpty) {
          primaryScanlator = scanCounts.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
        }

        final maxCh = _highestChapterNumber(effectiveChapters);

        final sourceModel = Source(
          id: qualifiedSourceId(src.id ?? ''),
          name: group.displayName,
          baseUrl: src.baseUrl ?? '',
          lang: activeLang,
          itemType: ItemType.manga,
        );

        return MahomiLoadResult(
          source: sourceModel,
          chapters: effectiveChapters,
          language: activeLang,
          availableLanguages: availableLanguages,
          scanlators: scanlators,
          matchedId: matchUrl,
          matchedTitle: matchTitle ?? detail.title ?? media.title,
          matchedUrl: matchUrl,
          primaryScanlator: primaryScanlator,
          scanlatorChapterCounts: scanCounts,
          sourceChapterCount: maxCh,
          confirmedChapterCount: media.totalChapters ?? maxCh,
          chapterCountFromSource: media.totalChapters == null && maxCh != null,
          usedFallbackProvider:
              forcedSourceId != null && !group.containsSourceId(forcedRaw),
        );
      } catch (e) {
        lastErr = e;
        if (strictSource) rethrow;
      }
    }

    throw StateError(describeError(lastErr ?? 'Could not load chapters.'));
  }

  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    String? sourceId,
  }) async {
    final ok = await ensureReady(allowDownload: false);
    if (!ok) {
      throw StateError(_lastError ?? 'Enable Aniyomi / Mihon in You → Plugins.');
    }
    final src = _findInstalledSource(sourceId) ??
        (enabledInstalledExtensions.isNotEmpty
            ? enabledInstalledExtensions.first
            : null);
    if (src == null) {
      throw StateError('Aniyomi / Mihon extension is not installed.');
    }

    final pageCacheKey = '${src.id ?? ''}|${episode.url ?? ''}';
    final cachedPages = _pageListCache[pageCacheKey];
    if (cachedPages != null &&
        DateTime.now().difference(cachedPages.cachedAt) <= _pageCacheTtl) {
      return cachedPages.pages;
    }

    final rawPages = await src.methods
        .getPageList(
          deb.DEpisode(
            url: episode.url,
            name: episode.name,
            episodeNumber: episode.episodeNumber,
            scanlator: episode.scanlator,
            dateUpload: episode.dateUpload,
          ),
        )
        .timeout(const Duration(seconds: 25));

    await _cookieStore.load();
    final out = <PageUrl>[];
    for (final p in rawPages) {
      final url = p.url.trim();
      if (url.isEmpty) continue;
      final headers = <String, String>{...?p.headers};
      final hasUa = headers.keys.any((k) => k.toLowerCase() == 'user-agent');
      if (!hasUa) headers['User-Agent'] = _network.userAgent;
      final hasCookie = headers.keys.any((k) => k.toLowerCase() == 'cookie');
      if (!hasCookie) {
        final cookie = _cookieStore.cookieHeaderForUrl(url);
        if (cookie != null && cookie.isNotEmpty) headers['Cookie'] = cookie;
      }
      final hasReferer = headers.keys.any((k) => k.toLowerCase() == 'referer');
      if (!hasReferer && (src.baseUrl?.trim().isNotEmpty == true)) {
        headers['Referer'] = src.baseUrl!.trim();
      }
      out.add(PageUrl(url, headers: headers, process: p.process));
    }
    if (out.isNotEmpty) {
      if (_pageListCache.length >= _maxPageCacheEntries) {
        _pageListCache.remove(_pageListCache.keys.first);
      }
      _pageListCache[pageCacheKey] = (
        pages: List.unmodifiable(out),
        cachedAt: DateTime.now(),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static int? _highestChapterNumber(List<DEpisode> chapters) {
    double maxVal = 0;
    for (final ep in chapters) {
      final num? parsed = double.tryParse(ep.episodeNumber.trim());
      if (parsed != null && parsed.isFinite && parsed > maxVal) {
        maxVal = parsed.toDouble();
      }
    }
    return maxVal > 0 ? maxVal.floor() : null;
  }

  static String _norm(String value) =>
      value.toLowerCase().replaceAll(_normRe, ' ').trim();

  static int _scoreTitleMatch(MediaItem media, String candidateTitle) {
    final cand = _norm(candidateTitle);
    if (cand.isEmpty) return 0;
    final targets = <String>{
      _norm(media.title),
      if (media.subtitle != null && media.subtitle!.trim().isNotEmpty)
        _norm(media.subtitle!),
      ...media.synonyms.map(_norm),
    }..removeWhere((s) => s.isEmpty);

    var best = 0;
    for (final target in targets) {
      if (cand == target) return 100;
      if (cand.startsWith(target) || target.startsWith(cand)) {
        if (best < 82) best = 82;
        continue;
      }
      if (cand.contains(target) || target.contains(cand)) {
        if (best < 68) best = 68;
        continue;
      }
      final tTokens = target.split(' ').where((t) => t.length > 1).toSet();
      final cTokens = cand.split(' ').where((t) => t.length > 1).toSet();
      if (tTokens.isNotEmpty && cTokens.isNotEmpty) {
        final overlap = tTokens.intersection(cTokens).length;
        final ratio = overlap / tTokens.length;
        final score = (ratio * 65).round();
        if (score > best) best = score;
      }
    }
    return best;
  }

  static String describeError(Object error) {
    if (error is deb.RepoException) return error.message;
    if (error is PlatformException) {
      final msg = error.message?.trim();
      if (msg != null && msg.isNotEmpty) return msg;
      return 'Extension error (${error.code})';
    }
    if (error is StateError) return error.message;
    return friendlyErrorMessage(
      error,
      fallback: 'Aniyomi / Mihon request failed. Please try again.',
    );
  }
}
