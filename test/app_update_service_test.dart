import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/services/apk_manifest_inspector.dart';
import 'package:mangrin/data/services/app_update_service.dart';
import 'package:mangrin/data/services/mahomi_service.dart';
import 'package:mangrin/features/you/about_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _buildMinimalAxml({
  required String packageName,
  required String versionName,
  required int versionCode,
  bool utf8Pool = true,
}) {
  final strings = <String>[
    'manifest',
    'package',
    'versionName',
    'versionCode',
    packageName,
    versionName,
  ];

  // Build string pool payload.
  final strBytes = BytesBuilder();
  final offsets = <int>[];
  for (final s in strings) {
    offsets.add(strBytes.length);
    if (utf8Pool) {
      final enc = utf8.encode(s);
      strBytes.addByte(s.length);
      strBytes.addByte(enc.length);
      strBytes.add(enc);
      strBytes.addByte(0);
    } else {
      final units = s.codeUnits;
      final buf = ByteData(2 + units.length * 2 + 2);
      buf.setUint16(0, units.length, Endian.little);
      for (var i = 0; i < units.length; i++) {
        buf.setUint16(2 + i * 2, units[i], Endian.little);
      }
      strBytes.add(buf.buffer.asUint8List());
    }
  }
  while (strBytes.length % 4 != 0) {
    strBytes.addByte(0);
  }
  final poolData = strBytes.takeBytes();
  final poolHeaderSize = 28;
  final stringsStart = poolHeaderSize + strings.length * 4;
  final poolChunkSize = stringsStart + poolData.length;
  final poolBuf = ByteData(poolChunkSize);
  poolBuf.setUint16(0, 0x0001, Endian.little); // RES_STRING_POOL_TYPE
  poolBuf.setUint16(2, poolHeaderSize, Endian.little);
  poolBuf.setUint32(4, poolChunkSize, Endian.little);
  poolBuf.setUint32(8, strings.length, Endian.little);
  poolBuf.setUint32(16, utf8Pool ? (1 << 8) : 0, Endian.little);
  poolBuf.setUint32(20, stringsStart, Endian.little);
  for (var i = 0; i < offsets.length; i++) {
    poolBuf.setUint32(poolHeaderSize + i * 4, offsets[i], Endian.little);
  }
  final poolBytes = poolBuf.buffer.asUint8List();
  poolBytes.setRange(stringsStart, poolChunkSize, poolData);

  // Build <manifest> START_ELEMENT chunk with 3 attributes.
  const elemHeaderSize = 16;
  const attrSize = 20;
  const attrCount = 3;
  final elemChunkSize = elemHeaderSize + 20 + attrCount * attrSize;
  final elemBuf = ByteData(elemChunkSize);
  elemBuf.setUint16(0, 0x0102, Endian.little); // RES_XML_START_ELEMENT_TYPE
  elemBuf.setUint16(2, elemHeaderSize, Endian.little);
  elemBuf.setUint32(4, elemChunkSize, Endian.little);
  final body = elemHeaderSize;
  elemBuf.setInt32(body + 0, -1, Endian.little); // ns
  elemBuf.setUint32(body + 4, 0, Endian.little); // name = "manifest"
  elemBuf.setUint16(body + 8, 20, Endian.little); // attrStart
  elemBuf.setUint16(body + 10, attrSize, Endian.little);
  elemBuf.setUint16(body + 12, attrCount, Endian.little);

  void writeAttr(int index, int nameIdx, int rawIdx, int type, int data) {
    final o = body + 20 + index * attrSize;
    elemBuf.setInt32(o + 0, -1, Endian.little);
    elemBuf.setUint32(o + 4, nameIdx, Endian.little);
    elemBuf.setInt32(o + 8, rawIdx, Endian.little);
    elemBuf.setUint16(o + 12, 8, Endian.little);
    elemBuf.setUint8(o + 14, 0);
    elemBuf.setUint8(o + 15, type);
    elemBuf.setInt32(o + 16, data, Endian.little);
  }

  writeAttr(0, 1, 4, 0x03, 4); // package="manga.grin"
  writeAttr(1, 2, 5, 0x03, 5); // versionName
  writeAttr(2, 3, -1, 0x10, versionCode); // versionCode (int dec)

  final totalSize = 8 + poolBytes.length + elemChunkSize;
  final out = ByteData(totalSize);
  out.setUint16(0, 0x0003, Endian.little); // RES_XML_TYPE
  out.setUint16(2, 8, Endian.little);
  out.setUint32(4, totalSize, Endian.little);
  final bytes = out.buffer.asUint8List();
  bytes.setRange(8, 8 + poolBytes.length, poolBytes);
  bytes.setRange(8 + poolBytes.length, totalSize, elemBuf.buffer.asUint8List());
  return bytes;
}

Uint8List _buildMinimalZipWithManifest(Uint8List manifestXml) {
  final nameBytes = utf8.encode('AndroidManifest.xml');
  final compressed = Uint8List.fromList(
    ZLibCodec(raw: true).encoder.convert(manifestXml),
  );
  final local = ByteData(30 + nameBytes.length);
  local.setUint32(0, 0x04034b50, Endian.little);
  local.setUint16(8, 8, Endian.little); // deflate
  local.setUint32(18, compressed.length, Endian.little);
  local.setUint32(22, manifestXml.length, Endian.little);
  local.setUint16(26, nameBytes.length, Endian.little);
  final localBytes = local.buffer.asUint8List();
  localBytes.setRange(30, 30 + nameBytes.length, nameBytes);

  final cdOffset = localBytes.length + compressed.length;
  final cd = ByteData(46 + nameBytes.length);
  cd.setUint32(0, 0x02014b50, Endian.little);
  cd.setUint16(10, 8, Endian.little); // deflate
  cd.setUint32(20, compressed.length, Endian.little);
  cd.setUint32(24, manifestXml.length, Endian.little);
  cd.setUint16(28, nameBytes.length, Endian.little);
  cd.setUint32(42, 0, Endian.little); // localHeaderOffset
  final cdBytes = cd.buffer.asUint8List();
  cdBytes.setRange(46, 46 + nameBytes.length, nameBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(10, 1, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, cdOffset, Endian.little);

  return Uint8List.fromList([
    ...localBytes,
    ...compressed,
    ...cdBytes,
    ...eocd.buffer.asUint8List(),
  ]);
}

String _makeSignedBundleJson({
  required String mahomiVersion,
  required int bundleSeq,
  required String minAppVersion,
  String updatedAt = '2026-12-27T07:00:00Z',
}) {
  final map = <String, dynamic>{
    'schema_version': '1.0',
    'bundle_version': 'bundle-$mahomiVersion-$bundleSeq',
    'mahomi_version': mahomiVersion,
    'bundle_seq': bundleSeq,
    'min_app_version': minAppVersion,
    'updated_at': updatedAt,
    'cycle_id': 'c1',
    'cache_epoch': 1,
    'kill_switches': {'mahomi_enabled': true},
    'domain_overrides': {},
    'fallback_mirrors': [],
    'configs': {
      'app_rules': {},
      'sources': {'sources': []},
      'scoring': {},
      'pipeline': {},
    },
    'keys': {},
    'status': {'sources': {}},
    'scores': {
      'by_source': {},
      'by_data_type': {
        'search': [],
        'metadata': [],
        'chapters': [],
        'pages': [],
      },
      'best_source': {},
    },
    'banners': [],
  };
  map['sha256'] = computeBundleSha256(map);
  return jsonEncode(map);
}

class _FakeUpdateNetwork implements AppUpdateNetworkClient {
  RemoteApkProbe? probe;
  Uint8List? zipBytes;
  String? mahomiRaw;
  int rangeCalls = 0;

  @override
  Future<RemoteApkProbe?> probeDriveApk(Uri initialUrl) async => probe;

  @override
  Future<Uint8List?> fetchRange(Uri url, int start, int end) async {
    rangeCalls++;
    final data = zipBytes;
    if (data == null || start < 0 || start >= data.length) return null;
    final clampedEnd = end >= data.length ? data.length - 1 : end;
    return Uint8List.sublistView(data, start, clampedEnd + 1);
  }

  @override
  Future<String?> downloadToFile({
    required Uri url,
    required String destinationPath,
    required void Function(double? progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    onProgress(1.0);
    return null;
  }

  @override
  Future<String?> fetchMahomiBundleRaw() async => mahomiRaw;
}

class _MemoryBundleCache extends MemoryBundleCacheStore {}

class _FakeBundleFetcher implements BundleHttpFetcher {
  _FakeBundleFetcher(this.raw);
  final String raw;
  @override
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 20),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    return BundleHttpResponse(
      status: 200,
      headers: const {'content-type': 'application/json'},
      body: Uint8List.fromList(utf8.encode(raw)),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ApkManifestInspector', () {
    test('parses UTF-8 and UTF-16LE AXML manifest attributes', () {
      for (final utf8Pool in [true, false]) {
        final axml = _buildMinimalAxml(
          packageName: 'manga.grin',
          versionName: '0.3.9-alpha',
          versionCode: 23,
          utf8Pool: utf8Pool,
        );
        final parsed = ApkManifestInspector.parseAndroidBinaryManifest(axml);
        expect(parsed, isNotNull);
        expect(parsed!.packageName, 'manga.grin');
        expect(parsed.versionName, '0.3.9-alpha');
        expect(parsed.versionCode, 23);
      }
    });

    test('extracts AndroidManifest.xml from remote ZIP via Range slices', () async {
      final zip = _buildMinimalZipWithManifest(
        _buildMinimalAxml(
          packageName: 'manga.grin',
          versionName: '0.4.0-beta',
          versionCode: 25,
        ),
      );
      final parsed = await ApkManifestInspector.inspectRemote(
        totalBytes: zip.length,
        fetchRange: (start, end) async =>
            Uint8List.sublistView(zip, start, end + 1),
      );
      expect(parsed, isNotNull);
      expect(parsed!.packageName, 'manga.grin');
      expect(parsed.versionName, '0.4.0-beta');
      expect(parsed.versionCode, 25);
    });
  });

  test('parseDriveConfirmForm extracts virus-scan warning params', () {
    const html = '''
      <form id="download-form" action="https://drive.usercontent.google.com/download" method="get">
        <input type="hidden" name="id" value="1ZWaNjR9k8SwiNJpFU_r8zzcijtARnv_u">
        <input type="hidden" name="export" value="download">
        <input type="hidden" name="confirm" value="t">
        <input type="hidden" name="uuid" value="abc-123">
      </form>
    ''';
    final uri = DriveAppUpdateNetworkClient.parseDriveConfirmForm(
      html,
      Uri.https('drive.usercontent.google.com', '/download'),
    );
    expect(uri, isNotNull);
    expect(uri!.queryParameters['confirm'], 't');
    expect(uri.queryParameters['uuid'], 'abc-123');
    expect(uri.queryParameters['id'], '1ZWaNjR9k8SwiNJpFU_r8zzcijtARnv_u');
  });

  group('AppUpdateService', () {
    late AppPreferencesRepository prefs;
    late _FakeUpdateNetwork net;
    late _MemoryBundleCache bundleCache;
    late MahomiService mahomi;

    setUp(() async {
      prefs = AppPreferencesRepository();
      await prefs.load();
      await prefs.setMahomiEnabled(true);
      net = _FakeUpdateNetwork();
      bundleCache = _MemoryBundleCache();
      await bundleCache.writeAtomic(
        _makeSignedBundleJson(
          mahomiVersion: '0.2.0-beta',
          bundleSeq: 1,
          minAppVersion: '0.3.8-alpha',
        ),
      );
      final loader = MahomiBundleLoader(
        driveFileIdOrUrl: '1zRJ99nWT2T4hpbkJnJwyw9gSMPzJkWB8',
        appVersion: '0.3.8-alpha',
        cache: bundleCache,
        fetcher: _FakeBundleFetcher(bundleCache.active!),
      );
      mahomi = MahomiService(bundleLoader: loader);
      await mahomi.ensureBundleLoaded();
    });

    test('skips Range manifest check when Drive date is older than install', () async {
      net.probe = RemoteApkProbe(
        resolvedUrl: Uri.https('drive.usercontent.google.com', '/download'),
        lastModified: DateTime.utc(2026, 12, 23, 10, 0),
        contentLength: 22093308,
        acceptsRanges: true,
      );
      net.mahomiRaw = bundleCache.active;
      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.3.8-alpha',
          versionCode: 22,
          lastUpdateTime: DateTime.utc(2026, 12, 27, 7, 0),
        ),
      );

      await svc.checkAll(prefs: prefs, force: true);
      expect(svc.appUpdate, isNull);
      expect(net.rangeCalls, 0);
    });

    test('detects newer APK via Range manifest and honors per-version ignore', () async {
      final zip = _buildMinimalZipWithManifest(
        _buildMinimalAxml(
          packageName: 'manga.grin',
          versionName: '0.3.9-alpha',
          versionCode: 23,
        ),
      );
      net.probe = RemoteApkProbe(
        resolvedUrl: Uri.https('drive.usercontent.google.com', '/download'),
        lastModified: DateTime.utc(2026, 12, 28, 12, 0),
        contentLength: zip.length,
        acceptsRanges: true,
      );
      net.zipBytes = zip;
      net.mahomiRaw = bundleCache.active;

      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.3.8-alpha',
          versionCode: 22,
          lastUpdateTime: DateTime.utc(2026, 12, 27, 7, 0),
        ),
      );

      await svc.checkAll(prefs: prefs, force: true);
      expect(svc.appUpdate, isNotNull);
      expect(svc.appUpdate!.versionName, '0.3.9-alpha');
      expect(svc.hasActionableAppUpdate, isTrue);
      expect(net.rangeCalls, greaterThan(0));

      await svc.ignoreAppUpdate(prefs);
      expect(svc.hasActionableAppUpdate, isFalse);
      expect(prefs.ignoredAppVersionKey, '0.3.9-alpha+23');

      // A newer build (0.4.0-alpha+24) resurfaces even though 0.3.9-alpha was ignored.
      net.zipBytes = _buildMinimalZipWithManifest(
        _buildMinimalAxml(
          packageName: 'manga.grin',
          versionName: '0.4.0-alpha',
          versionCode: 24,
        ),
      );
      await svc.checkAll(prefs: prefs, force: true);
      expect(svc.hasActionableAppUpdate, isTrue);
      expect(svc.appUpdate!.versionName, '0.4.0-alpha');
    });

    test('warns and blocks install when Mahomi min_app_version exceeds app version', () async {
      net.probe = RemoteApkProbe(
        resolvedUrl: Uri.https('drive.usercontent.google.com', '/download'),
        lastModified: DateTime.utc(2026, 12, 23, 10, 0),
        contentLength: 1000,
      );
      net.mahomiRaw = _makeSignedBundleJson(
        mahomiVersion: '0.3.0-beta',
        bundleSeq: 5,
        minAppVersion: '0.5.0-alpha',
      );
      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.3.8-alpha',
          versionCode: 22,
          lastUpdateTime: DateTime.utc(2026, 12, 27, 7, 0),
        ),
      );

      await svc.checkAll(prefs: prefs, force: true);
      expect(svc.mahomiBlockedByAppVersion, isTrue);
      expect(svc.hasActionableMahomiUpdate, isTrue);
      expect(svc.mahomiUpdate!.minAppVersion, '0.5.0-alpha');

      // Ignoring is blocked for incompatible Mahomi releases.
      await svc.ignoreMahomiUpdate(prefs);
      expect(svc.hasActionableMahomiUpdate, isTrue);
      final applyRes = await svc.applyMahomiUpdate(prefs: prefs);
      expect(applyRes.ok, isFalse);
      expect(applyRes.message, contains('0.5.0-alpha'));
    });

    test('compatible Mahomi update supports ignore and autoUpdatesEnabled gate', () async {
      net.probe = RemoteApkProbe(
        resolvedUrl: Uri.https('drive.usercontent.google.com', '/download'),
        lastModified: DateTime.utc(2026, 12, 23, 10, 0),
        contentLength: 1000,
      );
      net.mahomiRaw = _makeSignedBundleJson(
        mahomiVersion: '0.2.1-beta',
        bundleSeq: 2,
        minAppVersion: '0.3.8-alpha',
      );
      var applied = 0;
      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.3.8-alpha',
          versionCode: 22,
          lastUpdateTime: DateTime.utc(2026, 12, 27, 7, 0),
        ),
        mahomiApplier: () async {
          applied++;
          return BundleRefreshResult(
            ok: true,
            updated: true,
            skippedUnchanged: false,
            usedFallbackCache: false,
            checkedAt: DateTime.now(),
          );
        },
      );

      await svc.checkAll(prefs: prefs, force: true);
      expect(svc.mahomiUpdate, isNotNull);
      expect(svc.mahomiBlockedByAppVersion, isFalse);
      expect(svc.hasActionableMahomiUpdate, isTrue);

      await svc.ignoreMahomiUpdate(prefs);
      expect(svc.hasActionableMahomiUpdate, isFalse);
      expect(prefs.ignoredMahomiVersionKey, '0.2.1-beta');

      final res = await svc.applyMahomiUpdate(prefs: prefs);
      expect(res.ok, isTrue);
      expect(applied, 1);
      expect(prefs.ignoredMahomiVersionKey, isNull);

      // Auto-updates disabled skips respectInterval checks.
      await prefs.setAutoUpdatesEnabled(false);
      final beforeRev = svc.checkRevision;
      await svc.checkAll(prefs: prefs, respectInterval: true);
      expect(svc.checkRevision, beforeRev);
    });

    testWidgets('AboutScreen renders strictly App ID, Version, Mahomi and warning',
        (WidgetTester tester) async {
      net.probe = RemoteApkProbe(
        resolvedUrl: Uri.https('drive.usercontent.google.com', '/download'),
        lastModified: DateTime.utc(2026, 12, 23, 10, 0),
        contentLength: 1000,
      );
      net.mahomiRaw = _makeSignedBundleJson(
        mahomiVersion: '0.3.0-beta',
        bundleSeq: 5,
        minAppVersion: '0.5.0-alpha',
      );
      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.3.8-alpha',
          versionCode: 22,
          lastUpdateTime: DateTime.utc(2026, 12, 27, 7, 0),
        ),
      );
      await tester.runAsync(() => svc.checkAll(prefs: prefs, force: true));

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: AboutScreen(
            prefs: prefs,
            updateService: svc,
            mahomiService: mahomi,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('App ID'), findsOneWidget);
      expect(find.text(AppConstants.appId), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text(AppConstants.appVersion), findsOneWidget);
      expect(find.text('Mahomi'), findsOneWidget);
      expect(find.text('v0.2.0-beta'), findsOneWidget);
      expect(find.text('Auto-updates'), findsOneWidget);
      expect(find.text('Check for updates'), findsOneWidget);
      expect(find.textContaining('Changelog'), findsNothing);
      expect(find.textContaining('Build '), findsNothing);
      expect(find.textContaining('Minimal tracking companion'), findsNothing);

      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('App update needed'), findsOneWidget);
      expect(find.text('Update Mangrin'), findsOneWidget);
    });

    test('failed checks do not advance lastUpdateCheckAt and combinedErrorSummary names both targets', () async {
      net.probe = null;
      net.mahomiRaw = null;
      final svc = AppUpdateService(
        network: net,
        mahomi: mahomi,
        installedInfoLoader: () async => const InstalledAppInfo(
          packageName: 'manga.grin',
          versionName: '0.4.1-beta',
          versionCode: 25,
        ),
      );

      await svc.checkAll(prefs: prefs, force: true);
      expect(prefs.lastUpdateCheckAt, isNull);
      expect(svc.hasCheckErrors, isTrue);
      expect(svc.appCheckError, contains('Mangrin app'));
      expect(svc.mahomiCheckError, contains('Mahomi'));
      expect(svc.combinedErrorSummary, contains('Mangrin app'));
      expect(svc.combinedErrorSummary, contains('Mahomi'));
    });
  });
}
