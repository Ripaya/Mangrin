import '../models/media_item.dart';
import '../models/source_models.dart';
import '../plugins/content_plugin.dart';
import '../plugins/plugin_registry.dart';
import '../repositories/app_preferences_repository.dart';
import 'mahomi/mahomi_models.dart';

/// Unified router across all registered [ContentPlugin] implementations inside
/// [PluginRegistry].
///
/// Routing rules:
/// - If a source ID is owned by a specific plugin prefix (e.g. `aniyomi:`,
///   `mahomi:`), route exclusively to that plugin.
/// - Otherwise iterate through enabled plugins ordered by
///   `prefs.pluginPriority` (defaults to [PluginPriority.mihon]), falling
///   back cleanly if a higher-priority plugin fails.
/// - When searching across all sources, combine results from every enabled
///   plugin and break score ties by user priority.
class SourceRouter {
  SourceRouter._();

  static PluginRegistry get _registry => PluginRegistry.shared;

  static bool isAniyomiSourceId(String? sourceId) =>
      _registry.byId('mihon')?.ownsSourceId(sourceId) ?? false;

  static PluginPriority priorityFor(AppPreferencesRepository? prefs) =>
      prefs?.pluginPriority ?? PluginPriority.mihon;

  /// Extracts a routing source ID from a persisted `TrackedEntry.sourceExtensionId`.
  static String? rawSourceIdFromExtension(String? extensionId) {
    final trimmed = extensionId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final owner = _registry.ownerOfSourceId(trimmed);
    if (owner != null) return owner.rawSourceIdFromExtension(trimmed);
    for (final plugin in _registry.plugins) {
      final raw = plugin.rawSourceIdFromExtension(trimmed);
      if (raw != null && raw.isNotEmpty) return raw;
    }
    return null;
  }

  /// Formats a routing source ID for storage in `TrackedEntry.sourceExtensionId`.
  static String extensionIdFromSourceId(String sourceId) {
    final trimmed = sourceId.trim();
    final owner = _registry.ownerOfSourceId(trimmed);
    if (owner != null) return owner.formatExtensionId(trimmed);
    final bundle = _registry.byId('bundle');
    if (bundle != null) return bundle.formatExtensionId(trimmed);
    return trimmed;
  }

  static bool anySourceEnabled(AppPreferencesRepository? prefs) =>
      _registry.enabledOrderedFor(prefs).isNotEmpty;

  static List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  }) {
    final out = <MahomiSourceStatus>[];
    for (final plugin in _registry.enabledOrderedFor(prefs)) {
      out.addAll(plugin.sourcesSupporting(capability, prefs: prefs));
    }
    return out;
  }

  static String sourceDisplayName(String sourceId) {
    final owner = _registry.ownerOfSourceId(sourceId);
    if (owner != null) return owner.sourceDisplayName(sourceId);
    final bundle = _registry.byId('bundle');
    if (bundle != null) return bundle.sourceDisplayName(sourceId);
    return sourceId;
  }

  static String errorMessage(Object error) {
    for (final plugin in _registry.plugins) {
      if (plugin.handlesError(error)) return plugin.errorMessage(error);
    }
    final fallback = _registry.byId('bundle');
    if (fallback != null) return fallback.errorMessage(error);
    return error.toString();
  }

  static ContentPlugin? _resolvePluginForSource(
    String? sourceId, {
    required bool fallbackToBundle,
  }) {
    final trimmed = sourceId?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final owner = _registry.ownerOfSourceId(trimmed);
      if (owner != null) return owner;
      if (fallbackToBundle) return _registry.byId('bundle');
    }
    return null;
  }

  static Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    bool strictSource = false,
    bool searchAllSources = false,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) async {
    final forcedPlugin = _resolvePluginForSource(
      forcedSourceId,
      fallbackToBundle: true,
    );
    if (forcedPlugin != null) {
      if (!forcedPlugin.isEnabled(prefs)) {
        throw StateError('Enable ${forcedPlugin.displayName} in You → Plugins.');
      }
      return forcedPlugin.searchCandidatesForMedia(
        media,
        customQuery: customQuery,
        forcedSourceId: forcedSourceId,
        strictSource: strictSource,
        searchAllSources: searchAllSources,
        expectedChapterCount: expectedChapterCount,
        prefs: prefs,
      );
    }

    final enabled = _registry.enabledOrderedFor(prefs);
    if (enabled.isEmpty) {
      throw StateError('Enable a plugin in You → Plugins.');
    }

    final results = <MahomiSearchCandidate>[];
    Object? lastErr;
    for (final plugin in enabled) {
      try {
        results.addAll(
          await plugin.searchCandidatesForMedia(
            media,
            customQuery: customQuery,
            searchAllSources: searchAllSources,
            expectedChapterCount: expectedChapterCount,
            prefs: prefs,
          ),
        );
      } catch (e) {
        lastErr = e;
      }
    }

    if (results.isEmpty && lastErr != null) {
      throw lastErr;
    }

    final orderIndex = <String, int>{
      for (var i = 0; i < enabled.length; i++) enabled[i].id: i,
    };
    int pluginRank(String? sourceId) {
      final owner = _registry.ownerOfSourceId(sourceId) ?? _registry.byId('bundle');
      return owner != null ? (orderIndex[owner.id] ?? 99) : 99;
    }

    results.sort((a, b) {
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0) return scoreCmp;
      return pluginRank(a.sourceId).compareTo(pluginRank(b.sourceId));
    });
    return results;
  }

  static Future<MahomiLoadResult> loadChaptersForMedia(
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
    final forcedPlugin = _resolvePluginForSource(
      forcedSourceId,
      fallbackToBundle: true,
    );
    if (forcedPlugin != null) {
      if (!forcedPlugin.isEnabled(prefs)) {
        throw StateError('Enable ${forcedPlugin.displayName} in You → Plugins.');
      }
      return forcedPlugin.loadChaptersForMedia(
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

    final enabled = _registry.enabledOrderedFor(prefs);
    if (enabled.isEmpty) {
      throw StateError('Enable a plugin in You → Plugins.');
    }

    Object? lastErr;
    for (final plugin in enabled) {
      try {
        return await plugin.loadChaptersForMedia(
          media,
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
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? StateError('Enable a plugin in You → Plugins.');
  }

  static Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
  }) async {
    final explicit = _resolvePluginForSource(
      sourceId,
      fallbackToBundle: true,
    );
    if (explicit != null) {
      return explicit.getChapterPages(
        episode,
        prefs: prefs,
        sourceId: sourceId,
      );
    }
    final enabled = _registry.enabledOrderedFor(prefs);
    if (enabled.isNotEmpty) {
      return enabled.first.getChapterPages(
        episode,
        prefs: prefs,
        sourceId: sourceId,
      );
    }
    final bundle = _registry.byId('bundle');
    if (bundle != null) {
      return bundle.getChapterPages(
        episode,
        prefs: prefs,
        sourceId: sourceId,
      );
    }
    throw StateError('Enable a plugin in You → Plugins.');
  }
}
