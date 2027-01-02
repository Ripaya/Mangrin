import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import '../services/mahomi/mahomi_models.dart';
import '../services/mihon_extension_service.dart';
import 'content_plugin.dart';

/// [ContentPlugin] adapter for Aniyomi / Mihon extension repositories backed
/// by `dartotsu_extension_bridge`.
class ExtensionBridgePlugin implements ContentPlugin {
  ExtensionBridgePlugin({MihonExtensionService? service})
      : _service = service ?? MihonExtensionService.shared;

  final MihonExtensionService _service;

  @override
  String get id => 'mihon';

  @override
  String get displayName => 'Aniyomi / Mihon';

  @override
  String get sourcePrefix => 'aniyomi:';

  @override
  String? get badgeLabel => null;

  @override
  PluginPriority get priorityKey => PluginPriority.mihon;

  @override
  bool isEnabled(AppPreferencesRepository? prefs) =>
      prefs?.aniyomiEnabled ?? false;

  @override
  Future<void> setEnabled(AppPreferencesRepository prefs, bool value) =>
      prefs.setAniyomiEnabled(value);

  @override
  bool ownsSourceId(String? sourceId) =>
      MihonExtensionService.isAniyomiSourceId(sourceId);

  @override
  String? rawSourceIdFromExtension(String? extensionId) {
    final trimmed = extensionId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return ownsSourceId(trimmed) ? trimmed : null;
  }

  @override
  String formatExtensionId(String sourceId) {
    final trimmed = sourceId.trim();
    return ownsSourceId(trimmed) ? trimmed : '$sourcePrefix$trimmed';
  }

  @override
  List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  }) {
    if (!isEnabled(prefs)) return const [];
    return _service
        .sourceStatusesFor(prefs: prefs)
        .where((s) => !s.disabled && s.capabilities.contains(capability))
        .toList(growable: false);
  }

  @override
  String sourceDisplayName(String sourceId) =>
      _service.displayNameForSource(sourceId);

  @override
  bool handlesError(Object error) {
    final raw = error.toString();
    return raw.contains('Aniyomi') ||
        raw.contains('Mihon') ||
        raw.contains('repository');
  }

  @override
  String errorMessage(Object error) =>
      MihonExtensionService.describeError(error);

  @override
  Future<void> ensureReady({bool allowDownload = false}) async {
    await _service.ensureReady(allowDownload: allowDownload);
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
      forcedSourceId: ownsSourceId(forcedSourceId) ? forcedSourceId : null,
      strictSource: strictSource,
      overrideLanguage: overrideLanguage,
      preferredScanlator: preferredScanlator,
      stickToScanlator: stickToScanlator,
      forcedMatchedId: forcedMatchedId,
      forcedMatchedUrl: forcedMatchedUrl,
      forcedMatchedTitle: forcedMatchedTitle,
      prefs: prefs,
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
      sourceId: sourceId,
    );
  }
}
