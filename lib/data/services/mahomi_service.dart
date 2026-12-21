import 'dart:async';
import 'dart:typed_data';

import '../models/source_models.dart';
import 'package:mahomi_plugin/mahomi_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/utils/media_match_utils.dart';
import '../models/media_item.dart';
import '../models/promo_banner.dart';
import '../repositories/app_preferences_repository.dart';
import 'cookie_store.dart';
import 'mahomi_bundle_store.dart';
import 'mangrin_bridge_network.dart';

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
    this.slug,
    this.url,
    this.posterUrl,
    this.year,
    this.latestChapter,
  });

  final String id;
  final String title;
  final int score;
  final String? slug;
  final String? url;
  final String? posterUrl;
  final int? year;
  final num? latestChapter;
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
    this.usedFallbackProvider = false,
  });

  final Source source;
  final List<DEpisode> chapters;
  final String language;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final String matchedId;
  final String? matchedTitle;
  final bool usedFallbackProvider;
}

/// Tracks per-source runtime error state so `MahomiScreen` displays the
/// WebView button on demand in Auto mode.
class MahomiSourceStatus {
  const MahomiSourceStatus({
    required this.id,
    required this.name,
    required this.origin,
    this.blocked = false,
    this.disabled = false,
    this.healthStatus = 'ok',
    this.overallScore,
    this.lastError,
  });

  final String id;
  final String name;
  final String origin;
  final bool blocked;
  final bool disabled;
  final String healthStatus;
  final double? overallScore;
  final String? lastError;

  MahomiSourceStatus copyWith({
    String? origin,
    bool? blocked,
    bool? disabled,
    String? healthStatus,
    double? overallScore,
    String? lastError,
    bool clearError = false,
  }) =>
      MahomiSourceStatus(
        id: id,
        name: name,
        origin: origin ?? this.origin,
        blocked: blocked ?? this.blocked,
        disabled: disabled ?? this.disabled,
        healthStatus: healthStatus ?? this.healthStatus,
        overallScore: overallScore ?? this.overallScore,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

/// Bridges Mahomi's native Dart client into Mangrin's `ChaptersScreen` and
/// `ReaderScreen` with single-file `bundle.json` loading (direct HTTPS Google
/// Drive link + atomic local cache + kill-switches + domain overrides),
/// disk-persisted cookies, Cloudflare WebView challenge reporting,
/// language/scanlator deduplication, improved search disambiguation, and
/// Auto/Manual source routing.
class MahomiService extends ChangeNotifier {
  MahomiService({
    CookieStore? cookieStore,
    MahomiBundleLoader? bundleLoader,
    BundleCacheStore? bundleCache,
    String? driveFileIdOrUrl,
    String? resourceKey,
    List<String> fallbackMirrors = const [],
    String? appVersion,
  }) : _cookieStore = cookieStore ?? CookieStore.shared {
    _bundleLoader = bundleLoader ??
        MahomiBundleLoader(
          driveFileIdOrUrl: driveFileIdOrUrl ??
              (AppConstants.mahomiBundleDriveFileId.isEmpty
                  ? null
                  : AppConstants.mahomiBundleDriveFileId),
          resourceKey: resourceKey ??
              (AppConstants.mahomiBundleResourceKey.isEmpty
                  ? null
                  : AppConstants.mahomiBundleResourceKey),
          fallbackMirrors: fallbackMirrors,
          appVersion: appVersion ?? AppConstants.appVersion,
          cache: bundleCache ?? FileMahomiBundleStore(),
          defaultCheckInterval: AppConstants.mahomiBundleCheckInterval,
          onBundleUpdated: _applyBundle,
        );
  }

  static final MahomiService shared = MahomiService();

  static const String targetBranch = 'twins';

  static const String _defaultOrigin = 'https://mangafire.to';
  static const String mangafireSourceId = 'mangafire';
  static const String mangaballSourceId = 'mangaball';
  static const String anilistMetadataId = 'anilist';

  static const List<String> dataTypes = [
    'search',
    'metadata',
    'chapters',
    'pages',
  ];

  static const Map<String, String> knownLanguages = {
    'system': 'System Default',
    'en': 'English',
    'ja': 'Japanese',
    'ko': 'Korean',
    'zh': 'Chinese',
    'es': 'Spanish',
    'fr': 'French',
    'pt': 'Portuguese',
    'de': 'German',
    'it': 'Italian',
    'ru': 'Russian',
    'id': 'Indonesian',
    'vi': 'Vietnamese',
    'th': 'Thai',
    'ar': 'Arabic',
  };

  final CookieStore _cookieStore;
  late final MahomiBundleLoader _bundleLoader;
  String? _userAgentOverride;
  String _activeClientOrigin = _defaultOrigin;
  MangafireClient? _clientInstance;

  final Map<String, MahomiSourceStatus> _statuses = {
    mangafireSourceId: const MahomiSourceStatus(
      id: mangafireSourceId,
      name: 'MangaFire',
      origin: _defaultOrigin,
    ),
    mangaballSourceId: const MahomiSourceStatus(
      id: mangaballSourceId,
      name: 'MangaBall',
      origin: 'https://mangaball.net',
    ),
    anilistMetadataId: const MahomiSourceStatus(
      id: anilistMetadataId,
      name: 'AniList Metadata',
      origin: 'https://graphql.anilist.co',
    ),
  };

  bool _metadataFallbackToAniList = false;
  bool _cacheInitialized = false;

  Map<String, MahomiSourceStatus> get statuses => Map.unmodifiable(_statuses);
  bool get hasAnyBlockedSource => _statuses.values.any((s) => s.blocked);
  bool get metadataFallbackToAniList => _metadataFallbackToAniList;

  MahomiBundle? get activeBundle => _bundleLoader.activeBundle;
  String? get activeBundleVersion => _bundleLoader.activeVersion;
  DateTime? get lastBundleCheckAt => _bundleLoader.lastCheckedAt;
  String? get lastBundleError => _bundleLoader.lastError?.toString();
  bool get isUsingFallbackCache => _bundleLoader.usingFallbackCache;
  bool get isBundleConfigured => _bundleLoader.isConfigured;
  bool get isMahomiRemotelyDisabled =>
      activeBundle != null && !activeBundle!.killSwitches.mahomiEnabled;

  String get _effectiveOrigin {
    final ov = activeBundle?.domainOverrideFor(mangafireSourceId);
    final raw = (ov?.apiOrigin ?? ov?.origin ?? _defaultOrigin).trim();
    return raw.isEmpty ? _defaultOrigin : raw.replaceAll(RegExp(r'/+$'), '');
  }

  String get _effectiveReferer {
    final ov = activeBundle?.domainOverrideFor(mangafireSourceId);
    final raw = ov?.referer?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return '$_effectiveOrigin/';
  }

  List<MahomiSourceStatus> sourcesSupporting(String dataType) {
    final bundle = activeBundle;
    final candidates = <String>[
      mangafireSourceId,
      mangaballSourceId,
      if (dataType == 'metadata') anilistMetadataId,
    ];
    final result = <MahomiSourceStatus>[];
    for (final id in candidates) {
      final st = _statuses[id];
      if (st == null) continue;
      final disabled = bundle?.isCapabilityDisabled(id, dataType) ?? false;
      if (!disabled) result.add(st);
    }
    if (bundle != null) {
      final ranked = bundle.rankingFor(dataType);
      final order = <String, int>{
        for (var i = 0; i < ranked.length; i++) ranked[i].source: i,
      };
      result.sort((a, b) {
        final oa = order[a.id] ?? 999;
        final ob = order[b.id] ?? 999;
        return oa.compareTo(ob);
      });
    }
    return result;
  }

  double? scoreForSource(String sourceId, String dataType) {
    final bundle = activeBundle;
    if (bundle == null) return null;
    for (final entry in bundle.rankingFor(dataType)) {
      if (entry.source == sourceId) return entry.score;
    }
    final bySource = bundle.scores['by_source'];
    if (bySource is Map && bySource[sourceId] is Map) {
      final val = (bySource[sourceId] as Map)[dataType];
      if (val is num) return val.toDouble();
    }
    return null;
  }

  Future<void> clearAllCookies() async {
    await _cookieStore.clear();
    await NativePlatformService.instance.clearWebViewCookies();
    notifyListeners();
  }

  String get _effectiveUserAgent =>
      (_userAgentOverride != null && _userAgentOverride!.isNotEmpty)
          ? _userAgentOverride!
          : MangrinBridgeNetwork.defaultBrowserUserAgent;

  late final _CookieAwareTransport _transport = _CookieAwareTransport(
    cookieStore: _cookieStore,
    userAgentGetter: () => _effectiveUserAgent,
  );
  late final HttpPolicy _http = HttpPolicy(transport: _transport);
  late final MahomiBundleKeyProvider _keyProvider = MahomiBundleKeyProvider(
    loader: _bundleLoader,
    sourceId: mangafireSourceId,
  );

  MangafireClient get _client {
    final targetOrigin = _effectiveOrigin;
    if (_clientInstance == null || _activeClientOrigin != targetOrigin) {
      _activeClientOrigin = targetOrigin;
      _clientInstance = MangafireClient(
        origin: targetOrigin,
        http: _http,
        keyProvider: _keyProvider,
        headers: {'User-Agent': _effectiveUserAgent},
      );
    }
    return _clientInstance!;
  }

  /// Loads cached `bundle.json` once without network calls so offline startup
  /// immediately uses the last valid bundle.
  Future<MahomiBundle?> ensureBundleLoaded() async {
    if (_cacheInitialized) return activeBundle;
    _cacheInitialized = true;
    final cached = await _bundleLoader.loadCached();
    if (cached != null) {
      _applyBundle(cached);
    }
    return cached;
  }

  /// Checks for a newer `bundle.json` only when the light check interval elapsed.
  Future<BundleRefreshResult> checkForBundleUpdateIfDue() async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(
      force: false,
      respectInterval: true,
    );
    if (res.bundle != null && res.updated) {
      _applyBundle(res.bundle!);
    } else {
      notifyListeners();
    }
    return res;
  }

  /// Manually forces a fresh check against the configured Google Drive share link.
  Future<BundleRefreshResult> refreshBundle({bool force = true}) async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(force: force);
    if (res.bundle != null && res.updated) {
      _applyBundle(res.bundle!);
    } else {
      notifyListeners();
    }
    return res;
  }

  void _applyBundle(MahomiBundle bundle) {
    final nextOrigin = _effectiveOrigin;
    final mfReason = bundle.killSwitches.reason;
    final bySourceScores = bundle.scores['by_source'];

    for (final id in [mangafireSourceId, mangaballSourceId]) {
      final current = _statuses[id];
      if (current == null) continue;
      final disabled = bundle.isSourceDisabled(id);
      final st = bundle.sourceStatus(id);
      final health = (st['status'] ?? 'ok').toString();
      final ov = bundle.domainOverrideFor(id);
      final effectiveOrigin = id == mangafireSourceId
          ? nextOrigin
          : (ov?.apiOrigin ?? ov?.origin ?? current.origin);
      double? overall;
      if (bySourceScores is Map && bySourceScores[id] is Map) {
        final rawOverall = (bySourceScores[id] as Map)['overall'];
        if (rawOverall is num) overall = rawOverall.toDouble();
      }
      _statuses[id] = current.copyWith(
        origin: effectiveOrigin,
        disabled: disabled,
        healthStatus: disabled ? 'disabled' : health,
        overallScore: overall,
        lastError: disabled
            ? (mfReason ?? 'Disabled remotely by Mahomi bundle')
            : current.lastError,
        clearError: !disabled && !current.blocked,
      );
    }

    final mfDisabled = bundle.isSourceDisabled(mangafireSourceId);
    if (mfDisabled || !bundle.killSwitches.mahomiEnabled) {
      _metadataFallbackToAniList = true;
    } else if (!_statuses.values.any((s) => s.blocked)) {
      _metadataFallbackToAniList = false;
    }

    if (_activeClientOrigin != nextOrigin) {
      _clientInstance = null;
    }
    notifyListeners();
  }

  void _ensureSourceActive(String sourceId, {required String capability}) {
    final bundle = activeBundle;
    if (bundle == null) return;
    if (!bundle.killSwitches.mahomiEnabled) {
      final reason = bundle.killSwitches.reason;
      throw StateError(
        reason != null && reason.isNotEmpty
            ? 'Mahomi is temporarily disabled: $reason'
            : 'Mahomi is temporarily disabled remotely.',
      );
    }
    if (bundle.isCapabilityDisabled(sourceId, capability)) {
      final reason = bundle.killSwitches.reason;
      throw StateError(
        reason != null && reason.isNotEmpty
            ? 'Source "$sourceId" ($capability) is disabled: $reason'
            : 'Source "$sourceId" ($capability) is temporarily disabled remotely.',
      );
    }
  }

  /// Lightweight `Source` descriptor representing Mahomi (`mangafire`).
  Source createMahomiSource({String? sourceId, String? name}) => Source(
        id: 'mahomi:${sourceId ?? mangafireSourceId}',
        name: name ?? 'Mahomi',
        baseUrl: _effectiveOrigin,
        lang: 'en',
        itemType: ItemType.manga,
      );

  /// Opens the native Cloudflare/CAPTCHA WebView for [sourceId], persists
  /// captured cookies & user-agent, and clears the blocked status on success.
  Future<bool> solveChallengeForSource(String sourceId) async {
    final status = _statuses[sourceId] ?? _statuses[mangafireSourceId]!;
    final result = await NativePlatformService.instance.openChallengeWebView(
      url: status.origin,
      userAgent: _effectiveUserAgent,
      title: 'Verify ${status.name}',
    );
    if (result.userAgent != null && result.userAgent!.isNotEmpty) {
      _userAgentOverride = result.userAgent;
    }
    if (result.cookies.isNotEmpty) {
      await _cookieStore.setCookieHeader(status.origin, result.cookies);
    }
    if (result.solved) {
      _markSuccess(sourceId);
    }
    return result.solved;
  }

  void _markBlocked(String sourceId, String message) {
    final current = _statuses[sourceId];
    if (current == null) return;
    _statuses[sourceId] = current.copyWith(blocked: true, lastError: message);
    _metadataFallbackToAniList = true;
    notifyListeners();
  }

  void _markSuccess(String sourceId) {
    final current = _statuses[sourceId];
    if (current == null) return;
    if (current.blocked || current.lastError != null || _metadataFallbackToAniList) {
      _statuses[sourceId] = current.copyWith(blocked: false, clearError: true);
      if (!_statuses.values.any((s) => s.blocked)) {
        _metadataFallbackToAniList = false;
      }
      notifyListeners();
    }
  }

  MahomiChallengeException? _asChallengeException(
    Object error, {
    required String sourceId,
    required String fallbackUrl,
  }) {
    if (error is MahomiChallengeException) return error;
    if (error is MahomiSourceException) {
      if (error.isWaf || error.needsClient || error.httpStatus == 403 || error.httpStatus == 503) {
        return MahomiChallengeException(
          sourceId: sourceId,
          url: fallbackUrl,
          isWaf: error.isWaf,
          message: error.isWaf
              ? 'Cloudflare / bot protection blocked Mahomi. Open WebView to verify.'
              : 'Mahomi needs verification in WebView (${error.kind}).',
        );
      }
    }
    final raw = error.toString().toLowerCase();
    if (raw.contains('cloudflare') ||
        raw.contains('captcha') ||
        raw.contains('waf_blocked') ||
        raw.contains('anti-bot') ||
        raw.contains('cf-challenge')) {
      return MahomiChallengeException(
        sourceId: sourceId,
        url: fallbackUrl,
        isWaf: true,
        message: 'Cloudflare / bot protection blocked Mahomi. Open WebView to verify.',
      );
    }
    return null;
  }

  Future<String> resolveLanguage({
    String? overrideLanguage,
    AppPreferencesRepository? prefs,
  }) async {
    final ov = overrideLanguage?.trim().toLowerCase();
    if (ov != null && ov.isNotEmpty && ov != 'system') return ov;
    final pref = prefs?.defaultChapterLanguage.trim().toLowerCase() ?? 'system';
    if (pref != 'system' && pref.isNotEmpty) return pref;
    return NativePlatformService.instance.getSystemLanguageCode();
  }

  /// Searches across all normalized query variants and returns ranked candidates
  /// for both auto-selection and manual disambiguation.
  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
  }) async {
    await ensureBundleLoaded();
    _ensureSourceActive(mangafireSourceId, capability: 'search');
    await _cookieStore.load();
    final queries = customQuery != null && customQuery.trim().isNotEmpty
        ? buildSearchQueryVariants([customQuery])
        : buildSearchQueryVariants([
            media.title,
            media.subtitle,
            ...media.synonyms.take(3),
          ]);
    final targets = <String?>[
      media.title,
      media.subtitle,
      ...media.synonyms,
      ?customQuery,
    ];

    final seenIds = <String>{};
    final collected = <Map<String, dynamic>>[];

    for (final q in queries) {
      try {
        final res = await _client
            .search(keyword: q, page: 1, limit: 25)
            .timeout(const Duration(seconds: 15));
        _markSuccess(mangafireSourceId);
        for (final item in res.items) {
          final id = item['id']?.toString() ?? '';
          if (id.isEmpty || !seenIds.add(id)) continue;
          collected.add(item);
        }
        // Stop early if we already found an exact match on the primary query.
        if (collected.isNotEmpty) {
          final bestScore = scoreTitleMatch(
            (collected.first['title'] ?? '').toString(),
            targets,
          );
          if (bestScore >= 96) break;
        }
      } catch (e) {
        final challenge = _asChallengeException(
          e,
          sourceId: mangafireSourceId,
          fallbackUrl: _effectiveOrigin,
        );
        if (challenge != null) {
          _markBlocked(mangafireSourceId, challenge.message);
          throw challenge;
        }
        if (queries.last == q && collected.isEmpty) rethrow;
      }
    }

    if (collected.isEmpty) return const [];
    final mediaList = collected
        .map(
          (item) => DMedia(
            title: (item['title'] ?? '').toString(),
            url: (item['url'] ?? item['id'] ?? '').toString(),
          ),
        )
        .toList();
    final ranked = rankMediaMatches(mediaList, targets);
    return ranked.map((r) {
      final item = collected[r.index];
      return MahomiSearchCandidate(
        id: item['id']?.toString() ?? '',
        title: (item['title'] ?? '').toString(),
        score: r.score,
        slug: item['slug']?.toString(),
        url: item['url']?.toString(),
        posterUrl: item['poster_url']?.toString(),
        year: item['year'] is num ? (item['year'] as num).toInt() : null,
        latestChapter: item['latest_chapter'] as num?,
      );
    }).toList(growable: false);
  }

  /// Searches and loads deduplicated chapters for [media] in the resolved
  /// language (or throws [MahomiLanguageUnavailableException] with available
  /// languages so the UI can ask the user to choose one for this title).
  Future<MahomiLoadResult> loadChaptersForMedia(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
  }) async {
    await ensureBundleLoaded();
    _ensureSourceActive(mangafireSourceId, capability: 'chapters');
    await _cookieStore.load();
    final language = await resolveLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );

    String? matchedId = forcedMatchedId;
    String? matchedSlug = forcedMatchedSlug;
    String? matchedUrl = forcedMatchedUrl;
    String? matchedTitle = forcedMatchedTitle;

    if (matchedId == null || matchedId.isEmpty) {
      final candidates = await searchCandidatesForMedia(media);
      if (candidates.isEmpty) {
        throw StateError(
          'No results found for "${media.title}". Try picking manually.',
        );
      }
      final best = candidates.first;
      if (candidates.length > 1 && best.score < 32) {
        throw StateError(
          'Uncertain match for "${media.title}". Tap to pick manually.',
        );
      }
      matchedId = best.id;
      matchedSlug = best.slug;
      matchedUrl = best.url;
      matchedTitle = best.title;
    }

    List<Map<String, dynamic>> rawChapters;
    try {
      final chaptersRes = await _client
          .getChapters(
            matchedId,
            language: language,
            pageLimit: 200,
            maxPages: 25,
          )
          .timeout(const Duration(seconds: 22));
      _markSuccess(mangafireSourceId);
      rawChapters = chaptersRes.items;
    } catch (e) {
      final challenge = _asChallengeException(
        e,
        sourceId: mangafireSourceId,
        fallbackUrl: matchedUrl ?? _effectiveOrigin,
      );
      if (challenge != null) {
        _markBlocked(mangafireSourceId, challenge.message);
        throw challenge;
      }
      rethrow;
    }

    // If default language had zero chapters, probe title metadata for available
    // languages so the user can pick a fallback for this title only.
    if (rawChapters.isEmpty) {
      final available = <String>[];
      try {
        final meta = await _client
            .getMetadata(matchedId)
            .timeout(const Duration(seconds: 12));
        final langs = meta.item?['languages'];
        if (langs is List) {
          for (final l in langs) {
            final code = l.toString().trim().toLowerCase();
            if (code.isNotEmpty && !available.contains(code)) {
              available.add(code);
            }
          }
        }
      } catch (_) {}
      // Also probe common English fallback if not already requested.
      if (language != 'en' && available.isEmpty) {
        try {
          final enRes = await _client
              .getChapters(matchedId, language: 'en', pageLimit: 10, maxPages: 1)
              .timeout(const Duration(seconds: 10));
          if (enRes.items.isNotEmpty) available.add('en');
        } catch (_) {}
      }
      throw MahomiLanguageUnavailableException(
        requestedLanguage: language,
        availableLanguages: available,
        matchedId: matchedId,
        matchedSlug: matchedSlug,
        matchedUrl: matchedUrl,
        matchedTitle: matchedTitle,
      );
    }

    final availableLangs = availableChapterLanguages(rawChapters);
    if (!availableLangs.contains(language)) {
      availableLangs.insert(0, language);
    }

    final deduped = dedupeChaptersByNumber(
      rawChapters,
      language: language,
      preferredScanlator: preferredScanlator,
    );

    final scanlators = <String>{};
    for (final raw in rawChapters) {
      final s = raw['scanlator']?.toString().trim() ?? '';
      if (s.isNotEmpty) scanlators.add(s);
    }

    final baseUrl = (matchedUrl != null && matchedUrl.isNotEmpty)
        ? matchedUrl.replaceAll(RegExp(r'/$'), '')
        : '$_effectiveOrigin/title/$matchedId${matchedSlug != null && matchedSlug.isNotEmpty ? '-$matchedSlug' : ''}';

    final chapters = deduped.map((raw) {
      final id = raw['id']?.toString() ?? '';
      final number = raw['number']?.toString() ?? '';
      final name = raw['name']?.toString();
      final scanlator = raw['scanlator']?.toString();
      final label = (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : (number.isNotEmpty ? 'Chapter $number' : 'Chapter');
      final chapterUrl = id.isNotEmpty ? '$baseUrl/chapter/$id' : baseUrl;
      final altScans = raw['alt_scanlators'] is List
          ? (raw['alt_scanlators'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
          : const <String>[];
      return DEpisode(
        episodeNumber: number,
        name: label,
        url: chapterUrl,
        scanlator: scanlator,
        language: raw['language']?.toString().trim().toLowerCase() ?? language,
        dateUpload: raw['updated_at']?.toString(),
        altScanlators: altScans,
      );
    }).toList();

    return MahomiLoadResult(
      source: createMahomiSource(),
      chapters: chapters,
      language: language,
      availableLanguages: availableLangs,
      scanlators: scanlators.toList()..sort(),
      matchedId: matchedId,
      matchedTitle: matchedTitle,
    );
  }

  /// Extracts chapter ID from either a raw ID or canonical URL like
  /// `https://mangafire.to/title/l33-narutoo/chapter/4o2kq5`.
  static String extractChapterId(String rawUrlOrId) {
    final trimmed = rawUrlOrId.trim();
    final idx = trimmed.lastIndexOf('/chapter/');
    if (idx >= 0) {
      final tail = trimmed.substring(idx + '/chapter/'.length);
      return tail.split(RegExp(r'[/?#]')).first;
    }
    return trimmed;
  }

  Future<List<PageUrl>> getChapterPages(DEpisode episode) async {
    await ensureBundleLoaded();
    _ensureSourceActive(mangafireSourceId, capability: 'pages');
    await _cookieStore.load();
    final chapterId = extractChapterId(episode.url ?? episode.episodeNumber);
    if (chapterId.isEmpty) {
      throw StateError('Invalid Mahomi chapter ID');
    }
    try {
      final res = await _client
          .getPages(chapterId)
          .timeout(const Duration(seconds: 22));
      _markSuccess(mangafireSourceId);
      final rawPages = res.items;
      final cookieHeader = _cookieStore.cookieHeaderForUrl(_effectiveOrigin);
      final headers = <String, String>{
        'Referer': _effectiveReferer,
        'User-Agent': _effectiveUserAgent,
        'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
        if (cookieHeader != null && cookieHeader.isNotEmpty)
          'Cookie': cookieHeader,
      };
      return rawPages
          .map((p) => (p['url'] ?? '').toString().trim())
          .where((u) => u.startsWith('http://') || u.startsWith('https://'))
          .map((u) => PageUrl(u, headers: headers))
          .toList();
    } catch (e) {
      final challenge = _asChallengeException(
        e,
        sourceId: mangafireSourceId,
        fallbackUrl: episode.url ?? _effectiveOrigin,
      );
      if (challenge != null) {
        _markBlocked(mangafireSourceId, challenge.message);
        throw challenge;
      }
      rethrow;
    }
  }

  /// Reads optional declarative custom banners from the active `bundle.json`,
  /// respecting remote `kill_switches`. Silently returns an empty list when
  /// absent, disabled, or offline.
  Future<List<PromoBanner>> fetchCustomBanners() async {
    try {
      await ensureBundleLoaded();
      if (activeBundle == null && isBundleConfigured) {
        await checkForBundleUpdateIfDue();
      }
      final bundle = activeBundle;
      if (bundle == null || !bundle.killSwitches.bannersEnabled) {
        return const [];
      }
      return bundle.banners
          .map((m) => PromoBanner.fromJson(Map<String, dynamic>.from(m)))
          .where(
            (b) => b.isValid && !bundle.killSwitches.isBannerDisabled(b.id),
          )
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }
}

/// Wraps [IoHttpTransport] to inject persisted cookies & capture `Set-Cookie`
/// responses automatically across all Mahomi API requests.
class _CookieAwareTransport implements HttpTransport {
  _CookieAwareTransport({
    required this.cookieStore,
    required this.userAgentGetter,
  });

  final CookieStore cookieStore;
  final String Function() userAgentGetter;
  final IoHttpTransport _inner = IoHttpTransport();

  @override
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    final effectiveHeaders = Map<String, String>.from(headers);
    final hasCookie =
        effectiveHeaders.keys.any((k) => k.toLowerCase() == 'cookie');
    if (!hasCookie) {
      final cookie = cookieStore.cookieHeaderForUrl(url.toString());
      if (cookie != null && cookie.isNotEmpty) {
        effectiveHeaders['Cookie'] = cookie;
      }
    }
    if (!effectiveHeaders.keys.any((k) => k.toLowerCase() == 'user-agent')) {
      effectiveHeaders['User-Agent'] = userAgentGetter();
    }

    final response = await _inner.send(
      method,
      url,
      headers: effectiveHeaders,
      body: body,
      timeout: timeout,
      maxBytes: maxBytes,
    );

    final setCookie = response.header('set-cookie');
    if (setCookie != null && setCookie.isNotEmpty) {
      unawaited(
        cookieStore.setResponseCookies(url.toString(), [setCookie]),
      );
    }
    return response;
  }
}
