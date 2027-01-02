import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/plugins/security/native_addon_host_service.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_verifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(NativeAddonPolicy.hostMethodChannel);
  late Directory tempDir;
  late List<MethodCall> calls;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('mangrin_addon_host_test_');
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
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
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<({
    PluginTrustVerifier verifier,
    OfficialPluginEnvelope plugin,
    NativeAddonEnvelope addon,
    NativeAddonConsentRecord consent,
  })> buildValidFixture() async {
    final ed = Ed25519();
    final kp = await ed.newKeyPair();
    final pub = await kp.extractPublicKey();
    final verifier = PluginTrustVerifier(
      officialPublicKeyBytes: pub.bytes,
      algorithm: ed,
    );

    final pluginBytes = Uint8List.fromList(utf8.encode('plugin-js'));
    final pluginSha = PluginTrustVerifier.computeSha256Hex(pluginBytes);
    final pluginMsg = [
      'mangrin-official-plugin-v1',
      NativeAddonPolicy.officialMihonPluginId,
      '1.0.0',
      'mangrin-mihon-v1.0.0',
      pluginSha,
    ].join('\n');
    final pluginSig = await ed.sign(utf8.encode(pluginMsg), keyPair: kp);
    final plugin = OfficialPluginEnvelope(
      pluginId: NativeAddonPolicy.officialMihonPluginId,
      version: '1.0.0',
      releaseTag: 'mangrin-mihon-v1.0.0',
      sourceUrl: 'https://github.com/mangrin/mangrin-plugins',
      artifactSha256Hex: pluginSha,
      signatureBase64: base64Encode(pluginSig.bytes),
      artifactBytes: pluginBytes,
    );

    final addonBytes = Uint8List.fromList(utf8.encode('addon-apk'));
    final addonSha = PluginTrustVerifier.computeSha256Hex(addonBytes);
    final addonMsg = [
      'mangrin-official-addon-v1',
      NativeAddonPolicy.officialMihonAddonId,
      NativeAddonPolicy.officialMihonPluginId,
      '1.0.0',
      'android',
      NativeAddonFormat.androidApk.wireName,
      'mihon-runtime-v1.0.0',
      addonSha,
    ].join('\n');
    final addonSig = await ed.sign(utf8.encode(addonMsg), keyPair: kp);
    final addon = NativeAddonEnvelope(
      addonId: NativeAddonPolicy.officialMihonAddonId,
      parentPluginId: NativeAddonPolicy.officialMihonPluginId,
      version: '1.0.0',
      platform: 'android',
      format: NativeAddonFormat.androidApk,
      releaseTag: 'mihon-runtime-v1.0.0',
      sourceUrl: 'https://github.com/mangrin/mangrin-mihon-runtime',
      buildWorkflowUrl:
          'https://github.com/mangrin/mangrin-mihon-runtime/actions/runs/42',
      expectedSha256Hex: addonSha,
      signatureBase64: base64Encode(addonSig.bytes),
      artifactBytes: addonBytes,
    );

    final consent = NativeAddonConsentRecord(
      addonId: addon.addonId,
      version: addon.version,
      sha256Hex: addonSha,
      acceptedAtUtc: DateTime.now().toUtc(),
    );

    return (
      verifier: verifier,
      plugin: plugin,
      addon: addon,
      consent: consent,
    );
  }

  test('never calls native host when safe mode is enabled', () async {
    final f = await buildValidFixture();
    final service = NativeAddonHostService(
      verifier: f.verifier,
      isSafeMode: () => true,
      stagingDirProvider: () async => tempDir,
      isAndroidOverride: true,
    );

    await expectLater(
      () => service.verifyAndLoad(
        officialPlugin: f.plugin,
        addon: f.addon,
        consent: f.consent,
      ),
      throwsA(
        isA<PluginTrustException>()
            .having((e) => e.code, 'code', TrustFailureCode.safeModeActive),
      ),
    );
    expect(calls, isEmpty);
  });

  test('verifies, stages, invokes native host, and deletes staging file',
      () async {
    final f = await buildValidFixture();
    final service = NativeAddonHostService(
      verifier: f.verifier,
      isSafeMode: () => false,
      stagingDirProvider: () async => tempDir,
      isAndroidOverride: true,
    );

    final status = await service.verifyAndLoad(
      officialPlugin: f.plugin,
      addon: f.addon,
      consent: f.consent,
    );

    expect(status.loaded, isTrue);
    expect(status.addonId, NativeAddonPolicy.officialMihonAddonId);
    expect(calls.length, 1);
    expect(calls.first.method, 'loadVerifiedAddon');
    final args = calls.first.arguments as Map<Object?, Object?>;
    expect(args['expectedSha256'], f.addon.expectedSha256Hex);
    expect(args['safeMode'], isFalse);
    expect(tempDir.listSync(), isEmpty, reason: 'Staging file must be cleaned');
  });

  test('refuses to call native host on non-Android platforms for now', () async {
    final f = await buildValidFixture();
    final service = NativeAddonHostService(
      verifier: f.verifier,
      isSafeMode: () => false,
      stagingDirProvider: () async => tempDir,
      isAndroidOverride: false,
    );

    await expectLater(
      () => service.verifyAndLoad(
        officialPlugin: f.plugin,
        addon: f.addon,
        consent: f.consent,
      ),
      throwsA(
        isA<PluginTrustException>()
            .having((e) => e.code, 'code', TrustFailureCode.platformUnsupported),
      ),
    );
    expect(calls, isEmpty);
  });

  test('maps native SHA256_MISMATCH PlatformException cleanly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'SHA256_MISMATCH',
        message: 'Staged file hash mismatch.',
      );
    });

    final f = await buildValidFixture();
    final service = NativeAddonHostService(
      verifier: f.verifier,
      isSafeMode: () => false,
      stagingDirProvider: () async => tempDir,
      isAndroidOverride: true,
    );

    await expectLater(
      () => service.verifyAndLoad(
        officialPlugin: f.plugin,
        addon: f.addon,
        consent: f.consent,
      ),
      throwsA(
        isA<PluginTrustException>()
            .having((e) => e.code, 'code', TrustFailureCode.sha256Mismatch),
      ),
    );
    expect(tempDir.listSync(), isEmpty);
  });
}
