import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/data/services/mahomi_bundle_store.dart';
import 'package:mangrin/data/services/mahomi_service.dart';

Map<String, dynamic> _makeBundle({
  String version = '20261221T140000Z-e1',
  int seq = 1,
  String minAppVersion = '0.1.3-alpha',
  bool mahomiEnabled = true,
  bool bannersEnabled = true,
  List<String> disabledSources = const [],
  Map<String, List<String>> disabledCapabilities = const {},
  List<String> disabledBanners = const [],
  String? reason,
  Map<String, dynamic> domainOverrides = const {},
  List<String> fallbackMirrors = const [],
  List<Map<String, dynamic>> banners = const [],
  String prefix = '3kz',
  String keyId = '38fefb684c2a01fb',
}) {
  final unsigned = <String, dynamic>{
    'schema_version': '1.0',
    'bundle_version': version,
    'bundle_seq': seq,
    'min_app_version': minAppVersion,
    'updated_at': '2026-12-21T14:00:00Z',
    'cycle_id': '20261221T140000Z',
    'cache_epoch': seq,
    'kill_switches': {
      'mahomi_enabled': mahomiEnabled,
      'live_fetch_enabled': true,
      'banners_enabled': bannersEnabled,
      'disabled_sources': disabledSources,
      'disabled_capabilities': disabledCapabilities,
      'disabled_banners': disabledBanners,
      'reason': reason,
    },
    'domain_overrides': domainOverrides,
    'fallback_mirrors': fallbackMirrors,
    'configs': {
      'app_rules': {
        'schema_version': '1.0',
        'sync': {'background_sync_interval_seconds': 900},
      },
      'sources': {'schema_version': '1.0', 'sources': []},
      'scoring': {'schema_version': '1.0'},
      'pipeline': {'schema_version': '1.0'},
    },
    'keys': {
      'mangafire': {
        'schema_version': '1.0',
        'provider': 'mangafire',
        'api_origin': 'https://mangafire.to',
        'generated_at': '2026-12-21T08:44:20Z',
        'build': 'a41e8de08a6a3e59891ed462bf05aa2a',
        'prefix': prefix,
        'sign_key_hex':
            '76fee65af04911d79730a93585b31cc4efd99da4c9b733eedb877e9af6b1cd40',
        'data_key_hex':
            '80cad9780763df4f94142f95a3e38fc54da265319c7c07e0bef593a553625e75',
        'key_id': keyId,
        'period_seconds': 600,
      },
    },
    'status': {
      'sources': {
        'mangafire': {'enabled': true, 'status': 'ok'},
      },
      'waf_blocks': {},
      'keys': {},
      'webview_fallbacks': [],
    },
    'scores': {
      'by_source': {
        'mangafire': {'overall': 99.46, 'search': 99.46},
      },
      'by_data_type': {
        'search': [
          {'rank': 1, 'raw_rank': 1, 'source': 'mangafire', 'score': 99.46},
        ],
        'metadata': [],
        'chapters': [],
        'pages': [],
      },
      'best_source': {'search': 'mangafire'},
      'hysteresis': {},
    },
    'banners': banners,
    'aggregates': {'index': [], 'titles': {}},
    'snapshots': {},
  };
  return {
    ...unsigned,
    'sha256': computeBundleSha256(unsigned),
  };
}

class _MockBundleFetcher implements BundleHttpFetcher {
  _MockBundleFetcher(this.handler);

  final Future<BundleHttpResponse> Function(Uri url) handler;
  final List<Uri> requestedUrls = [];

  @override
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 20),
    int maxBytes = 8 * 1024 * 1024,
  }) {
    requestedUrls.add(url);
    return handler(url);
  }
}

BundleHttpResponse _resp(
  int status,
  String body, {
  Map<String, String> headers = const {'content-type': 'application/json'},
}) =>
    BundleHttpResponse(
      status: status,
      headers: headers,
      body: Uint8List.fromList(utf8.encode(body)),
    );

void main() {
  test('cross-language SHA-256 validates real Mahomi exported data/bundle.json',
      () async {
    final file = File('../Mahomi/data/bundle.json');
    expect(file.existsSync(), isTrue, reason: 'Run npm run bundle in Mahomi');
    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final res = validateBundleJson(decoded, appVersion: AppConstants.appVersion);
    expect(res.ok, isTrue, reason: res.errors.join('; '));
    expect(res.bundle!.keysFor('mangafire'), isNotNull);
    expect(res.bundle!.bestSourceFor('search'), 'mangafire');
  });

  test('buildGoogleDriveDownloadUrl handles share links, FILE_ID, resourcekey',
      () {
    final fromId = buildGoogleDriveDownloadUrl('1AbCdEfGhIjKlMnOpQrStUv');
    expect(
      fromId.toString(),
      'https://drive.google.com/uc?export=download&id=1AbCdEfGhIjKlMnOpQrStUv',
    );

    final fromShare = buildGoogleDriveDownloadUrl(
      'https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUv/view?usp=sharing&resourcekey=0-XYZ',
    );
    expect(
      fromShare.toString(),
      'https://drive.google.com/uc?export=download&id=1AbCdEfGhIjKlMnOpQrStUv&resourcekey=0-XYZ',
    );

    final fromBad = buildGoogleDriveDownloadUrl('https://evil.example.com/x');
    expect(fromBad, isNull);
  });

  test('follows Google Drive redirect chain and updates cache on valid bundle',
      () async {
    final cache = MemoryBundleCacheStore();
    var updates = 0;
    final bundleV1 = _makeBundle(version: 'v1', seq: 1);
    final fetcher = _MockBundleFetcher((url) async {
      if (url.host == 'drive.google.com') {
        return _resp(
          303,
          '',
          headers: {
            'location':
                'https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUv&export=download',
          },
        );
      }
      if (url.host == 'drive.usercontent.google.com') {
        return _resp(200, jsonEncode(bundleV1));
      }
      return _resp(404, '');
    });

    final loader = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      appVersion: '0.1.3-alpha',
      cache: cache,
      fetcher: fetcher,
      sleep: (_) async {},
      onBundleUpdated: (_) => updates++,
    );

    final res = await loader.refresh(force: true);
    expect(res.ok, isTrue);
    expect(res.updated, isTrue);
    expect(res.skippedUnchanged, isFalse);
    expect(loader.activeVersion, 'v1');
    expect(updates, 1);
    expect(cache.active, isNotNull);

    // Unchanged version skips redundant rewrite and listener callback.
    final sameRes = await loader.refresh(force: true);
    expect(sameRes.ok, isTrue);
    expect(sameRes.updated, isFalse);
    expect(sameRes.skippedUnchanged, isTrue);
    expect(updates, 1);
  });

  test('same bundle_version with refreshed keys still applies immediately',
      () async {
    final cache = MemoryBundleCacheStore();
    var updates = 0;
    var current = _makeBundle(
      version: '20261222T000000Z-e1',
      seq: 7,
      keyId: 'oldkeys000000001',
    );
    final fetcher = _MockBundleFetcher((_) async => _resp(200, jsonEncode(current)));
    final loader = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      appVersion: '0.2.3-alpha',
      cache: cache,
      fetcher: fetcher,
      sleep: (_) async {},
      onBundleUpdated: (_) => updates++,
    );

    final first = await loader.refresh(force: true);
    expect(first.updated, isTrue);
    expect(updates, 1);

    // Rebuilt bundle keeps the cycle-derived bundle_version but rotates keys.
    current = _makeBundle(
      version: '20261222T000000Z-e1',
      seq: 7,
      keyId: 'newkeys000000002',
    );
    final second = await loader.refresh(force: true);
    expect(second.ok, isTrue);
    expect(second.updated, isTrue);
    expect(second.skippedUnchanged, isFalse);
    expect(updates, 2);
    expect(
      loader.activeBundle!.keysFor('mangafire')!['key_id'],
      'newkeys000000002',
    );

    // Identical content still skips redundant work.
    final third = await loader.refresh(force: true);
    expect(third.updated, isFalse);
    expect(third.skippedUnchanged, isTrue);
    expect(updates, 2);
  });

  test('rejects HTML sign-in, warning, quota, and malformed JSON responses',
      () async {
    final cache = MemoryBundleCacheStore();
    final initial = _makeBundle(version: 'good-v1', seq: 1);
    await cache.writeAtomic(jsonEncode(initial));

    final badPayloads = <BundleHttpResponse>[
      _resp(200, '{truncated-json'),
      _resp(
        200,
        '<!doctype html><html><title>Sign in</title>accounts.google.com</html>',
        headers: {'content-type': 'text/html'},
      ),
      _resp(
        200,
        '<html>Google Drive - Virus scan warning</html>',
        headers: {'content-type': 'text/html'},
      ),
      _resp(
        403,
        '{"error":{"errors":[{"reason":"downloadQuotaExceeded"}]}}',
      ),
      _resp(
        302,
        '',
        headers: {'location': 'https://accounts.google.com/ServiceLogin'},
      ),
      _resp(
        302,
        '',
        headers: {'location': 'https://attacker.example.com/bundle.json'},
      ),
    ];

    for (final bad in badPayloads) {
      final loader = MahomiBundleLoader(
        driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
        appVersion: '0.1.3-alpha',
        cache: cache,
        fetcher: _MockBundleFetcher((_) async => bad),
        sleep: (_) async {},
        maxRetries: 0,
      );
      final res = await loader.refresh(force: true);
      expect(res.ok, isFalse);
      expect(res.usedFallbackCache, isTrue);
      expect(loader.activeVersion, 'good-v1');
    }
  });

  test('rejects checksum mismatch and min_app_version mismatch cleanly',
      () async {
    final cache = MemoryBundleCacheStore();
    final initial = _makeBundle(version: 'good-v1', seq: 1);
    await cache.writeAtomic(jsonEncode(initial));

    final tampered = _makeBundle(version: 'bad-hash', seq: 2);
    tampered['kill_switches'] = {
      ...tampered['kill_switches'] as Map<String, dynamic>,
      'mahomi_enabled': false,
    };

    final loaderTampered = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      appVersion: '0.1.3-alpha',
      cache: cache,
      fetcher: _MockBundleFetcher(
        (_) async => _resp(200, jsonEncode(tampered)),
      ),
      sleep: (_) async {},
    );
    final resHash = await loaderTampered.refresh(force: true);
    expect(resHash.ok, isFalse);
    expect(resHash.usedFallbackCache, isTrue);
    expect(loaderTampered.activeVersion, 'good-v1');

    final tooNew = _makeBundle(version: 'v-future', seq: 3, minAppVersion: '0.2.0');
    final loaderNew = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      appVersion: '0.1.3-alpha',
      cache: cache,
      fetcher: _MockBundleFetcher(
        (_) async => _resp(200, jsonEncode(tooNew)),
      ),
      sleep: (_) async {},
    );
    final resVer = await loaderNew.refresh(force: true);
    expect(resVer.ok, isFalse);
    expect(resVer.usedFallbackCache, isTrue);
    expect(loaderNew.activeVersion, 'good-v1');
  });

  test('falls back to mirror on 429/quota and works offline from .bak cache',
      () async {
    final cache = MemoryBundleCacheStore();
    final mirrorBundle = _makeBundle(version: 'mirror-v2', seq: 2);

    final loader = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      fallbackMirrors: const ['https://mirror.example.org/bundle.json'],
      appVersion: '0.1.3-alpha',
      cache: cache,
      fetcher: _MockBundleFetcher((url) async {
        if (url.host == 'drive.google.com') {
          return _resp(
            429,
            'rate limit',
            headers: {'retry-after': '1'},
          );
        }
        return _resp(200, jsonEncode(mirrorBundle));
      }),
      sleep: (_) async {},
      maxRetries: 1,
    );

    final res = await loader.refresh(force: true);
    expect(res.ok, isTrue);
    expect(res.usedMirror, isTrue);
    expect(loader.activeVersion, 'mirror-v2');

    // Disk store backup recovery when primary file is corrupted.
    final tmpDir = await Directory.systemTemp.createTemp('mangrin-bundle-');
    addTearDown(() => tmpDir.delete(recursive: true));
    final fileStore = FileMahomiBundleStore(directoryProvider: () async => tmpDir);
    await fileStore.writeAtomic(jsonEncode(_makeBundle(version: 'bak-v1', seq: 1)));
    await fileStore.writeAtomic(jsonEncode(_makeBundle(version: 'active-v2', seq: 2)));
    await File('${tmpDir.path}/mahomi/bundle.json').writeAsString('{corrupt');

    final offlineLoader = MahomiBundleLoader(
      driveFileIdOrUrl: null,
      appVersion: '0.1.3-alpha',
      cache: fileStore,
      fetcher: _MockBundleFetcher((_) async => throw const SocketException('offline')),
    );
    final cached = await offlineLoader.loadCached();
    expect(cached, isNotNull);
    expect(cached!.bundleVersion, 'bak-v1');
  });

  test('MahomiService applies kill-switches, banners, and domain overrides',
      () async {
    final cache = MemoryBundleCacheStore();
    final bundle = _makeBundle(
      version: 'ks-v1',
      seq: 1,
      disabledSources: ['mangafire'],
      disabledBanners: ['b-hidden'],
      reason: 'Scheduled fix',
      domainOverrides: {
        'mangafire': {
          'origin': 'https://alt.mangafire.to',
          'api_origin': 'https://alt.mangafire.to',
          'referer': 'https://alt.mangafire.to/',
        },
      },
      banners: [
        {'id': 'b-shown', 'title': 'Shown', 'image_url': 'https://example.org/a.png'},
        {'id': 'b-hidden', 'title': 'Hidden', 'image_url': 'https://example.org/b.png'},
      ],
    );
    await cache.writeAtomic(jsonEncode(bundle));

    final service = MahomiService(bundleCache: cache);
    await service.ensureBundleLoaded();

    expect(service.createMahomiSource().baseUrl, 'https://alt.mangafire.to');
    expect(service.statuses['mangafire']!.disabled, isTrue);
    expect(service.statuses.containsKey('mangaball'), isFalse);
    expect(service.sourcesSupporting('chapters'), isEmpty);
  });

  test('language and scanlator split helpers keep fields strictly separate', () {
    final chapters = <Map<String, dynamic>>[
      {'id': '1', 'number': 1, 'language': 'en', 'scanlator': 'Alpha'},
      {'id': '2', 'number': 1, 'language': 'en', 'scanlator': 'Beta'},
      {'id': '3', 'number': 2, 'language': 'en', 'scanlator': 'Alpha'},
      {'id': '4', 'number': 1, 'language': 'es', 'scanlator': 'GrupoES'},
    ];
    expect(countChaptersByLanguage(chapters), equals({'en': 3, 'es': 1}));
    expect(
      countChaptersByScanlator(chapters, language: 'en'),
      equals({'Alpha': 2, 'Beta': 1}),
    );
    expect(
      availableScanlatorsForLanguage(chapters, language: 'en'),
      equals(['Alpha', 'Beta']),
    );
    expect(
      availableScanlatorsForLanguage(chapters, language: 'es'),
      equals(['GrupoES']),
    );
  });

  test('respects check interval on non-forced refresh', () async {
    var now = DateTime.utc(2026, 12, 21, 14, 0, 0);
    final cache = MemoryBundleCacheStore();
    final fetcher = _MockBundleFetcher(
      (_) async => _resp(200, jsonEncode(_makeBundle(version: 'v1', seq: 1))),
    );
    final loader = MahomiBundleLoader(
      driveFileIdOrUrl: '1AbCdEfGhIjKlMnOpQrStUv',
      appVersion: '0.1.3-alpha',
      cache: cache,
      fetcher: fetcher,
      clock: () => now,
    );

    await loader.refresh(force: false, respectInterval: true);
    expect(fetcher.requestedUrls.length, 1);

    now = now.add(const Duration(minutes: 5));
    final skipped = await loader.refresh(force: false, respectInterval: true);
    expect(skipped.skippedUnchanged, isTrue);
    expect(fetcher.requestedUrls.length, 1);

    now = now.add(const Duration(minutes: 15));
    await loader.refresh(force: false, respectInterval: true);
    expect(fetcher.requestedUrls.length, 2);
  });
}
