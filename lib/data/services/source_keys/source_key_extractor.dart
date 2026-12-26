part of '../source_key_service.dart';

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

