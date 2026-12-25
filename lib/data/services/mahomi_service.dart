import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/source_models.dart';

import 'package:mahomi_plugin/mahomi_plugin.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/services/native_webview_service.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/media_match_utils.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/media_item.dart';
import '../repositories/app_preferences_repository.dart';
import '../sources/anilist_source.dart';
import 'cookie_store.dart';
import 'mahomi_bundle_store.dart';
import 'mahomi_response_cache.dart';
import 'mangrin_bridge_network.dart';
import 'source_key_service.dart';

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
          'Refresh the Mahomi bundle in You → Mahomi, or choose another source.';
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
    SourceKeyStore? keyStore,
    SourceJsKeyRunner? keyRunner,
    DateTime Function()? clock,
    String? driveFileIdOrUrl,
    String? resourceKey,
    List<String> fallbackMirrors = const [],
    String? appVersion,
    MahomiResponseCache? responseCache,
  })  : _cookieStore = cookieStore ?? CookieStore.shared,
        _responseCache = responseCache ?? MahomiResponseCache.shared,
        _keyStore = keyStore ?? FileSourceKeyStore() {
    _keyExtractor = SourceKeyExtractor(
      http: _http,
      jsRunner: keyRunner,
      clock: clock,
    );
    _bundleLoader =
        bundleLoader ??
        MahomiBundleLoader(
          driveFileIdOrUrl:
              driveFileIdOrUrl ??
              (AppConstants.mahomiBundleDriveFileId.isEmpty
                  ? null
                  : AppConstants.mahomiBundleDriveFileId),
          resourceKey:
              resourceKey ??
              (AppConstants.mahomiBundleResourceKey.isEmpty
                  ? null
                  : AppConstants.mahomiBundleResourceKey),
          fallbackMirrors: fallbackMirrors,
          appVersion: appVersion ?? AppConstants.appVersion,
          cache: bundleCache ?? FileMahomiBundleStore(),
          fetcher: _FastDriveBundleFetcher(),
          cacheBuster: () => DateTime.now().millisecondsSinceEpoch.toString(),
          defaultCheckInterval: AppConstants.mahomiBundleCheckInterval,
          onBundleUpdated: _applyBundle,
        );
    unawaited(_initUserAgentOverride());
  }

  static final MahomiService shared = MahomiService();

  static const String targetBranch = 'twins';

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

  static const String _userAgentOverrideStorageKey = 'mangrin_user_agent_override';
  static const String _chaptersCacheNamespace = 'chapters';
  static const String _searchCacheNamespace = 'search';
  static const String _pagesCacheNamespace = 'pages';
  static const Duration chaptersCacheTtl = Duration(minutes: 3);
  static const Duration searchCacheTtl = Duration(minutes: 15);
  static const Duration pagesCacheTtl = Duration(minutes: 8);

  final CookieStore _cookieStore;
  final MahomiResponseCache _responseCache;
  final SourceKeyStore _keyStore;
  late final SourceKeyExtractor _keyExtractor;
  late final MahomiBundleLoader _bundleLoader;
  final Map<String, SelfHealingSourceKeyProvider> _keyProviders = {};
  String? _userAgentOverride;
  String _activeClientCacheKey = '';
  MangafireClient? _clientInstance;
  late final AniListSource _anilistSource = AniListSource();

  final Map<String, MahomiSourceStatus> _statuses = {};
  final Map<String, DateTime> _keysRotatedUntil = {};
  final Map<String, Future<MahomiLoadResult>> _inFlightChapters = {};
  final Map<String, Future<List<MahomiSearchCandidate>>> _inFlightSearch = {};
  final Map<String, Future<List<String>>> _inFlightPages = {};
  String? _lastBundleCacheSignature;

  Future<MahomiBundle?>? _loadBundleFuture;
  Future<BundleRefreshResult>? _forcedRefreshInFlight;

  Map<String, MahomiSourceStatus> get statuses => Map.unmodifiable(_statuses);
  bool get hasAnyBlockedSource => _statuses.values.any((s) => s.blocked);

  /// True only when Mahomi cannot currently serve content from any healthy
  /// source. A single blocked source must not poison metadata for the others.
  bool get metadataFallbackToAniList {
    final bundle = activeBundle;
    if (bundle == null) return false;
    if (!bundle.killSwitches.mahomiEnabled) return true;
    return !_statuses.values.any(
      (s) => s.id != anilistMetadataId && !s.disabled && !s.blocked,
    );
  }

  MahomiBundle? get activeBundle => _bundleLoader.activeBundle;
  String? get activeBundleVersion => _bundleLoader.activeVersion;
  String? get activeMahomiVersion {
    final b = activeBundle;
    if (b == null) return null;
    final raw = b.displayVersion.trim();
    return raw.isNotEmpty ? raw : null;
  }

  String? get activeSchemaVersion => activeBundle?.schemaVersion;
  String? get activeMinAppVersion => activeBundle?.minAppVersion;
  String? get activeBundleUpdatedAt => activeBundle?.updatedAt;
  DateTime? get lastBundleCheckAt => _bundleLoader.lastCheckedAt;
  String? get lastBundleError => _bundleLoader.lastError?.toString();
  bool get isUsingFallbackCache => _bundleLoader.usingFallbackCache;
  bool get isBundleConfigured => _bundleLoader.isConfigured;
  bool get isMahomiRemotelyDisabled =>
      activeBundle != null && !activeBundle!.killSwitches.mahomiEnabled;

  bool _isKeyCooldownActive(String sourceId) {
    final until = _keysRotatedUntil[sourceId];
    if (until == null) return false;
    if (!DateTime.now().isBefore(until)) {
      _keysRotatedUntil.remove(sourceId);
      return false;
    }
    return true;
  }

  bool _supportsCapability(String sourceId, String capability) {
    final status = _statuses[sourceId];
    if (status == null) return false;
    if (status.id == anilistMetadataId) return false;
    if (status.disabled) return false;
    final bundle = activeBundle;
    if (bundle != null && bundle.isCapabilityDisabled(sourceId, capability)) {
      return false;
    }
    if (status.capabilities.isNotEmpty &&
        !status.capabilities.contains(capability)) {
      return false;
    }
    return true;
  }

  /// Ordered candidate source IDs for [capability]. In Manual mode with an
  /// explicit manual choice only that source is returned. In Auto mode blocked,
  /// disabled, and key-expired sources are skipped whenever another usable
  /// source is available, with any preferred/bound source tried first.
  List<String> _candidateSourceIds(
    String capability, {
    String? forcedSourceId,
    AppPreferencesRepository? prefs,
  }) {
    if (_statuses.isEmpty) return const [];

    if (prefs != null && prefs.mahomiSourceMode == MahomiSourceMode.manual) {
      // In Manual mode an explicit source binding (or the user's manual
      // setting) is strict: never silently fail over to another source.
      if (forcedSourceId != null &&
          forcedSourceId.isNotEmpty &&
          _statuses.containsKey(forcedSourceId)) {
        return [forcedSourceId];
      }
      final manual = prefs.mahomiManualSources[capability]?.trim();
      if (manual != null &&
          manual.isNotEmpty &&
          _statuses.containsKey(manual)) {
        return [manual];
      }
    }

    final base = <String>[];
    void addBase(String? id) {
      if (id == null || id.isEmpty || base.contains(id)) return;
      if (_supportsCapability(id, capability)) base.add(id);
    }

    final bundle = activeBundle;
    if (bundle != null) {
      addBase(bundle.bestSourceFor(capability));
      for (final entry in bundle.rankingFor(capability)) {
        addBase(entry.source);
      }
    }
    for (final status in sourcesSupporting(capability)) {
      addBase(status.id);
    }
    for (final id in _statuses.keys) {
      addBase(id);
    }
    if (base.isEmpty) return const [];

    final preferred =
        (forcedSourceId != null &&
            forcedSourceId.isNotEmpty &&
            base.contains(forcedSourceId))
        ? forcedSourceId
        : null;

    final usable = <String>[];
    if (preferred != null) {
      final status = _statuses[preferred]!;
      if (!status.blocked && !_isKeyCooldownActive(preferred)) {
        usable.add(preferred);
      }
    }
    for (final id in base) {
      if (id == preferred) continue;
      final status = _statuses[id]!;
      if (status.blocked) continue;
      if (_isKeyCooldownActive(id)) continue;
      usable.add(id);
    }
    if (usable.isNotEmpty) return usable;

    // No clean source is available: return ranked candidates (preferring the
    // bound one) so the caller can surface an actionable challenge/key error.
    if (preferred != null) {
      return [preferred, ...base.where((id) => id != preferred)];
    }
    return base;
  }

  String? get primarySourceId {
    for (final dt in const ['chapters', 'pages', 'search', 'metadata']) {
      final candidates = _candidateSourceIds(dt);
      if (candidates.isNotEmpty) return candidates.first;
    }
    for (final id in _statuses.keys) {
      if (id != anilistMetadataId) return id;
    }
    return _statuses.keys.firstOrNull;
  }

  String _requireSourceId(String dataType, {AppPreferencesRepository? prefs}) {
    final id = sourceIdForCapability(dataType, prefs: prefs);
    if (id == null || id.isEmpty) {
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }
    return id;
  }

  String? sourceIdForCapability(
    String dataType, {
    AppPreferencesRepository? prefs,
  }) {
    final candidates = _candidateSourceIds(dataType, prefs: prefs);
    if (candidates.isNotEmpty) return candidates.first;
    return null;
  }

  String _originFor(String sourceId) {
    final ov = activeBundle?.domainOverrideFor(sourceId);
    final raw =
        (ov?.apiOrigin ?? ov?.origin ?? _statuses[sourceId]?.origin ?? '')
            .trim();
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  /// Public (non-API) origin for [sourceId]: adapter clients send
  /// `Origin`/`Referer` for the public site, not for the API host.
  String _publicOriginFor(String sourceId) {
    final ov = activeBundle?.domainOverrideFor(sourceId);
    final raw =
        (ov?.origin ?? _statuses[sourceId]?.origin ?? '')
            .trim();
    if (raw.isNotEmpty) return raw.replaceAll(RegExp(r'/+$'), '');
    return _originFor(sourceId);
  }

  String get _effectiveOrigin {
    final id = primarySourceId;
    if (id == null) return '';
    return _originFor(id);
  }

  String _refererFor(String sourceId) {
    final ov = activeBundle?.domainOverrideFor(sourceId);
    final raw = ov?.referer?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    final origin = _originFor(sourceId);
    return origin.isNotEmpty ? '$origin/' : '';
  }

  List<MahomiSourceStatus> sourcesSupporting(String dataType) {
    final bundle = activeBundle;
    final result = <MahomiSourceStatus>[];
    for (final entry in _statuses.entries) {
      final id = entry.key;
      final st = entry.value;
      if (st.capabilities.isNotEmpty && !st.capabilities.contains(dataType)) {
        continue;
      }
      final disabled =
          bundle?.isCapabilityDisabled(id, dataType) ?? st.disabled;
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
    await NativeWebViewService.instance.clearCookies();
    _userAgentOverride = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_userAgentOverrideStorageKey);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _initUserAgentOverride() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_userAgentOverrideStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        _userAgentOverride = raw;
      }
    } catch (_) {}
  }

  Future<void> _persistUserAgentOverride(String userAgent) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userAgentOverrideStorageKey, userAgent);
    } catch (_) {}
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
  Map<String, dynamic>? _sourceConfigEntryFor(String sourceId) {
    final cfgRaw = activeBundle?.configs['sources'];
    List? entries;
    if (cfgRaw is Map && cfgRaw['sources'] is List) {
      entries = cfgRaw['sources'] as List;
    } else if (cfgRaw is List) {
      entries = cfgRaw;
    }
    if (entries == null) return null;
    for (final entry in entries) {
      if (entry is Map &&
          (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                  ?.toString()
                  .trim() ==
              sourceId) {
        return Map<String, dynamic>.from(entry);
      }
    }
    return null;
  }

  SourceKeySpec? _keySpecFor(String sourceId) {
    final entry = _sourceConfigEntryFor(sourceId);
    if (entry == null) return null;
    return SourceKeySpec.fromSourceConfig(entry);
  }

  SelfHealingSourceKeyProvider _keyProviderFor(String sourceId) {
    return _keyProviders.putIfAbsent(
      sourceId,
      () => SelfHealingSourceKeyProvider(
        sourceId: sourceId,
        originGetter: () => _publicOriginFor(sourceId),
        specGetter: () => _keySpecFor(sourceId),
        headersGetter: () => {'User-Agent': _effectiveUserAgent},
        bundleLoader: _bundleLoader,
        store: _keyStore,
        extractor: _keyExtractor,
        onKeysUpdated: (id, _) {
          _keysRotatedUntil.remove(id);
          final current = _statuses[id];
          if (current != null && (current.blocked || current.lastError != null)) {
            _statuses[id] = current.copyWith(blocked: false, clearError: true);
          }
          notifyListeners();
        },
      ),
    );
  }

  /// Whether [sourceId] uses ephemeral request-signing/decryption keys.
  bool sourceRequiresKeys(String sourceId) {
    final entry = _sourceConfigEntryFor(sourceId);
    if (entry != null) {
      if (entry['requires_keys'] == true) return true;
      if (entry['key_spec'] is Map) return true;
      if (entry['requires_keys'] == false) return false;
    }
    return activeBundle?.keysFor(sourceId) != null;
  }

  /// Returns current on-device vs bundle signing key status for [sourceId].
  SourceKeyStatus keyStatusForSource(String sourceId) {
    final requires = sourceRequiresKeys(sourceId);
    final provider = _keyProviders[sourceId] ??
        (requires ? _keyProviderFor(sourceId) : null);
    if (provider == null) {
      return SourceKeyStatus(sourceId: sourceId, requiresKeys: false);
    }
    return provider.statusSnapshot(requiresKeys: requires);
  }

  /// Creates fresh signing keys for [sourceId] directly from its live origin
  /// on-device, persists them atomically, and clears any key-rotation cooldown.
  Future<SourceKeyRecord> regenerateKeysForSource(String sourceId) async {
    await ensureBundleLoaded();
    final provider = _keyProviderFor(sourceId);
    try {
      return await provider.generateLocalOnly();
    } catch (e) {
      final mapped = _mapSourceFailure(e, sourceId, _publicOriginFor(sourceId));
      if (mapped is MahomiChallengeException) {
        _markBlocked(sourceId, mapped.message);
        throw mapped;
      }
      if (identical(mapped, e)) rethrow;
      throw mapped;
    }
  }

  /// Removes all locally generated source signing keys from disk and memory.
  Future<void> clearGeneratedSourceKeys() async {
    await _keyStore.clearAll();
    for (final provider in _keyProviders.values) {
      provider.clearMemoryCache();
    }
    notifyListeners();
  }

  MangafireClient _clientFor(String sourceId) {
    final targetOrigin = _originFor(sourceId);
    if (targetOrigin.isEmpty) {
      throw StateError(
        'No origin URL configured for source "$sourceId" in Mahomi bundle.',
      );
    }
    final cacheKey = '$sourceId|$targetOrigin|$_effectiveUserAgent';
    if (_clientInstance == null || _activeClientCacheKey != cacheKey) {
      _activeClientCacheKey = cacheKey;
      _clientInstance = MangafireClient(
        origin: targetOrigin,
        http: _http,
        keyProvider: _keyProviderFor(sourceId),
        headers: {'User-Agent': _effectiveUserAgent},
      );
    }
    return _clientInstance!;
  }

  _MahomiAdapterClient _adapterFor(String sourceId) {
    final normalized = sourceId.trim().toLowerCase();
    final cfgRaw = activeBundle?.configs['sources'];
    String? adapterName;
    if (cfgRaw is Map) {
      final list = cfgRaw['sources'];
      if (list is List) {
        for (final entry in list) {
          if (entry is Map && entry['id']?.toString().trim() == sourceId) {
            adapterName = entry['adapter']?.toString().trim().toLowerCase();
            break;
          }
        }
      }
    }
    final kind = adapterName ?? normalized;
    if (kind == 'mangaball') {
      return _MangaballAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    if (kind == 'mangadex') {
      return _MangadexAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    if (kind == 'fanfox') {
      return _FanfoxAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    return _MangafireAdapterClient(_clientFor(sourceId));
  }

  /// Loads cached `bundle.json` once without network calls so offline startup
  /// immediately uses the last valid bundle.
  Future<MahomiBundle?> ensureBundleLoaded() {
    return _loadBundleFuture ??= () async {
      await _initUserAgentOverride();
      final cached = await _bundleLoader.loadCached();
      if (cached != null) {
        _applyBundle(cached);
      }
      await _preloadLocalSourceKeys();
      return cached;
    }();
  }

  Future<void> _preloadLocalSourceKeys() async {
    var loadedAny = false;
    final ids = <String>{
      for (final id in _statuses.keys)
        if (sourceRequiresKeys(id)) id,
      if (activeBundle != null) ...activeBundle!.keys.keys,
    };
    for (final id in ids) {
      final rec = await _keyProviderFor(id).loadLocalCached();
      if (rec != null) loadedAny = true;
    }
    if (loadedAny) notifyListeners();
  }

  /// Checks for a newer `bundle.json` only when the light check interval elapsed.
  Future<BundleRefreshResult> checkForBundleUpdateIfDue() async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(
      force: false,
      respectInterval: true,
    );
    // onBundleUpdated already calls _applyBundle when res.updated is true.
    if (!res.updated) {
      notifyListeners();
    }
    return res;
  }

  /// Manually forces a fresh check against the configured Google Drive share link.
  ///
  /// Forced refreshes are single-flight: concurrent calls share one in-flight
  /// refresh instead of each hitting the network.
  Future<BundleRefreshResult> refreshBundle({bool force = true}) async {
    if (force) {
      return _refreshBundleSingleFlight();
    }
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(force: false);
    if (!res.updated) {
      notifyListeners();
    }
    return res;
  }

  Future<BundleRefreshResult> _refreshBundleSingleFlight() {
    final existing = _forcedRefreshInFlight;
    if (existing != null) return existing;
    final future = _performForcedBundleRefresh();
    _forcedRefreshInFlight = future;
    future.whenComplete(() {
      if (identical(_forcedRefreshInFlight, future)) {
        _forcedRefreshInFlight = null;
      }
    });
    return future;
  }

  Future<BundleRefreshResult> _performForcedBundleRefresh() async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(force: true);
    if (!res.updated) {
      notifyListeners();
    }
    return res;
  }

  /// Runs [operation]; if it fails with a key rotation error, refreshes the
  /// bundle once (single-flight) and retries [operation] exactly once.
  Future<T> _withKeyRotationRecovery<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on MahomiSourceException catch (e) {
      if (!e.isKeyRotation) rethrow;
      await _refreshBundleSingleFlight();
      // The refreshed bundle may not have registered a new signature yet;
      // clear key cooldowns so the single retry can reach the sources again.
      _keysRotatedUntil.clear();
      return await operation();
    }
  }

  String _humanizeSourceId(String raw) {
    return raw
        .split(RegExp(r'[-_\s]+'))
        .where((p) => p.isNotEmpty)
        .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
        .join(' ');
  }

  String _bundleCacheSignature(MahomiBundle? bundle) {
    if (bundle == null) return 'none';
    var keysPart = '';
    try {
      keysPart = jsonEncode(bundle.keys);
    } catch (_) {
      keysPart = '';
    }
    final origins = (_statuses.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key)))
        .map((e) => '${e.key}=${e.value.origin}')
        .join(',');
    return '${bundle.bundleVersion}|${bundle.updatedAt}|$origins|$keysPart';
  }

  void _applyBundle(MahomiBundle bundle) {
    final mfReason = bundle.killSwitches.reason;
    final statusSources = bundle.status['sources'];
    final statusMap = statusSources is Map
        ? Map<String, dynamic>.from(statusSources)
        : const <String, dynamic>{};
    final configSourcesRaw = bundle.configs['sources'];
    final configSourcesMap = <String, Map<String, dynamic>>{};
    // Bundle configs.sources is {schema_version, description, rate_limit, sources: [...]}
    // not a flat map; extract the actual source entries from the nested 'sources' array.
    if (configSourcesRaw is Map) {
      final sourcesList = configSourcesRaw['sources'] as List?;
      if (sourcesList is List) {
        for (final entry in sourcesList) {
          if (entry is Map) {
            final id = (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                ?.toString()
                .trim();
            if (id != null && id.isNotEmpty) {
              configSourcesMap[id] = Map<String, dynamic>.from(entry);
            }
          }
        }
      }
    } else if (configSourcesRaw is List) {
      for (final item in configSourcesRaw) {
        if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final id = (m['id'] ?? m['source_id'] ?? m['provider'])
              ?.toString()
              .trim();
          if (id != null && id.isNotEmpty) configSourcesMap[id] = m;
        }
      }
    }
    final bySourceScores = bundle.scores['by_source'] is Map
        ? Map<String, dynamic>.from(bundle.scores['by_source'] as Map)
        : const <String, dynamic>{};

    // Collect every source dynamically announced by the Mahomi bundle.
    final discoveredIds = <String>{
      ...statusMap.keys.map((k) => k.toString()),
      ...configSourcesMap.keys,
      ...bundle.domainOverrides.keys,
      ...bundle.keys.keys.map((k) => k.toString()),
      ...bySourceScores.keys.map((k) => k.toString()),
    };
    for (final dt in dataTypes) {
      for (final entry in bundle.rankingFor(dt)) {
        if (entry.source.isNotEmpty) discoveredIds.add(entry.source);
      }
    }

    final previous = Map<String, MahomiSourceStatus>.from(_statuses);
    _statuses.clear();

    for (final id in discoveredIds) {
      if (id.trim().isEmpty) continue;
      final existing = previous[id];
      final st = statusMap[id] is Map
          ? Map<String, dynamic>.from(statusMap[id] as Map)
          : const <String, dynamic>{};
      final cfg = configSourcesMap[id] ?? const <String, dynamic>{};
      final keyEntry = bundle.keysFor(id) ?? const <String, dynamic>{};
      final ov = bundle.domainOverrideFor(id);

      final name =
          (st['display_name'] ??
                  st['name'] ??
                  cfg['display_name'] ??
                  cfg['name'] ??
                  existing?.name ??
                  _humanizeSourceId(id))
              .toString()
              .trim();

      final origin =
          (ov?.apiOrigin ??
                  ov?.origin ??
                  st['api_origin'] ??
                  st['origin'] ??
                  st['base_url'] ??
                  cfg['api_origin'] ??
                  cfg['origin'] ??
                  cfg['base_url'] ??
                  keyEntry['api_origin'] ??
                  keyEntry['origin'] ??
                  st['webview_fallback_url'] ??
                  cfg['webview_fallback_url'] ??
                  existing?.origin ??
                  '')
              .toString()
              .trim()
              .replaceAll(RegExp(r'/+$'), '');

      final version =
          (st['version'] ??
                  cfg['version'] ??
                  keyEntry['version'] ??
                  (bundle.bundleVersion.isNotEmpty
                      ? bundle.bundleVersion
                      : null))
              ?.toString()
              .trim();

      final caps = <String>{};
      final rawCaps = st['capabilities'] ?? cfg['capabilities'];
      if (rawCaps is List) {
        for (final c in rawCaps) {
          final s = c?.toString().trim();
          if (s != null && s.isNotEmpty) caps.add(s);
        }
      }
      final scoreMap = bySourceScores[id] is Map
          ? Map<String, dynamic>.from(bySourceScores[id] as Map)
          : const <String, dynamic>{};
      if (caps.isEmpty) {
        for (final dt in dataTypes) {
          if (scoreMap.containsKey(dt)) caps.add(dt);
        }
      }

      double? overall;
      final rawOverall = scoreMap['overall'];
      if (rawOverall is num) overall = rawOverall.toDouble();

      final disabled = bundle.isSourceDisabled(id);
      final health = disabled ? 'disabled' : (st['status'] ?? 'ok').toString();
      final blocked = existing?.blocked ?? false;

      _statuses[id] = MahomiSourceStatus(
        id: id,
        name: name.isNotEmpty ? name : _humanizeSourceId(id),
        origin: origin,
        version: (version != null && version.isNotEmpty) ? version : null,
        capabilities: caps,
        blocked: blocked,
        disabled: disabled,
        healthStatus: health,
        overallScore: overall,
        lastError: disabled
            ? (mfReason ?? 'Disabled remotely by Mahomi bundle')
            : (blocked ? existing?.lastError : null),
      );
    }

    // Compute the cache signature after _statuses reflects the new bundle's
    // origins/domain overrides so origin changes invalidate caches right away.
    final signature = _bundleCacheSignature(bundle);
    final signatureChanged = _lastBundleCacheSignature != null &&
        _lastBundleCacheSignature != signature;
    if (signatureChanged) {
      _responseCache.clearMemory();
      unawaited(_responseCache.clear());
    }
    if (signatureChanged || _lastBundleCacheSignature == null) {
      _clientInstance = null;
      _activeClientCacheKey = '';
    }
    _lastBundleCacheSignature = signature;
    _keysRotatedUntil.clear();
    unawaited(_preloadLocalSourceKeys());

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

  /// Lightweight `Source` descriptor representing the active Mahomi source.
  /// Extracts the bundle source id from a persisted extension id such as
  /// `mahomi:mangadex`. Returns `null` when no concrete source is bound.
  static String? sourceIdFromExtension(String? extensionId) {
    final trimmed = extensionId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    const prefix = 'mahomi:';
    if (!trimmed.startsWith(prefix)) return null;
    final sourceId = trimmed.substring(prefix.length).trim();
    return sourceId.isEmpty ? null : sourceId;
  }

  Source createMahomiSource({String? sourceId, String? name}) {
    final resolvedId = sourceId ?? primarySourceId ?? '';
    final status = resolvedId.isNotEmpty ? _statuses[resolvedId] : null;
    return Source(
      id: resolvedId.isNotEmpty ? 'mahomi:$resolvedId' : 'mahomi',
      name: name ?? status?.name ?? 'Mahomi',
      baseUrl: status?.origin ?? _effectiveOrigin,
      lang: 'en',
      itemType: ItemType.manga,
    );
  }

  /// Opens the native Cloudflare/CAPTCHA WebView for [sourceId], persists
  /// captured cookies & user-agent, and clears the blocked status on success.
  Future<bool> solveChallengeForSource(String sourceId) async {
    final status =
        _statuses[sourceId] ??
        (primarySourceId != null ? _statuses[primarySourceId!] : null);
    if (status == null || (status.origin.isEmpty && activeBundle == null)) {
      return false;
    }
    // Prefer the bundle's explicit webview fallback URL when present, then
    // fall back to the user-facing origin (never an API subdomain like
    // api.mangaball.net / api.mangadex.org which returns JSON or 404).
    var webUrl = '';
    final bundle = activeBundle;
    if (bundle != null) {
      final statusSources = bundle.status['sources'];
      if (statusSources is Map && statusSources[status.id] is Map) {
        final st = statusSources[status.id] as Map;
        webUrl = (st['webview_fallback_url'] ?? '').toString().trim();
      }
      if (webUrl.isEmpty) {
        final configSources = bundle.configs['sources'];
        List? entries;
        if (configSources is Map && configSources['sources'] is List) {
          entries = configSources['sources'] as List;
        } else if (configSources is List) {
          entries = configSources;
        }
        if (entries != null) {
          for (final entry in entries) {
            if (entry is Map &&
                (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                        ?.toString()
                        .trim() ==
                    status.id) {
              webUrl = (entry['webview_fallback_url'] ?? '').toString().trim();
              break;
            }
          }
        }
      }
    }
    if (webUrl.isEmpty) webUrl = status.origin;
    if (webUrl.isEmpty) return false;
    final parsed = Uri.tryParse(webUrl);
    if (parsed != null && parsed.host.startsWith('api.')) {
      webUrl = parsed
          .replace(host: parsed.host.substring('api.'.length))
          .toString();
    }
    // Sync cookies back for every host that belongs to this source
    // (API origin, public origin, WebView fallback) except API subdomains
    // (they never receive browser cookies and are not webview targets).
    final sourceHosts = _sourceHostsFor(status.id);
    final extraSyncUrls = <String>{
      if (webUrl.isNotEmpty) webUrl,
      ...sourceHosts
          .where((h) => h.isNotEmpty && !h.startsWith('api.'))
          .map((h) => h.contains('://') ? h : 'https://$h/'),
    }.toList();
    final result = await NativeWebViewService.instance.openWebView(
      url: webUrl,
      title: status.name,
      extraSyncUrls: extraSyncUrls,
      cookieStore: _cookieStore,
    );
    // Treat verification as solved when completed normally OR when the user
    // cleared stale cookies and earned fresh cookies inside the same session.
    final solved =
        result.completed && (!result.cleared || result.cookies.isNotEmpty);
    if (solved) {
      if (result.userAgent != null && result.userAgent!.isNotEmpty) {
        _userAgentOverride = result.userAgent;
        await _persistUserAgentOverride(result.userAgent!);
        _activeClientCacheKey = '';
      }
      _markSuccess(status.id);
    }
    return solved;
  }

  void _markBlocked(String sourceId, String message) {
    final current = _statuses[sourceId];
    if (current == null) return;
    final alreadySame = current.blocked && current.lastError == message;
    _statuses[sourceId] = current.copyWith(blocked: true, lastError: message);
    if (!alreadySame) notifyListeners();
  }

  void _markKeysRotated(String sourceId, String message) {
    _keysRotatedUntil[sourceId] = DateTime.now().add(
      const Duration(minutes: 10),
    );
    final current = _statuses[sourceId];
    if (current != null && !current.blocked) {
      _statuses[sourceId] = current.copyWith(lastError: message);
    }
    notifyListeners();
  }

  /// Marks a source as having rotated signing keys. Automatic on-device key
  /// generation is attempted inside [SelfHealingSourceKeyProvider.refresh]
  /// before this fallback is reached.
  void _handleKeysRotated(String sourceId, String message) {
    _markKeysRotated(sourceId, message);
  }

  void _markSuccess(String sourceId) {
    _keysRotatedUntil.remove(sourceId);
    final current = _statuses[sourceId];
    if (current == null) return;
    if (current.blocked || current.lastError != null) {
      _statuses[sourceId] = current.copyWith(blocked: false, clearError: true);
      notifyListeners();
    }
  }

  String _sourceDisplayName(String sourceId) =>
      _statuses[sourceId]?.name ?? _humanizeSourceId(sourceId);

  String _friendlyKeyRotationMessage(String sourceId) {
    return '${_sourceDisplayName(sourceId)} signing keys expired or rotated. '
        'Refresh the Mahomi bundle in You → Mahomi, generate new keys, or choose another source.';
  }

  /// Maps provider errors to either a WebView challenge or a friendly
  /// keys_rotated failure. Key rotation is explicitly never converted into a
  /// Cloudflare/WebView challenge even when the HTTP status is 403/503.
  Object _mapSourceFailure(Object error, String sourceId, String fallbackUrl) {
    if (error is MahomiChallengeException) return error;
    if (error is MahomiSourceException) {
      if (error.isKeyRotation) {
        return MahomiSourceException(
          error.kind,
          _friendlyKeyRotationMessage(sourceId),
          httpStatus: error.httpStatus,
          wafBlocked: false,
          retryable: error.retryable,
          detail: error.detail,
        );
      }
      final challenge = _asChallengeException(
        error,
        sourceId: sourceId,
        fallbackUrl: fallbackUrl,
      );
      return challenge ?? error;
    }
    return _asChallengeException(
          error,
          sourceId: sourceId,
          fallbackUrl: fallbackUrl,
        ) ??
        error;
  }

  MahomiChallengeException? _asChallengeException(
    Object error, {
    required String sourceId,
    required String fallbackUrl,
  }) {
    if (error is MahomiChallengeException) return error;
    if (error is MahomiSourceException) {
      if (error.isKeyRotation) return null;
      if (error.isWaf ||
          error.needsClient ||
          error.httpStatus == 403 ||
          error.httpStatus == 503) {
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

  /// Executes [error] classification and marks the source state accordingly,
  /// always throwing the mapped error. Used by source attempts that are
  /// allowed to fail over.
  Never _throwMappedSourceFailure(
    Object error,
    String sourceId,
    String fallbackUrl,
  ) {
    final mapped = _mapSourceFailure(error, sourceId, fallbackUrl);
    if (mapped is MahomiChallengeException) {
      _markBlocked(sourceId, mapped.message);
      throw mapped;
    }
    if (mapped is MahomiSourceException && mapped.isKeyRotation) {
      _handleKeysRotated(sourceId, mapped.message);
      throw mapped;
    }
    if (identical(mapped, error)) {
      throw error;
    }
    throw mapped;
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

  /// Public entry point for searching candidates for [media].
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) {
    return _withKeyRotationRecovery(
      () => _searchCandidatesForMediaImpl(
        media,
        customQuery: customQuery,
        forcedSourceId: forcedSourceId,
        expectedChapterCount: expectedChapterCount,
        prefs: prefs,
      ),
    );
  }

  /// Searches across all normalized query variants and returns ranked candidates
  /// for both auto-selection and manual disambiguation.
  ///
  /// Candidate sources are tried in ranking order (preferred/bound source
  /// first). Blocked, disabled, and key-expired sources are skipped in Auto
  /// mode; Manual mode with an explicit source stays strict.
  ///
  /// When [expectedChapterCount] is supplied (e.g. confirmed from AniList),
  /// candidates with matching/similar chapter counts receive a tie-breaking
  /// boost so wrong series with similar names are avoided.
  Future<List<MahomiSearchCandidate>> _searchCandidatesForMediaImpl(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) async {
    await ensureBundleLoaded();
    final candidates = _candidateSourceIds(
      'search',
      forcedSourceId: forcedSourceId,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }

    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;
    Object? firstError;
    for (final sourceId in candidates) {
      try {
        final results = await _searchSourceCandidates(
          media,
          sourceId: sourceId,
          customQuery: customQuery,
          expectedChapterCount: expectedChapterCount,
        );
        if (results.isNotEmpty) return results;
      } on MahomiChallengeException catch (e) {
        challengeError ??= e;
      } on MahomiLanguageUnavailableException {
        rethrow;
      } on MahomiSourceException catch (e) {
        if (e.isKeyRotation) {
          keyRotationError ??= e;
        } else {
          firstError ??= e;
        }
      } catch (e) {
        firstError ??= e;
      }
    }
    if (challengeError != null) throw challengeError;
    if (keyRotationError != null) throw keyRotationError;
    if (firstError != null) throw firstError;
    return const [];
  }

  Future<List<MahomiSearchCandidate>> _searchSourceCandidates(
    MediaItem media, {
    required String sourceId,
    String? customQuery,
    int? expectedChapterCount,
  }) async {
    _ensureSourceActive(sourceId, capability: 'search');
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      sourceId,
      customQuery?.trim() ?? '',
      expectedChapterCount?.toString() ?? '',
      media.id,
      media.title,
      media.subtitle ?? '',
      media.synonyms.join('|'),
    ].join('\u0001');
    final cached = _decodeSearchCandidates(
      await _responseCache.get(_searchCacheNamespace, cacheKey),
    );
    if (cached != null) return cached;
    final pending = _inFlightSearch[cacheKey];
    if (pending != null) return pending;
    final future = _searchSourceCandidatesUncached(
      media,
      sourceId: sourceId,
      customQuery: customQuery,
      expectedChapterCount: expectedChapterCount,
    );
    _inFlightSearch[cacheKey] = future;
    try {
      final results = await future;
      if (results.isNotEmpty) {
        await _responseCache.put(
          _searchCacheNamespace,
          cacheKey,
          _encodeSearchCandidates(results),
          ttl: searchCacheTtl,
        );
      }
      return results;
    } finally {
      if (identical(_inFlightSearch[cacheKey], future)) {
        _inFlightSearch.remove(cacheKey);
      }
    }
  }

  Future<List<MahomiSearchCandidate>> _searchSourceCandidatesUncached(
    MediaItem media, {
    required String sourceId,
    String? customQuery,
    int? expectedChapterCount,
  }) async {
    _ensureSourceActive(sourceId, capability: 'search');
    final client = _adapterFor(sourceId);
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
    Object? lastError;
    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;

    void ingest(EngineResult res) {
      for (final item in res.items) {
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty || !seenIds.add(id)) continue;
        collected.add(item);
      }
    }

    if (queries.isNotEmpty) {
      // Run primary query first with a tighter timeout; stop immediately on a
      // strong match instead of firing extra sequential searches.
      try {
        final res = await client
            .search(keyword: queries.first, page: 1, limit: 25)
            .timeout(const Duration(seconds: 8));
        _markSuccess(sourceId);
        ingest(res);
      } catch (e) {
        final mapped = _mapSourceFailure(e, sourceId, _originFor(sourceId));
        if (mapped is MahomiChallengeException) {
          _markBlocked(sourceId, mapped.message);
          throw mapped;
        }
        if (mapped is MahomiSourceException && mapped.isKeyRotation) {
          _handleKeysRotated(sourceId, mapped.message);
          throw mapped;
        }
        lastError = mapped;
      }

      final bestPrimaryScore = collected.isEmpty
          ? 0
          : collected
                .map(
                  (item) => scoreTitleMatch(
                    (item['title'] ?? '').toString(),
                    targets,
                  ),
                )
                .reduce((a, b) => a > b ? a : b);

      // Only fan out remaining query variants (in parallel) if the primary
      // query didn't already return a strong match.
      if (bestPrimaryScore < 82 && queries.length > 1) {
        final extras = queries.skip(1).take(3).toList();
        await Future.wait(
          extras.map((q) async {
            try {
              final res = await client
                  .search(keyword: q, page: 1, limit: 25)
                  .timeout(const Duration(seconds: 8));
              _markSuccess(sourceId);
              ingest(res);
            } catch (e) {
              final mapped = _mapSourceFailure(
                e,
                sourceId,
                _originFor(sourceId),
              );
              if (mapped is MahomiChallengeException) {
                _markBlocked(sourceId, mapped.message);
                challengeError ??= mapped;
              } else if (mapped is MahomiSourceException &&
                  mapped.isKeyRotation) {
                _handleKeysRotated(sourceId, mapped.message);
                keyRotationError ??= mapped;
              } else {
                lastError ??= mapped;
              }
            }
          }),
        );
        if (collected.isEmpty) {
          if (challengeError != null) throw challengeError!;
          if (keyRotationError != null) throw keyRotationError!;
        }
      }
    }

    if (collected.isEmpty) {
      final err = lastError;
      if (err != null) throw err;
      return const [];
    }
    final mediaList = collected
        .map(
          (item) => DMedia(
            title: (item['title'] ?? '').toString(),
            url: (item['url'] ?? item['id'] ?? '').toString(),
          ),
        )
        .toList();
    final ranked = rankMediaMatches(mediaList, targets);
    final candidates = ranked.map((r) {
      final item = collected[r.index];
      final latestCh = item['latest_chapter'] as num?;
      var adjusted = r.score;
      if (expectedChapterCount != null &&
          expectedChapterCount > 0 &&
          latestCh != null &&
          latestCh > 0 &&
          r.score >= 55) {
        final ratio = latestCh / expectedChapterCount;
        if (ratio >= 0.85 && ratio <= 1.2) {
          adjusted = (adjusted + 8).clamp(0, 100);
        } else if (ratio < 0.25 && expectedChapterCount >= 20) {
          adjusted = (adjusted - 10).clamp(0, 100);
        }
      }
      return MahomiSearchCandidate(
        id: item['id']?.toString() ?? '',
        title: (item['title'] ?? '').toString(),
        score: adjusted,
        sourceId: sourceId,
        slug: item['slug']?.toString(),
        url: item['url']?.toString(),
        posterUrl: item['poster_url']?.toString(),
        year: item['year'] is num ? (item['year'] as num).toInt() : null,
        latestChapter: latestCh,
      );
    }).toList();
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates;
  }

  /// Public entry point for loading chapters for [media].
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<MahomiLoadResult> loadChaptersForMedia(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
    bool forceRefresh = false,
  }) {
    return _withKeyRotationRecovery(
      () => _loadChaptersForMediaImpl(
        media,
        overrideLanguage: overrideLanguage,
        preferredScanlator: preferredScanlator,
        stickToScanlator: stickToScanlator,
        forcedSourceId: forcedSourceId,
        forcedMatchedId: forcedMatchedId,
        forcedMatchedUrl: forcedMatchedUrl,
        forcedMatchedSlug: forcedMatchedSlug,
        forcedMatchedTitle: forcedMatchedTitle,
        prefs: prefs,
        forceRefresh: forceRefresh,
      ),
    );
  }

  /// Searches and loads deduplicated chapters for [media] in the resolved
  /// language (or throws [MahomiLanguageUnavailableException] with available
  /// languages so the UI can ask the user to choose one for this title).
  ///
  /// Confirms chapter count against AniList first when applicable; if AniList
  /// has no chapter count, returns the scraped source's highest chapter count
  /// with `chapterCountFromSource == true`.
  ///
  /// When [preferredScanlator] is unset, selects the scanlator with the **most
  /// distinct chapters** and reports any other scanlators that have posted
  /// further ahead via `continuationScanlators` / `primaryScanlatorMaxChapter`.
  Future<MahomiLoadResult> _loadChaptersForMediaImpl(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
    bool forceRefresh = false,
  }) async {
    await ensureBundleLoaded();
    final candidates = _candidateSourceIds(
      'chapters',
      forcedSourceId: forcedSourceId,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }
    final language = await resolveLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      candidates.join(','),
      media.id,
      media.title,
      media.subtitle ?? '',
      media.synonyms.join('|'),
      media.totalChapters?.toString() ?? '',
      language,
      preferredScanlator ?? '',
      stickToScanlator ? '1' : '0',
      forcedSourceId ?? '',
      forcedMatchedId ?? '',
      forcedMatchedUrl ?? '',
      forcedMatchedSlug ?? '',
      forcedMatchedTitle ?? '',
    ].join('\u0001');
    if (!forceRefresh) {
      final cached = _decodeLoadResult(
        await _responseCache.get(_chaptersCacheNamespace, cacheKey),
      );
      if (cached != null && cached.chapters.isNotEmpty) return cached;
      final pending = _inFlightChapters[cacheKey];
      if (pending != null) return pending;
    }
    final future = _loadChaptersForMediaUncached(
      media,
      overrideLanguage: language,
      preferredScanlator: preferredScanlator,
      stickToScanlator: stickToScanlator,
      forcedSourceId: forcedSourceId,
      forcedMatchedId: forcedMatchedId,
      forcedMatchedUrl: forcedMatchedUrl,
      forcedMatchedSlug: forcedMatchedSlug,
      forcedMatchedTitle: forcedMatchedTitle,
      prefs: prefs,
    );
    _inFlightChapters[cacheKey] = future;
    try {
      final result = await future;
      if (result.chapters.isNotEmpty) {
        await _responseCache.put(
          _chaptersCacheNamespace,
          cacheKey,
          _encodeLoadResult(result),
          ttl: chaptersCacheTtl,
        );
      }
      return result;
    } finally {
      if (identical(_inFlightChapters[cacheKey], future)) {
        _inFlightChapters.remove(cacheKey);
      }
    }
  }

  Future<MahomiLoadResult> _loadChaptersForMediaUncached(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
  }) async {
    await ensureBundleLoaded();
    final candidates = _candidateSourceIds(
      'chapters',
      forcedSourceId: forcedSourceId,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }
    final language = await resolveLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );

    // Avoid blocking the scrape on an extra AniList round-trip when the media
    // already carries a chapter count.
    int? confirmedAniListCount =
        (media.totalChapters != null && media.totalChapters! > 0)
        ? media.totalChapters
        : null;
    Future<int?>? remoteCountFuture;
    if (confirmedAniListCount == null && media.id.startsWith('anilist:')) {
      final anilistId = int.tryParse(media.id.substring('anilist:'.length));
      if (anilistId != null) {
        remoteCountFuture = _anilistSource
            .fetchChapterCount(anilistId)
            .timeout(const Duration(seconds: 4), onTimeout: () => null)
            .catchError((_) => null);
      }
    }

    final boundMatchedUrlHost = _normalizedHost(forcedMatchedUrl);
    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;
    MahomiLanguageUnavailableException? languageError;
    Object? firstError;

    Future<MahomiLoadResult?> trySource(String sourceId) async {
      // Only reuse a bound match on the source that produced it. If we cannot
      // identify that source (no explicit source and no matched URL host),
      // fall back to a fresh search instead of guessing on another source.
      final useForcedMatch =
          forcedMatchedId != null &&
          forcedMatchedId.isNotEmpty &&
          ((forcedSourceId != null && sourceId == forcedSourceId) ||
              (forcedSourceId == null &&
                  boundMatchedUrlHost != null &&
                  _sourceHostsFor(sourceId).contains(boundMatchedUrlHost)));
      try {
        final result = await _loadChaptersFromSource(
          media,
          sourceId: sourceId,
          language: language,
          confirmedAniListCount: confirmedAniListCount,
          preferredScanlator: preferredScanlator,
          stickToScanlator: stickToScanlator,
          forcedMatchedId: useForcedMatch ? forcedMatchedId : null,
          forcedMatchedUrl: useForcedMatch ? forcedMatchedUrl : null,
          forcedMatchedSlug: useForcedMatch ? forcedMatchedSlug : null,
          forcedMatchedTitle: useForcedMatch ? forcedMatchedTitle : null,
        );
        if (result.chapters.isNotEmpty) return result;
        firstError ??= StateError(
          'No chapters returned by ${_sourceDisplayName(sourceId)}.',
        );
      } on MahomiChallengeException catch (e) {
        challengeError ??= e;
      } on MahomiLanguageUnavailableException catch (e) {
        languageError ??= e;
      } on MahomiSourceException catch (e) {
        if (e.isKeyRotation) {
          keyRotationError ??= e;
        } else {
          firstError ??= e;
        }
      } catch (e) {
        firstError ??= e;
      }
      return null;
    }

    // Hedged source dispatch: start the primary source immediately, and if it
    // hasn't finished within 1.5s, launch the next candidate in parallel so a
    // slow or blocked source never stalls chapter loading.
    MahomiLoadResult? winningResult;
    if (candidates.length == 1) {
      winningResult = await trySource(candidates.first);
    } else {
      final completer = Completer<MahomiLoadResult?>();
      var remaining = candidates.length;
      var cancelled = false;
      var nextIndex = 0;

      void launchNext() {
        if (cancelled || nextIndex >= candidates.length) return;
        final sourceId = candidates[nextIndex++];
        trySource(sourceId).then((res) {
          remaining--;
          if (res != null && !completer.isCompleted) {
            cancelled = true;
            completer.complete(res);
            return;
          }
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(null);
            return;
          }
          if (!cancelled) launchNext();
        }, onError: (Object e) {
          // trySource should never reject, but never leave the hedge counter
          // dangling (which would hang the whole dispatch).
          remaining--;
          firstError ??= e;
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(null);
            return;
          }
          if (!cancelled) launchNext();
        });
      }

      launchNext();
      Timer? hedgeTimer;
      if (nextIndex < candidates.length) {
        hedgeTimer = Timer(const Duration(milliseconds: 1500), () {
          if (!cancelled && !completer.isCompleted) {
            launchNext();
          }
        });
      }
      winningResult = await completer.future;
      hedgeTimer?.cancel();
    }

    if (winningResult != null) {
      if (remoteCountFuture != null && winningResult.chapterCountFromSource) {
        final remoteCount = await remoteCountFuture;
        if (remoteCount != null && remoteCount > 0) {
          return MahomiLoadResult(
            source: winningResult.source,
            chapters: winningResult.chapters,
            language: winningResult.language,
            availableLanguages: winningResult.availableLanguages,
            scanlators: winningResult.scanlators,
            matchedId: winningResult.matchedId,
            matchedTitle: winningResult.matchedTitle,
            matchedUrl: winningResult.matchedUrl,
            matchedSlug: winningResult.matchedSlug,
            primaryScanlator: winningResult.primaryScanlator,
            primaryScanlatorMaxChapter:
                winningResult.primaryScanlatorMaxChapter,
            continuationScanlators: winningResult.continuationScanlators,
            scanlatorChapterCounts: winningResult.scanlatorChapterCounts,
            confirmedChapterCount: remoteCount,
            sourceChapterCount: winningResult.sourceChapterCount,
            chapterCountFromSource: false,
          );
        }
      }
      return winningResult;
    }

    // Only surface a challenge/key/error once no other source succeeded.
    final chErr = challengeError;
    if (chErr != null) throw chErr;
    final keyErr = keyRotationError;
    if (keyErr != null) throw keyErr;
    final langErr = languageError;
    if (langErr != null) throw langErr;
    final err = firstError;
    if (err != null) throw err;
    throw StateError(
      'No results found for "${media.title}". Try picking manually.',
    );
  }

  String? _hostOfUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final host = Uri.tryParse(raw.trim())?.host.trim().toLowerCase();
    return (host == null || host.isEmpty) ? null : host;
  }

  Future<MahomiLoadResult> _loadChaptersFromSource(
    MediaItem media, {
    required String sourceId,
    required String language,
    int? confirmedAniListCount,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
  }) async {
    _ensureSourceActive(sourceId, capability: 'chapters');
    final client = _adapterFor(sourceId);
    final sourceOrigin = _originFor(sourceId);
    await _cookieStore.load();

    String? matchedId = forcedMatchedId;
    String? matchedSlug = forcedMatchedSlug;
    String? matchedUrl = forcedMatchedUrl;
    String? matchedTitle = forcedMatchedTitle;

    if (matchedId == null || matchedId.isEmpty) {
      final candidates = await _searchSourceCandidates(
        media,
        sourceId: sourceId,
        expectedChapterCount: confirmedAniListCount,
      );
      if (candidates.isEmpty) {
        throw StateError(
          'No results found for "${media.title}". Try picking manually.',
        );
      }
      final best = candidates.first;
      if (best.score < 32) {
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
      final chaptersRes = await client
          .getChapters(
            matchedId,
            language: language,
            pageLimit: 200,
            maxPages: 25,
          )
          .timeout(const Duration(seconds: 12));
      _markSuccess(sourceId);
      rawChapters = chaptersRes.items;
    } catch (e) {
      _throwMappedSourceFailure(e, sourceId, matchedUrl ?? sourceOrigin);
    }

    // If default language had zero chapters, probe title metadata for available
    // languages so the user can pick a fallback for this title only.
    if (rawChapters.isEmpty) {
      final available = <String>[];
      try {
        final meta = await client
            .getMetadata(matchedId)
            .timeout(const Duration(seconds: 6));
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
          final enRes = await client
              .getChapters(
                matchedId,
                language: 'en',
                pageLimit: 10,
                maxPages: 1,
              )
              .timeout(const Duration(seconds: 6));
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

    // Normalize scanlator names across sources so sorting and grouping work
    // identically for MangaFire, MangaBall, MangaDex, and FanFox.
    final normalizedRawChapters = rawChapters.map((raw) {
      final scan = extractScanlatorName(raw);
      if (scan != null && raw['scanlator'] != scan) {
        return <String, dynamic>{...raw, 'scanlator': scan};
      }
      return raw;
    }).toList();

    final availableLangs = availableChapterLanguages(normalizedRawChapters);
    if (!availableLangs.contains(language)) {
      availableLangs.insert(0, language);
    }

    // Filter to language first, analyze scanlator coverage so we ALWAYS pick
    // the scanlator with the most chapters (and detect continuation groups).
    final langFiltered = normalizedRawChapters.where((raw) {
      final lang = raw['language']?.toString().trim().toLowerCase();
      if (lang == null || lang.isEmpty) return true;
      return lang == language || lang.startsWith('$language-');
    }).toList();

    final continuity = analyzeScanlatorContinuity(
      langFiltered.isNotEmpty ? langFiltered : normalizedRawChapters,
      preferredScanlator: preferredScanlator,
    );
    final chosenPrimary = continuity.primaryScanlator;

    // If user chose to strictly stick to their scanlator, exclude chapters
    // only uploaded by other groups beyond their limit.
    final dedupeInput =
        (stickToScanlator && chosenPrimary != null && chosenPrimary.isNotEmpty)
        ? (langFiltered.isNotEmpty ? langFiltered : normalizedRawChapters)
              .where((raw) {
                final s = (extractScanlatorName(raw) ?? '').trim();
                return s.isEmpty ||
                    s.toLowerCase() == chosenPrimary.toLowerCase();
              })
              .toList()
        : normalizedRawChapters;

    final deduped = dedupeChaptersByNumber(
      dedupeInput,
      language: language,
      preferredScanlator: preferredScanlator ?? chosenPrimary,
    );

    final sortedScanlators = availableScanlatorsForLanguage(
      normalizedRawChapters,
      language: language,
    );

    final baseUrl = (matchedUrl != null && matchedUrl.isNotEmpty)
        ? matchedUrl.replaceAll(RegExp(r'/$'), '')
        : '$sourceOrigin/title/$matchedId${matchedSlug != null && matchedSlug.isNotEmpty ? '-$matchedSlug' : ''}';

    int? sourceMaxChapter;
    final chapters = deduped.map((raw) {
      final id = raw['id']?.toString() ?? '';
      final number = raw['number']?.toString() ?? '';
      final numVal = parseChapterValue(
        number,
        fallbackText: raw['name']?.toString(),
      );
      if (numVal != null && numVal > 0) {
        final floored = numVal.floor();
        if (sourceMaxChapter == null || floored > sourceMaxChapter!) {
          sourceMaxChapter = floored;
        }
      }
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
        dateUpload:
            (raw['updated_at'] ?? raw['created_at'] ?? raw['date_upload'])
                ?.toString(),
        altScanlators: altScans,
      );
    }).toList();

    final fromSource =
        confirmedAniListCount == null &&
        sourceMaxChapter != null &&
        sourceMaxChapter! > 0;
    final finalChapterCount = fromSource
        ? sourceMaxChapter
        : confirmedAniListCount;

    return MahomiLoadResult(
      source: createMahomiSource(sourceId: sourceId),
      chapters: chapters,
      language: language,
      availableLanguages: availableLangs,
      scanlators: sortedScanlators,
      matchedId: matchedId,
      matchedTitle: matchedTitle,
      matchedUrl: matchedUrl,
      matchedSlug: matchedSlug,
      primaryScanlator: chosenPrimary,
      primaryScanlatorMaxChapter: continuity.primaryMaxChapter,
      continuationScanlators: continuity.continuationScanlators,
      scanlatorChapterCounts: continuity.chapterCounts,
      confirmedChapterCount: finalChapterCount,
      sourceChapterCount: sourceMaxChapter,
      chapterCountFromSource: fromSource,
    );
  }

  /// Extracts chapter ID from either a raw ID or canonical URL like
  /// `https://example.org/title/<id>/chapter/<chapterId>`.
  static String extractChapterId(String rawUrlOrId) {
    final trimmed = rawUrlOrId.trim();
    final idx = trimmed.lastIndexOf('/chapter/');
    if (idx >= 0) {
      final tail = trimmed.substring(idx + '/chapter/'.length);
      return tail
          .split(RegExp(r'[?#]'))
          .first
          .replaceAll(RegExp(r'^/+|/+$'), '');
    }
    return trimmed;
  }

  String? _normalizedHost(String? raw) {
    final host = _hostOfUrl(raw);
    if (host == null) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// All hostnames that belong to [sourceId]: API origin, public origin,
  /// WebView fallback, domain override, and the bundle source config.
  Set<String> _sourceHostsFor(String sourceId) {
    final hosts = <String>{};
    void add(String? raw) {
      final host = _normalizedHost(raw);
      if (host != null && host.isNotEmpty) hosts.add(host);
    }

    add(_originFor(sourceId));
    add(_publicOriginFor(sourceId));
    add(_statuses[sourceId]?.origin);
    final ov = activeBundle?.domainOverrideFor(sourceId);
    add(ov?.apiOrigin);
    add(ov?.origin);
    final statusSources = activeBundle?.status['sources'];
    if (statusSources is Map && statusSources[sourceId] is Map) {
      final st = statusSources[sourceId] as Map;
      add(st['api_origin']?.toString());
      add(st['origin']?.toString());
      add(st['base_url']?.toString());
      add(st['webview_fallback_url']?.toString());
    }
    final configSources = activeBundle?.configs['sources'];
    List? entries;
    if (configSources is Map && configSources['sources'] is List) {
      entries = configSources['sources'] as List;
    } else if (configSources is List) {
      entries = configSources;
    }
    if (entries != null) {
      for (final entry in entries) {
        if (entry is Map &&
            (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                    ?.toString()
                    .trim() ==
                sourceId) {
          add(entry['api_origin']?.toString());
          add(entry['origin']?.toString());
          add(entry['base_url']?.toString());
          add(entry['webview_fallback_url']?.toString());
          break;
        }
      }
    }
    return hosts;
  }

  /// Resolves which source owns [episode] by matching the chapter URL host
  /// against each configured source origin/domain override. This keeps page
  /// loading pinned to the source that produced the chapters instead of the
  /// current global primary source.
  String? _sourceIdForEpisode(DEpisode episode, {String? explicitSourceId}) {
    if (explicitSourceId != null &&
        explicitSourceId.isNotEmpty &&
        _statuses.containsKey(explicitSourceId)) {
      return explicitSourceId;
    }
    final host = _normalizedHost(episode.url);
    if (host != null) {
      for (final id in _statuses.keys) {
        if (id == anilistMetadataId) continue;
        if (_sourceHostsFor(id).contains(host)) return id;
      }
    }
    return null;
  }

  /// Public entry point for loading a chapter's page URLs.
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
    bool forceRefresh = false,
  }) {
    return _withKeyRotationRecovery(
      () => _getChapterPagesImpl(
        episode,
        prefs: prefs,
        sourceId: sourceId,
        forceRefresh: forceRefresh,
      ),
    );
  }

  Future<List<PageUrl>> _getChapterPagesImpl(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
    bool forceRefresh = false,
  }) async {
    await ensureBundleLoaded();
    final resolvedSourceId =
        _sourceIdForEpisode(episode, explicitSourceId: sourceId) ??
        _requireSourceId('pages', prefs: prefs);
    _ensureSourceActive(resolvedSourceId, capability: 'pages');
    final client = _adapterFor(resolvedSourceId);
    final sourceOrigin = _originFor(resolvedSourceId);
    await _cookieStore.load();
    final chapterId = extractChapterId(episode.url ?? episode.episodeNumber);
    if (chapterId.isEmpty) {
      throw StateError('Invalid Mahomi chapter ID');
    }
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      resolvedSourceId,
      chapterId,
    ].join('\u0001');
    List<String>? rawUrls;
    if (!forceRefresh) {
      rawUrls = _decodePageUrls(
        await _responseCache.get(_pagesCacheNamespace, cacheKey),
      );
    }
    if (rawUrls == null) {
      Future<List<String>> fetchPages() async {
        try {
          final res = await client
              .getPages(chapterId)
              .timeout(const Duration(seconds: 22));
          _markSuccess(resolvedSourceId);
          return res.items
              .map((p) => (p['url'] ?? '').toString().trim())
              .where(
                (u) => u.startsWith('https://') || u.startsWith('http://'),
              )
              .toList(growable: false);
        } catch (e) {
          _throwMappedSourceFailure(
            e,
            resolvedSourceId,
            episode.url ?? sourceOrigin,
          );
        }
      }

      final pending = _inFlightPages[cacheKey];
      if (pending != null && !forceRefresh) {
        rawUrls = await pending;
      } else {
        final future = fetchPages();
        _inFlightPages[cacheKey] = future;
        try {
          final fetched = await future;
          if (fetched.isNotEmpty) {
            await _responseCache.put(
              _pagesCacheNamespace,
              cacheKey,
              fetched,
              ttl: pagesCacheTtl,
            );
          }
          rawUrls = fetched;
        } finally {
          if (identical(_inFlightPages[cacheKey], future)) {
            _inFlightPages.remove(cacheKey);
          }
        }
      }
    }
    final referer = _refererFor(resolvedSourceId);
    final sourceHosts = _sourceHostsFor(resolvedSourceId);
    final sourceCookie = _cookieStore.cookieHeaderForUrl(sourceOrigin);
    final baseHeaders = <String, String>{
      if (referer.isNotEmpty) 'Referer': referer,
      'User-Agent': _effectiveUserAgent,
      'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    };
    return rawUrls.map((u) {
      final pageHost = _normalizedHost(u);
      final sameSource =
          pageHost != null &&
          sourceHosts.any((h) => pageHost == h || pageHost.endsWith('.$h'));
      final headers = <String, String>{
        ...baseHeaders,
        if (sameSource && sourceCookie != null && sourceCookie.isNotEmpty)
          'Cookie': sourceCookie,
      };
      return PageUrl(u, headers: headers);
    }).toList();
  }
}

Map<String, dynamic> _encodeLoadResult(MahomiLoadResult r) => {
  'source': {
    'id': r.source.id,
    'name': r.source.name,
    'baseUrl': r.source.baseUrl,
    'lang': r.source.lang,
  },
  'language': r.language,
  'availableLanguages': r.availableLanguages,
  'scanlators': r.scanlators,
  'matchedId': r.matchedId,
  'matchedTitle': r.matchedTitle,
  'matchedUrl': r.matchedUrl,
  'matchedSlug': r.matchedSlug,
  'usedFallbackProvider': r.usedFallbackProvider,
  'primaryScanlator': r.primaryScanlator,
  'primaryScanlatorMaxChapter': r.primaryScanlatorMaxChapter,
  'continuationScanlators': r.continuationScanlators,
  'scanlatorChapterCounts': r.scanlatorChapterCounts,
  'confirmedChapterCount': r.confirmedChapterCount,
  'sourceChapterCount': r.sourceChapterCount,
  'chapterCountFromSource': r.chapterCountFromSource,
  'chapters': r.chapters
      .map(
        (c) => {
          'episodeNumber': c.episodeNumber,
          'name': c.name,
          'url': c.url,
          'scanlator': c.scanlator,
          'language': c.language,
          'dateUpload': c.dateUpload,
          'altScanlators': c.altScanlators,
        },
      )
      .toList(growable: false),
};

MahomiLoadResult? _decodeLoadResult(Object? raw) {
  if (raw is! Map) return null;
  final sourceRaw = raw['source'];
  final chaptersRaw = raw['chapters'];
  final matchedId = raw['matchedId']?.toString() ?? '';
  if (sourceRaw is! Map || chaptersRaw is! List || matchedId.isEmpty) {
    return null;
  }
  final chapters = <DEpisode>[];
  for (final item in chaptersRaw) {
    if (item is! Map) continue;
    chapters.add(
      DEpisode(
        episodeNumber: item['episodeNumber']?.toString() ?? '',
        name: item['name']?.toString(),
        url: item['url']?.toString(),
        scanlator: item['scanlator']?.toString(),
        language: item['language']?.toString(),
        dateUpload: item['dateUpload']?.toString(),
        altScanlators: (item['altScanlators'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
      ),
    );
  }
  if (chapters.isEmpty) return null;
  final counts = <String, int>{};
  final rawCounts = raw['scanlatorChapterCounts'];
  if (rawCounts is Map) {
    rawCounts.forEach((k, v) {
      if (v is num) counts[k.toString()] = v.toInt();
    });
  }
  final rawMax = raw['primaryScanlatorMaxChapter'];
  return MahomiLoadResult(
    source: Source(
      id: sourceRaw['id']?.toString(),
      name: sourceRaw['name']?.toString(),
      baseUrl: sourceRaw['baseUrl']?.toString(),
      lang: sourceRaw['lang']?.toString(),
      itemType: ItemType.manga,
    ),
    chapters: chapters,
    language: raw['language']?.toString() ?? 'en',
    availableLanguages: (raw['availableLanguages'] as List? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false),
    scanlators: (raw['scanlators'] as List? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false),
    matchedId: matchedId,
    matchedTitle: raw['matchedTitle']?.toString(),
    matchedUrl: raw['matchedUrl']?.toString(),
    matchedSlug: raw['matchedSlug']?.toString(),
    usedFallbackProvider: raw['usedFallbackProvider'] == true,
    primaryScanlator: raw['primaryScanlator']?.toString(),
    primaryScanlatorMaxChapter: rawMax is num ? rawMax.toDouble() : null,
    continuationScanlators:
        (raw['continuationScanlators'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
    scanlatorChapterCounts: counts,
    confirmedChapterCount: (raw['confirmedChapterCount'] as num?)?.toInt(),
    sourceChapterCount: (raw['sourceChapterCount'] as num?)?.toInt(),
    chapterCountFromSource: raw['chapterCountFromSource'] == true,
  );
}

List<Map<String, dynamic>> _encodeSearchCandidates(
  List<MahomiSearchCandidate> candidates,
) => candidates
    .map(
      (c) => {
        'id': c.id,
        'title': c.title,
        'score': c.score,
        'sourceId': c.sourceId,
        'slug': c.slug,
        'url': c.url,
        'posterUrl': c.posterUrl,
        'year': c.year,
        'latestChapter': c.latestChapter,
      },
    )
    .toList(growable: false);

List<MahomiSearchCandidate>? _decodeSearchCandidates(Object? raw) {
  if (raw is! List) return null;
  final result = <MahomiSearchCandidate>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id']?.toString() ?? '';
    final title = item['title']?.toString() ?? '';
    if (id.isEmpty) continue;
    final scoreRaw = item['score'];
    final latest = item['latestChapter'];
    result.add(
      MahomiSearchCandidate(
        id: id,
        title: title,
        score: scoreRaw is num ? scoreRaw.toInt() : 0,
        sourceId: item['sourceId']?.toString(),
        slug: item['slug']?.toString(),
        url: item['url']?.toString(),
        posterUrl: item['posterUrl']?.toString(),
        year: (item['year'] as num?)?.toInt(),
        latestChapter: latest is num ? latest : null,
      ),
    );
  }
  return result;
}

List<String>? _decodePageUrls(Object? raw) {
  if (raw is! List) return null;
  final result = raw
      .map((e) => e.toString().trim())
      .where((e) => e.startsWith('https://') || e.startsWith('http://'))
      .toList(growable: false);
  return result.isEmpty ? null : result;
}

/// Unified internal adapter interface so MahomiService talks natively to
/// MangaFire, MangaBall, MangaDex, and FanFox instead of forcing every source
/// through MangaFire's VRF/AES-GCM client.
abstract class _MahomiAdapterClient {
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  });
  Future<EngineResult> getMetadata(String id);
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  });
  Future<EngineResult> getPages(String chapterId);
}

class _MangafireAdapterClient implements _MahomiAdapterClient {
  const _MangafireAdapterClient(this._inner);
  final MangafireClient _inner;

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) => _inner.search(keyword: keyword, page: page, limit: limit);

  @override
  Future<EngineResult> getMetadata(String id) => _inner.getMetadata(id);

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) => _inner.getChapters(
    id,
    language: language,
    pageLimit: pageLimit,
    maxPages: maxPages,
  );

  @override
  Future<EngineResult> getPages(String chapterId) => _inner.getPages(chapterId);
}

class _MangaballAdapterClient implements _MahomiAdapterClient {
  _MangaballAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;
  static const String _apiBase = 'https://api.mangaball.net/api/v1';

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Origin': origin,
    'Referer': '$origin/',
    'Accept': 'application/json',
  };

  String? _resolvePoster(Map<String, dynamic> raw) {
    final image = raw['image'] is Map
        ? Map<String, dynamic>.from(raw['image'] as Map)
        : const <String, dynamic>{};
    final cdn =
        (image['cdn_mangadex'] ??
                raw['cdn_mangadex'] ??
                image['cdn_mangaupdate'])
            ?.toString()
            .trim();
    if (cdn != null && cdn.startsWith('https://')) return cdn;
    final cover = image['cover'] is Map
        ? Map<String, dynamic>.from(image['cover'] as Map)
        : const <String, dynamic>{};
    final path = (cover['path'] ?? image['path'])?.toString().trim();
    if (path != null && path.isNotEmpty) {
      final norm = path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      return norm.startsWith('https://') ? norm : '$origin/storage/$norm';
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(String url) async {
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
    );
    if (res.status < 200 || res.status >= 300) {
      throw MahomiSourceException(
        res.status == 404
            ? 'not_found'
            : res.status == 403
            ? 'blocked'
            : res.status == 429
            ? 'rate_limited'
            : 'http_error',
        'MangaBall HTTP ${res.status}',
        httpStatus: res.status,
      );
    }
    final decoded = jsonDecode(res.text);
    if (decoded is! Map) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaBall returned unexpected JSON payload',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final url =
        '$_apiBase/title/search-advanced?keyword=${Uri.encodeQueryComponent(keyword)}&page=$page&limit=$limit';
    final parsed = await _getJson(url);
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList.whereType<Map>().map((e) {
      final raw = Map<String, dynamic>.from(e);
      final id = (raw['id'] ?? raw['_id'] ?? '').toString();
      final slug = raw['slug']?.toString();
      final titleUrl = slug != null && slug.isNotEmpty
          ? '$origin/title-detail/$id-$slug'
          : '$origin/title-detail/$id';
      return <String, dynamic>{
        'id': id,
        'slug': slug,
        'title': (raw['name'] ?? raw['title'] ?? '').toString().trim(),
        'url': titleUrl,
        'poster_url': _resolvePoster(raw),
        'year': raw['date_published'] is num
            ? (raw['date_published'] as num).toInt()
            : null,
        'latest_chapter': raw['latest_chapter'] is num
            ? raw['latest_chapter']
            : null,
      };
    }).toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final parsed = await _getJson(
      '$_apiBase/title/detail/${Uri.encodeComponent(id)}',
    );
    final raw = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final langs = raw['availableTranslatedLanguages'] is List
        ? (raw['availableTranslatedLanguages'] as List)
              .map((e) => e.toString())
              .toList()
        : const <String>[];
    return EngineResult(
      item: {
        'id': (raw['id'] ?? raw['_id'] ?? id).toString(),
        'title': (raw['name'] ?? raw['title'] ?? '').toString(),
        'poster_url': _resolvePoster(raw),
        'languages': langs,
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) async {
    final body = <String, dynamic>{'title_id': id, 'user_id': 'demo_user'};
    if (language.isNotEmpty && language != 'all') body['lang'] = language;
    final res = await http.fetch(
      Uri.parse('$_apiBase/chapter/chapter-listing-by-title-id'),
      method: 'POST',
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: Uint8List.fromList(utf8.encode(jsonEncode(body))),
    );
    if (res.status < 200 || res.status >= 300) {
      throw MahomiSourceException(
        res.status == 404 ? 'not_found' : 'http_error',
        'MangaBall chapters HTTP ${res.status}',
        httpStatus: res.status,
      );
    }
    final decoded = jsonDecode(res.text);
    final parsed = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : const <String, dynamic>{};
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList
        .whereType<Map>()
        .map((e) {
          final raw = Map<String, dynamic>.from(e);
          final chId = (raw['id'] ?? raw['_id'] ?? '').toString();
          final lang = (raw['lang'] ?? raw['translatedLanguage'] ?? language)
              .toString();
          return <String, dynamic>{
            'id': chId,
            'url': chId.isNotEmpty ? '$origin/chapter-detail/$chId' : null,
            'number': raw['chapter_number'] ?? raw['number'],
            'name': raw['name'] ?? raw['title'],
            'volume': raw['volume'],
            'language': lang,
            'scanlator': extractScanlatorName(raw),
            'updated_at': raw['updated_at'] ?? raw['created_at'],
          };
        })
        .where((c) => (c['id']?.toString() ?? '').isNotEmpty)
        .toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final cleanId = chapterId.contains('/chapter-detail/')
        ? chapterId.split('/chapter-detail/').last.split(RegExp(r'[/?#]')).first
        : chapterId.trim();
    final parsed = await _getJson(
      '$_apiBase/chapter-detail?chapter_id=${Uri.encodeQueryComponent(cleanId)}&user_id=demo_user',
    );
    final data = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final chapter = data['chapter'] is Map
        ? Map<String, dynamic>.from(data['chapter'] as Map)
        : data;
    final rawPages = chapter['pages'] is List
        ? chapter['pages'] as List
        : const [];
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < rawPages.length; i++) {
      final entry = rawPages[i];
      var u = entry is Map
          ? (entry['url'] ?? entry['path'])?.toString()
          : entry?.toString();
      if (u == null) continue;
      u = u.trim().replaceAll('\\', '/');
      if (u.startsWith('//')) u = 'https:$u';
      if (!u.startsWith('https://')) continue;
      items.add({'index': i, 'page': i + 1, 'url': u});
    }
    return EngineResult(items: items);
  }
}

class _MangadexAdapterClient implements _MahomiAdapterClient {
  _MangadexAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;
  static const String _apiBase = 'https://api.mangadex.org';

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Accept': 'application/json',
  };

  String? _pickTitle(Map<String, dynamic> attrs) {
    final title = attrs['title'];
    if (title is Map) {
      for (final k in const ['en', 'ja-ro', 'ja', 'ko-ro', 'zh-ro']) {
        final v = title[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      for (final v in title.values) {
        final s = v?.toString().trim();
        if (s != null && s.isNotEmpty) return s;
      }
    }
    return null;
  }

  String? _coverUrl(Map<String, dynamic> raw) {
    final id = raw['id']?.toString() ?? '';
    final rels = raw['relationships'];
    if (id.isEmpty || rels is! List) return null;
    for (final r in rels) {
      if (r is Map && r['type'] == 'cover_art') {
        final attrs = r['attributes'];
        final file = attrs is Map ? attrs['fileName']?.toString() : null;
        if (file != null && file.isNotEmpty) {
          return 'https://uploads.mangadex.org/covers/$id/$file';
        }
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(String url) async {
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
    );
    if (res.status < 200 || res.status >= 300) {
      throw MahomiSourceException(
        res.status == 404
            ? 'not_found'
            : res.status == 403
            ? 'blocked'
            : res.status == 429
            ? 'rate_limited'
            : 'http_error',
        'MangaDex HTTP ${res.status}',
        httpStatus: res.status,
      );
    }
    final decoded = jsonDecode(res.text);
    if (decoded is! Map) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex returned unexpected JSON payload',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final offset = (page - 1) * limit;
    final url =
        '$_apiBase/manga?title=${Uri.encodeQueryComponent(keyword)}&limit=$limit&offset=$offset&includes[]=cover_art&contentRating[]=safe&contentRating[]=suggestive';
    final parsed = await _getJson(url);
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList.whereType<Map>().map((e) {
      final raw = Map<String, dynamic>.from(e);
      final attrs = raw['attributes'] is Map
          ? Map<String, dynamic>.from(raw['attributes'] as Map)
          : const <String, dynamic>{};
      final id = raw['id']?.toString() ?? '';
      return <String, dynamic>{
        'id': id,
        'slug': id,
        'title': _pickTitle(attrs) ?? id,
        'url': '$origin/title/$id',
        'poster_url': _coverUrl(raw),
        'year': attrs['year'] is num ? (attrs['year'] as num).toInt() : null,
        'latest_chapter': num.tryParse(attrs['lastChapter']?.toString() ?? ''),
      };
    }).toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final parsed = await _getJson(
      '$_apiBase/manga/${Uri.encodeComponent(id)}?includes[]=cover_art',
    );
    final raw = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final attrs = raw['attributes'] is Map
        ? Map<String, dynamic>.from(raw['attributes'] as Map)
        : const <String, dynamic>{};
    final langs = attrs['availableTranslatedLanguages'] is List
        ? (attrs['availableTranslatedLanguages'] as List)
              .map((e) => e.toString())
              .toList()
        : const <String>[];
    return EngineResult(
      item: {
        'id': (raw['id'] ?? id).toString(),
        'title': _pickTitle(attrs) ?? '',
        'poster_url': _coverUrl(raw),
        'languages': langs,
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 500,
    int maxPages = 10,
  }) async {
    // MangaDex /feed supports up to 500 items per page — maximize page size
    // and fetch remaining pages in parallel once page 0 returns `total`.
    final effLimit = pageLimit <= 200 ? 500 : pageLimit.clamp(1, 500);
    final cappedMaxPages = maxPages.clamp(1, 10);
    final langQuery = (language.isNotEmpty && language != 'all')
        ? '&translatedLanguage[]=${Uri.encodeQueryComponent(language)}'
        : '';

    List<Map<String, dynamic>> parseFeed(List rawList) {
      final parsedItems = <Map<String, dynamic>>[];
      for (final e in rawList) {
        if (e is! Map) continue;
        final raw = Map<String, dynamic>.from(e);
        final attrs = raw['attributes'] is Map
            ? Map<String, dynamic>.from(raw['attributes'] as Map)
            : const <String, dynamic>{};
        final rels = raw['relationships'] is List
            ? raw['relationships'] as List
            : const [];
        String? scanlator;
        for (final r in rels) {
          if (r is Map && r['type'] == 'scanlation_group') {
            final ra = r['attributes'];
            final name = ra is Map ? ra['name']?.toString().trim() : null;
            if (name != null && name.isNotEmpty) {
              scanlator = name;
              break;
            }
          }
        }
        final chId = raw['id']?.toString() ?? '';
        final ext = attrs['externalUrl']?.toString();
        final pages = attrs['pages'] is num
            ? (attrs['pages'] as num).toInt()
            : 0;
        parsedItems.add({
          'id': chId,
          'url': '$origin/chapter/$chId',
          'number': attrs['chapter'],
          'name': attrs['title'],
          'volume': attrs['volume'],
          'language': attrs['translatedLanguage'] ?? language,
          'scanlator': scanlator,
          'external_url': ext,
          'pages_count': pages,
          'updated_at': attrs['updatedAt'] ?? attrs['publishAt'],
        });
      }
      return parsedItems;
    }

    Future<Map<String, dynamic>> fetchPage(int pageIndex) {
      final offset = pageIndex * effLimit;
      final url =
          '$_apiBase/manga/${Uri.encodeComponent(id)}/feed?limit=$effLimit&offset=$offset&order[chapter]=desc$langQuery&includes[]=scanlation_group&contentRating[]=safe&contentRating[]=suggestive';
      return _getJson(url);
    }

    final firstParsed = await fetchPage(0);
    final firstRaw = firstParsed['data'] is List
        ? firstParsed['data'] as List
        : const [];
    final all = <Map<String, dynamic>>[...parseFeed(firstRaw)];
    final total = firstParsed['total'] is num
        ? (firstParsed['total'] as num).toInt()
        : null;

    if (firstRaw.length >= effLimit &&
        total != null &&
        total > firstRaw.length) {
      final totalPages = ((total + effLimit - 1) ~/ effLimit).clamp(
        1,
        cappedMaxPages,
      );
      if (totalPages > 1) {
        final extraPages = await Future.wait([
          for (var p = 1; p < totalPages; p++) fetchPage(p),
        ]);
        for (final pageJson in extraPages) {
          final rawList = pageJson['data'] is List
              ? pageJson['data'] as List
              : const [];
          all.addAll(parseFeed(rawList));
        }
      }
    }

    final hosted = all.where((c) {
      final ext = c['external_url']?.toString() ?? '';
      final pages = c['pages_count'] is int ? c['pages_count'] as int : 0;
      return ext.isEmpty && pages > 0;
    }).toList();
    return EngineResult(items: hosted.isNotEmpty ? hosted : all);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final parsed = await _getJson(
      '$_apiBase/at-home/server/${Uri.encodeComponent(chapterId.trim())}',
    );
    final base = (parsed['baseUrl'] ?? '').toString().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    if (!base.startsWith('https://')) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex at-home server returned invalid baseUrl',
      );
    }
    final ch = parsed['chapter'] is Map
        ? Map<String, dynamic>.from(parsed['chapter'] as Map)
        : const <String, dynamic>{};
    final hash = (ch['hash'] ?? '').toString().trim();
    if (hash.isEmpty || hash.contains('/') || hash.contains('..')) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex at-home server returned invalid hash',
      );
    }
    final data = ch['data'] is List ? ch['data'] as List : const [];
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < data.length; i++) {
      final file = (data[i] ?? '').toString().trim();
      if (file.isEmpty || file.contains('/') || file.contains('..')) continue;
      items.add({
        'index': items.length,
        'page': items.length + 1,
        'url':
            '$base/data/${Uri.encodeComponent(hash)}/${Uri.encodeComponent(file)}',
      });
    }
    return EngineResult(items: items);
  }
}

class _FanfoxAdapterClient implements _MahomiAdapterClient {
  _FanfoxAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Referer': '$origin/',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  };

  String _abs(String raw) {
    final t = raw.trim().replaceAll('&amp;', '&');
    if (t.startsWith('//')) return 'https:$t';
    if (t.startsWith('http')) return t;
    return '$origin/${t.replaceFirst(RegExp(r'^/+'), '')}';
  }

  String _chapterPath(String raw) {
    var s = raw.trim();
    if (s.contains('/roll_manga/')) s = s.split('/roll_manga/').last;
    if (s.contains('/manga/')) s = s.split('/manga/').last;
    s = s.split(RegExp(r'[?#]')).first.replaceAll(RegExp(r'^/+|/+$'), '');
    return s.replaceFirst(RegExp(r'/\d+\.html?$', caseSensitive: false), '');
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final q = Uri.encodeQueryComponent(keyword.trim()).replaceAll('%20', '+');
    final url = page > 1
        ? '$origin/search?k=$q&page=$page'
        : '$origin/search?k=$q';
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
    );
    final html = res.text;
    final items = <Map<String, dynamic>>[];
    final blockRe = RegExp(
      r'<a\s+href="([^"]*/manga/([^"/]+)[^"]*)"[^>]*>.*?<img[^>]*src="([^"]+)"[^>]*>.*?<p\s+class="title">([^<]+)</p>',
      caseSensitive: false,
      dotAll: true,
    );
    final seen = <String>{};
    for (final m in blockRe.allMatches(html)) {
      final slug = m.group(2)!.trim();
      if (!seen.add(slug)) continue;
      items.add({
        'id': slug,
        'slug': slug,
        'title': m.group(4)!.trim(),
        'url': '$origin/manga/$slug',
        'poster_url': _abs(m.group(3)!),
      });
      if (items.length >= limit) break;
    }
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final slug = id.contains('/manga/')
        ? id.split('/manga/').last.split(RegExp(r'[/?#]')).first
        : id.trim();
    return EngineResult(
      item: {
        'id': slug,
        'title': slug,
        'url': '$origin/manga/$slug',
        'languages': const ['en'],
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) async {
    final slug = id.contains('/manga/')
        ? id.split('/manga/').last.split(RegExp(r'[/?#]')).first
        : id.trim();
    final res = await http.fetch(
      Uri.parse('$origin/manga/$slug'),
      method: 'GET',
      headers: _headers,
    );
    final html = res.text;
    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    final chRe = RegExp(
      r'<a\s+href="([^"]*/manga/[^"]+/c(\d+(?:\.\d+)?)/1\.html)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final m in chRe.allMatches(html)) {
      final path = _chapterPath(m.group(1)!);
      if (!seen.add(path)) continue;
      final numStr = m.group(2)!;
      items.add({
        'id': path,
        'url': '$origin/manga/$path/1.html',
        'number': double.tryParse(numStr) ?? numStr,
        'name': 'Ch $numStr',
        'language': 'en',
        'scanlator': null,
        'updated_at': null,
      });
    }
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final path = _chapterPath(chapterId);
    final rollRes = await http.fetch(
      Uri.parse('$origin/roll_manga/$path/1.html'),
      method: 'GET',
      headers: _headers,
    );
    final rollRe = RegExp(r'data-original="([^"]+)"', caseSensitive: false);
    final items = <Map<String, dynamic>>[];
    for (final m in rollRe.allMatches(rollRes.text)) {
      final url = _abs(m.group(1)!);
      if (url.contains('MF-Loading') || url.contains('nopicture')) continue;
      items.add({'index': items.length, 'page': items.length + 1, 'url': url});
    }
    if (items.isNotEmpty) return EngineResult(items: items);

    // Fallback: split-page reader (/manga/{slug}/{chapter}/1.html, 2.html, ...)
    final p1 = await http.fetch(
      Uri.parse('$origin/manga/$path/1.html'),
      method: 'GET',
      headers: _headers,
    );
    final imgRe = RegExp(
      r'<img[^>]*id="image"[^>]*src="([^"]+)"',
      caseSensitive: false,
    );
    final selectBlock = RegExp(
      r'<select[^>]*page[^>]*>([\s\S]*?)</select>',
      caseSensitive: false,
    ).firstMatch(p1.text)?.group(1);
    final optRe = RegExp(r'<option[^>]*value="([^"]+)"', caseSensitive: false);
    final firstImg = imgRe.firstMatch(p1.text)?.group(1);
    if (firstImg != null) {
      items.add({'index': 0, 'page': 1, 'url': _abs(firstImg)});
    }
    final pageUrlSource = selectBlock ?? p1.text;
    final pageUrls = optRe
        .allMatches(pageUrlSource)
        .map((m) => _abs(m.group(1)!))
        .where((u) => RegExp(r'/\d+\.html?(?:[?#]|$)', caseSensitive: false).hasMatch(u))
        .toSet()
        .skip(1)
        .take(199)
        .toList();
    for (var start = 0; start < pageUrls.length; start += 4) {
      final batch = pageUrls.skip(start).take(4).toList();
      final results = await Future.wait(
        batch.map((u) async {
          try {
            final pr = await http.fetch(
              Uri.parse(u),
              method: 'GET',
              headers: _headers,
            );
            return imgRe.firstMatch(pr.text)?.group(1);
          } catch (_) {
            return null;
          }
        }),
      );
      for (final src in results) {
        if (src != null) {
          items.add({
            'index': items.length,
            'page': items.length + 1,
            'url': _abs(src),
          });
        }
      }
    }
    return EngineResult(items: items);
  }
}

/// Fast Google Drive HTTP fetcher with persistent connection reuse, gzip
/// compression, no-cache headers, and automatic virus-scan confirmation bypass
/// so newer `bundle.json` releases load quickly and reliably.
class _FastDriveBundleFetcher implements BundleHttpFetcher {
  _FastDriveBundleFetcher()
    : _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..idleTimeout = const Duration(seconds: 15)
        ..autoUncompress = true;

  final HttpClient _client;

  @override
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    final request = await _client.getUrl(url).timeout(timeout);
    request.followRedirects = false;
    request.headers.set('Cache-Control', 'no-cache, no-store, must-revalidate');
    request.headers.set('Pragma', 'no-cache');
    request.headers.set('Accept-Encoding', 'gzip');
    request.headers.set('User-Agent', AppConstants.userAgent);
    headers.forEach((k, v) => request.headers.set(k, v));

    final response = await request.close().timeout(timeout);
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        await response
            .detachSocket()
            .then((socket) => socket.destroy())
            .catchError((_) {});
        throw MahomiSourceException(
          'response_too_large',
          'Bundle exceeded $maxBytes bytes',
          httpStatus: response.statusCode,
        );
      }
    }
    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = values.join(', ');
    });
    return BundleHttpResponse(
      status: response.statusCode,
      headers: responseHeaders,
      body: builder.takeBytes(),
    );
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
    final hasCookie = effectiveHeaders.keys.any(
      (k) => k.toLowerCase() == 'cookie',
    );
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
        cookieStore.setCookieHeaders(url.toString(), setCookie.split('\n')),
      );
    }
    return response;
  }
}
