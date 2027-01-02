import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/data/services/source_key_service.dart';

const String _signA =
    '1111111111111111111111111111111111111111111111111111111111111111';
const String _dataA =
    '2222222222222222222222222222222222222222222222222222222222222222';
const String _signB =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _dataB =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

const SourceKeySpec _sampleSpec = SourceKeySpec(
  strategy: 'module_import_hook',
  entryPath: '/',
  allowedAssetSuffixes: ['.cdn.example'],
  configPattern: r'window\.__cfg\s*=\s*"([^"]+)"',
  buildPattern: r'window\.__ver\s*=\s*"([^"]+)"',
  entryModulePattern: r'''(https://[^"'\s<>]+/loader-[^"'\s<>]+\.js)''',
  moduleImportPattern: r'''(?:from\s*|import\s*)["'](\.\.?/[^"']+\.js)["']''',
  configGlobal: '__cfg',
  buildGlobal: '__ver',
  probePath: '/api/probe',
  probeQueryParam: 'sig',
  probePrefixPattern: r'^([^.]+)\.',
);

String _shortSha(String value) =>
    sha256.convert(utf8.encode(value)).toString().substring(0, 16);

TransportResponse _textResponse(
  Uri url,
  String body, {
  int status = 200,
  Map<String, String> headers = const {},
}) {
  return TransportResponse(
    status: status,
    url: url.toString(),
    headers: headers.map((k, v) => MapEntry(k.toLowerCase(), v)),
    body: Uint8List.fromList(utf8.encode(body)),
    elapsedMs: 5,
  );
}

class _FakeTransport implements HttpTransport {
  _FakeTransport(this.handler);

  final Future<TransportResponse> Function(String method, Uri url) handler;
  final List<Uri> requested = [];

  @override
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    requested.add(url);
    return handler(method, url);
  }
}

class _FakeJsRunner implements SourceJsKeyRunner {
  _FakeJsRunner({
    this.isSupported = true,
    this.handler,
  });

  @override
  final bool isSupported;
  final Future<Map<String, String>> Function({
    required SourceKeySpec spec,
    required String origin,
    required String config,
    required String build,
    required String entryModuleUrl,
    required Map<String, String> modules,
    required Duration timeout,
  })? handler;

  int calls = 0;
  SourceKeySpec? lastSpec;
  Map<String, String>? lastModules;
  String? lastConfig;
  String? lastBuild;
  String? lastEntryModuleUrl;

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
    calls++;
    lastSpec = spec;
    lastModules = Map<String, String>.from(modules);
    lastConfig = config;
    lastBuild = build;
    lastEntryModuleUrl = entryModuleUrl;
    if (handler != null) {
      return handler!(
        spec: spec,
        origin: origin,
        config: config,
        build: build,
        entryModuleUrl: entryModuleUrl,
        modules: modules,
        timeout: timeout,
      );
    }
    return {
      'prefix': 'hc2',
      'sign_key_hex': _signB,
      'data_key_hex': _dataB,
    };
  }
}

MahomiBundle _makeBundle({
  required String version,
  required int seq,
  required String updatedAt,
  String sourceId = 'acme',
  Map<String, dynamic>? sourceKeys,
}) {
  final unsigned = <String, dynamic>{
    'schema_version': '1.0',
    'bundle_version': version,
    'bundle_seq': seq,
    'min_app_version': '0.1.0',
    'updated_at': updatedAt,
    'cycle_id': version,
    'cache_epoch': seq,
    'kill_switches': {
      'mahomi_enabled': true,
      'live_fetch_enabled': true,
      'banners_enabled': true,
      'disabled_sources': <String>[],
      'disabled_capabilities': <String, dynamic>{},
      'disabled_banners': <String>[],
    },
    'domain_overrides': <String, dynamic>{},
    'fallback_mirrors': <String>[],
    'configs': {
      'app_rules': {
        'schema_version': '1.0',
        'sync': {'background_sync_interval_seconds': 900},
      },
      'sources': {'schema_version': '1.0', 'sources': <dynamic>[]},
      'scoring': {'schema_version': '1.0'},
      'pipeline': {'schema_version': '1.0'},
    },
    'keys': {
      sourceId: ?sourceKeys,
    },
    'status': {
      'sources': {
        sourceId: {'enabled': true, 'status': 'ok'},
      },
      'waf_blocks': <String, dynamic>{},
      'keys': <String, dynamic>{},
      'webview_fallbacks': <dynamic>[],
    },
    'scores': {
      'by_source': {
        sourceId: {'overall': 99.0, 'search': 99.0},
      },
      'by_data_type': {
        'search': [
          {'rank': 1, 'raw_rank': 1, 'source': sourceId, 'score': 99.0},
        ],
        'metadata': <dynamic>[],
        'chapters': <dynamic>[],
        'pages': <dynamic>[],
      },
      'best_source': {'search': sourceId},
      'hysteresis': <String, dynamic>{},
    },
    'banners': <dynamic>[],
    'aggregates': {'index': <dynamic>[], 'titles': <String, dynamic>{}},
    'snapshots': <String, dynamic>{},
  };
  final raw = <String, dynamic>{
    ...unsigned,
    'sha256': computeBundleSha256(unsigned),
  };
  return validateBundleJson(raw, appVersion: '0.3.3-alpha').bundle!;
}

class _StubBundleLoader extends MahomiBundleLoader {
  _StubBundleLoader({
    this.initialBundle,
    this.refreshBundleResult,
  }) : super(driveFileIdOrUrl: null, appVersion: '0.3.3-alpha');

  MahomiBundle? initialBundle;
  MahomiBundle? refreshBundleResult;
  int refreshCalls = 0;

  @override
  MahomiBundle? get activeBundle => initialBundle;

  @override
  Future<MahomiBundle?> loadCached() async => initialBundle;

  @override
  Future<BundleRefreshResult> refresh({
    bool force = false,
    bool respectInterval = false,
  }) async {
    refreshCalls++;
    if (refreshBundleResult != null) {
      initialBundle = refreshBundleResult;
      return BundleRefreshResult(
        ok: true,
        updated: true,
        skippedUnchanged: false,
        usedFallbackCache: false,
        bundle: initialBundle,
        checkedAt: DateTime.utc(2026, 12, 25, 12, 0),
      );
    }
    return BundleRefreshResult(
      ok: false,
      updated: false,
      skippedUnchanged: false,
      usedFallbackCache: initialBundle != null,
      bundle: initialBundle,
      error: const MahomiSourceException('network_error', 'offline'),
      checkedAt: DateTime.utc(2026, 12, 25, 12, 0),
    );
  }
}

void main() {
  group('SourceKeySpec', () {
    test('parses declarative key_spec from Mahomi source config', () {
      final spec = SourceKeySpec.fromSourceConfig({
        'id': 'acme',
        'allowed_hosts': ['acme.example', 'assets.acme.example'],
        'key_spec': {
          'strategy': 'module_import_hook',
          'entry_path': '/home',
          'allowed_asset_suffixes': ['cdn.example'],
          'config_pattern': r'window\.__cfg\s*=\s*"([^"]+)"',
          'build_pattern': r'window\.__ver\s*=\s*"([^"]+)"',
          'entry_module_pattern': r'(https://[^"\s]+/loader\.js)',
          'config_global': '__cfg',
          'build_global': '__ver',
          'probe_path': 'api/check',
          'probe_query_param': 'tok',
          'probe_prefix_pattern': r'^([a-z0-9]+)-',
          'sign_key': {'algorithm': 'hmac', 'usage': 'SIGN', 'hex_length': 64},
          'data_key': {'algorithm': 'aes-gcm', 'usage': 'DECRYPT', 'hex_length': 64},
          'period_seconds': 300,
        },
      });

      expect(spec, isNotNull);
      expect(spec!.entryPath, '/home');
      expect(spec.probePath, '/api/check');
      expect(spec.allowedAssetSuffixes, ['.cdn.example']);
      expect(spec.allowedHosts, ['acme.example', 'assets.acme.example']);
      expect(spec.signKey.algorithm, 'HMAC');
      expect(spec.signKey.usage, 'sign');
      expect(spec.periodSeconds, 300);
      final harness = spec.toHarnessJson();
      expect(harness['probe_path'], '/api/check');
      expect(harness['probe_query_param'], 'tok');
      expect(harness['config_global'], '__cfg');
    });

    test('returns null when required key_spec fields are missing', () {
      expect(SourceKeySpec.fromSourceConfig({'id': 'plain'}), isNull);
      expect(
        SourceKeySpec.fromSourceConfig({
          'id': 'incomplete',
          'key_spec': {'strategy': 'module_import_hook'},
        }),
        isNull,
      );
    });
  });

  group('isAllowedKeyAssetUrl', () {
    const base = 'https://acme.example';

    test('allows origin, origin subdomains, allowed suffixes, and allowed hosts', () {
      expect(
        isAllowedKeyAssetUrl(
          'https://static.cdn.example/build/assets/loader-abc.js',
          base,
          allowedSuffixes: ['.cdn.example'],
        ),
        isTrue,
      );
      expect(
        isAllowedKeyAssetUrl('https://acme.example/assets/loader.js', base),
        isTrue,
      );
      expect(
        isAllowedKeyAssetUrl('https://sub.acme.example/assets/loader.js', base),
        isTrue,
      );
      expect(
        isAllowedKeyAssetUrl(
          'https://mirror.other.example/assets/loader.js',
          base,
          allowedHosts: ['other.example'],
        ),
        isTrue,
      );
    });

    test('rejects unrelated hosts, bare suffix root, HTTP, and invalid URLs', () {
      expect(
        isAllowedKeyAssetUrl(
          'https://evil.example.com/loader.js',
          base,
          allowedSuffixes: ['.cdn.example'],
        ),
        isFalse,
      );
      expect(
        isAllowedKeyAssetUrl(
          'http://static.cdn.example/loader.js',
          base,
          allowedSuffixes: ['.cdn.example'],
        ),
        isFalse,
      );
      expect(
        isAllowedKeyAssetUrl(
          'https://notcdn.example/loader.js',
          base,
          allowedSuffixes: ['.cdn.example'],
        ),
        isFalse,
      );
      expect(
        isAllowedKeyAssetUrl(
          'https://cdn.example/loader.js',
          base,
          allowedSuffixes: ['.cdn.example'],
        ),
        isFalse,
      );
      expect(isAllowedKeyAssetUrl('not a url', base), isFalse);
    });
  });

  group('SourceKeyExtractor', () {
    test('downloads module tree from declarative spec and computes key_id', () async {
      const entryUrl = 'https://s.cdn.example/build/assets/loader-abc.js';
      const runtimeUrl = 'https://s.cdn.example/build/assets/runtime-xyz.js';
      final transport = _FakeTransport((method, url) async {
        if (url.toString() == 'https://acme.example/') {
          return _textResponse(
            url,
            r'''
            <html><head>
            <script>window.__cfg = "cfg-token-123";</script>
            <script>window.__ver = "build-999";</script>
            <link rel="modulepreload" href="https:\/\/s.cdn.example\/build\/assets\/loader-abc.js" />
            </head></html>
            ''',
          );
        }
        if (url.toString() == entryUrl) {
          return _textResponse(
            url,
            'import{r}from"./runtime-xyz.js";export function sign(a,b){return b(a);}',
          );
        }
        if (url.toString() == runtimeUrl) {
          return _textResponse(url, 'export const r = 1;');
        }
        return _textResponse(url, 'not found', status: 404);
      });
      final runner = _FakeJsRunner();
      final extractor = SourceKeyExtractor(
        http: HttpPolicy(transport: transport),
        jsRunner: runner,
        clock: () => DateTime.utc(2026, 12, 25, 12, 30, 45),
      );

      final record = await extractor.extract(
        sourceId: 'acme',
        origin: 'https://acme.example',
        spec: _sampleSpec,
      );

      expect(runner.calls, 1);
      expect(runner.lastSpec?.probePath, '/api/probe');
      expect(runner.lastConfig, 'cfg-token-123');
      expect(runner.lastBuild, 'build-999');
      expect(runner.lastEntryModuleUrl, entryUrl);
      expect(runner.lastModules?.keys, containsAll([entryUrl, runtimeUrl]));
      expect(record.sourceId, 'acme');
      expect(record.originType, 'local');
      expect(record.keys.prefix, 'hc2');
      expect(record.keys.signKeyHex, _signB);
      expect(record.keys.dataKeyHex, _dataB);
      expect(record.keys.keyId, _shortSha('hc2:$_signB:$_dataB'));
      expect(record.configSha256, _shortSha('cfg-token-123'));
      expect(record.keys.generatedAt, '2026-12-25T12:30:45Z');
    });

    test('surfaces waf_blocked when homepage returns Cloudflare challenge', () async {
      final transport = _FakeTransport((method, url) async {
        return _textResponse(
          url,
          '<html><title>Just a moment...</title></html>',
          status: 403,
          headers: {'cf-mitigated': 'challenge'},
        );
      });
      final extractor = SourceKeyExtractor(
        http: HttpPolicy(transport: transport),
        jsRunner: _FakeJsRunner(),
      );

      await expectLater(
        extractor.extract(
          sourceId: 'acme',
          origin: 'https://acme.example',
          spec: _sampleSpec,
        ),
        throwsA(
          isA<MahomiSourceException>().having((e) => e.isWaf, 'isWaf', isTrue),
        ),
      );
    });

    test('rejects disallowed entry module CDN hosts', () async {
      final transport = _FakeTransport((method, url) async {
        return _textResponse(
          url,
          '<link href="https://evil.example.com/assets/loader-1.js" />',
        );
      });
      final extractor = SourceKeyExtractor(
        http: HttpPolicy(transport: transport),
        jsRunner: _FakeJsRunner(),
      );

      await expectLater(
        extractor.extract(
          sourceId: 'acme',
          origin: 'https://acme.example',
          spec: _sampleSpec,
        ),
        throwsA(
          isA<MahomiSourceException>()
              .having((e) => e.kind, 'kind', 'schema_error'),
        ),
      );
    });
  });

  group('FileSourceKeyStore', () {
    test('writes atomically, falls back to .bak, and clears all', () async {
      final tempDir = await Directory.systemTemp.createTemp('mangrin_keys_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final store = FileSourceKeyStore(directoryProvider: () async => tempDir);
      final recA = SourceKeyRecord(
        sourceId: 'acme',
        originType: 'local',
        keys: MangafireKeys(
          provider: 'acme',
          prefix: 'old',
          signKeyHex: _signA,
          dataKeyHex: _dataA,
          keyId: _shortSha('old:$_signA:$_dataA'),
          generatedAt: '2026-12-25T10:00:00Z',
        ),
      );
      final recB = SourceKeyRecord(
        sourceId: 'acme',
        originType: 'local',
        keys: MangafireKeys(
          provider: 'acme',
          prefix: 'new',
          signKeyHex: _signB,
          dataKeyHex: _dataB,
          keyId: _shortSha('new:$_signB:$_dataB'),
          generatedAt: '2026-12-25T12:00:00Z',
        ),
      );

      await store.write(recA);
      await store.write(recB);
      expect((await store.read('acme'))?.keys.prefix, 'new');

      // Corrupt primary file -> should recover recA from .bak.
      final active = File('${tempDir.path}/mahomi/source_keys/acme.json');
      await active.writeAsString('{corrupt');
      expect((await store.read('acme'))?.keys.prefix, 'old');

      await store.clearAll();
      expect(await store.read('acme'), isNull);
    });
  });

  group('SelfHealingSourceKeyProvider', () {
    test('prefers newer record between local and bundle keys', () {
      final olderBundle = SourceKeyRecord(
        sourceId: 'acme',
        originType: 'bundle',
        keys: const MangafireKeys(
          provider: 'acme',
          prefix: '32o',
          signKeyHex: _signA,
          dataKeyHex: _dataA,
          keyId: 'old',
          generatedAt: '2026-12-24T09:00:00Z',
        ),
      );
      final newerLocal = SourceKeyRecord(
        sourceId: 'acme',
        originType: 'local',
        keys: const MangafireKeys(
          provider: 'acme',
          prefix: 'hc2',
          signKeyHex: _signB,
          dataKeyHex: _dataB,
          keyId: 'new',
          generatedAt: '2026-12-25T09:00:00Z',
        ),
      );
      final newerBundle = SourceKeyRecord(
        sourceId: 'acme',
        originType: 'bundle',
        keys: const MangafireKeys(
          provider: 'acme',
          prefix: 'z9x',
          signKeyHex: _signA,
          dataKeyHex: _dataA,
          keyId: 'newest',
          generatedAt: '2026-12-26T09:00:00Z',
        ),
      );

      expect(
        SelfHealingSourceKeyProvider.selectPreferredRecord(
          newerLocal,
          olderBundle,
        )?.keys.prefix,
        'hc2',
      );
      expect(
        SelfHealingSourceKeyProvider.selectPreferredRecord(
          newerLocal,
          newerBundle,
        )?.keys.prefix,
        'z9x',
      );
      expect(
        SelfHealingSourceKeyProvider.selectPreferredRecord(null, olderBundle)
            ?.keys
            .prefix,
        '32o',
      );
    });

    test('self-heals key_retired without remote bundle refresh using spec', () async {
      const entryUrl = 'https://s.cdn.example/assets/loader-v2.js';
      final apiCalls = <String>[];
      final transport = _FakeTransport((method, url) async {
        final s = url.toString();
        if (s == 'https://acme.example/') {
          return _textResponse(
            url,
            '<script>window.__cfg = "cfg";window.__ver = "bld2";</script>'
            '<script src="$entryUrl"></script>',
          );
        }
        if (s == entryUrl) {
          return _textResponse(url, 'export function sign(a,b){return b(a);}');
        }
        if (url.path == '/api/v2/titles') {
          final vrf = url.queryParameters['vrf'] ?? '';
          apiCalls.add(vrf);
          if (vrf.startsWith('32o.')) {
            return _textResponse(
              url,
              jsonEncode({'code': 'key_retired', 'message': 'old key'}),
              status: 403,
            );
          }
          if (vrf.startsWith('hc2.')) {
            return _textResponse(
              url,
              jsonEncode({
                'data': [
                  {'id': 'l33', 'title': 'Naruto'},
                ],
                'meta': {'page': 1, 'limit': 30, 'total': 1, 'last_page': 1},
              }),
            );
          }
        }
        return _textResponse(url, 'not found', status: 404);
      });

      final bundleLoader = _StubBundleLoader(
        initialBundle: _makeBundle(
          version: '2026.12.24',
          seq: 1,
          updatedAt: '2026-12-24T09:25:51Z',
          sourceKeys: {
            'provider': 'acme',
            'api_origin': 'https://acme.example',
            'generated_at': '2026-12-24T09:25:51Z',
            'build': 'oldbuild',
            'prefix': '32o',
            'sign_key_hex': _signA,
            'data_key_hex': _dataA,
            'key_id': _shortSha('32o:$_signA:$_dataA'),
          },
        ),
      );
      final store = MemorySourceKeyStore();
      final runner = _FakeJsRunner();
      final http = HttpPolicy(transport: transport);
      var updatedCount = 0;

      final provider = SelfHealingSourceKeyProvider(
        sourceId: 'acme',
        originGetter: () => 'https://acme.example',
        specGetter: () => _sampleSpec,
        headersGetter: () => const {'User-Agent': 'test-agent'},
        bundleLoader: bundleLoader,
        store: store,
        extractor: SourceKeyExtractor(
          http: http,
          jsRunner: runner,
          clock: () => DateTime.utc(2026, 12, 25, 12, 0),
        ),
        onKeysUpdated: (_, _) => updatedCount++,
      );

      final client = MangafireClient(
        origin: 'https://acme.example',
        http: http,
        keyProvider: provider,
      );

      final result = await client.search(keyword: 'naruto');
      expect(result.items, hasLength(1));
      expect(result.items.first['id'], 'l33');
      expect(apiCalls.length, 2);
      expect(apiCalls.first.startsWith('32o.'), isTrue);
      expect(apiCalls.last.startsWith('hc2.'), isTrue);
      expect(runner.calls, 1);
      expect(bundleLoader.refreshCalls, 0);
      expect(updatedCount, 1);
      expect((await store.read('acme'))?.keys.prefix, 'hc2');
    });

    test('falls back to bundle refresh when key_spec is missing', () async {
      final bundleLoader = _StubBundleLoader(
        initialBundle: _makeBundle(
          version: '2026.12.24',
          seq: 1,
          updatedAt: '2026-12-24T09:00:00Z',
          sourceKeys: {
            'provider': 'acme',
            'api_origin': 'https://acme.example',
            'generated_at': '2026-12-24T09:00:00Z',
            'prefix': '32o',
            'sign_key_hex': _signA,
            'data_key_hex': _dataA,
            'key_id': _shortSha('32o:$_signA:$_dataA'),
          },
        ),
        refreshBundleResult: _makeBundle(
          version: '2026.12.25',
          seq: 2,
          updatedAt: '2026-12-25T10:00:00Z',
          sourceKeys: {
            'provider': 'acme',
            'api_origin': 'https://acme.example',
            'generated_at': '2026-12-25T10:00:00Z',
            'prefix': 'z9x',
            'sign_key_hex': _signB,
            'data_key_hex': _dataB,
            'key_id': _shortSha('z9x:$_signB:$_dataB'),
          },
        ),
      );
      final provider = SelfHealingSourceKeyProvider(
        sourceId: 'acme',
        originGetter: () => 'https://acme.example',
        specGetter: () => null,
        headersGetter: () => const {},
        bundleLoader: bundleLoader,
        store: MemorySourceKeyStore(),
        extractor: SourceKeyExtractor(
          http: HttpPolicy(
            transport: _FakeTransport((_, url) async => _textResponse(url, '')),
          ),
          jsRunner: _FakeJsRunner(isSupported: true),
        ),
      );

      final refreshed = await provider.refresh();
      expect(refreshed.prefix, 'z9x');
      expect(bundleLoader.refreshCalls, 1);
    });

    test('deduplicates concurrent refresh calls (single-flight)', () async {
      const entryUrl = 'https://s.cdn.example/assets/loader-sf.js';
      final transport = _FakeTransport((method, url) async {
        if (url.toString() == 'https://acme.example/') {
          return _textResponse(url, '<script src="$entryUrl"></script>');
        }
        if (url.toString() == entryUrl) {
          return _textResponse(url, 'export function s(a,b){return b(a);}');
        }
        return _textResponse(url, 'nope', status: 404);
      });
      final runner = _FakeJsRunner(
        handler: ({
          required spec,
          required origin,
          required config,
          required build,
          required entryModuleUrl,
          required modules,
          required timeout,
        }) async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return {'prefix': 'sf1', 'sign_key_hex': _signB, 'data_key_hex': _dataB};
        },
      );
      final provider = SelfHealingSourceKeyProvider(
        sourceId: 'acme',
        originGetter: () => 'https://acme.example',
        specGetter: () => _sampleSpec,
        headersGetter: () => const {},
        bundleLoader: _StubBundleLoader(),
        store: MemorySourceKeyStore(),
        extractor: SourceKeyExtractor(
          http: HttpPolicy(transport: transport),
          jsRunner: runner,
        ),
      );

      final results = await Future.wait([
        provider.refresh(),
        provider.refresh(),
        provider.refresh(),
      ]);
      expect(runner.calls, 1);
      for (final k in results) {
        expect(k.prefix, 'sf1');
      }
    });

    test('ignores stored local keys created for a different origin host', () async {
      final store = MemorySourceKeyStore();
      await store.write(
        SourceKeyRecord(
          sourceId: 'acme',
          originType: 'local',
          keys: const MangafireKeys(
            provider: 'acme',
            apiOrigin: 'https://old.acme.example',
            prefix: 'old',
            signKeyHex: _signA,
            dataKeyHex: _dataA,
            keyId: 'oldkey',
            generatedAt: '2026-12-26T00:00:00Z',
          ),
        ),
      );
      final bundleLoader = _StubBundleLoader(
        initialBundle: _makeBundle(
          version: '2026.12.25',
          seq: 1,
          updatedAt: '2026-12-25T00:00:00Z',
          sourceKeys: {
            'provider': 'acme',
            'api_origin': 'https://acme.example',
            'generated_at': '2026-12-25T00:00:00Z',
            'prefix': 'cur',
            'sign_key_hex': _signB,
            'data_key_hex': _dataB,
            'key_id': _shortSha('cur:$_signB:$_dataB'),
          },
        ),
      );
      final provider = SelfHealingSourceKeyProvider(
        sourceId: 'acme',
        originGetter: () => 'https://acme.example',
        specGetter: () => _sampleSpec,
        headersGetter: () => const {},
        bundleLoader: bundleLoader,
        store: store,
        extractor: SourceKeyExtractor(
          http: HttpPolicy(
            transport: _FakeTransport((_, url) async => _textResponse(url, '')),
          ),
          jsRunner: _FakeJsRunner(isSupported: false),
        ),
      );

      final keys = await provider.ensure();
      expect(keys.prefix, 'cur');
    });
  });
}
