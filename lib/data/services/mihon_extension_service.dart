import 'dart:convert';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';

/// Mihon / Aniyomi repository & extension bridge service powered by
/// `DartotsuExtensionBridge`, with repo/extension state & uptime checks.
class MihonExtensionService extends ChangeNotifier {
  MihonExtensionService({this._prefs});

  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _initializing = false;
  String? _lastError;

  final Map<String, String> _repoAliases = {};
  final Set<String> _pausedRepos = {};
  final Set<String> _disabledExtensionIds = {};
  String? _defaultExtensionId;
  bool _dohEnabled = true;
  bool _clearCookiesOnExit = false;

  bool get isInitialized => _initialized;
  bool get isInitializing => _initializing;
  String? get lastError => _lastError;
  String? get defaultExtensionId => _defaultExtensionId;
  bool get dohEnabled => _dohEnabled;
  bool get clearCookiesOnExit => _clearCookiesOnExit;

  bool isRepoPaused(String url) => _pausedRepos.contains(url);
  String repoDisplayName(Repo repo) =>
      _repoAliases[repo.url] ?? (repo.name?.trim().isNotEmpty == true ? repo.name! : repo.url);
  bool isExtensionDisabled(String id) => _disabledExtensionIds.contains(id);

  Future<void> initialize() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    _lastError = null;
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.extensionSettingsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final aliases = decoded['repoAliases'];
        if (aliases is Map<String, dynamic>) {
          _repoAliases.addAll(aliases.map((k, v) => MapEntry(k, v.toString())));
        }
        _pausedRepos.addAll(
          (decoded['pausedRepos'] as List<dynamic>? ?? const [])
              .map((e) => e.toString()),
        );
        _disabledExtensionIds.addAll(
          (decoded['disabledExt'] as List<dynamic>? ?? const [])
              .map((e) => e.toString()),
        );
        _defaultExtensionId = decoded['defaultExtId'] as String?;
        _dohEnabled = decoded['doh'] as bool? ?? true;
        _clearCookiesOnExit = decoded['clearCookies'] as bool? ?? false;
      }

      await DartotsuExtensionBridge.init();
      final mangaExt = _mangaExtension;
      await mangaExt?.ensureInitialized();
      await mangaExt?.initializeInstalled(ItemType.manga);
      _initialized = true;
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  Extension? get _mangaExtension {
    if (!_initialized && !_initializing) return null;
    try {
      return DartotsuExtensionBridge.extensions[ItemType.manga];
    } catch (_) {
      return null;
    }
  }

  List<Repo> get repos =>
      _mangaExtension?.loadRepos(ItemType.manga) ?? const [];

  Repo? get activeRepo => _mangaExtension?.state(ItemType.manga).activeRepo.value;

  List<Source> get installedExtensions =>
      _mangaExtension?.state(ItemType.manga).installed.value ?? const [];

  List<Source> get availableExtensions =>
      _mangaExtension?.state(ItemType.manga).available.value ?? const [];

  Source? get activeDefaultSource {
    final installed = installedExtensions
        .where((s) => !isExtensionDisabled(s.id ?? s.name ?? ''))
        .toList();
    if (installed.isEmpty) return null;
    if (_defaultExtensionId != null) {
      for (final s in installed) {
        if ((s.id ?? s.name) == _defaultExtensionId) return s;
      }
    }
    return installed.first;
  }

  Stream<double> addRepo(String repoUrl) {
    final ext = _mangaExtension;
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    return ext.addRepo(repoUrl.trim(), ItemType.manga);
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
    try {
      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<void> removeRepo(
    String repoUrl, {
    bool deleteExtensions = false,
  }) async {
    final ext = _mangaExtension;
    if (ext == null) return;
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
    await _persistMeta();
    notifyListeners();
  }

  Future<void> selectRepo(Repo? repo) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    if (repo == null) {
      ext.state(ItemType.manga).activeRepo.value = null;
      notifyListeners();
      return;
    }
    await ext.selectRepo(repo, ItemType.manga);
    notifyListeners();
  }

  Stream<double> installExtension(Source source) {
    final ext = _mangaExtension;
    if (ext == null) {
      return Stream<double>.error(
        StateError('Extension bridge is not initialized.'),
      );
    }
    return ext.installSource(source);
  }

  Future<void> uninstallExtension(Source source) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    await ext.uninstallSource(source);
    final sid = source.id ?? source.name ?? '';
    _disabledExtensionIds.remove(sid);
    if (_defaultExtensionId == sid) _defaultExtensionId = null;
    await _persistMeta();
    notifyListeners();
  }

  Future<void> toggleExtensionDisabled(Source source) async {
    final sid = source.id ?? source.name ?? '';
    if (!_disabledExtensionIds.add(sid)) {
      _disabledExtensionIds.remove(sid);
    }
    await _persistMeta();
    notifyListeners();
  }

  Future<void> setDefaultExtension(Source source) async {
    _defaultExtensionId = source.id ?? source.name;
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

  /// Benchmarks installed extensions and selects the fastest responsive one.
  Future<Source?> benchmarkAndSelectBest() async {
    Source? best;
    var bestMs = 999999;
    for (final s in installedExtensions) {
      if (isExtensionDisabled(s.id ?? s.name ?? '')) continue;
      final sw = Stopwatch()..start();
      try {
        await s.methods.getPopular(1).timeout(const Duration(seconds: 6));
        sw.stop();
        if (sw.elapsedMilliseconds < bestMs) {
          bestMs = sw.elapsedMilliseconds;
          best = s;
        }
      } catch (_) {}
    }
    if (best != null) {
      await setDefaultExtension(best);
    }
    return best;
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

  Future<void> _persistMeta() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.extensionSettingsKey,
      jsonEncode({
        'repoAliases': _repoAliases,
        'pausedRepos': _pausedRepos.toList(),
        'disabledExt': _disabledExtensionIds.toList(),
        'defaultExtId': _defaultExtensionId,
        'doh': _dohEnabled,
        'clearCookies': _clearCookiesOnExit,
      }),
    );
  }
}
