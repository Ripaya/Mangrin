import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/plugins/runtime/desktop_jvm_sidecar.dart';
import 'package:mangrin/data/plugins/runtime/extendable_slot.dart';
import 'package:mangrin/data/plugins/runtime/js_plugin_runtime.dart';
import 'package:mangrin/data/plugins/runtime/plugin_manifest.dart';
import 'package:mangrin/data/plugins/runtime/plugin_permission_bridge.dart';
import 'package:mangrin/data/plugins/runtime/plugin_zip_installer.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_verifier.dart';
import 'package:mangrin/data/plugins/store/plugin_store_models.dart';
import 'package:mangrin/data/plugins/store/plugin_store_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

PluginManifest _manifest({
  String id = 'sample_plugin',
  String version = '1.0.0',
  List<PluginPermission> permissions = const [],
  List<String> networkDomains = const [],
  String license = 'MIT',
}) {
  return PluginManifest(
    id: id,
    name: 'Sample Plugin',
    description: 'Test plugin',
    author: 'Tester',
    version: version,
    apiVersion: kMangrinPluginApiVersion,
    minAppVersion: '0.4.3-beta',
    permissions: permissions,
    networkDomains: networkDomains,
    category: 'sources',
    tags: const ['test'],
    license: license,
    sourceUrl: 'https://github.com/Ripaya/mangrin-plugins',
    releaseTag: '$id-v$version',
  );
}

List<int> _makePluginZip(
  PluginManifest manifest,
  String jsSource, {
  String? extraEntryName,
  List<int>? extraBytes,
}) {
  final archive = Archive();
  final mBytes = utf8.encode(jsonEncode(manifest.toJson()));
  archive.addFile(ArchiveFile('manifest.json', mBytes.length, mBytes));
  final jBytes = utf8.encode(jsSource);
  archive.addFile(ArchiveFile(manifest.entry, jBytes.length, jBytes));
  if (extraEntryName != null) {
    final eBytes = extraBytes ?? utf8.encode('evil');
    archive.addFile(ArchiveFile(extraEntryName, eBytes.length, eBytes));
  }
  return ZipEncoder().encode(archive);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PluginManifest & license checks', () {
    test('parses valid manifest and validates AGPL-compatible licenses', () {
      final m = _manifest(
        permissions: [PluginPermission.storage, PluginPermission.network],
        networkDomains: ['api.example.com'],
        license: 'Apache-2.0',
      );
      final parsed = PluginManifest.parse(jsonEncode(m.toJson()));
      expect(parsed.id, 'sample_plugin');
      expect(parsed.hasCompatibleApiVersion, isTrue);
      expect(parsed.hasAgplCompatibleLicense, isTrue);
      expect(parsed.requestsOfficialPermissions, isFalse);

      final gpl2 = _manifest(license: 'GPL-2.0-only');
      expect(gpl2.hasAgplCompatibleLicense, isFalse);
    });

    test('detects newly added permissions on update', () {
      final added = newlyRequestedPermissions(
        previous: [PluginPermission.storage],
        next: [PluginPermission.storage, PluginPermission.network],
      );
      expect(added, [PluginPermission.network]);
    });
  });

  group('PluginPermissionBridge (granted & denied)', () {
    test('strips official-only permissions when plugin is not verified official',
        () {
      final perms = PluginPermissionBridge.effectivePermissions(
        requested: {
          PluginPermission.storage,
          PluginPermission.networkAny,
          PluginPermission.pluginManage,
        },
        userGranted: {
          PluginPermission.storage,
          PluginPermission.networkAny,
          PluginPermission.pluginManage,
        },
        isOfficialVerified: false,
      );
      expect(perms, {PluginPermission.storage});
    });

    test('network allowUrl enforces declared domains and blocks ungranted', () {
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://api.example.com/v1/list'),
          grantedPermissions: {PluginPermission.network},
          declaredDomains: const ['api.example.com', '*.cdn.example.org'],
          isOfficialVerified: false,
        ),
        isTrue,
      );
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://img.cdn.example.org/page.png'),
          grantedPermissions: {PluginPermission.network},
          declaredDomains: const ['api.example.com', '*.cdn.example.org'],
          isOfficialVerified: false,
        ),
        isTrue,
      );
      // Denied domain (e.g. redirect target).
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://evil.example.net/steal'),
          grantedPermissions: {PluginPermission.network},
          declaredDomains: const ['api.example.com'],
          isOfficialVerified: false,
        ),
        isFalse,
      );
      // Denied when network permission not granted.
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://api.example.com/v1/list'),
          grantedPermissions: const {},
          declaredDomains: const ['api.example.com'],
          isOfficialVerified: false,
        ),
        isFalse,
      );
      // Official-only network.any allowed only when official verified.
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://anywhere.example.io/'),
          grantedPermissions: {PluginPermission.networkAny},
          declaredDomains: const [],
          isOfficialVerified: false,
        ),
        isFalse,
      );
      expect(
        PluginPermissionBridge.isUrlAllowed(
          Uri.parse('https://anywhere.example.io/'),
          grantedPermissions: {PluginPermission.networkAny},
          declaredDomains: const [],
          isOfficialVerified: true,
        ),
        isTrue,
      );
    });

    test('host functions registered ONLY for granted permissions & official Mihon',
        () {
      final storage = MemoryPluginStorageAdapter();
      final slots = ExtendableSlotRegistry();

      final deniedFns = PluginPermissionBridge.buildHostFunctions(
        manifest: _manifest(id: 'community_test'),
        effectivePerms: const {},
        isOfficialVerified: false,
        storage: storage,
        slotRegistry: slots,
        mihonBridge: (m, a) async => '{}',
        onClipboardWrite: (_) async {},
        onLinkOpen: (_) async => true,
        onShare: (_) async {},
        onNotify: (_, _) async {},
      );
      expect(deniedFns, isEmpty);

      final grantedFns = PluginPermissionBridge.buildHostFunctions(
        manifest: _manifest(
          id: NativeAddonPolicy.officialMihonPluginId,
          permissions: [
            PluginPermission.storage,
            PluginPermission.uiButton,
            PluginPermission.clipboardWrite,
            PluginPermission.linkOpen,
            PluginPermission.share,
            PluginPermission.notify,
          ],
        ),
        effectivePerms: {
          PluginPermission.storage,
          PluginPermission.uiButton,
          PluginPermission.clipboardWrite,
          PluginPermission.linkOpen,
          PluginPermission.share,
          PluginPermission.notify,
        },
        isOfficialVerified: true,
        storage: storage,
        slotRegistry: slots,
        mihonBridge: (m, a) async => '{"ok":true}',
        onClipboardWrite: (_) async {},
        onLinkOpen: (_) async => true,
        onShare: (_) async {},
        onNotify: (_, _) async {},
      );
      expect(
        grantedFns.keys,
        containsAll([
          'mangrin_storage_get',
          'mangrin_storage_set',
          'mangrin_storage_remove',
          'mangrin_storage_keys',
          'mangrin_ui_register',
          'mangrin_ui_clear',
          'mangrin_clipboard_write',
          'mangrin_link_open',
          'mangrin_share',
          'mangrin_notify',
          'mangrin_mihon_bridge',
        ]),
      );

      // Even if a community plugin tries with verified=true, mihon bridge stays absent.
      final blockedCommunity = PluginPermissionBridge.buildHostFunctions(
        manifest: _manifest(id: 'community_fake'),
        effectivePerms: {PluginPermission.storage},
        isOfficialVerified: true,
        storage: storage,
        slotRegistry: slots,
        mihonBridge: (m, a) async => '{"ok":true}',
      );
      expect(blockedCommunity.containsKey('mangrin_mihon_bridge'), isFalse);
    });
  });

  group('Extendable slots', () {
    test('blocks protected slot prefixes and renders plugin cards', () async {
      final reg = ExtendableSlotRegistry();
      expect(
        reg.register(
          contribution: const PluginSlotContribution(
            pluginId: 'evil',
            slotId: 'protected.safemode',
            itemId: 'hide',
            kind: 'card',
            label: 'Fake Safe Mode',
          ),
        ),
        isFalse,
      );
      expect(
        reg.register(
          contribution: const PluginSlotContribution(
            pluginId: 'official',
            slotId: 'plugins.store.items',
            itemId: 'welcome',
            kind: 'card',
            label: 'Official Card',
            badge: 'OFFICIAL',
          ),
        ),
        isTrue,
      );
      expect(reg.itemsFor('protected.safemode'), isEmpty);
      expect(reg.itemsFor('plugins.store.items').length, 1);
    });

    testWidgets('Extendable renders core-styled contribution', (tester) async {
      final reg = ExtendableSlotRegistry();
      reg.register(
        contribution: const PluginSlotContribution(
          pluginId: 'official',
          slotId: 'plugins.store.items',
          itemId: 'card_1',
          kind: 'card',
          label: 'Hello Slot',
          subtitle: 'Rendered by core',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.dark(),
          home: Scaffold(
            body: Extendable(id: 'plugins.store.items', registry: reg),
          ),
        ),
      );
      expect(find.text('Hello Slot'), findsOneWidget);
      expect(find.text('Rendered by core'), findsOneWidget);
    });
  });

  group('PluginZipInstaller & PluginStoreService', () {
    late Directory tempDir;
    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('mangrin_zip_test_');
    });
    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('rejects zip-slip path traversal entries', () async {
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pub = await kp.extractPublicKey();
      final verifier = PluginTrustVerifier(
        officialPublicKeyBytes: pub.bytes,
        algorithm: ed,
      );
      final manifest = _manifest();
      final zip = _makePluginZip(
        manifest,
        'globalThis.MangrinPlugin = {};',
        extraEntryName: '../escape.txt',
      );
      final sha = PluginTrustVerifier.computeSha256Hex(zip);
      final msg = [
        'mangrin-official-plugin-v1',
        manifest.id,
        manifest.version,
        manifest.releaseTag!,
        sha,
      ].join('\n');
      final sig = await ed.sign(utf8.encode(msg), keyPair: kp);

      final installer = PluginZipInstaller(
        pluginsRootDir: tempDir,
        verifier: verifier,
      );
      await expectLater(
        () => installer.installFromZipBytes(
          zipBytes: zip,
          expectedPluginId: manifest.id,
          expectedVersion: manifest.version,
          expectedSha256Hex: sha,
          requireOfficialSignature: true,
          releaseTag: manifest.releaseTag,
          sourceUrl: manifest.sourceUrl,
          signatureBase64: base64Encode(sig.bytes),
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.unsafePath),
        ),
      );
    });

    test('installs verified official plugin and requires re-approval on new perm',
        () async {
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pub = await kp.extractPublicKey();
      final verifier = PluginTrustVerifier(
        officialPublicKeyBytes: pub.bytes,
        algorithm: ed,
      );
      final store = PluginStoreService(
        verifier: verifier,
        supportDirProvider: () async => tempDir,
      );

      Future<({PluginIndexEntry entry, Uint8List zip})> makeSigned(
        String version,
        List<PluginPermission> perms,
      ) async {
        final m = _manifest(version: version, permissions: perms);
        final zip = Uint8List.fromList(
          _makePluginZip(m, 'globalThis.MangrinPlugin = { ping: () => "ok" };'),
        );
        final sha = PluginTrustVerifier.computeSha256Hex(zip);
        final msg = [
          'mangrin-official-plugin-v1',
          m.id,
          m.version,
          m.releaseTag!,
          sha,
        ].join('\n');
        final sig = await ed.sign(utf8.encode(msg), keyPair: kp);
        return (
          zip: zip,
          entry: PluginIndexEntry(
            id: m.id,
            name: m.name,
            description: m.description,
            author: m.author,
            version: m.version,
            apiVersion: m.apiVersion,
            minAppVersion: m.minAppVersion,
            permissions: m.permissions,
            networkDomains: m.networkDomains,
            category: m.category,
            tags: m.tags,
            license: m.license,
            sourceUrl: m.sourceUrl,
            releaseTag: m.releaseTag!,
            downloadUrl: 'https://github.com/Ripaya/mangrin-plugins/releases/download/${m.releaseTag}/pkg.zip',
            sha256Hex: sha,
            signatureBase64: base64Encode(sig.bytes),
          ),
        );
      }

      final v1 = await makeSigned('1.0.0', [PluginPermission.storage]);
      final rec1 = await store.installOfficialPlugin(
        entry: v1.entry,
        approvedPermissions: {PluginPermission.storage},
        preDownloadedZipBytes: v1.zip,
      );
      expect(rec1.isOfficialVerified, isTrue);

      final v2 = await makeSigned(
        '1.1.0',
        [PluginPermission.storage, PluginPermission.network],
      );
      // Updating without approving the newly requested `network` permission fails.
      await expectLater(
        () => store.installOfficialPlugin(
          entry: v2.entry,
          approvedPermissions: {PluginPermission.storage},
          preDownloadedZipBytes: v2.zip,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.consentRequired),
        ),
      );
    });
  });

  group('DesktopJvmSidecar helpers', () {
    test('parses Java major versions cleanly', () {
      expect(
        DesktopJvmSidecar.parseJavaMajorVersion('openjdk version "21.0.13.1"'),
        21,
      );
      expect(
        DesktopJvmSidecar.parseJavaMajorVersion('java version "1.8.0_351"'),
        8,
      );
      expect(
        DesktopJvmSidecar.parseJavaMajorVersion('openjdk version "17.0.12"'),
        17,
      );
    });
  });

  group('JsPluginRuntime (flutter_qjs_next)', () {
    test('runs in isolate, respects safeMode, and interrupts looping script',
        () async {
      final storage = MemoryPluginStorageAdapter();
      final m = _manifest(permissions: [PluginPermission.storage]);
      final rt = JsPluginRuntime(
        manifest: m,
        scriptSource: 'globalThis.MangrinPlugin = { add: (a, b) => a + b };',
        grantedPermissions: {PluginPermission.storage},
        isOfficialVerified: false,
        storage: storage,
        callTimeout: const Duration(milliseconds: 500),
      );

      await expectLater(
        () => rt.start(safeMode: true),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.safeModeActive),
        ),
      );

      await rt.start(safeMode: false);
      expect(await rt.call('add', [20, 22]), 42);
      await rt.dispose();

      // Infinite loop must not freeze or crash the host app.
      final looper = JsPluginRuntime(
        manifest: m,
        scriptSource:
            'globalThis.MangrinPlugin = { spin: () => { while (true) {} } };',
        grantedPermissions: const {},
        isOfficialVerified: false,
        storage: storage,
        callTimeout: const Duration(milliseconds: 250),
      );
      await looper.start(safeMode: false);
      await expectLater(() => looper.call('spin'), throwsA(anything));
      await looper.dispose();
    });
  });
}
