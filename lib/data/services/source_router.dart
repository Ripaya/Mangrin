import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import 'mahomi_service.dart';
import 'mihon_extension_service.dart';

/// Unified router across optional Mahomi sources and optional Aniyomi / Mihon
/// extensions (`dartotsu_extension_bridge`).
///
/// Routing rules:
/// - If a source ID starts with `aniyomi:`, always route to [MihonExtensionService].
/// - If Mahomi is OFF and Aniyomi / Mihon is ON, route default loads to
///   [MihonExtensionService].
/// - When searching across "All" sources, combine whichever backends are enabled.
class SourceRouter {
  SourceRouter._();

  static bool isAniyomiSourceId(String? sourceId) =>
      MihonExtensionService.isAniyomiSourceId(sourceId);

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
    final out = <MahomiSourceStatus>[];
    if (aniyomiOn) {
      out.addAll(
        MihonExtensionService.shared
            .sourceStatusesFor(prefs: prefs)
            .where((s) => !s.disabled && s.capabilities.contains(capability)),
      );
    }
    if (mahomiOn) {
      out.addAll(MahomiService.shared.sourcesSupporting(capability));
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

    if (isAniyomiSourceId(forcedSourceId)) {
      if (!aniyomiOn) {
        throw StateError('Enable Aniyomi / Mihon in You → Sources.');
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
        throw StateError('Enable Mahomi in You → Sources.');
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

    final results = <MahomiSearchCandidate>[];
    Object? lastErr;

    if (aniyomiOn) {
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

    if (mahomiOn) {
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

    if (results.isEmpty && lastErr != null) {
      throw lastErr;
    }
    if (!mahomiOn && !aniyomiOn) {
      throw StateError('Enable a source in You → Sources.');
    }

    results.sort((a, b) => b.score.compareTo(a.score));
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

    final useAniyomi = isAniyomiSourceId(forcedSourceId) ||
        (forcedSourceId == null && aniyomiOn && !mahomiOn);

    if (useAniyomi) {
      if (!aniyomiOn) {
        throw StateError('Enable Aniyomi / Mihon in You → Sources.');
      }
      return MihonExtensionService.shared.loadChaptersForMedia(
        media,
        forcedSourceId: isAniyomiSourceId(forcedSourceId) ? forcedSourceId : null,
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

    if (!mahomiOn) {
      if (aniyomiOn) {
        return MihonExtensionService.shared.loadChaptersForMedia(
          media,
          strictSource: false,
          overrideLanguage: overrideLanguage,
          preferredScanlator: preferredScanlator,
          stickToScanlator: stickToScanlator,
          prefs: prefs,
        );
      }
      throw StateError('Enable a source in You → Sources.');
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
    if (prefs != null && !prefs.mahomiEnabled && prefs.aniyomiEnabled) {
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
