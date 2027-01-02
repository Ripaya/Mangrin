import 'dart:async';
import 'dart:convert';

import '../models/source_models.dart';

import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/services/native_webview_service.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/media_match_utils.dart';
import '../models/media_item.dart';
import '../models/publishing_status.dart';
import '../repositories/app_preferences_repository.dart';
import '../sources/anilist_source.dart';
import 'cookie_store.dart';
import 'mahomi/mahomi_adapters.dart';
import 'mahomi/mahomi_cache_codec.dart';
import 'mahomi/mahomi_models.dart';
import 'mahomi/mahomi_transports.dart';
import 'mahomi_bundle_store.dart';
import 'mahomi_response_cache.dart';
import 'mangrin_bridge_network.dart';
import 'source_key_service.dart';

export 'mahomi/mahomi_models.dart';

part 'mahomi/mahomi_service_bundle.dart';
part 'mahomi/mahomi_service_matching.dart';
part 'mahomi/mahomi_service_chapters.dart';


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
          fetcher: FastDriveBundleFetcher(),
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

  /// Exposes source candidate ordering for deterministic routing unit tests.
  @visibleForTesting
  List<String> debugCandidateSourceIds(
    String capability, {
    String? forcedSourceId,
    bool strictSource = false,
    AppPreferencesRepository? prefs,
  }) => _candidateSourceIds(
    capability,
    forcedSourceId: forcedSourceId,
    strictSource: strictSource,
    prefs: prefs,
  );

  /// Marks a source blocked or in key-rotation cooldown for routing tests.
  @visibleForTesting
  void debugMarkSourceState(
    String sourceId, {
    bool blocked = false,
    bool keysRotated = false,
  }) {
    if (blocked) {
      _markBlocked(sourceId, 'Blocked for test');
    } else {
      _markSuccess(sourceId);
    }
    if (keysRotated) {
      _keysRotatedUntil[sourceId] = DateTime.now().add(
        const Duration(minutes: 10),
      );
    } else {
      _keysRotatedUntil.remove(sourceId);
    }
  }

  /// Ordered candidate source IDs for [capability].
  ///
  /// When [strictSource] is `true` and [forcedSourceId] is set, only that
  /// exact source is returned — even in Auto mode and even if it is blocked,
  /// in key-rotation cooldown, or lower ranked — so explicit user source
  /// choices and manual searches are never silently overridden.
  List<String> _candidateSourceIds(
    String capability, {
    String? forcedSourceId,
    bool strictSource = false,
    AppPreferencesRepository? prefs,
  }) {
    if (_statuses.isEmpty) return const [];

    if (strictSource && forcedSourceId != null && forcedSourceId.isNotEmpty) {
      return _statuses.containsKey(forcedSourceId)
          ? [forcedSourceId]
          : const [];
    }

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



  late final CookieAwareTransport _transport = CookieAwareTransport(
    cookieStore: _cookieStore,
    userAgentGetter: () => _effectiveUserAgent,
  );
  late final HttpPolicy _http = HttpPolicy(transport: _transport);

  void _notify() => notifyListeners();
}
