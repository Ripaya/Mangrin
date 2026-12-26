part of '../source_key_service.dart';

/// Rule describing a single WebCrypto key captured from `crypto.subtle.importKey`.
class KeyCaptureRule {
  const KeyCaptureRule({
    required this.algorithm,
    required this.usage,
    this.hexLength = 64,
  });

  final String algorithm;
  final String usage;
  final int hexLength;

  static KeyCaptureRule fromJson(
    Map<String, dynamic>? json, {
    required KeyCaptureRule fallback,
  }) {
    if (json == null) return fallback;
    final alg = json['algorithm']?.toString().trim().toUpperCase();
    final usage = json['usage']?.toString().trim().toLowerCase();
    final len = json['hex_length'];
    return KeyCaptureRule(
      algorithm: (alg != null && alg.isNotEmpty) ? alg : fallback.algorithm,
      usage: (usage != null && usage.isNotEmpty) ? usage : fallback.usage,
      hexLength: (len is num && len.toInt() > 0) ? len.toInt() : fallback.hexLength,
    );
  }

  Map<String, dynamic> toJson() => {
        'algorithm': algorithm,
        'usage': usage,
        'hex_length': hexLength,
      };
}

/// Declarative key-extraction specification delivered by Mahomi's `sources.json`
/// (`key_spec`). Keeps all source-specific host suffixes, HTML/JS patterns, and
/// probe parameters out of the app binary.
class SourceKeySpec {
  const SourceKeySpec({
    this.strategy = 'module_import_hook',
    this.entryPath = '/',
    this.allowedAssetSuffixes = const [],
    this.allowedHosts = const [],
    this.configPattern,
    this.buildPattern,
    required this.entryModulePattern,
    this.moduleImportPattern = r'''(?:from\s*|import\s*)["'](\.\.?/[^"']+\.js)["']''',
    this.configGlobal,
    this.buildGlobal,
    required this.probePath,
    required this.probeQueryParam,
    this.probePrefixPattern = r'^([^.]+)\.',
    this.signKey = const KeyCaptureRule(
      algorithm: 'HMAC',
      usage: 'sign',
      hexLength: 64,
    ),
    this.dataKey = const KeyCaptureRule(
      algorithm: 'AES-GCM',
      usage: 'decrypt',
      hexLength: 64,
    ),
    this.periodSeconds = vrfPeriodSeconds,
    this.maxModules = 40,
    this.maxDepth = 5,
    this.maxModuleBytes = 2 * 1024 * 1024,
    this.maxTotalModuleBytes = 12 * 1024 * 1024,
  });

  final String strategy;
  final String entryPath;
  final List<String> allowedAssetSuffixes;
  final List<String> allowedHosts;
  final String? configPattern;
  final String? buildPattern;
  final String entryModulePattern;
  final String moduleImportPattern;
  final String? configGlobal;
  final String? buildGlobal;
  final String probePath;
  final String probeQueryParam;
  final String probePrefixPattern;
  final KeyCaptureRule signKey;
  final KeyCaptureRule dataKey;
  final int periodSeconds;
  final int maxModules;
  final int maxDepth;
  final int maxModuleBytes;
  final int maxTotalModuleBytes;

  bool get isSupportedStrategy => strategy == 'module_import_hook';

  static String? _nonEmpty(dynamic raw) {
    final value = raw?.toString().trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim().toLowerCase() ?? '')
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  static int _positiveInt(dynamic raw, int fallback) {
    if (raw is num && raw.toInt() > 0) return raw.toInt();
    return fallback;
  }

  static int _nonNegativeInt(dynamic raw, int fallback) {
    if (raw is num && raw.toInt() >= 0) return raw.toInt();
    return fallback;
  }

  /// Parses `key_spec` from a single source entry in Mahomi's `configs.sources`.
  /// Returns `null` when the source does not declare a valid `key_spec`.
  static SourceKeySpec? fromSourceConfig(Map<String, dynamic> sourceEntry) {
    final rawSpec = sourceEntry['key_spec'];
    if (rawSpec is! Map) return null;
    final spec = Map<String, dynamic>.from(rawSpec);
    final strategy = _nonEmpty(spec['strategy']) ?? '';
    final entryModulePattern = _nonEmpty(spec['entry_module_pattern']);
    final probePath = _nonEmpty(spec['probe_path']);
    final probeQueryParam = _nonEmpty(spec['probe_query_param']);
    if (strategy.isEmpty ||
        entryModulePattern == null ||
        probePath == null ||
        probeQueryParam == null) {
      return null;
    }
    final rawEntryPath = _nonEmpty(spec['entry_path']) ?? '/';
    final entryPath = rawEntryPath.startsWith('/') ? rawEntryPath : '/$rawEntryPath';
    final normalizedProbePath =
        probePath.startsWith('/') ? probePath : '/$probePath';
    final rawSuffixes = _stringList(spec['allowed_asset_suffixes'])
        .map((s) => s.startsWith('.') ? s : '.$s')
        .toList(growable: false);
    final rawAllowedHosts = _stringList(sourceEntry['allowed_hosts']);

    return SourceKeySpec(
      strategy: strategy,
      entryPath: entryPath,
      allowedAssetSuffixes: rawSuffixes,
      allowedHosts: rawAllowedHosts,
      configPattern: _nonEmpty(spec['config_pattern']),
      buildPattern: _nonEmpty(spec['build_pattern']),
      entryModulePattern: entryModulePattern,
      moduleImportPattern: _nonEmpty(spec['module_import_pattern']) ??
          r'''(?:from\s*|import\s*)["'](\.\.?/[^"']+\.js)["']''',
      configGlobal: _nonEmpty(spec['config_global']),
      buildGlobal: _nonEmpty(spec['build_global']),
      probePath: normalizedProbePath,
      probeQueryParam: probeQueryParam,
      probePrefixPattern:
          _nonEmpty(spec['probe_prefix_pattern']) ?? r'^([^.]+)\.',
      signKey: KeyCaptureRule.fromJson(
        spec['sign_key'] is Map
            ? Map<String, dynamic>.from(spec['sign_key'] as Map)
            : null,
        fallback: const KeyCaptureRule(
          algorithm: 'HMAC',
          usage: 'sign',
          hexLength: 64,
        ),
      ),
      dataKey: KeyCaptureRule.fromJson(
        spec['data_key'] is Map
            ? Map<String, dynamic>.from(spec['data_key'] as Map)
            : null,
        fallback: const KeyCaptureRule(
          algorithm: 'AES-GCM',
          usage: 'decrypt',
          hexLength: 64,
        ),
      ),
      periodSeconds: _positiveInt(spec['period_seconds'], vrfPeriodSeconds),
      maxModules: _positiveInt(spec['max_modules'], 40),
      maxDepth: _nonNegativeInt(spec['max_depth'], 5),
      maxModuleBytes: _positiveInt(spec['max_module_bytes'], 2 * 1024 * 1024),
      maxTotalModuleBytes:
          _positiveInt(spec['max_total_module_bytes'], 12 * 1024 * 1024),
    );
  }

  /// Minimal spec payload forwarded to the native JS harness.
  Map<String, dynamic> toHarnessJson() => {
        'strategy': strategy,
        if (configGlobal != null) 'config_global': configGlobal,
        if (buildGlobal != null) 'build_global': buildGlobal,
        'probe_path': probePath,
        'probe_query_param': probeQueryParam,
        'probe_prefix_pattern': probePrefixPattern,
        'sign_key': signKey.toJson(),
        'data_key': dataKey.toJson(),
      };
}

/// Checks whether [candidateUrl] is allowed for module downloads under
/// [baseOrigin] and the allowlist supplied by [SourceKeySpec].
bool isAllowedKeyAssetUrl(
  String candidateUrl,
  String baseOrigin, {
  Iterable<String> allowedSuffixes = const [],
  Iterable<String> allowedHosts = const [],
}) {
  final parsed = Uri.tryParse(candidateUrl);
  final base = Uri.tryParse(baseOrigin);
  if (parsed == null || base == null) return false;
  if (parsed.scheme.toLowerCase() != 'https') return false;
  final host = parsed.host.toLowerCase();
  final baseHost = base.host.toLowerCase();
  if (host.isEmpty || baseHost.isEmpty) return false;
  if (host == baseHost || host.endsWith('.$baseHost')) return true;
  for (final rawSuffix in allowedSuffixes) {
    final normalized = rawSuffix.trim().toLowerCase();
    if (normalized.isEmpty) continue;
    final suffix = normalized.startsWith('.') ? normalized : '.$normalized';
    if (host.endsWith(suffix)) return true;
  }
  for (final rawHost in allowedHosts) {
    final allowed = rawHost.trim().toLowerCase();
    if (allowed.isEmpty) continue;
    if (host == allowed || host.endsWith('.$allowed')) return true;
  }
  return false;
}

/// Validated signing key entry plus metadata about where it came from.
class SourceKeyRecord {
  const SourceKeyRecord({
    required this.sourceId,
    required this.keys,
    required this.originType,
    this.configSha256,
  });

  final String sourceId;
  final MangafireKeys keys;

  /// `'local'` when generated on-device, `'bundle'` when sourced from bundle.json.
  final String originType;
  final String? configSha256;

  bool get isLocal => originType == 'local';

  DateTime? get generatedAt {
    final raw = keys.generatedAt.trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  Map<String, dynamic> toJson() => {
        ...keys.toJson(),
        'source_id': sourceId,
        'origin_type': originType,
        if (configSha256 != null && configSha256!.isNotEmpty)
          'config_sha256': configSha256,
      };

  static SourceKeyRecord? fromJson(
    String sourceId,
    Map<String, dynamic> json, {
    String defaultOriginType = 'local',
  }) {
    try {
      final keys = MangafireKeys.fromJson(json);
      final rawOriginType = json['origin_type']?.toString().trim();
      final originType = (rawOriginType == 'local' || rawOriginType == 'bundle')
          ? rawOriginType!
          : defaultOriginType;
      final cfgSha = json['config_sha256']?.toString().trim();
      return SourceKeyRecord(
        sourceId: sourceId,
        keys: keys,
        originType: originType,
        configSha256: (cfgSha != null && cfgSha.isNotEmpty) ? cfgSha : null,
      );
    } on MahomiConfigException {
      return null;
    }
  }
}

/// Lightweight UI snapshot of a source's signing key state.
class SourceKeyStatus {
  const SourceKeyStatus({
    required this.sourceId,
    required this.requiresKeys,
    this.activeOriginType,
    this.keyId,
    this.build,
    this.prefix,
    this.generatedAt,
    this.hasLocalKeys = false,
    this.hasBundleKeys = false,
  });

  final String sourceId;
  final bool requiresKeys;

  /// `'local'`, `'bundle'`, or `null` when no valid key is available.
  final String? activeOriginType;
  final String? keyId;
  final String? build;
  final String? prefix;
  final DateTime? generatedAt;
  final bool hasLocalKeys;
  final bool hasBundleKeys;

  bool get hasKeys =>
      activeOriginType != null &&
      (keyId?.isNotEmpty == true || prefix?.isNotEmpty == true);
}

