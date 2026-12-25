import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:mahomi_plugin/mahomi_plugin.dart';
import 'package:path_provider/path_provider.dart';

final RegExp _captchaHtmlPattern = RegExp(
  r'captcha|challenge|error 1010',
  caseSensitive: false,
);

String _sha256Short(String input, [int length = 16]) {
  final digest = sha256.convert(utf8.encode(input)).toString();
  return digest.length <= length ? digest : digest.substring(0, length);
}

String _isoNowUtc([DateTime? now]) {
  final utc = (now ?? DateTime.now()).toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  final ss = utc.second.toString().padLeft(2, '0');
  return '$y-$m-${d}T$hh:$mm:${ss}Z';
}

String _normalizeOrigin(String raw) =>
    raw.trim().replaceAll(RegExp(r'/+$'), '');

String? _hostOf(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final uri = Uri.tryParse(raw.trim());
  final host = uri?.host.trim().toLowerCase();
  return (host == null || host.isEmpty) ? null : host;
}

bool _isHexOfLength(String value, int expectedLength) {
  if (expectedLength <= 0 || value.length != expectedLength) return false;
  return RegExp('^[a-f0-9]{$expectedLength}\$', caseSensitive: false)
      .hasMatch(value);
}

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

abstract class SourceKeyStore {
  Future<SourceKeyRecord?> read(String sourceId);
  Future<void> write(SourceKeyRecord record);
  Future<void> delete(String sourceId);
  Future<void> clearAll();
}

class MemorySourceKeyStore implements SourceKeyStore {
  final Map<String, SourceKeyRecord> _records = {};

  @override
  Future<SourceKeyRecord?> read(String sourceId) async => _records[sourceId];

  @override
  Future<void> write(SourceKeyRecord record) async {
    _records[record.sourceId] = record;
  }

  @override
  Future<void> delete(String sourceId) async {
    _records.remove(sourceId);
  }

  @override
  Future<void> clearAll() async {
    _records.clear();
  }
}

/// Atomic on-device persistence for generated source signing keys.
class FileSourceKeyStore implements SourceKeyStore {
  FileSourceKeyStore({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directoryProvider;

  String _safeId(String sourceId) =>
      sourceId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  Future<Directory> _keysDir() async {
    final base = await _directoryProvider();
    final dir = Directory('${base.path}/mahomi/source_keys');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _activeFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json');
  Future<File> _backupFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json.bak');
  Future<File> _tempFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json.tmp');

  @override
  Future<SourceKeyRecord?> read(String sourceId) async {
    for (final fileFuture in [_activeFile(sourceId), _backupFile(sourceId)]) {
      try {
        final file = await fileFuture;
        if (!await file.exists()) continue;
        final raw = await file.readAsString();
        if (raw.trim().isEmpty) continue;
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final record = SourceKeyRecord.fromJson(
          sourceId,
          Map<String, dynamic>.from(decoded),
          defaultOriginType: 'local',
        );
        if (record != null) return record;
      } catch (_) {
        // Try backup file on corruption.
      }
    }
    return null;
  }

  @override
  Future<void> write(SourceKeyRecord record) async {
    final active = await _activeFile(record.sourceId);
    final backup = await _backupFile(record.sourceId);
    final temp = await _tempFile(record.sourceId);
    final encoded =
        '${const JsonEncoder.withIndent('  ').convert(record.toJson())}\n';

    await temp.writeAsString(encoded, flush: true);
    if (await active.exists()) {
      try {
        await active.copy(backup.path);
      } catch (_) {}
    }
    await temp.rename(active.path);
  }

  @override
  Future<void> delete(String sourceId) async {
    for (final fileFuture in [
      _activeFile(sourceId),
      _backupFile(sourceId),
      _tempFile(sourceId),
    ]) {
      try {
        final file = await fileFuture;
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      final dir = await _keysDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}

/// Platform runtime that evaluates a source's ES module tree in an isolated
/// JS environment using a declarative [SourceKeySpec] with
/// `crypto.subtle.importKey` hooked to capture keys.
abstract class SourceJsKeyRunner {
  bool get isSupported;

  Future<Map<String, String>> extract({
    required SourceKeySpec spec,
    required String origin,
    required String config,
    required String build,
    required String entryModuleUrl,
    required Map<String, String> modules,
    required Duration timeout,
  });
}

class MethodChannelSourceJsKeyRunner implements SourceJsKeyRunner {
  const MethodChannelSourceJsKeyRunner();

  static const MethodChannel _channel = MethodChannel('com.mangrin/source_keys');

  @override
  bool get isSupported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Map<String, String>> extract({
    required SourceKeySpec spec,
    required String origin,
    required String config,
    required String build,
    required String entryModuleUrl,
    required Map<String, String> modules,
    required Duration timeout,
  }) async {
    if (!isSupported) {
      throw const MahomiSourceException(
        'unsupported',
        'On-device signing key extraction is only supported on Android.',
      );
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'extractSourceKeys',
        {
          'spec': spec.toHarnessJson(),
          'origin': origin,
          'config': config,
          'build': build,
          'entryModuleUrl': entryModuleUrl,
          'modules': modules,
          'timeoutMs': timeout.inMilliseconds,
        },
      );
      if (res == null) {
        throw const MahomiSourceException(
          'schema_error',
          'Key extractor returned no result.',
        );
      }
      return res.map((k, v) => MapEntry(k, v?.toString() ?? ''));
    } on PlatformException catch (e) {
      final kind = switch (e.code) {
        'timeout' => 'timeout',
        'unsupported' => 'unsupported',
        'render_process_gone' => 'temporary_error',
        _ => 'schema_error',
      };
      throw MahomiSourceException(
        kind,
        e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Key extraction failed (${e.code}).',
      );
    }
  }
}

/// Downloads a source's entry HTML & module tree via [HttpPolicy] according to
/// a Mahomi-provided [SourceKeySpec] and extracts fresh signing/decryption keys
/// on-device. Contains no hardcoded source names, domains, or regexes.
class SourceKeyExtractor {
  SourceKeyExtractor({
    required this.http,
    SourceJsKeyRunner? jsRunner,
    DateTime Function()? clock,
  })  : _jsRunner = jsRunner ?? const MethodChannelSourceJsKeyRunner(),
        _clock = clock ?? DateTime.now;

  final HttpPolicy http;
  final SourceJsKeyRunner _jsRunner;
  final DateTime Function() _clock;

  bool get isSupported => _jsRunner.isSupported;

  Future<SourceKeyRecord> extract({
    required String sourceId,
    required String origin,
    required SourceKeySpec spec,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
    int retries = 2,
  }) async {
    if (!_jsRunner.isSupported) {
      throw const MahomiSourceException(
        'unsupported',
        'On-device signing key extraction is not supported on this platform.',
      );
    }
    if (!spec.isSupportedStrategy) {
      throw MahomiSourceException(
        'unsupported',
        'Unsupported key extraction strategy "${spec.strategy}" for $sourceId.',
      );
    }
    final baseOrigin = _normalizeOrigin(origin);
    final baseUri = Uri.tryParse(baseOrigin);
    if (baseUri == null ||
        baseUri.scheme.toLowerCase() != 'https' ||
        baseUri.host.isEmpty) {
      throw MahomiSourceException(
        'schema_error',
        'Invalid HTTPS origin for key extraction: $origin',
      );
    }
    final baseHost = baseUri.host.toLowerCase();
    final homeAllowedHosts = <String>{baseHost};

    final home = await http.fetch(
      Uri.parse('$baseOrigin${spec.entryPath}'),
      method: 'GET',
      headers: {
        ...headers,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      },
      timeoutMs: timeout.inMilliseconds,
      maxBytes: spec.maxModuleBytes,
      retries: retries,
      allowedHosts: homeAllowedHosts,
    );
    final html = home.text;
    final homeWaf = detectWafBlock(
      status: home.status,
      headers: home.headers,
      text: html,
    );
    if (homeWaf.waf) {
      throw MahomiSourceException(
        'waf_blocked',
        '$sourceId homepage blocked by Cloudflare/WAF (${homeWaf.reason ?? 'blocked'}).',
        httpStatus: home.status,
        wafBlocked: true,
      );
    }
    if (home.status != 200) {
      final blocked = home.status == 403 ||
          home.status == 503 ||
          _captchaHtmlPattern.hasMatch(html);
      throw MahomiSourceException(
        blocked
            ? 'blocked'
            : home.status >= 500
                ? 'temporary_error'
                : 'http_error',
        'Homepage failed with HTTP ${home.status}',
        httpStatus: home.status,
      );
    }
    final finalHost = Uri.tryParse(home.url)?.host.toLowerCase() ?? '';
    if (finalHost.isEmpty ||
        (finalHost != baseHost && !finalHost.endsWith('.$baseHost'))) {
      throw MahomiSourceException(
        'schema_error',
        'Homepage redirected to unexpected host: ${home.url}',
      );
    }

    final normalizedHtml = html.replaceAll(r'\/', '/');
    final configRegex = _compileSpecRegex(spec.configPattern, 'config_pattern', sourceId);
    final buildRegex = _compileSpecRegex(spec.buildPattern, 'build_pattern', sourceId);
    final entryRegex = _compileSpecRegex(spec.entryModulePattern, 'entry_module_pattern', sourceId)!;
    final importRegex = _compileSpecRegex(spec.moduleImportPattern, 'module_import_pattern', sourceId)!;
    final config = configRegex != null
        ? (configRegex.firstMatch(normalizedHtml)?.group(1) ?? '')
        : '';
    final build = buildRegex != null
        ? (buildRegex.firstMatch(normalizedHtml)?.group(1) ?? '')
        : '';
    final entryModuleUrl = entryRegex.firstMatch(normalizedHtml)?.group(1);
    if (entryModuleUrl == null || entryModuleUrl.isEmpty) {
      throw MahomiSourceException(
        'schema_error',
        'Entry module asset URL not found in $sourceId homepage HTML',
      );
    }
    if (!isAllowedKeyAssetUrl(
      entryModuleUrl,
      baseOrigin,
      allowedSuffixes: spec.allowedAssetSuffixes,
      allowedHosts: spec.allowedHosts,
    )) {
      throw MahomiSourceException(
        'schema_error',
        'Disallowed entry module origin for $sourceId: $entryModuleUrl',
      );
    }

    final modules = <String, String>{};
    var totalBytes = 0;
    await _downloadModuleTree(
      entryModuleUrl,
      sourceId: sourceId,
      baseOrigin: baseOrigin,
      spec: spec,
      importRegex: importRegex,
      headers: headers,
      timeout: timeout,
      retries: retries,
      modules: modules,
      onBytes: (count) {
        totalBytes += count;
        if (totalBytes > spec.maxTotalModuleBytes) {
          throw MahomiSourceException(
            'response_too_large',
            '$sourceId module tree exceeded ${spec.maxTotalModuleBytes} bytes',
          );
        }
      },
      depth: 0,
    );

    final rawKeys = await _jsRunner.extract(
      spec: spec,
      origin: baseOrigin,
      config: config,
      build: build,
      entryModuleUrl: entryModuleUrl,
      modules: modules,
      timeout: timeout,
    );

    final prefix = (rawKeys['prefix'] ?? '').trim();
    final signHex = (rawKeys['sign_key_hex'] ?? '').trim().toLowerCase();
    final dataHex = (rawKeys['data_key_hex'] ?? '').trim().toLowerCase();
    if (prefix.isEmpty ||
        !_isHexOfLength(signHex, spec.signKey.hexLength) ||
        !_isHexOfLength(dataHex, spec.dataKey.hexLength)) {
      throw MahomiSourceException(
        'schema_error',
        'Could not extract valid $sourceId signing/decryption keys',
      );
    }

    final keyId = _sha256Short('$prefix:$signHex:$dataHex', 16);
    final configSha = config.isEmpty ? null : _sha256Short(config, 16);
    final keys = MangafireKeys(
      provider: sourceId,
      apiOrigin: baseOrigin,
      prefix: prefix,
      signKeyHex: signHex,
      dataKeyHex: dataHex,
      keyId: keyId,
      build: build,
      generatedAt: _isoNowUtc(_clock()),
      periodSeconds: spec.periodSeconds,
    );
    return SourceKeyRecord(
      sourceId: sourceId,
      keys: keys,
      originType: 'local',
      configSha256: configSha,
    );
  }

  static RegExp? _compileSpecRegex(
    String? pattern,
    String field,
    String sourceId,
  ) {
    if (pattern == null || pattern.isEmpty) return null;
    try {
      return RegExp(pattern);
    } on FormatException catch (e) {
      throw MahomiSourceException(
        'schema_error',
        'Invalid key_spec.$field regex for $sourceId: ${e.message}',
      );
    }
  }

  Future<void> _downloadModuleTree(
    String url, {
    required String sourceId,
    required String baseOrigin,
    required SourceKeySpec spec,
    required RegExp importRegex,
    required Map<String, String> headers,
    required Duration timeout,
    required int retries,
    required Map<String, String> modules,
    required void Function(int bytes) onBytes,
    required int depth,
  }) async {
    if (modules.containsKey(url) ||
        modules.length >= spec.maxModules ||
        depth > spec.maxDepth) {
      return;
    }
    if (!isAllowedKeyAssetUrl(
      url,
      baseOrigin,
      allowedSuffixes: spec.allowedAssetSuffixes,
      allowedHosts: spec.allowedHosts,
    )) {
      throw MahomiSourceException(
        'schema_error',
        'Blocked disallowed $sourceId asset URL: $url',
      );
    }
    final assetUri = Uri.parse(url);
    final res = await http.fetch(
      assetUri,
      method: 'GET',
      headers: {
        ...headers,
        'Accept': '*/*',
        'Referer': '$baseOrigin/',
      },
      timeoutMs: timeout.inMilliseconds,
      maxBytes: spec.maxModuleBytes,
      retries: retries,
      allowedHosts: {assetUri.host.toLowerCase()},
    );
    final text = res.text;
    final waf = detectWafBlock(
      status: res.status,
      headers: res.headers,
      text: text,
    );
    if (waf.waf) {
      throw MahomiSourceException(
        'waf_blocked',
        '$sourceId asset blocked by Cloudflare/WAF (${waf.reason ?? 'blocked'}).',
        httpStatus: res.status,
        wafBlocked: true,
      );
    }
    if (res.status != 200) {
      final blocked = res.status == 403 || res.status == 503;
      throw MahomiSourceException(
        blocked
            ? 'blocked'
            : res.status >= 500
                ? 'temporary_error'
                : 'http_error',
        'Asset download failed (${res.status}): $url',
        httpStatus: res.status,
      );
    }

    onBytes(res.body.length);
    modules[url] = text;

    final baseUri = Uri.parse(url);
    for (final match in importRegex.allMatches(text)) {
      final rel = match.group(1);
      if (rel == null || rel.isEmpty) continue;
      final childUrl = baseUri.resolve(rel).toString();
      await _downloadModuleTree(
        childUrl,
        sourceId: sourceId,
        baseOrigin: baseOrigin,
        spec: spec,
        importRegex: importRegex,
        headers: headers,
        timeout: timeout,
        retries: retries,
        modules: modules,
        onBytes: onBytes,
        depth: depth + 1,
      );
    }
  }
}

/// Key provider that blends persisted on-device generated keys with bundle
/// keys (picking whichever valid record is fresher) and automatically creates
/// fresh signing keys directly from the live source origin using its Mahomi
/// [SourceKeySpec] when missing or rotated.
class SelfHealingSourceKeyProvider implements MangafireKeyProvider {
  SelfHealingSourceKeyProvider({
    required this.sourceId,
    required this.originGetter,
    required this.specGetter,
    required this.headersGetter,
    required this.bundleLoader,
    required this.store,
    required this.extractor,
    this.onKeysUpdated,
  });

  final String sourceId;
  final String Function() originGetter;
  final SourceKeySpec? Function() specGetter;
  final Map<String, String> Function() headersGetter;
  final MahomiBundleLoader bundleLoader;
  final SourceKeyStore store;
  final SourceKeyExtractor extractor;
  final void Function(String sourceId, SourceKeyRecord record)? onKeysUpdated;

  SourceKeyRecord? _localRecord;
  bool _localLoaded = false;
  Future<MangafireKeys>? _inFlightRefresh;
  Future<SourceKeyRecord>? _inFlightLocalGenerate;

  SourceKeyRecord? _bundleRecord() {
    final raw = bundleLoader.activeBundle?.keysFor(sourceId);
    if (raw == null) return null;
    return SourceKeyRecord.fromJson(
      sourceId,
      raw,
      defaultOriginType: 'bundle',
    );
  }

  bool _matchesCurrentOrigin(SourceKeyRecord record) {
    final currentHost = _hostOf(originGetter());
    final keyHost = _hostOf(record.keys.apiOrigin);
    if (currentHost == null || keyHost == null) return true;
    return currentHost == keyHost;
  }

  SourceKeyRecord? _usableLocalRecord() {
    final local = _localRecord;
    if (local == null) return null;
    return _matchesCurrentOrigin(local) ? local : null;
  }

  static bool _isSameKeySet(SourceKeyRecord a, SourceKeyRecord b) {
    if (a.keys.prefix != b.keys.prefix) return false;
    if (a.keys.keyId.isNotEmpty && b.keys.keyId.isNotEmpty) {
      return a.keys.keyId == b.keys.keyId;
    }
    return a.keys.signKeyHex == b.keys.signKeyHex &&
        a.keys.dataKeyHex == b.keys.dataKeyHex;
  }

  /// Picks the fresher valid key set between on-device generated keys and
  /// bundle keys. Local keys win ties or when either timestamp is unavailable.
  static SourceKeyRecord? selectPreferredRecord(
    SourceKeyRecord? local,
    SourceKeyRecord? bundle,
  ) {
    if (local == null) return bundle;
    if (bundle == null) return local;
    final localTime = local.generatedAt;
    final bundleTime = bundle.generatedAt;
    if (localTime != null && bundleTime != null) {
      if (bundleTime.isAfter(localTime)) return bundle;
      return local;
    }
    if (localTime != null) return local;
    if (bundleTime != null) return bundle;
    return local;
  }

  Future<SourceKeyRecord?> loadLocalCached() async {
    if (_localLoaded) return _usableLocalRecord();
    _localLoaded = true;
    _localRecord = await store.read(sourceId);
    return _usableLocalRecord();
  }

  void clearMemoryCache() {
    _localRecord = null;
    _localLoaded = false;
  }

  SourceKeyStatus statusSnapshot({required bool requiresKeys}) {
    final local = _usableLocalRecord();
    final bundle = _bundleRecord();
    final active = selectPreferredRecord(local, bundle);
    return SourceKeyStatus(
      sourceId: sourceId,
      requiresKeys: requiresKeys,
      activeOriginType: active?.originType,
      keyId: active?.keys.keyId,
      build: active?.keys.build,
      prefix: active?.keys.prefix,
      generatedAt: active?.generatedAt,
      hasLocalKeys: local != null,
      hasBundleKeys: bundle != null,
    );
  }

  @override
  Future<MangafireKeys> ensure() async {
    await bundleLoader.loadCached();
    await loadLocalCached();
    final preferred =
        selectPreferredRecord(_usableLocalRecord(), _bundleRecord());
    if (preferred != null) return preferred.keys;
    return refresh();
  }

  @override
  Future<MangafireKeys> refresh() {
    final existing = _inFlightRefresh;
    if (existing != null) return existing;
    late final Future<MangafireKeys> future;
    future = _doRefresh().whenComplete(() {
      if (identical(_inFlightRefresh, future)) {
        _inFlightRefresh = null;
      }
    });
    _inFlightRefresh = future;
    return future;
  }

  Future<MangafireKeys> _doRefresh() async {
    await bundleLoader.loadCached();
    await loadLocalCached();
    final previous =
        selectPreferredRecord(_usableLocalRecord(), _bundleRecord());

    final spec = specGetter();
    SourceKeyRecord? extracted;
    Object? localError;
    if (extractor.isSupported &&
        spec != null &&
        spec.isSupportedStrategy &&
        originGetter().trim().isNotEmpty) {
      try {
        extracted = await generateLocalOnly();
        if (previous == null || !_isSameKeySet(previous, extracted)) {
          return extracted.keys;
        }
      } catch (e) {
        localError = e;
      }
    }

    // Fall back to refreshing the remote bundle if no key_spec is available,
    // local extraction failed, or it returned the same key set that was rejected.
    final bundleRes = await bundleLoader.refresh(force: true);
    final refreshedBundle = _bundleRecord();
    if (refreshedBundle != null &&
        (previous == null || !_isSameKeySet(previous, refreshedBundle))) {
      return refreshedBundle.keys;
    }

    if (extracted != null) {
      return extracted.keys;
    }

    if (localError is MahomiSourceException &&
        (localError.isWaf || localError.needsClient)) {
      throw localError;
    }
    if (localError is MahomiSourceException && extractor.isSupported) {
      throw localError;
    }
    if (bundleRes.error is MahomiSourceException) {
      throw bundleRes.error as MahomiSourceException;
    }
    if (localError != null) {
      throw MahomiSourceException(
        'schema_error',
        'Could not create $sourceId signing keys: $localError',
      );
    }
    throw MahomiSourceException(
      'network_error',
      'No valid $sourceId signing keys available (${bundleRes.error ?? 'missing'})',
    );
  }

  /// Generates fresh signing keys directly from the live source origin on-device
  /// and persists them atomically. Single-flight per source.
  Future<SourceKeyRecord> generateLocalOnly() {
    final existing = _inFlightLocalGenerate;
    if (existing != null) return existing;
    late final Future<SourceKeyRecord> future;
    future = _doGenerateLocalOnly().whenComplete(() {
      if (identical(_inFlightLocalGenerate, future)) {
        _inFlightLocalGenerate = null;
      }
    });
    _inFlightLocalGenerate = future;
    return future;
  }

  Future<SourceKeyRecord> _doGenerateLocalOnly() async {
    final origin = _normalizeOrigin(originGetter());
    if (origin.isEmpty) {
      throw StateError('No origin URL configured for source "$sourceId".');
    }
    final spec = specGetter();
    if (spec == null) {
      throw MahomiSourceException(
        'schema_error',
        'No key_spec configured for source "$sourceId" in Mahomi bundle.',
      );
    }
    final next = await extractor.extract(
      sourceId: sourceId,
      origin: origin,
      spec: spec,
      headers: headersGetter(),
    );
    _localLoaded = true;
    _localRecord = next;
    await store.write(next);
    onKeysUpdated?.call(sourceId, next);
    return next;
  }
}
