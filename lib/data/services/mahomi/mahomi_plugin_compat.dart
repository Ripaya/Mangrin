import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Indicates that the built-in Mahomi plugin compatibility layer implements
/// the full `MangafireClient`, `MahomiBundleLoader`, and adapter stack so both
/// Mahomi and Aniyomi/Mihon plugins work seamlessly out of the box.
const bool kMahomiExternalPluginAvailable = true;

/// Default signing-key rotation window in seconds.
const int vrfPeriodSeconds = 600;

/// Thrown when a Mahomi bundle or key configuration is invalid.
class MahomiConfigException implements Exception {
  const MahomiConfigException(this.message);
  final String message;

  @override
  String toString() => 'MahomiConfigException: $message';
}

/// Typed exception surfaced by Mahomi sources and HTTP/bundle layers.
class MahomiSourceException implements Exception {
  const MahomiSourceException(
    this.kind,
    this.message, {
    this.httpStatus,
    this.wafBlocked = false,
    this.retryable = false,
    this.detail,
  });

  final String kind;
  final String message;
  final int? httpStatus;
  final bool wafBlocked;
  final bool retryable;
  final String? detail;

  bool get isWaf => wafBlocked || kind == 'waf_blocked';

  bool get isKeyRotation =>
      kind == 'keys_rotated' ||
      kind == 'key_expired' ||
      kind == 'signature_invalid';

  bool get needsClient =>
      kind == 'needs_client' ||
      kind == 'challenge_required' ||
      kind == 'captcha';

  @override
  String toString() => message;
}

/// Normalized result container for adapter calls.
class EngineResult {
  const EngineResult({
    this.items = const [],
    this.item,
    this.raw,
  });

  final List<Map<String, dynamic>> items;
  final Map<String, dynamic>? item;
  final dynamic raw;
}

/// Raw HTTP response returned by an [HttpTransport].
class TransportResponse {
  const TransportResponse({
    required this.status,
    required this.headers,
    required this.body,
    this.url = '',
    this.elapsedMs = 0,
  });

  final int status;
  final Map<String, String> headers;
  final Uint8List body;
  final String url;
  final int elapsedMs;

  String get text => utf8.decode(body, allowMalformed: true);

  String? header(String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) return entry.value;
    }
    return null;
  }
}

/// Low-level HTTP transport interface used by [HttpPolicy].
abstract interface class HttpTransport {
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 8 * 1024 * 1024,
  });
}

/// Default `dart:io` implementation of [HttpTransport].
class IoHttpTransport implements HttpTransport {
  IoHttpTransport();

  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 7)
    ..idleTimeout = const Duration(seconds: 10)
    ..autoUncompress = true;

  @override
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 12),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    HttpClientRequest? request;
    try {
      request = await _client.openUrl(method, url).timeout(timeout);
      headers.forEach((k, v) => request!.headers.set(k, v));
      if (body != null && body.isNotEmpty) {
        request.add(body);
      }
      final response = await request.close().timeout(timeout);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        builder.add(chunk);
        if (builder.length > maxBytes) {
          request.abort();
          try {
            await response.detachSocket().then((socket) => socket.destroy());
          } catch (_) {}
          throw MahomiSourceException(
            'response_too_large',
            'Response exceeded $maxBytes bytes',
            httpStatus: response.statusCode,
          );
        }
      }
      final outHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        outHeaders[name.toLowerCase()] = values.join('\n');
      });
      return TransportResponse(
        status: response.statusCode,
        headers: outHeaders,
        body: builder.takeBytes(),
        url: url.toString(),
      );
    } on TimeoutException {
      // Abort the underlying socket so dead connections never hang the pool.
      request?.abort();
      rethrow;
    } on MahomiSourceException {
      rethrow;
    } catch (_) {
      request?.abort();
      rethrow;
    }
  }
}

/// Result of inspecting an HTTP response for anti-bot/WAF gates.
class WafDetectionResult {
  const WafDetectionResult({required this.waf, this.reason});
  final bool waf;
  final String? reason;
}

/// Detects common Cloudflare/anti-bot challenge pages from status, headers,
/// and HTML body markers.
WafDetectionResult detectWafBlock({
  required int status,
  required Map<String, String> headers,
  required String text,
}) {
  final lowerHeaders = {
    for (final e in headers.entries) e.key.toLowerCase(): e.value.toLowerCase(),
  };
  final lowerBody = text.length > 8192
      ? text.substring(0, 8192).toLowerCase()
      : text.toLowerCase();

  final cfMitigated = lowerHeaders['cf-mitigated'];
  if (cfMitigated != null && cfMitigated.contains('challenge')) {
    return const WafDetectionResult(waf: true, reason: 'cloudflare_challenge');
  }
  if (status == 403 || status == 503 || status == 429) {
    if (lowerBody.contains('cf-challenge') ||
        lowerBody.contains('just a moment...') ||
        lowerBody.contains('attention required') ||
        lowerBody.contains('turnstile')) {
      return const WafDetectionResult(waf: true, reason: 'cloudflare_challenge');
    }
    if (lowerBody.contains('ddos-guard')) {
      return const WafDetectionResult(waf: true, reason: 'ddos_guard');
    }
    if (lowerBody.contains('captcha') ||
        lowerBody.contains('verify you are human')) {
      return const WafDetectionResult(waf: true, reason: 'captcha_challenge');
    }
  }
  return const WafDetectionResult(waf: false);
}

/// Thin HTTP policy wrapper adding WAF detection and normalized exceptions.
class HttpPolicy {
  HttpPolicy({HttpTransport? transport})
      : _transport = transport ?? IoHttpTransport();

  final HttpTransport _transport;

  Future<TransportResponse> fetch(
    Uri url, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 25),
    int? timeoutMs,
    int retries = 0,
    Iterable<String>? allowedHosts,
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    if (allowedHosts != null && allowedHosts.isNotEmpty) {
      final host = url.host.toLowerCase();
      final allowed = allowedHosts.any((h) {
        final target = h.toLowerCase();
        return host == target || host.endsWith('.$target');
      });
      if (!allowed) {
        throw MahomiSourceException(
          'blocked',
          'Host "$host" is not allowlisted',
          retryable: false,
        );
      }
    }
    final effectiveTimeout =
        timeoutMs != null ? Duration(milliseconds: timeoutMs) : timeout;
    Object? lastErr;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        final res = await _transport.send(
          method,
          url,
          headers: headers,
          body: body,
          timeout: effectiveTimeout,
          maxBytes: maxBytes,
        );
        final waf = detectWafBlock(
          status: res.status,
          headers: res.headers,
          text: res.text,
        );
        if (waf.waf) {
          throw MahomiSourceException(
            'waf_blocked',
            'Blocked by anti-bot protection (${waf.reason ?? 'waf'})',
            httpStatus: res.status,
            wafBlocked: true,
            retryable: false,
            detail: waf.reason,
          );
        }
        return res;
      } on MahomiSourceException {
        rethrow;
      } on TimeoutException catch (e) {
        lastErr = MahomiSourceException(
          'timeout',
          'Request timed out',
          retryable: true,
          detail: e.toString(),
        );
      } on SocketException catch (e) {
        lastErr = MahomiSourceException(
          'network_error',
          'Network request failed',
          retryable: true,
          detail: e.message,
        );
      } on HttpException catch (e) {
        lastErr = MahomiSourceException(
          'network_error',
          'Network request failed',
          retryable: true,
          detail: e.message,
        );
      }
      if (attempt >= retries) break;
    }
    throw lastErr ??
        const MahomiSourceException('network_error', 'Network request failed');
  }
}

/// HTTP response shape for Google Drive bundle fetches.
class BundleHttpResponse {
  const BundleHttpResponse({
    required this.status,
    required this.headers,
    required this.body,
  });

  final int status;
  final Map<String, String> headers;
  final Uint8List body;

  String get text => utf8.decode(body, allowMalformed: true);

  String? header(String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) return entry.value;
    }
    return null;
  }
}

/// Fetcher abstraction for downloading `bundle.json`.
abstract interface class BundleHttpFetcher {
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
    int maxBytes = 8 * 1024 * 1024,
  });
}

/// Persistent cache store contract for `bundle.json`.
abstract interface class BundleCacheStore {
  Future<String?> readActive();
  Future<String?> readBackup();
  Future<void> writeAtomic(String rawJson);
}

/// In-memory [BundleCacheStore] implementation for tests and fallback use.
class MemoryBundleCacheStore implements BundleCacheStore {
  String? _active;
  String? _backup;

  String? get active => _active;
  String? get backup => _backup;

  @override
  Future<String?> readActive() async => _active;

  @override
  Future<String?> readBackup() async => _backup;

  @override
  Future<void> writeAtomic(String rawJson) async {
    if (_active != null) _backup = _active;
    _active = rawJson;
  }
}

/// Safely parses JSON text, returning `null` on failure.
dynamic tryParseJson(String raw) {
  try {
    return jsonDecode(raw);
  } catch (_) {
    return null;
  }
}

/// Safely converts a dynamic value to `Map<String, dynamic>`.
Map<String, dynamic>? asJsonMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return null;
}

/// Canonical JSON serialization for SHA-256 verification.
dynamic _canonicalize(dynamic value) {
  if (value is Map) {
    final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
    return {
      for (final k in sortedKeys) k: _canonicalize(value[k]),
    };
  }
  if (value is List) {
    return value.map(_canonicalize).toList();
  }
  return value;
}

/// Computes the canonical SHA-256 digest of a Mahomi bundle map (excluding
/// `sha256` and `signature`).
String computeBundleSha256(Map<String, dynamic> bundleJson) {
  final unsigned = Map<String, dynamic>.from(bundleJson)
    ..remove('sha256')
    ..remove('signature');
  final canonical = jsonEncode(_canonicalize(unsigned));
  return sha256.convert(utf8.encode(canonical)).toString();
}

/// Validation result returned by [validateBundleJson].
class BundleValidationResult {
  const BundleValidationResult({
    required this.ok,
    this.bundle,
    this.errors = const [],
  });

  final bool ok;
  final MahomiBundle? bundle;
  final List<String> errors;
}

/// Validates and parses a raw `bundle.json` string or map.
BundleValidationResult validateBundleJson(
  dynamic raw, {
  String? appVersion,
}) {
  final map = raw is String ? asJsonMap(tryParseJson(raw)) : asJsonMap(raw);
  if (map == null) {
    return const BundleValidationResult(
      ok: false,
      errors: ['Bundle is not a valid JSON object.'],
    );
  }
  final errors = <String>[];
  final expectedSha = map['sha256']?.toString().trim().toLowerCase();
  if (expectedSha != null && expectedSha.isNotEmpty) {
    final actualSha = computeBundleSha256(map);
    if (actualSha != expectedSha) {
      errors.add('Bundle SHA-256 verification failed.');
    }
  }
  final bundle = MahomiBundle.fromJson(map);
  if (appVersion != null &&
      appVersion.trim().isNotEmpty &&
      bundle.minAppVersion.trim().isNotEmpty &&
      compareAppVersions(appVersion, bundle.minAppVersion) < 0) {
    errors.add(
      'App version $appVersion is older than required ${bundle.minAppVersion}.',
    );
  }
  return BundleValidationResult(
    ok: errors.isEmpty,
    bundle: errors.isEmpty ? bundle : null,
    errors: errors,
  );
}

/// Compares semantic/prerelease app versions (`-1` if a < b, `0` if equal, `1` if a > b).
int compareAppVersions(String a, String b) {
  List<int> parseCore(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final core = clean.split('-').first;
    return core
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList(growable: false);
  }

  String parsePre(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final dash = clean.indexOf('-');
    return dash >= 0 ? clean.substring(dash + 1) : '';
  }

  final ca = parseCore(a);
  final cb = parseCore(b);
  final len = ca.length > cb.length ? ca.length : cb.length;
  for (var i = 0; i < len; i++) {
    final va = i < ca.length ? ca[i] : 0;
    final vb = i < cb.length ? cb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  final pa = parsePre(a);
  final pb = parsePre(b);
  if (pa == pb) return 0;
  if (pa.isEmpty) return 1;
  if (pb.isEmpty) return -1;
  return pa.compareTo(pb);
}

/// Returns true for allowed Google Drive download/share hosts.
bool isAllowedDriveHost(String host) {
  final h = host.trim().toLowerCase();
  return h == 'drive.google.com' ||
      h == 'drive.usercontent.google.com' ||
      h.endsWith('.googleusercontent.com');
}

/// Returns true when a redirect lands on Google Sign-In.
bool isGoogleSignInHost(String host) {
  final h = host.trim().toLowerCase();
  return h == 'accounts.google.com' || h.endsWith('.accounts.google.com');
}

/// Converts a Google Drive file ID or share URL into a direct download URI.
Uri? buildGoogleDriveDownloadUrl(
  String? fileIdOrUrl, {
  String? resourceKey,
  String? cacheBuster,
}) {
  final raw = fileIdOrUrl?.trim() ?? '';
  if (raw.isEmpty) return null;
  String? fileId;
  if (raw.contains('drive.google.com')) {
    final uri = Uri.tryParse(raw);
    if (uri != null) {
      fileId = uri.queryParameters['id'];
      if (fileId == null || fileId.isEmpty) {
        final match = RegExp(r'/file/d/([^/]+)').firstMatch(uri.path);
        fileId = match?.group(1);
      }
      resourceKey ??= uri.queryParameters['resourcekey'];
    }
  } else if (RegExp(r'^[a-zA-Z0-9_-]{10,}$').hasMatch(raw)) {
    fileId = raw;
  }
  if (fileId == null || fileId.isEmpty) return null;
  var url = 'https://drive.google.com/uc?export=download&id=$fileId';
  if (resourceKey != null && resourceKey.trim().isNotEmpty) {
    url += '&resourcekey=${Uri.encodeQueryComponent(resourceKey.trim())}';
  }
  if (cacheBuster != null && cacheBuster.trim().isNotEmpty) {
    url += '&cacheBuster=${Uri.encodeQueryComponent(cacheBuster.trim())}';
  }
  return Uri.parse(url);
}

class KillSwitches {
  const KillSwitches({
    this.mahomiEnabled = true,
    this.liveFetchEnabled = true,
    this.bannersEnabled = true,
    this.disabledSources = const [],
    this.disabledCapabilities = const {},
    this.disabledBanners = const [],
    this.reason,
  });

  final bool mahomiEnabled;
  final bool liveFetchEnabled;
  final bool bannersEnabled;
  final List<String> disabledSources;
  final Map<String, List<String>> disabledCapabilities;
  final List<String> disabledBanners;
  final String? reason;

  factory KillSwitches.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const KillSwitches();
    final rawCaps = asJsonMap(json['disabled_capabilities']) ?? const {};
    return KillSwitches(
      mahomiEnabled: json['mahomi_enabled'] != false,
      liveFetchEnabled: json['live_fetch_enabled'] != false,
      bannersEnabled: json['banners_enabled'] != false,
      disabledSources: (json['disabled_sources'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      disabledCapabilities: {
        for (final e in rawCaps.entries)
          e.key: (e.value as List<dynamic>? ?? const [])
              .map((v) => v.toString())
              .toList(growable: false),
      },
      disabledBanners: (json['disabled_banners'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      reason: json['reason']?.toString(),
    );
  }
}

class SourceDomainOverride {
  const SourceDomainOverride({this.origin, this.apiOrigin, this.referer});

  final String? origin;
  final String? apiOrigin;
  final String? referer;

  factory SourceDomainOverride.fromJson(Map<String, dynamic> json) {
    return SourceDomainOverride(
      origin: json['origin']?.toString(),
      apiOrigin: json['api_origin']?.toString(),
      referer: json['referer']?.toString(),
    );
  }
}

class SourceScoreEntry {
  const SourceScoreEntry({
    required this.source,
    required this.score,
    this.rank = 0,
  });

  final String source;
  final double score;
  final int rank;
}

class MahomiBundle {
  const MahomiBundle({
    required this.raw,
    required this.schemaVersion,
    required this.bundleVersion,
    required this.bundleSeq,
    required this.minAppVersion,
    required this.updatedAt,
    required this.mahomiVersion,
    required this.killSwitches,
    required this.domainOverrides,
    required this.fallbackMirrors,
    required this.configs,
    required this.keys,
    required this.status,
    required this.scores,
    required this.banners,
    this.sha256 = '',
  });

  final Map<String, dynamic> raw;
  final String schemaVersion;
  final String bundleVersion;
  final int bundleSeq;
  final String minAppVersion;
  final String updatedAt;
  final String mahomiVersion;
  final KillSwitches killSwitches;
  final Map<String, SourceDomainOverride> domainOverrides;
  final List<String> fallbackMirrors;
  final Map<String, dynamic> configs;
  final Map<String, dynamic> keys;
  final Map<String, dynamic> status;
  final Map<String, dynamic> scores;
  final List<Map<String, dynamic>> banners;
  final String sha256;

  String get displayVersion =>
      mahomiVersion.trim().isNotEmpty ? mahomiVersion.trim() : bundleVersion;

  List<Map<String, dynamic>> get activeBanners {
    if (!killSwitches.bannersEnabled) return const [];
    return banners
        .where((b) => !killSwitches.disabledBanners.contains(b['id']?.toString()))
        .toList(growable: false);
  }

  bool isSourceDisabled(String sourceId) =>
      !killSwitches.mahomiEnabled ||
      killSwitches.disabledSources.contains(sourceId);

  bool isCapabilityDisabled(String sourceId, String capability) {
    if (isSourceDisabled(sourceId)) return true;
    final disabled = killSwitches.disabledCapabilities[sourceId];
    return disabled != null && disabled.contains(capability);
  }

  SourceDomainOverride? domainOverrideFor(String sourceId) =>
      domainOverrides[sourceId];

  Map<String, dynamic>? keysFor(String sourceId) => asJsonMap(keys[sourceId]);

  String? bestSourceFor(String dataType) {
    final best = asJsonMap(scores['best_source']);
    final v = best?[dataType]?.toString().trim();
    return (v != null && v.isNotEmpty) ? v : null;
  }

  List<SourceScoreEntry> rankingFor(String dataType) {
    final byType = asJsonMap(scores['by_data_type']);
    final list = byType?[dataType];
    if (list is! List) return const [];
    final out = <SourceScoreEntry>[];
    for (final rawEntry in list) {
      final m = asJsonMap(rawEntry);
      if (m == null) continue;
      final source = m['source']?.toString().trim() ?? '';
      if (source.isEmpty) continue;
      out.add(
        SourceScoreEntry(
          source: source,
          score: (m['score'] as num?)?.toDouble() ?? 0.0,
          rank: (m['rank'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  factory MahomiBundle.fromJson(Map<String, dynamic> json) {
    final rawOverrides = asJsonMap(json['domain_overrides']) ?? const {};
    final overrides = <String, SourceDomainOverride>{};
    rawOverrides.forEach((k, v) {
      final m = asJsonMap(v);
      if (m != null) overrides[k] = SourceDomainOverride.fromJson(m);
    });
    final rawBanners = json['banners'] as List<dynamic>? ?? const [];
    return MahomiBundle(
      raw: json,
      schemaVersion: json['schema_version']?.toString() ?? '1.0',
      bundleVersion: json['bundle_version']?.toString() ?? '',
      bundleSeq: (json['bundle_seq'] as num?)?.toInt() ?? 0,
      minAppVersion: json['min_app_version']?.toString() ?? '',
      updatedAt: json['updated_at']?.toString() ?? '',
      mahomiVersion: json['mahomi_version']?.toString() ?? '',
      killSwitches: KillSwitches.fromJson(asJsonMap(json['kill_switches'])),
      domainOverrides: overrides,
      fallbackMirrors: (json['fallback_mirrors'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      configs: asJsonMap(json['configs']) ?? const {},
      keys: asJsonMap(json['keys']) ?? const {},
      status: asJsonMap(json['status']) ?? const {},
      scores: asJsonMap(json['scores']) ?? const {},
      banners: rawBanners
          .map(asJsonMap)
          .whereType<Map<String, dynamic>>()
          .toList(growable: false),
      sha256: json['sha256']?.toString().trim() ?? '',
    );
  }
}

class BundleRefreshResult {
  const BundleRefreshResult({
    this.ok = false,
    this.bundle,
    this.updated = false,
    this.skippedUnchanged = false,
    this.usedFallbackCache = false,
    this.usedMirror = false,
    this.checkedAt,
    this.error,
  });

  final bool ok;
  final MahomiBundle? bundle;
  final bool updated;
  final bool skippedUnchanged;
  final bool usedFallbackCache;
  final bool usedMirror;
  final DateTime? checkedAt;
  final Object? error;
}

class _NoopBundleFetcher implements BundleHttpFetcher {
  const _NoopBundleFetcher();

  @override
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    throw const MahomiSourceException(
      'disabled',
      'Mahomi bundle fetching is disabled in this compatibility build.',
    );
  }
}

/// Optional bundle loader that supports local cache loading and Google Drive
/// bundle refreshes when Mahomi is enabled.
class MahomiBundleLoader {
  MahomiBundleLoader({
    this.driveFileIdOrUrl,
    this.resourceKey,
    this.fallbackMirrors = const [],
    this.appVersion = '0.0.0',
    BundleCacheStore? cache,
    BundleHttpFetcher? fetcher,
    this.cacheBuster,
    this.defaultCheckInterval = const Duration(minutes: 15),
    this.onBundleUpdated,
    this.maxRetries = 1,
    Future<void> Function(Duration)? sleep,
    DateTime Function()? clock,
  })  : cache = cache ?? MemoryBundleCacheStore(),
        fetcher = fetcher ?? const _NoopBundleFetcher(),
        _sleep = sleep ?? Future<void>.delayed,
        _clock = clock ?? DateTime.now;

  final String? driveFileIdOrUrl;
  final String? resourceKey;
  final List<String> fallbackMirrors;
  final String appVersion;
  final BundleCacheStore cache;
  final BundleHttpFetcher fetcher;
  final String Function()? cacheBuster;
  final Duration defaultCheckInterval;
  final void Function(MahomiBundle bundle)? onBundleUpdated;
  final int maxRetries;
  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _clock;

  MahomiBundle? _activeBundle;
  DateTime? _lastCheckedAt;
  Object? _lastError;
  bool _usingFallbackCache = false;
  String? _lastRawJson;

  MahomiBundle? get activeBundle => _activeBundle;
  String? get activeVersion => _activeBundle?.bundleVersion;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  Object? get lastError => _lastError;
  bool get usingFallbackCache => _usingFallbackCache;
  bool get isConfigured =>
      (driveFileIdOrUrl != null && driveFileIdOrUrl!.trim().isNotEmpty) ||
      fallbackMirrors.isNotEmpty;

  Future<MahomiBundle?> loadCached() async {
    if (_activeBundle != null) return _activeBundle;
    for (final reader in [cache.readActive, cache.readBackup]) {
      try {
        final raw = await reader();
        if (raw == null || raw.trim().isEmpty) continue;
        final validation = validateBundleJson(raw, appVersion: appVersion);
        if (!validation.ok || validation.bundle == null) continue;
        _activeBundle = validation.bundle!;
        _usingFallbackCache = identical(reader, cache.readBackup);
        _lastRawJson = raw;
        onBundleUpdated?.call(_activeBundle!);
        return _activeBundle;
      } catch (_) {}
    }
    return null;
  }

  Future<BundleRefreshResult> refresh({
    bool force = false,
    bool respectInterval = false,
  }) async {
    final now = _clock();
    if (!isConfigured) {
      return BundleRefreshResult(
        ok: _activeBundle != null,
        bundle: _activeBundle,
        skippedUnchanged: true,
        checkedAt: now,
      );
    }
    if (!force &&
        respectInterval &&
        _lastCheckedAt != null &&
        now.difference(_lastCheckedAt!) < defaultCheckInterval) {
      return BundleRefreshResult(
        ok: true,
        bundle: _activeBundle,
        skippedUnchanged: true,
        checkedAt: _lastCheckedAt,
      );
    }
    _lastCheckedAt = now;
    final primaryUrl = buildGoogleDriveDownloadUrl(
      driveFileIdOrUrl,
      resourceKey: resourceKey,
      cacheBuster: cacheBuster?.call(),
    );
    final candidates = <({Uri uri, bool isMirror})>[
      if (primaryUrl != null) (uri: primaryUrl, isMirror: false),
      for (final m in fallbackMirrors)
        if (Uri.tryParse(m) case final Uri u) (uri: u, isMirror: true),
    ];
    Object? lastErr;
    for (final candidate in candidates) {
      for (var attempt = 0; attempt <= maxRetries; attempt++) {
        var uri = candidate.uri;
        try {
          var res = await fetcher.get(uri);
          var hops = 0;
          while ((res.status == 301 ||
                  res.status == 302 ||
                  res.status == 303 ||
                  res.status == 307 ||
                  res.status == 308) &&
              hops < 5) {
            final loc = res.header('location');
            if (loc == null || loc.isEmpty) break;
            final next = uri.resolve(loc);
            if (isGoogleSignInHost(next.host)) {
              throw const MahomiSourceException(
                'blocked',
                'Google Drive share link requires sign-in',
                httpStatus: 403,
              );
            }
            if (!isAllowedDriveHost(next.host)) {
              throw MahomiSourceException(
                'blocked',
                'Unexpected Drive redirect host: ${next.host}',
              );
            }
            uri = next;
            res = await fetcher.get(uri);
            hops++;
          }
          if (res.status < 200 || res.status >= 300) {
            throw MahomiSourceException(
              'http_error',
              'Bundle HTTP ${res.status}',
              httpStatus: res.status,
              retryable: res.status >= 500 || res.status == 429,
            );
          }
          var contentType = (res.header('content-type') ?? '').toLowerCase();
          var rawText = res.text;
          // Google Drive sometimes serves a virus-scan confirmation page for
          // larger JSON bundles; follow the direct download link once if safe.
          if ((contentType.contains('text/html') ||
                  rawText.trimLeft().startsWith('<')) &&
              rawText.contains('drive.usercontent.google.com') &&
              hops < 5) {
            final match = RegExp(
              r'action="(https://drive\.usercontent\.google\.com/download[^"]*)"',
              caseSensitive: false,
            ).firstMatch(rawText);
            final directRaw = match?.group(1)?.replaceAll('&amp;', '&');
            final directUri = directRaw != null ? Uri.tryParse(directRaw) : null;
            if (directUri != null && isAllowedDriveHost(directUri.host)) {
              res = await fetcher.get(directUri);
              contentType = (res.header('content-type') ?? '').toLowerCase();
              rawText = res.text;
              hops++;
            }
          }
          if (contentType.contains('text/html') ||
              rawText.trimLeft().startsWith('<')) {
            throw const MahomiSourceException(
              'blocked',
              'Google Drive returned an HTML page instead of bundle JSON.',
              httpStatus: 403,
            );
          }
          final validation = validateBundleJson(rawText, appVersion: appVersion);
          if (!validation.ok || validation.bundle == null) {
            throw MahomiConfigException(
              validation.errors.isNotEmpty
                  ? validation.errors.join('; ')
                  : 'Invalid bundle',
            );
          }
          final bundle = validation.bundle!;
          if (rawText == _lastRawJson) {
            _lastError = null;
            return BundleRefreshResult(
              ok: true,
              bundle: _activeBundle,
              skippedUnchanged: true,
              usedMirror: candidate.isMirror,
              checkedAt: now,
            );
          }
          await cache.writeAtomic(rawText);
          _activeBundle = bundle;
          _lastRawJson = rawText;
          _usingFallbackCache = false;
          _lastError = null;
          onBundleUpdated?.call(bundle);
          return BundleRefreshResult(
            ok: true,
            bundle: bundle,
            updated: true,
            usedMirror: candidate.isMirror,
            checkedAt: now,
          );
        } catch (e) {
          lastErr = e;
          if (attempt < maxRetries) {
            await _sleep(Duration(milliseconds: 250 * (attempt + 1)));
          }
        }
      }
    }
    _lastError = lastErr;
    if (_activeBundle == null) {
      await loadCached();
    }
    if (_activeBundle != null) {
      _usingFallbackCache = true;
    }
    return BundleRefreshResult(
      ok: false,
      bundle: _activeBundle,
      usedFallbackCache: _activeBundle != null,
      checkedAt: now,
      error: lastErr,
    );
  }
}

/// Ephemeral signing key bundle used by key-protected Mahomi sources.
class MangafireKeys {
  const MangafireKeys({
    this.apiOrigin = '',
    this.generatedAt = '',
    this.build = '',
    required this.prefix,
    required this.signKeyHex,
    required this.dataKeyHex,
    required this.keyId,
    this.periodSeconds = vrfPeriodSeconds,
    this.provider = 'mangafire',
    this.schemaVersion = '1.0',
  });

  final String apiOrigin;
  final String generatedAt;
  final String build;
  final String prefix;
  final String signKeyHex;
  final String dataKeyHex;
  final String keyId;
  final int periodSeconds;
  final String provider;
  final String schemaVersion;

  factory MangafireKeys.fromJson(Map<String, dynamic> json) {
    final prefix = json['prefix']?.toString().trim() ?? '';
    final signHex = json['sign_key_hex']?.toString().trim() ?? '';
    final dataHex = json['data_key_hex']?.toString().trim() ?? '';
    if (prefix.isEmpty || signHex.isEmpty || dataHex.isEmpty) {
      throw const MahomiConfigException('Incomplete signing key record.');
    }
    return MangafireKeys(
      apiOrigin: json['api_origin']?.toString().trim() ?? '',
      generatedAt: json['generated_at']?.toString().trim() ?? '',
      build: json['build']?.toString().trim() ?? '',
      prefix: prefix,
      signKeyHex: signHex,
      dataKeyHex: dataHex,
      keyId: json['key_id']?.toString().trim() ?? '',
      periodSeconds: (json['period_seconds'] as num?)?.toInt() ?? vrfPeriodSeconds,
      provider: json['provider']?.toString().trim() ?? 'mangafire',
      schemaVersion: json['schema_version']?.toString().trim() ?? '1.0',
    );
  }

  Map<String, dynamic> toJson() => {
        'schema_version': schemaVersion,
        'provider': provider,
        'api_origin': apiOrigin,
        'generated_at': generatedAt,
        'build': build,
        'prefix': prefix,
        'sign_key_hex': signKeyHex,
        'data_key_hex': dataKeyHex,
        'key_id': keyId,
        'period_seconds': periodSeconds,
      };
}

abstract interface class MangafireKeyProvider {
  Future<MangafireKeys> ensure();
  Future<MangafireKeys> refresh();
}

/// Mangafire client for the signed `/api/v2` endpoints.
class MangafireClient {
  MangafireClient({
    required this.origin,
    this.http,
    this.keyProvider,
    this.headers = const {},
    String? apiOrigin,
  })  : _http = http ?? HttpPolicy(),
        _apiOrigin = _normalizeOriginUrl(apiOrigin ?? origin);

  final String origin;
  final HttpPolicy? http;
  final HttpPolicy _http;
  final MangafireKeyProvider? keyProvider;
  final Map<String, String> headers;
  final String _apiOrigin;

  static String _normalizeOriginUrl(String raw) {
    var v = raw.trim();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  MangafireKeys? _keys;

  Future<MangafireKeys> _ensureKeys() async {
    if (keyProvider == null) {
      throw const MahomiSourceException(
        'disabled',
        'Mangafire client requires a signing key provider.',
      );
    }
    return _keys ??= await keyProvider!.ensure();
  }

  Future<void> _refreshKeys() async {
    if (keyProvider == null) return;
    _keys = await keyProvider!.refresh();
  }

  bool _isRotationCode(String code) {
    switch (code) {
      case 'key_retired':
      case 'token_expired':
      case 'invalid_token':
      case 'keys_rotated':
      case 'signature_invalid':
        return true;
      default:
        return false;
    }
  }

  String _computeVrf(String pathQuery, MangafireKeys keys) {
    final period = keys.periodSeconds > 0 ? keys.periodSeconds : vrfPeriodSeconds;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final step = ((nowMs ~/ 1000) ~/ period).toRadixString(36);
    final message = '$step\n$pathQuery';
    final keyBytes = utf8.encode(keys.signKeyHex);
    final hmac = Hmac(sha256, keyBytes);
    final digest = hmac.convert(utf8.encode(message));
    final mac = digest.bytes.take(12).toList();
    var b64 = base64Url.encode(mac);
    while (b64.endsWith('=')) {
      b64 = b64.substring(0, b64.length - 1);
    }
    return '${keys.prefix}.$step.$b64';
  }

  String _signedUrl(String pathQuery, MangafireKeys keys) {
    final vrf = _computeVrf(pathQuery, keys);
    final sep = pathQuery.contains('?') ? '&' : '?';
    final signed = '$pathQuery${sep}vrf=$vrf';
    if (signed.startsWith('http://') || signed.startsWith('https://')) {
      return signed;
    }
    return '$_apiOrigin$signed';
  }

  Future<Map<String, dynamic>> _getJson(String pathQuery) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final keys = await _ensureKeys();
      final url = _signedUrl(pathQuery, keys);
      final res = await _http.fetch(
        Uri.parse(url),
        method: 'GET',
        headers: {...headers, 'Accept': 'application/json'},
        timeoutMs: 9000,
        maxBytes: 8 * 1024 * 1024,
        retries: 0,
      );
      if (res.status == 403) {
        final body = tryParseJson(res.text);
        final code = body is Map ? body['code']?.toString() : null;
        if (code != null && _isRotationCode(code) && attempt == 0) {
          await _refreshKeys();
          continue;
        }
      }
      if (res.status != 200) {
        final kind = switch (res.status) {
          404 => 'not_found',
          403 => 'blocked',
          429 => 'rate_limited',
          >= 500 => 'temporary_error',
          _ => 'http_error',
        };
        throw MahomiSourceException(
          kind,
          'Mangafire API HTTP ${res.status}',
          httpStatus: res.status,
        );
      }
      final decoded = tryParseJson(res.text);
      if (decoded is! Map) {
        throw const MahomiSourceException(
          'schema_error',
          'Mangafire API returned invalid JSON payload.',
        );
      }
      return Map<String, dynamic>.from(decoded.cast());
    }
    throw const MahomiSourceException(
      'network_error',
      'Mangafire key rotation failed.',
    );
  }

  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final query = <String, String>{
      'keyword': keyword,
      'page': page.toString(),
      'limit': limit.toString(),
    };
    final pathQuery =
        '/api/v2/titles?${query.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final envelope = await _getJson(pathQuery);
    final data = envelope['data'];
    final List<dynamic> rawList;
    if (data is List) {
      rawList = data;
    } else if (data is Map && data['items'] is List) {
      rawList = data['items'] as List;
    } else {
      rawList = const <dynamic>[];
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in rawList) {
      if (raw is! Map) continue;
      items.add(_normalizeSearchItem(Map<String, dynamic>.from(raw.cast())));
    }
    return EngineResult(items: items);
  }

  Map<String, dynamic> _normalizeSearchItem(Map<String, dynamic> raw) {
    final id = raw['id']?.toString() ?? raw['hid']?.toString() ?? '';
    final slug = raw['slug']?.toString() ?? '';
    return <String, dynamic>{
      ...raw,
      if (id.isNotEmpty) 'id': id,
      if (raw['title'] == null) 'title': raw['name']?.toString() ?? id,
      if (raw['url'] == null)
        'url': id.isNotEmpty ? '$_apiOrigin/title/$id-$slug' : '',
    };
  }

  Future<EngineResult> getMetadata(String id) async {
    final envelope = await _getJson('/api/v2/titles/$id');
    final data = envelope['data'];
    final item = data is Map
        ? Map<String, dynamic>.from(data.cast())
        : <String, dynamic>{};
    item.putIfAbsent('id', () => id);
    item.putIfAbsent('title', () => id);
    return EngineResult(item: item);
  }

  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) async {
    final query = <String, String>{
      'order': 'desc',
      'page': '1',
      'limit': pageLimit.toString(),
      'with_total': '1',
    };
    if (language.isNotEmpty && language != 'all') {
      query['language'] = language;
    }
    final pathQuery =
        '/api/v2/titles/$id/chapters?${query.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final envelope = await _getJson(pathQuery);
    final data = envelope['data'];
    final List<dynamic> rawList;
    if (data is List) {
      rawList = data;
    } else if (data is Map && data['items'] is List) {
      rawList = data['items'] as List;
    } else {
      rawList = const <dynamic>[];
    }
    final items = <Map<String, dynamic>>[];
    for (final raw in rawList) {
      if (raw is! Map) continue;
      items.add(_normalizeChapterItem(Map<String, dynamic>.from(raw.cast())));
    }
    return EngineResult(items: items);
  }

  Map<String, dynamic> _normalizeChapterItem(Map<String, dynamic> raw) {
    return <String, dynamic>{
      ...raw,
      'id': raw['id']?.toString() ?? raw['hid']?.toString() ?? '',
      'number': raw['number'] ?? raw['chapter'] ?? raw['num'],
      'language': raw['language']?.toString() ?? 'en',
      'scanlator': extractScanlatorName(raw),
      'updated_at': raw['updated_at'] ?? raw['created_at'],
    };
  }

  Future<EngineResult> getPages(String chapterId) async {
    final envelope = await _getJson('/api/v2/chapters/$chapterId');
    final data = envelope['data'];
    final pagesMap = data is Map ? data['pages'] : null;
    final pagesList = pagesMap is Map && pagesMap['items'] is List
        ? pagesMap['items'] as List
        : const <dynamic>[];
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < pagesList.length; i++) {
      final raw = pagesList[i];
      final url = raw is Map
          ? raw['url']?.toString() ?? raw['src']?.toString()
          : raw?.toString();
      if (url == null || url.isEmpty) continue;
      items.add({'index': i, 'page': i + 1, 'url': url});
    }
    return EngineResult(items: items);
  }
}

/// Extracts a readable scanlator group name from a raw chapter payload.
String? extractScanlatorName(Map<String, dynamic> raw) {
  final direct = raw['scanlator'] ?? raw['group'] ?? raw['group_name'];
  if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  if (direct is Map) {
    final name = direct['name']?.toString().trim();
    if (name != null && name.isNotEmpty) return name;
  }
  final groups = raw['groups'] ?? raw['scanlation_groups'];
  if (groups is List) {
    for (final g in groups) {
      if (g is String && g.trim().isNotEmpty) return g.trim();
      if (g is Map) {
        final name = g['name']?.toString().trim();
        if (name != null && name.isNotEmpty) return name;
      }
    }
  }
  return null;
}

List<String> availableChapterLanguages(List<Map<String, dynamic>> chapters) {
  final out = <String>[];
  for (final ch in chapters) {
    final lang = (ch['language']?.toString() ?? '').trim().toLowerCase();
    if (lang.isNotEmpty && !out.contains(lang)) out.add(lang);
  }
  return out;
}

Map<String, int> countChaptersByLanguage(List<Map<String, dynamic>> chapters) {
  final counts = <String, int>{};
  for (final ch in chapters) {
    final lang = (ch['language']?.toString() ?? '').trim().toLowerCase();
    if (lang.isEmpty) continue;
    counts[lang] = (counts[lang] ?? 0) + 1;
  }
  return counts;
}

List<String> availableScanlatorsForLanguage(
  List<Map<String, dynamic>> chapters, {
  String language = 'en',
}) {
  final out = <String>[];
  final target = language.trim().toLowerCase();
  for (final ch in chapters) {
    final lang = (ch['language']?.toString() ?? '').trim().toLowerCase();
    if (target.isNotEmpty && target != 'all' && lang.isNotEmpty && lang != target) {
      continue;
    }
    final scan = extractScanlatorName(ch);
    if (scan != null && !out.contains(scan)) out.add(scan);
  }
  return out;
}

Map<String, int> countChaptersByScanlator(
  List<Map<String, dynamic>> chapters, {
  String? language,
}) {
  final counts = <String, int>{};
  final target = language?.trim().toLowerCase() ?? '';
  for (final ch in chapters) {
    final lang = (ch['language']?.toString() ?? '').trim().toLowerCase();
    if (target.isNotEmpty && target != 'all' && lang.isNotEmpty && lang != target) {
      continue;
    }
    final scan = extractScanlatorName(ch);
    if (scan == null) continue;
    counts[scan] = (counts[scan] ?? 0) + 1;
  }
  return counts;
}

List<Map<String, dynamic>> dedupeChaptersByNumber(
  List<Map<String, dynamic>> chapters, {
  String? language,
  String? preferredScanlator,
}) {
  if (chapters.isEmpty) return const [];
  final targetLang = language?.trim().toLowerCase() ?? '';
  final filtered = (targetLang.isEmpty || targetLang == 'all')
      ? chapters
      : chapters.where((ch) {
          final lang = (ch['language']?.toString() ?? '').trim().toLowerCase();
          return lang.isEmpty || lang == targetLang;
        }).toList();
  if (filtered.length <= 1) return filtered;
  final pref = preferredScanlator?.trim().toLowerCase();
  final scanCounts = countChaptersByScanlator(filtered, language: targetLang);
  final byKey = <String, Map<String, dynamic>>{};
  final altScans = <String, List<String>>{};
  final order = <String>[];
  for (final ch in filtered) {
    final numStr = ch['number']?.toString().trim() ?? '';
    final key = numStr.isNotEmpty
        ? 'n:$numStr'
        : 'id:${ch['id'] ?? ch['url'] ?? order.length}';
    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = Map<String, dynamic>.from(ch);
      altScans[key] = [];
      order.add(key);
      continue;
    }
    final candScan = extractScanlatorName(ch);
    final existScan = extractScanlatorName(existing);
    final candMatchesPref = pref != null &&
        pref.isNotEmpty &&
        candScan?.toLowerCase() == pref;
    final existMatchesPref = pref != null &&
        pref.isNotEmpty &&
        existScan?.toLowerCase() == pref;
    final candCount = candScan != null ? (scanCounts[candScan] ?? 0) : 0;
    final existCount = existScan != null ? (scanCounts[existScan] ?? 0) : 0;
    final candDate =
        DateTime.tryParse(ch['updated_at']?.toString() ?? '');
    final existDate =
        DateTime.tryParse(existing['updated_at']?.toString() ?? '');
    final candIsNewer = candDate != null &&
        (existDate == null || candDate.isAfter(existDate));

    final replace = (candMatchesPref && !existMatchesPref) ||
        (!existMatchesPref && candCount > existCount) ||
        (!existMatchesPref && candCount == existCount && candIsNewer);
    if (replace) {
      if (existScan != null && !altScans[key]!.contains(existScan)) {
        altScans[key]!.add(existScan);
      }
      byKey[key] = Map<String, dynamic>.from(ch);
    } else if (candScan != null &&
        candScan != existScan &&
        !altScans[key]!.contains(candScan)) {
      altScans[key]!.add(candScan);
    }
  }
  return [
    for (final k in order)
      {
        ...byKey[k]!,
        if (altScans[k]!.isNotEmpty) 'alt_scanlators': altScans[k]!,
      },
  ];
}
