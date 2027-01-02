import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import '../services/mahomi/mahomi_models.dart';
import 'content_plugin.dart';
import 'security/plugin_trust_models.dart';
import 'store/plugin_store_service.dart';

/// Adapter exposing the new official store `mangrin_mihon` JS plugin +
/// verified `mihon_runtime` add-on through Mangrin's existing [ContentPlugin]
/// interface.
///
/// Uses a distinct plugin ID (`mangrin_mihon`) and source prefix (`mm_mihon:`)
/// so the legacy preloaded `DartotsuExtensionBridge` plugin (`mihon`,
/// `aniyomi:`) stays completely untouched and works side by side.
class MangrinMihonPlugin implements ContentPlugin {
  MangrinMihonPlugin({
    PluginStoreService? store,
  }) : _store = store ?? PluginStoreService.shared;

  static const String pluginId = NativeAddonPolicy.officialMihonPluginId;
  static const String prefix = 'mm_mihon:';

  final PluginStoreService _store;

  @override
  String get id => pluginId;

  @override
  String get displayName => 'Mihon (Store)';

  @override
  String get sourcePrefix => prefix;

  @override
  String? get badgeLabel => 'OFFICIAL';

  @override
  PluginPriority get priorityKey => PluginPriority.mihon;

  @override
  bool isEnabled(AppPreferencesRepository? prefs) {
    final rec = _store.installedById(pluginId);
    return rec != null &&
        rec.enabled &&
        rec.isOfficialVerified &&
        !_store.isSafeModeActive;
  }

  @override
  Future<void> setEnabled(AppPreferencesRepository prefs, bool value) =>
      _store.setPluginEnabled(pluginId, value);

  @override
  bool ownsSourceId(String? sourceId) {
    final trimmed = sourceId?.trim().toLowerCase();
    if (trimmed == null || trimmed.isEmpty) return false;
    return trimmed.startsWith(prefix);
  }

  @override
  String? rawSourceIdFromExtension(String? extensionId) {
    final trimmed = extensionId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (!ownsSourceId(trimmed)) return null;
    final raw = trimmed.substring(prefix.length).trim();
    return raw.isEmpty ? null : raw;
  }

  @override
  String formatExtensionId(String sourceId) {
    final trimmed = sourceId.trim();
    return ownsSourceId(trimmed) ? trimmed : '$prefix$trimmed';
  }

  @override
  List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  }) =>
      const [];

  @override
  String sourceDisplayName(String sourceId) =>
      rawSourceIdFromExtension(sourceId) ?? 'Mihon (Store)';

  @override
  bool handlesError(Object error) =>
      error.toString().contains('mangrin_mihon') ||
      error.toString().contains('mihon_runtime');

  @override
  String errorMessage(Object error) => error.toString();

  @override
  Future<void> ensureReady({bool allowDownload = false}) async {
    await _store.load();
    if (!isEnabled(null)) return;
    await _store.startPlugin(
      pluginId,
      mihonBridge: _forwardToVerifiedRuntime,
    );
  }

  Future<String> _forwardToVerifiedRuntime(String method, String argsJson) =>
      _store.invokeVerifiedMihonAddon(method, argsJson);

  Future<dynamic> callPluginMethod(String method, [List<Object?> args = const []]) =>
      _callPlugin(method, args);

  Future<List<Map<String, dynamic>>> listRepos() async {
    final raw = await _callPlugin('listRepos', const []);
    return _asMapList(raw);
  }

  Future<Map<String, dynamic>> addRepo(String url, {String? name}) async {
    final raw = await _callPlugin('addRepo', [url, name ?? '']);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<bool> removeRepo(String url) async {
    final raw = await _callPlugin('removeRepo', [url]);
    return raw is Map && raw['removed'] == true;
  }

  Future<List<Map<String, dynamic>>> refreshRepos() async {
    final raw = await _callPlugin('refreshRepos', const []);
    return _asMapList(raw);
  }

  Future<List<Map<String, dynamic>>> listAvailableExtensions() async {
    final raw = await _callPlugin('listAvailableExtensions', const []);
    return _asMapList(raw);
  }

  Future<List<Map<String, dynamic>>> listInstalledExtensions() async {
    final raw = await _callPlugin('listInstalledExtensions', const []);
    return _asMapList(raw);
  }

  Future<Map<String, dynamic>> installExtension(String pkgName) async {
    final raw = await _callPlugin('installExtension', [pkgName]);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<Map<String, dynamic>> updateExtension(String pkgName) async {
    final raw = await _callPlugin('updateExtension', [pkgName]);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<bool> uninstallExtension(String pkgName) async {
    final raw = await _callPlugin('uninstallExtension', [pkgName]);
    return raw is Map && raw['uninstalled'] == true;
  }

  Future<List<Map<String, dynamic>>> getExtensionSettings(String sourceId) async {
    final raw = await _callPlugin('getExtensionSettings', [sourceId]);
    return _asMapList(raw);
  }

  Future<bool> setExtensionSetting(
    String sourceId,
    String key,
    Object? value,
  ) async {
    final raw = await _callPlugin('setExtensionSetting', [sourceId, key, value]);
    return raw is Map && raw['saved'] == true;
  }

  Future<Map<String, dynamic>> popular(String sourceId, {int page = 1}) async {
    final raw = await _callPlugin('popular', [
      {'sourceId': sourceId, 'page': page},
    ]);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<Map<String, dynamic>> latest(String sourceId, {int page = 1}) async {
    final raw = await _callPlugin('latest', [
      {'sourceId': sourceId, 'page': page},
    ]);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<Map<String, dynamic>> details(
    String sourceId,
    String url, {
    String title = '',
  }) async {
    final raw = await _callPlugin('details', [
      {'sourceId': sourceId, 'url': url, 'title': title},
    ]);
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<List<Map<String, dynamic>>> search(
    String query, {
    String? sourceId,
    int page = 1,
  }) async {
    final raw = await _callPlugin('search', [
      {'query': query, 'sourceId': sourceId, 'page': page},
    ]);
    return _asMapList(raw);
  }

  static List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<dynamic> _callPlugin(String method, List<Object?> args) async {
    final rt = _store.runtimeFor(pluginId) ??
        await _store.startPlugin(
          pluginId,
          mihonBridge: _forwardToVerifiedRuntime,
        );
    return rt.call(method, args);
  }

  @override
  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    bool strictSource = false,
    bool searchAllSources = false,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) async {
    final raw = await _callPlugin('search', [
      {
        'query': (customQuery?.trim().isNotEmpty == true)
            ? customQuery!.trim()
            : media.title,
        'sourceId': rawSourceIdFromExtension(forcedSourceId),
        'page': 1,
      },
    ]);
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          MahomiSearchCandidate(
            id: (item['url'] ?? item['id'] ?? '').toString(),
            title: (item['title'] ?? '').toString(),
            score: (item['score'] as num?)?.toInt() ?? 50,
            sourceId: formatExtensionId((item['sourceId'] ?? '').toString()),
            url: item['url']?.toString(),
            posterUrl: item['coverUrl']?.toString(),
          ),
    ];
  }

  @override
  Future<MahomiLoadResult> loadChaptersForMedia(
    MediaItem media, {
    String? forcedSourceId,
    bool strictSource = false,
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
    bool forceRefresh = false,
  }) async {
    final raw = await _callPlugin('loadChapters', [
      {
        'sourceId': rawSourceIdFromExtension(forcedSourceId),
        'url': forcedMatchedUrl ?? forcedMatchedId,
        'title': forcedMatchedTitle ?? media.title,
        'language': overrideLanguage,
      },
    ]);
    if (raw is! Map) {
      throw StateError('Invalid chapter response from mangrin_mihon plugin.');
    }
    final chapters = <DEpisode>[
      if (raw['chapters'] is List)
        for (final ep in raw['chapters'] as List)
          if (ep is Map)
            DEpisode(
              episodeNumber: (ep['chapterNumber'] ?? ep['number'] ?? '0').toString(),
              name: (ep['name'] ?? '').toString(),
              url: ep['url']?.toString(),
              scanlator: ep['scanlator']?.toString(),
              dateUpload: ep['dateUpload']?.toString(),
            ),
    ];
    final sourceId = formatExtensionId((raw['sourceId'] ?? '').toString());
    return MahomiLoadResult(
      source: Source(
        id: sourceId,
        name: (raw['sourceName'] ?? 'Mihon (Store)').toString(),
        baseUrl: (raw['baseUrl'] ?? '').toString(),
        lang: (raw['lang'] ?? 'en').toString(),
        itemType: ItemType.manga,
      ),
      chapters: chapters,
      language: (raw['lang'] ?? 'en').toString(),
      availableLanguages: [
        if (raw['lang'] != null) raw['lang'].toString(),
      ],
      scanlators: [
        if (raw['scanlators'] is List)
          for (final s in raw['scanlators'] as List) s.toString(),
      ],
      matchedId: (raw['matchedUrl'] ?? raw['matchedId'] ?? '').toString(),
      matchedTitle: raw['matchedTitle']?.toString() ?? media.title,
      matchedUrl: (raw['matchedUrl'] ?? '').toString(),
    );
  }

  @override
  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
  }) async {
    final raw = await _callPlugin('getPages', [
      {
        'sourceId': rawSourceIdFromExtension(sourceId),
        'url': episode.url,
      },
    ]);
    if (raw is! List) return const [];
    return [
      for (final page in raw)
        if (page is Map && (page['url']?.toString().isNotEmpty ?? false))
          PageUrl(
            page['url'].toString(),
            headers: page['headers'] is Map
                ? (page['headers'] as Map).map(
                    (k, v) => MapEntry(k.toString(), v.toString()),
                  )
                : const {},
          ),
    ];
  }
}
