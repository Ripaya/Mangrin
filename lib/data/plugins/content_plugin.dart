import '../models/media_item.dart';
import '../models/source_models.dart';
import '../repositories/app_preferences_repository.dart';
import '../services/mahomi/mahomi_models.dart';

/// General contract implemented by every content plugin registered with
/// [PluginRegistry] (extension bridges, remote source bundles, future custom
/// plugins, etc.).
abstract interface class ContentPlugin {
  /// Stable plugin identifier (e.g. `'mihon'`, `'bundle'`).
  String get id;

  /// Human-readable display name shown in the collective Plugins screen.
  String get displayName;

  /// Prefix used when persisting `TrackedEntry.sourceExtensionId`.
  String get sourcePrefix;

  /// Optional short badge (e.g. `'BETA'`), or `null` for none.
  String? get badgeLabel;

  /// Matching [PluginPriority] bucket for routing order.
  PluginPriority get priorityKey;

  bool isEnabled(AppPreferencesRepository? prefs);

  Future<void> setEnabled(AppPreferencesRepository prefs, bool value);

  bool ownsSourceId(String? sourceId);

  /// Strips the plugin prefix into a raw backend source ID if owned.
  String? rawSourceIdFromExtension(String? extensionId);

  /// Adds the plugin prefix to persist in `TrackedEntry.sourceExtensionId`.
  String formatExtensionId(String sourceId);

  List<MahomiSourceStatus> sourcesSupporting(
    String capability, {
    AppPreferencesRepository? prefs,
  });

  String sourceDisplayName(String sourceId);

  bool handlesError(Object error);

  String errorMessage(Object error);

  Future<void> ensureReady({bool allowDownload = false});

  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    bool strictSource = false,
    bool searchAllSources = false,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  });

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
  });

  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
  });
}
