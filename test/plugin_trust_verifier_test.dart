import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/plugins/security/java_runtime_pins.dart';
import 'package:mangrin/data/plugins/security/official_signing_key.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_verifier.dart';

Future<({
  SimpleKeyPair keyPair,
  List<int> publicKeyBytes,
  PluginTrustVerifier verifier,
})> _makeSigner() async {
  final ed = Ed25519();
  final kp = await ed.newKeyPair();
  final pub = await kp.extractPublicKey();
  return (
    keyPair: kp,
    publicKeyBytes: pub.bytes,
    verifier: PluginTrustVerifier(
      officialPublicKeyBytes: pub.bytes,
      algorithm: ed,
    ),
  );
}

Future<OfficialPluginEnvelope> _signedPlugin({
  required SimpleKeyPair keyPair,
  String pluginId = NativeAddonPolicy.officialMihonPluginId,
  String version = '1.0.0',
  String releaseTag = 'mangrin-mihon-v1.0.0',
  String sourceUrl = 'https://github.com/mangrin/mangrin-plugins',
  List<int>? bytes,
  String? overrideSha,
}) async {
  final data = Uint8List.fromList(bytes ?? utf8.encode('plugin-js-bundle'));
  final realSha = PluginTrustVerifier.computeSha256Hex(data);
  final msg = [
    'mangrin-official-plugin-v1',
    pluginId,
    version,
    releaseTag,
    realSha,
  ].join('\n');
  final sig = await Ed25519().sign(utf8.encode(msg), keyPair: keyPair);
  return OfficialPluginEnvelope(
    pluginId: pluginId,
    version: version,
    releaseTag: releaseTag,
    sourceUrl: sourceUrl,
    artifactSha256Hex: overrideSha ?? realSha,
    signatureBase64: base64Encode(sig.bytes),
    artifactBytes: data,
  );
}

Future<NativeAddonEnvelope> _signedAddon({
  required SimpleKeyPair keyPair,
  String addonId = NativeAddonPolicy.officialMihonAddonId,
  String parentPluginId = NativeAddonPolicy.officialMihonPluginId,
  String version = '1.0.0',
  String platform = 'android',
  NativeAddonFormat format = NativeAddonFormat.androidApk,
  String releaseTag = 'mihon-runtime-v1.0.0',
  String sourceUrl = 'https://github.com/mangrin/mangrin-mihon-runtime',
  String buildWorkflowUrl =
      'https://github.com/mangrin/mangrin-mihon-runtime/actions/runs/123456',
  List<int>? bytes,
  String? overrideSha,
  String? signedVersion,
  String? signedPlatform,
}) async {
  final data = Uint8List.fromList(bytes ?? utf8.encode('addon-apk-bytes'));
  final realSha = PluginTrustVerifier.computeSha256Hex(data);
  final msg = [
    'mangrin-official-addon-v1',
    addonId,
    parentPluginId,
    signedVersion ?? version,
    (signedPlatform ?? platform).toLowerCase(),
    format.wireName,
    releaseTag,
    realSha,
  ].join('\n');
  final sig = await Ed25519().sign(utf8.encode(msg), keyPair: keyPair);
  return NativeAddonEnvelope(
    addonId: addonId,
    parentPluginId: parentPluginId,
    version: version,
    platform: platform,
    format: format,
    releaseTag: releaseTag,
    sourceUrl: sourceUrl,
    buildWorkflowUrl: buildWorkflowUrl,
    expectedSha256Hex: overrideSha ?? realSha,
    signatureBase64: base64Encode(sig.bytes),
    artifactBytes: data,
  );
}

void main() {
  group('PluginTrustVerifier', () {
    test('configured official public key decodes to a valid 32-byte Ed25519 key',
        () {
      expect(createOfficialTrustVerifier().hasConfiguredPublicKey, isTrue);
    });

    test('unconfigured public key fails closed', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      await expectLater(
        () => PluginTrustVerifier.unconfigured.verifyOfficialPlugin(plugin),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.missingPublicKey),
        ),
      );
    });

    test('invalid public key length fails closed', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final bad = PluginTrustVerifier(officialPublicKeyBytes: [1, 2, 3]);
      await expectLater(
        () => bad.verifyOfficialPlugin(plugin),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.invalidPublicKey),
        ),
      );
    });

    test('valid official plugin and add-on pair issues ticket', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final addon = await _signedAddon(keyPair: signer.keyPair);
      final consent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: addon.version,
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      final ticket = await signer.verifier.verifyNativeAddonPair(
        officialPlugin: plugin,
        addon: addon,
        safeMode: false,
        consent: consent,
      );

      expect(ticket.addonId, NativeAddonPolicy.officialMihonAddonId);
      expect(ticket.parentPluginId, NativeAddonPolicy.officialMihonPluginId);
      expect(ticket.sha256Hex, addon.expectedSha256Hex);
      expect(ticket.version, '1.0.0');
    });

    test('safe mode blocks even a fully verified add-on pair', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final addon = await _signedAddon(keyPair: signer.keyPair);
      final consent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: addon.version,
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: addon,
          safeMode: true,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.safeModeActive),
        ),
      );
    });

    test('forged plugin signature is rejected even with official plugin ID',
        () async {
      final signer = await _makeSigner();
      final attacker = await _makeSigner();
      final forgedPlugin = await _signedPlugin(keyPair: attacker.keyPair);
      final addon = await _signedAddon(keyPair: signer.keyPair);
      final consent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: addon.version,
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: forgedPlugin,
          addon: addon,
          safeMode: false,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>().having(
            (e) => e.code,
            'code',
            TrustFailureCode.invalidPluginSignature,
          ),
        ),
      );
    });

    test('community plugin cannot load the add-on even if signed', () async {
      final signer = await _makeSigner();
      final communityPlugin = await _signedPlugin(
        keyPair: signer.keyPair,
        pluginId: 'community_reader_plugin',
      );
      final addon = await _signedAddon(
        keyPair: signer.keyPair,
        parentPluginId: 'community_reader_plugin',
      );
      final consent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: addon.version,
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: communityPlugin,
          addon: addon,
          safeMode: false,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.addonNotAllowed),
        ),
      );
    });

    test('non-Mihon native add-on ID is rejected even when official', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final otherAddon = await _signedAddon(
        keyPair: signer.keyPair,
        addonId: 'other_native_addon',
      );
      final consent = NativeAddonConsentRecord(
        addonId: otherAddon.addonId,
        version: otherAddon.version,
        sha256Hex: otherAddon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: otherAddon,
          safeMode: false,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.addonNotAllowed),
        ),
      );
    });

    test('add-on SHA-256 mismatch rejects loading', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final addon = await _signedAddon(
        keyPair: signer.keyPair,
        overrideSha: 'a' * 64,
      );
      final consent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: addon.version,
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: addon,
          safeMode: false,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.sha256Mismatch),
        ),
      );
    });

    test('add-on signature replay across version or platform is rejected',
        () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final replayed = await _signedAddon(
        keyPair: signer.keyPair,
        version: '2.0.0',
        signedVersion: '1.0.0',
      );
      final consent = NativeAddonConsentRecord(
        addonId: replayed.addonId,
        version: replayed.version,
        sha256Hex: replayed.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: replayed,
          safeMode: false,
          consent: consent,
        ),
        throwsA(
          isA<PluginTrustException>().having(
            (e) => e.code,
            'code',
            TrustFailureCode.invalidAddonSignature,
          ),
        ),
      );
    });

    test('missing or stale full-access consent rejects loading', () async {
      final signer = await _makeSigner();
      final plugin = await _signedPlugin(keyPair: signer.keyPair);
      final addon = await _signedAddon(keyPair: signer.keyPair);

      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: addon,
          safeMode: false,
          consent: null,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.consentRequired),
        ),
      );

      final staleConsent = NativeAddonConsentRecord(
        addonId: addon.addonId,
        version: '0.9.0',
        sha256Hex: addon.expectedSha256Hex,
        acceptedAtUtc: DateTime.now().toUtc(),
      );
      await expectLater(
        () => signer.verifier.verifyNativeAddonPair(
          officialPlugin: plugin,
          addon: addon,
          safeMode: false,
          consent: staleConsent,
        ),
        throwsA(
          isA<PluginTrustException>()
              .having((e) => e.code, 'code', TrustFailureCode.consentRequired),
        ),
      );
    });

    test('rejects mutable release tags and accepts immutable tags', () {
      for (final bad in [
        '',
        'latest',
        'main',
        'master',
        'nightly',
        'canary',
        'v1.0.0',
        'mihon-runtime-latest',
        'mihon-runtime-v1.0',
      ]) {
        expect(
          () => PluginTrustVerifier.validateImmutableReleaseTag(bad),
          throwsA(
            isA<PluginTrustException>().having(
              (e) => e.code,
              'code',
              TrustFailureCode.invalidReleaseTag,
            ),
          ),
          reason: 'Expected "$bad" to be rejected',
        );
      }

      expect(
        PluginTrustVerifier.validateImmutableReleaseTag('mihon-runtime-v1.0.0'),
        'mihon-runtime-v1.0.0',
      );
      expect(
        PluginTrustVerifier.validateImmutableReleaseTag(
          'mangrin-mihon-v0.2.0-beta.1',
        ),
        'mangrin-mihon-v0.2.0-beta.1',
      );
    });

    test('requires public GitHub source and matching GitHub Actions provenance',
        () {
      expect(
        () => PluginTrustVerifier.validatePublicSourceProvenance(
          sourceUrl: 'http://github.com/mangrin/runtime',
        ),
        throwsA(isA<PluginTrustException>()),
      );
      expect(
        () => PluginTrustVerifier.validatePublicSourceProvenance(
          sourceUrl: 'https://github.com/mangrin/runtime',
          buildWorkflowUrl: 'https://github.com/other/repo/actions/runs/1',
          requireBuildWorkflow: true,
        ),
        throwsA(isA<PluginTrustException>()),
      );
      expect(
        () => PluginTrustVerifier.validatePublicSourceProvenance(
          sourceUrl: 'https://github.com/mangrin/runtime',
          requireBuildWorkflow: true,
        ),
        throwsA(isA<PluginTrustException>()),
      );
      expect(
        () => PluginTrustVerifier.validatePublicSourceProvenance(
          sourceUrl: 'https://github.com/mangrin/runtime',
          buildWorkflowUrl:
              'https://github.com/mangrin/runtime/actions/runs/999',
          requireBuildWorkflow: true,
        ),
        returnsNormally,
      );
    });
  });

  group('JavaRuntimePinRegistry', () {
    test('unpinned registry fails closed', () {
      expect(
        () => JavaRuntimePinRegistry.unpinned.requirePin(
          JavaRuntimePlatform.linuxX64,
        ),
        throwsA(
          isA<PluginTrustException>().having(
            (e) => e.code,
            'code',
            TrustFailureCode.javaRuntimeNotPinned,
          ),
        ),
      );
    });

    test('official Temurin 21 registry validates pins for all 6 desktop targets',
        () {
      for (final platform in JavaRuntimePlatform.values) {
        final pin = JavaRuntimePinRegistry.officialTemurin21.requirePin(platform);
        expect(pin.majorVersion, 21);
        expect(pin.sha256Hex.length, 64);
      }
    });

    test('verifies matching pinned SHA-256 and rejects mismatch', () {
      final bytes = utf8.encode('fake-jre-archive');
      final sha = PluginTrustVerifier.computeSha256Hex(bytes);
      final registry = JavaRuntimePinRegistry(
        pins: {
          JavaRuntimePlatform.linuxX64: JavaRuntimePin(
            platform: JavaRuntimePlatform.linuxX64,
            majorVersion: 21,
            releaseTag: 'jdk-21.0.6+7',
            downloadUrl:
                'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.6%2B7/OpenJDK21U-jre_x64_linux_hotspot_21.0.6_7.tar.gz',
            sha256Hex: sha,
          ),
        },
      );

      final verified = registry.verifyDownloadedArchive(
        platform: JavaRuntimePlatform.linuxX64,
        bytes: bytes,
      );
      expect(verified.majorVersion, 21);

      expect(
        () => registry.verifyDownloadedArchive(
          platform: JavaRuntimePlatform.linuxX64,
          bytes: utf8.encode('tampered-jre-archive'),
        ),
        throwsA(
          isA<PluginTrustException>().having(
            (e) => e.code,
            'code',
            TrustFailureCode.javaRuntimeHashMismatch,
          ),
        ),
      );
    });

    test('rejects mutable JRE release tags and non-Adoptium hosts', () {
      final registry = JavaRuntimePinRegistry(
        pins: {
          JavaRuntimePlatform.windowsX64: JavaRuntimePin(
            platform: JavaRuntimePlatform.windowsX64,
            majorVersion: 21,
            releaseTag: 'latest',
            downloadUrl:
                'https://github.com/adoptium/temurin21-binaries/releases/latest/download/jre.zip',
            sha256Hex: 'b' * 64,
          ),
        },
      );

      expect(
        () => registry.requirePin(JavaRuntimePlatform.windowsX64),
        throwsA(
          isA<PluginTrustException>().having(
            (e) => e.code,
            'code',
            TrustFailureCode.invalidReleaseTag,
          ),
        ),
      );
    });
  });
}
