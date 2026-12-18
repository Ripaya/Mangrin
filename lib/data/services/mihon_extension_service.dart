import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

/// Mihon / Aniyomi repository & extension bridge service powered by
/// `DartotsuExtensionBridge`. Ready for UI integration when requested.
class MihonExtensionService extends ChangeNotifier {
  MihonExtensionService();

  bool _initialized = false;
  bool _initializing = false;
  String? _lastError;

  bool get isInitialized => _initialized;
  bool get isInitializing => _initializing;
  String? get lastError => _lastError;

  Future<void> initialize() async {
    if (_initialized || _initializing) return;
    _initializing = true;
    _lastError = null;
    notifyListeners();
    try {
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

  Stream<double> addRepo(String repoUrl) {
    final ext = _mangaExtension;
    if (ext == null) {
      return Stream<double>.error(
        StateError('MihonExtensionService is not initialized.'),
      );
    }
    return ext.addRepo(repoUrl.trim(), ItemType.manga);
  }

  Future<void> removeRepo(String repoUrl) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    await ext.removeRepo(repoUrl, ItemType.manga);
    notifyListeners();
  }

  Future<void> selectRepo(Repo repo) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    await ext.selectRepo(repo, ItemType.manga);
    notifyListeners();
  }

  Stream<double> installExtension(Source source) {
    final ext = _mangaExtension;
    if (ext == null) {
      return Stream<double>.error(
        StateError('MihonExtensionService is not initialized.'),
      );
    }
    return ext.installSource(source);
  }

  Future<void> uninstallExtension(Source source) async {
    final ext = _mangaExtension;
    if (ext == null) return;
    await ext.uninstallSource(source);
    notifyListeners();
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
}
