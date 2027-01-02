import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import 'mahomi_service.dart';
import 'mihon_extension_service.dart';

/// Unified router across optional Aniyomi / Mihon extensions
/// (`dartotsu_extension_bridge`) and optional Mahomi sources.
///
/// Routing rules:
/// - If a source ID starts with `aniyomi:`, always route to [MihonExtensionService].
/// - If a source ID specifies a Mahomi source, always route to [MahomiService].
/// - When both plugins are enabled and no source is forced, prioritize
///   `prefs.pluginPriority` (defaults to [PluginPriority.mihon]) and fall back
///   to the other enabled plugin when needed.
/// - When searching across "All" sources, combine whichever plugins are enabled,
///   ranking the prioritized plugin ahead on ties.
class SourceRouter {
  SourceRouter._();

  static bool isAniyomiSourceId(String? sourceId) =>
      MihonExtensionService.isAniyomiSourceId(sourceId);

  static PluginPriority priorityFor(AppPreferencesRepository? prefs) =>
      prefs?.pluginPriority ?? PluginPriority.mihon;

  /// Extracts a routing source ID from a persisted `TrackedEntry.sourceExtensionId`.
  /// Preserves the `aniyomi:` prefix for Mihon/Aniyomi extensions and strips
  /// `mahomi:` for Mahomi sources.
  static String? rawSourceIdFromExtension(String? extensionId) {
    final trimmed = extensionId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (isAniyomiSourceId(trimmed)) return trimmed;
    return MahomiService.sourceIdFromExtension(trimmed);
  }

  /// Formats a routing source ID for storage in `TrackedEntry.sourceExtensionId`.
  static String extensionIdFromSourceId(String sourceId) {
    final trimmed = sourceId.trim();
    if (isAniyomiSourceId(trimmed)) return trimmed;
    if (trimmed.startsWith('mahomi:')) return trimmed;
    return 'mahomi:$trimmed';
  }

  static bool anySourceEnabled(AppPreferencesRepository? prefs) {
    if (prefs == null) return false;
    return prefs.mahomiEnabled || prefs.aniyomiEnabled;
  }

  static List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  }) {
    final mahomiOn = prefs?.mahomiEnabled ?? false;
    final aniyomiOn = prefs?.aniyomiEnabled ?? false;
    final priority = priorityFor(prefs);
    final out = <MahomiSourceStatus>[];

    void addAniyomi() {
      if (!aniyomiOn) return;
      out.addAll(
        MihonExtensionService.shared
            .sourceStatusesFor(prefs: prefs)
            .where((s) => !s.disabled && s.capabilities.contains(capability)),
      );
    }

    void addMahomi() {
      if (!mahomiOn) return;
      out.addAll(MahomiService.shared.sourcesSupporting(capability));
    }

    if (priority == PluginPriority.mahomi) {
      addMahomi();
      addAniyomi();
    } else {
      addAniyomi();
      addMahomi();
    }
    return out;
  }

  static String sourceDisplayName(String sourceId) {
    if (isAniyomiSourceId(sourceId)) {
      return MihonExtensionService.shared.displayNameForSource(sourceId);
    }
    return MahomiService.shared.sourceDisplayName(sourceId);
  }

  static String errorMessage(Object error) {
    final raw = error.toString();
    if (raw.contains('Aniyomi') || raw.contains('Mihon') || raw.contains('repository')) {
      return MihonExtensionService.describeError(error);
    }
    return mahomiErrorMessage(error);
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
    final mahomiOn = prefs?.mahomiEnabled ?? false;
    final aniyomiOn = prefs?.aniyomiEnabled ?? false;
    final priority = priorityFor(prefs);

    if (isAniyomiSourceId(forcedSourceId)) {
      if (!aniyomiOn) {
        throw StateError('Enable Aniyomi / Mihon in You → Plugins.');
      }
      return MihonExtensionService.shared.searchCandidatesForMedia(
        media,
        customQuery: customQuery,
        forcedSourceId: forcedSourceId,
        prefs: prefs,
      );
    }

    if (forcedSourceId != null && forcedSourceId.isNotEmpty) {
      if (!mahomiOn) {
        throw StateError('Enable Mahomi in You → Plugins.');
      }
      return MahomiService.shared.searchCandidatesForMedia(
        media,
        customQuery: customQuery,
        forcedSourceId: forcedSourceId,
        strictSource: strictSource,
        searchAllSources: searchAllSources,
        expectedChapterCount: expectedChapterCount,
        prefs: prefs,
      );
    }

    if (!mahomiOn && !aniyomiOn) {
      throw StateError('Enable a plugin in You → Plugins.');
    }

    final results = <MahomiSearchCandidate>[];
    Object? lastErr;

    Future<void> runAniyomi() async {
      if (!aniyomiOn) return;
      try {
        results.addAll(
          await MihonExtensionService.shared.searchCandidatesForMedia(
            media,
            customQuery: customQuery,
            searchAllSources: searchAllSources,
            prefs: prefs,
          ),
        );
      } catch (e) {
        lastErr = e;
      }
    }

    Future<void> runMahomi() async {
      if (!mahomiOn) return;
      try {
        results.addAll(
          await MahomiService.shared.searchCandidatesForMedia(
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

    if (priority == PluginPriority.mahomi) {
      await runMahomi();
      await runAniyomi();
    } else {
      await runAniyomi();
      await runMahomi();
    }

    if (results.isEmpty && lastErr != null) {
      throw lastErr!;
    }

    results.sort((a, b) {
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0) return scoreCmp;
      final aAniyomi = isAniyomiSourceId(a.sourceId);
      final bAniyomi = isAniyomiSourceId(b.sourceId);
      if (aAniyomi == bAniyomi) return 0;
      if (priority == PluginPriority.mihon) {
        return aAniyomi ? -1 : 1;
      }
      return aAniyomi ? 1 : -1;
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
    final mahomiOn = prefs?.mahomiEnabled ?? false;
    final aniyomiOn = prefs?.aniyomiEnabled ?? false;
    final priority = priorityFor(prefs);

    if (isAniyomiSourceId(forcedSourceId)) {
      if (!aniyomiOn) {
        throw StateError('Enable Aniyomi / Mihon in You → Plugins.');
      }
      return MihonExtensionService.shared.loadChaptersForMedia(
        media,
        forcedSourceId: forcedSourceId,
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

    if (forcedSourceId != null && forcedSourceId.isNotEmpty) {
      if (!mahomiOn) {
        throw StateError('Enable Mahomi in You → Plugins.');
      }
      return MahomiService.shared.loadChaptersForMedia(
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

    if (!mahomiOn && !aniyomiOn) {
      throw StateError('Enable a plugin in You → Plugins.');
    }

    final order = <PluginPriority>[
      if (priority == PluginPriority.mahomi) ...[
        if (mahomiOn) PluginPriority.mahomi,
        if (aniyomiOn) PluginPriority.mihon,
      ] else ...[
        if (aniyomiOn) PluginPriority.mihon,
        if (mahomiOn) PluginPriority.mahomi,
      ],
    ];

    Object? lastErr;
    for (final backend in order) {
      try {
        if (backend == PluginPriority.mihon) {
          return await MihonExtensionService.shared.loadChaptersForMedia(
            media,
            strictSource: strictSource,
            overrideLanguage: overrideLanguage,
            preferredScanlator: preferredScanlator,
            stickToScanlator: stickToScanlator,
            forcedMatchedId: forcedMatchedId,
            forcedMatchedUrl: forcedMatchedUrl,
            forcedMatchedTitle: forcedMatchedTitle,
            prefs: prefs,
          );
        } else {
          return await MahomiService.shared.loadChaptersForMedia(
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
        }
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
    if (isAniyomiSourceId(sourceId)) {
      return MihonExtensionService.shared.getChapterPages(
        episode,
        sourceId: sourceId,
      );
    }
    if (sourceId != null && sourceId.isNotEmpty) {
      return MahomiService.shared.getChapterPages(
        episode,
        prefs: prefs,
        sourceId: MahomiService.sourceIdFromExtension(sourceId),
      );
    }
    final mahomiOn = prefs?.mahomiEnabled ?? false;
    final aniyomiOn = prefs?.aniyomiEnabled ?? false;
    final priority = priorityFor(prefs);
    if (aniyomiOn && (priority == PluginPriority.mihon || !mahomiOn)) {
      return MihonExtensionService.shared.getChapterPages(
        episode,
        sourceId: sourceId,
      );
    }
    return MahomiService.shared.getChapterPages(
      episode,
      prefs: prefs,
      sourceId: MahomiService.sourceIdFromExtension(sourceId),
    );
  }
}
