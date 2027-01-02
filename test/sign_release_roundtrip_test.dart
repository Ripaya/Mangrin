import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/plugins/security/native_addon_host_service.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_verifier.dart';
import 'package:mangrin/data/plugins/store/plugin_store_models.dart';
import 'package:mangrin/data/plugins/store/plugin_store_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeAddonPolicy.hostMethodChannel);
  late Directory tempDir;
  late Directory repoCopy;
  late List<MethodCall> nativeCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('mangrin_sign_rt_');
    repoCopy = Directory('${tempDir.path}/repo')..createSync(recursive: true);
    nativeCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      nativeCalls.add(call);
      if (call.method == 'loadVerifiedAddon') {
        final args = call.arguments as Map<Object?, Object?>;
        return {
          'loaded': true,
          'addonId': args['addonId'],
          'version': args['version'],
          'sha256Hex': args['expectedSha256'],
        };
      }
      if (call.method == 'getStatus') {
        return {'loaded': false};
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('scripts/sign-release signatures verify end-to-end in Dart', () async {
    const srcRepo = '/data/data/com.termux/files/home/mangrin-plugins';
    final dstPluginDir = Directory('${repoCopy.path}/plugins/mangrin_mihon')
      ..createSync(recursive: true);
    final dstScriptsDir = Directory('${repoCopy.path}/scripts')
      ..createSync(recursive: true);

    File('$srcRepo/plugins/mangrin_mihon/manifest.json')
        .copySync('${dstPluginDir.path}/manifest.json');
    File('$srcRepo/plugins/mangrin_mihon/main.js')
        .copySync('${dstPluginDir.path}/main.js');
    File('$srcRepo/scripts/build-index')
        .copySync('${dstScriptsDir.path}/build-index');
    File('$srcRepo/scripts/sign-release')
        .copySync('${dstScriptsDir.path}/sign-release');

    // Generate throwaway Ed25519 keypair strictly inside tempDir.
    final privPath = '${tempDir.path}/tmp.pkcs8.b64';
    final gen = Process.runSync('bun', [
      '-e',
      '''
      import { writeFileSync } from "fs";
      const kp = await crypto.subtle.generateKey({ name: "Ed25519" }, true, ["sign", "verify"]);
      const priv = new Uint8Array(await crypto.subtle.exportKey("pkcs8", kp.privateKey));
      const pub = new Uint8Array(await crypto.subtle.exportKey("raw", kp.publicKey));
      writeFileSync(${jsonEncode(privPath)}, Buffer.from(priv).toString("base64"));
      console.log(Buffer.from(pub).toString("base64"));
      ''',
    ]);
    expect(gen.exitCode, 0, reason: '${gen.stderr}');
    final pubBytes = base64Decode(gen.stdout.toString().trim());

    // Build fake plugin zip + fake apk + fake jar.
    final manifestJson = File('${dstPluginDir.path}/manifest.json').readAsStringSync();
    final jsBytes = File('${dstPluginDir.path}/main.js').readAsBytesSync();
    final archive = Archive()
      ..addFile(ArchiveFile('manifest.json', utf8.encode(manifestJson).length, utf8.encode(manifestJson)))
      ..addFile(ArchiveFile('main.js', jsBytes.length, jsBytes));
    final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final zipFile = File('${tempDir.path}/mangrin_mihon-0.1.0.zip')..writeAsBytesSync(zipBytes);
    final apkBytes = Uint8List.fromList(utf8.encode('fake-android-runtime-apk'));
    final apkFile = File('${tempDir.path}/mihon_runtime-0.1.0-android.apk')..writeAsBytesSync(apkBytes);
    final jarBytes = Uint8List.fromList(utf8.encode('fake-desktop-runtime-jar'));
    final jarFile = File('${tempDir.path}/mihon_runtime-0.1.0-desktop.jar')..writeAsBytesSync(jarBytes);

    final signed = Process.runSync('bun', [
      '${dstScriptsDir.path}/sign-release',
      '--repo-root',
      repoCopy.path,
      '--key',
      privPath,
      '--plugin-zip',
      zipFile.path,
      '--android-apk',
      apkFile.path,
      '--desktop-jar',
      jarFile.path,
      '--workflow-url',
      'https://github.com/Ripaya/mangrin-plugins/actions/runs/1001',
    ]);
    expect(signed.exitCode, 0, reason: '${signed.stdout}\n${signed.stderr}');

    final indexMap = jsonDecode(
      File('${repoCopy.path}/index.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final index = PluginStoreIndex.fromJson(indexMap);
    final entry = index.plugins.single;
    expect(entry.signatureBase64, isNotEmpty);
    expect(entry.nativeAddon?.artifacts.containsKey('android'), isTrue);
    expect(entry.nativeAddon?.artifacts.containsKey('desktop'), isTrue);

    final verifier = PluginTrustVerifier(officialPublicKeyBytes: pubBytes);
    final host = NativeAddonHostService(
      verifier: verifier,
      isSafeMode: () => false,
      stagingDirProvider: () async => tempDir,
      isAndroidOverride: true,
    );
    final store = PluginStoreService(
      verifier: verifier,
      addonHost: host,
      isSafeMode: () => false,
      supportDirProvider: () async => Directory('${tempDir.path}/support'),
      isAndroidOverride: true,
    );

    final androidArt = entry.nativeAddon!.artifacts['android']!;
    final consent = NativeAddonConsentRecord(
      addonId: entry.nativeAddon!.addonId,
      version: entry.nativeAddon!.version,
      sha256Hex: androidArt.sha256Hex,
      acceptedAtUtc: DateTime.now().toUtc(),
    );

    final rec = await store.installOfficialPlugin(
      entry: entry,
      approvedPermissions: entry.permissions.toSet(),
      addonConsent: consent,
      preDownloadedZipBytes: zipBytes,
      preDownloadedAddonBytes: apkBytes,
    );

    expect(rec.isOfficialVerified, isTrue);
    expect(rec.addonArtifactPath, isNotNull);
    expect(nativeCalls.where((c) => c.method == 'loadVerifiedAddon').length, 1);

    // Restart re-verification path reloads cleanly from saved verified files.
    await store.ensureAddonLoaded(entry.id);
    expect(nativeCalls.where((c) => c.method == 'loadVerifiedAddon').length, 2);

    // Safe mode blocks re-loading immediately.
    store.bindSafeModeProvider(() => true);
    await expectLater(
      () => store.ensureAddonLoaded(entry.id),
      throwsA(
        isA<PluginTrustException>()
            .having((e) => e.code, 'code', TrustFailureCode.safeModeActive),
      ),
    );
  });
}
