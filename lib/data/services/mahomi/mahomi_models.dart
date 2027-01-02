import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';

import '../../../core/utils/network_error_utils.dart';
import '../../models/source_models.dart';

/// Raised when Mahomi hits Cloudflare, CAPTCHA, or another anti-bot gate and
/// the user should solve it via the in-app WebView.
class MahomiChallengeException implements Exception {
  const MahomiChallengeException({
    required this.sourceId,
    required this.url,
    required this.message,
    this.isWaf = false,
  });

  final String sourceId;
  final String url;
  final String message;
  final bool isWaf;

  @override
  String toString() => message;
}

/// Raised when no chapters exist in the requested language, carrying all
/// available languages so the user can pick a fallback for that title only.
class MahomiLanguageUnavailableException implements Exception {
  const MahomiLanguageUnavailableException({
    required this.requestedLanguage,
    required this.availableLanguages,
    required this.matchedId,
    this.matchedSlug,
    this.matchedUrl,
    this.matchedTitle,
  });

  final String requestedLanguage;
  final List<String> availableLanguages;
  final String matchedId;
  final String? matchedSlug;
  final String? matchedUrl;
  final String? matchedTitle;

  @override
  String toString() => availableLanguages.isEmpty
      ? 'No chapters available for this title.'
      : 'No chapters in "$requestedLanguage". Available: ${availableLanguages.join(', ')}';
}

/// Candidate match returned when searching Mahomi manually or disambiguating.
class MahomiSearchCandidate {
  const MahomiSearchCandidate({
    required this.id,
    required this.title,
    required this.score,
    this.sourceId,
    this.slug,
    this.url,
    this.posterUrl,
    this.year,
    this.latestChapter,
  });

  final String id;
  final String title;
  final int score;

  /// The Mahomi source that produced this result, so selecting a manual match
  /// keeps chapters and pages on the same source.
  final String? sourceId;
  final String? slug;
  final String? url;
  final String? posterUrl;
  final int? year;
  final num? latestChapter;
}

/// Converts Mahomi/plugin failures into concise, actionable user-facing copy
/// (never exposing raw `MahomiSourceException[...]` diagnostics or treating
/// expired signing keys as a Cloudflare challenge).
String mahomiErrorMessage(Object error) {
  if (error is MahomiChallengeException) return error.message;
  if (error is MahomiLanguageUnavailableException) return error.toString();
  if (error is MahomiSourceException) {
    if (error.isKeyRotation) {
      final msg = error.message.trim();
      final lower = msg.toLowerCase();
      if (lower.contains('refresh') || lower.contains('rotated')) {
        return msg;
      }
      return 'Mahomi source signing keys expired or rotated. '
          'Refresh the Mahomi bundle in You → Plugins, or choose another source.';
    }
    if (error.kind == 'network_error' ||
        error.kind == 'timeout' ||
        isNetworkError(error)) {
      return friendlyErrorMessage(
        error,
        fallback:
            'Network request failed. Check your connection and try again.',
      );
    }
    final msg = error.message.trim();
    if (msg.isNotEmpty) return msg;
  }
  if (error is StateError) return error.message;
  return friendlyErrorMessage(
    error,
    fallback: 'Mahomi request failed. Please try again.',
  );
}

class MahomiLoadResult {
  const MahomiLoadResult({
    required this.source,
    required this.chapters,
    required this.language,
    required this.availableLanguages,
    required this.scanlators,
    required this.matchedId,
    this.matchedTitle,
    this.matchedUrl,
    this.matchedSlug,
    this.usedFallbackProvider = false,
    this.primaryScanlator,
    this.primaryScanlatorMaxChapter,
    this.continuationScanlators = const [],
    this.scanlatorChapterCounts = const {},
    this.confirmedChapterCount,
    this.sourceChapterCount,
    this.chapterCountFromSource = false,
    this.confirmedByAniList = false,
    this.anilistConfirmedNoCount = false,
  });

  final Source source;
  final List<DEpisode> chapters;
  final String language;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final String matchedId;
  final String? matchedTitle;
  final String? matchedUrl;
  final String? matchedSlug;
  final bool usedFallbackProvider;
  final String? primaryScanlator;
  final double? primaryScanlatorMaxChapter;
  final List<String> continuationScanlators;
  final Map<String, int> scanlatorChapterCounts;

  /// Confirmed chapter count from AniList (or updated from source when AniList
  /// did not report one).
  final int? confirmedChapterCount;

  /// Highest integer chapter number scraped from the source.
  final int? sourceChapterCount;

  /// True when AniList had no chapter count and [confirmedChapterCount] came
  /// from the scraped source.
  final bool chapterCountFromSource;

  /// True when [confirmedChapterCount] was explicitly returned by AniList
  /// during this load (so it can supersede stale totals).
  final bool confirmedByAniList;

  /// True when AniList was reached and explicitly returned `chapters: null`,
  /// confirming any previously stored legacy total was not from AniList.
  final bool anilistConfirmedNoCount;

  bool get hasScanlatorContinuation =>
      primaryScanlator != null &&
      primaryScanlatorMaxChapter != null &&
      continuationScanlators.isNotEmpty;
}

/// Tracks per-source runtime error state so `MahomiScreen` displays the
/// WebView button on demand in Auto mode.
class MahomiSourceStatus {
  const MahomiSourceStatus({
    required this.id,
    required this.name,
    required this.origin,
    this.version,
    this.capabilities = const {},
    this.blocked = false,
    this.disabled = false,
    this.healthStatus = 'ok',
    this.overallScore,
    this.lastError,
  });

  final String id;
  final String name;
  final String origin;
  final String? version;
  final Set<String> capabilities;
  final bool blocked;
  final bool disabled;
  final String healthStatus;
  final double? overallScore;
  final String? lastError;

  MahomiSourceStatus copyWith({
    String? name,
    String? origin,
    String? version,
    Set<String>? capabilities,
    bool? blocked,
    bool? disabled,
    String? healthStatus,
    double? overallScore,
    String? lastError,
    bool clearError = false,
  }) => MahomiSourceStatus(
    id: id,
    name: name ?? this.name,
    origin: origin ?? this.origin,
    version: version ?? this.version,
    capabilities: capabilities ?? this.capabilities,
    blocked: blocked ?? this.blocked,
    disabled: disabled ?? this.disabled,
    healthStatus: healthStatus ?? this.healthStatus,
    overallScore: overallScore ?? this.overallScore,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}
