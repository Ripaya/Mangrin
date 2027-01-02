import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import '../services/mahomi_service.dart';
import 'content_plugin.dart';

/// [ContentPlugin] adapter for remote signed source-bundle plugins.
///
/// The display name is read dynamically from the loaded bundle manifest
/// (`plugin_name` / `name` / `display_name`) with a generic fallback so the
/// rest of the app never hardcodes a specific bundle provider name.
class RemoteBundlePlugin implements ContentPlugin {
  RemoteBundlePlugin({MahomiService? service})
      : _service = service ?? MahomiService.shared;

  final MahomiService _service;

  @override
  String get id => 'bundle';

  @override
  String get displayName {
    final raw = _service.activeBundle?.raw;
    final fromBundle = (raw?['plugin_name'] ??
            raw?['display_name'] ??
            raw?['name'])
        ?.toString()
        .trim();
    if (fromBundle != null && fromBundle.isNotEmpty) return fromBundle;
    return 'Mahomi';
  }

  @override
  String get sourcePrefix => 'mahomi:';

  @override
  String? get badgeLabel => 'BETA';

  @override
  PluginPriority get priorityKey => PluginPriority.mahomi;

  @override
  bool isEnabled(AppPreferencesRepository? prefs) =>
      prefs?.mahomiEnabled ?? false;

  @override
  Future<void> setEnabled(AppPreferencesRepository prefs, bool value) =>
      prefs.setMahomiEnabled(value);

  @override
  bool ownsSourceId(String? sourceId) {
    final trimmed = sourceId?.trim();
    if (trimmed == null || trimmed.isEmpty) return false;
    return trimmed.startsWith(sourcePrefix);
  }

  @override
  String? rawSourceIdFromExtension(String? extensionId) =>
      MahomiService.sourceIdFromExtension(extensionId);

  @override
  String formatExtensionId(String sourceId) {
    final trimmed = sourceId.trim();
    return trimmed.startsWith(sourcePrefix) ? trimmed : '$sourcePrefix$trimmed';
  }

  @override
  List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  }) {
    if (!isEnabled(prefs)) return const [];
    return _service.sourcesSupporting(capability);
  }

  @override
  String sourceDisplayName(String sourceId) =>
      _service.sourceDisplayName(sourceId);

  @override
  bool handlesError(Object error) => false;

  @override
  String errorMessage(Object error) => mahomiErrorMessage(error);

  @override
  Future<void> ensureReady({bool allowDownload = false}) async {
    await _service.ensureBundleLoaded();
    if (_service.statuses.isEmpty && _service.isBundleConfigured) {
      await _service.refreshBundle(force: false);
    }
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
  }) {
    return _service.searchCandidatesForMedia(
      media,
      customQuery: customQuery,
      forcedSourceId: forcedSourceId,
      strictSource: strictSource,
      searchAllSources: searchAllSources,
      expectedChapterCount: expectedChapterCount,
      prefs: prefs,
    );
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
  }) {
    return _service.loadChaptersForMedia(
      media,
      forcedSourceId: forcedSourceId,
      strictSource: strictSource,
      overrideLanguage: overrideLanguage,
      preferredScanlator: preferredScanlator,
      stickToScanlator: stickToScanlator,
      forcedMatchedId: forcedMatchedId,
      forcedMatchedUrl: forcedMatchedUrl,
      forcedMatchedSlug: forcedMatchedSlug,
      forcedMatchedTitle: forcedMatchedTitle,
      prefs: prefs,
      forceRefresh: forceRefresh,
    );
  }

  @override
  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
  }) {
    return _service.getChapterPages(
      episode,
      prefs: prefs,
      sourceId: MahomiService.sourceIdFromExtension(sourceId),
    );
  }
}
