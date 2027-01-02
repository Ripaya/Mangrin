import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import 'plugin_trust_models.dart';

/// Verifies official plugin signatures, official native add-on hashes and
/// signatures, immutable release tags, and public-source GitHub Actions
/// provenance.
///
/// Never embeds a private key. Ships with no default public key so all official
/// signature checks fail closed until the owner pins their real 32-byte Ed25519
/// public key.
class PluginTrustVerifier {
  PluginTrustVerifier({
    List<int>? officialPublicKeyBytes,
    Ed25519? algorithm,
    DateTime Function()? now,
  })  : _officialPublicKeyBytes = officialPublicKeyBytes == null
            ? null
            : Uint8List.fromList(officialPublicKeyBytes),
        _algorithm = algorithm ?? Ed25519(),
        _now = now ?? (() => DateTime.now().toUtc());

  /// Placeholder empty public key used until the owner pins their real key.
  /// Any verification against this verifier fails closed.
  static final PluginTrustVerifier unconfigured = PluginTrustVerifier();

  static final RegExp _sha256HexRe = RegExp(r'^[a-fA-F0-9]{64}$');
  static final RegExp _immutableTagRe = RegExp(
    r'^[a-z0-9][a-z0-9._-]*-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-(?:alpha|beta|rc)\.(0|[1-9][0-9]*))?$',
  );
  static final RegExp _safeVersionRe = RegExp(
    r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-(?:alpha|beta|rc)\.(0|[1-9][0-9]*))?$',
  );
  static const Set<String> _forbiddenTagTokens = {
    'latest',
    'main',
    'master',
    'head',
    'nightly',
    'canary',
    'edge',
    'dev',
    'develop',
    'snapshot',
  };

  final Uint8List? _officialPublicKeyBytes;
  final Ed25519 _algorithm;
  final DateTime Function() _now;

  bool get hasConfiguredPublicKey =>
      _officialPublicKeyBytes != null && _officialPublicKeyBytes.length == 32;

  /// Computes lowercase SHA-256 hex digest of [bytes].
  static String computeSha256Hex(List<int> bytes) {
    return crypto.sha256.convert(bytes).toString().toLowerCase();
  }

  /// Validates that [hex] is exactly 64 hexadecimal characters.
  static String normalizeSha256Hex(String hex) {
    final trimmed = hex.trim().toLowerCase();
    if (trimmed.isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.missingSha256,
        'SHA-256 hash is required.',
      );
    }
    if (!_sha256HexRe.hasMatch(trimmed)) {
      throw const PluginTrustException(
        TrustFailureCode.invalidSha256,
        'SHA-256 hash must be 64 hexadecimal characters.',
      );
    }
    return trimmed;
  }

  /// Constant-time string comparison for fixed-length hex digests.
  static bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    var diff = 0;
    for (var i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  /// Computes and verifies [bytes] against [expectedSha256Hex].
  static String verifySha256(List<int> bytes, String expectedSha256Hex) {
    final expected = normalizeSha256Hex(expectedSha256Hex);
    final actual = computeSha256Hex(bytes);
    if (!constantTimeEquals(actual, expected)) {
      throw const PluginTrustException(
        TrustFailureCode.sha256Mismatch,
        'Downloaded file hash did not match the expected SHA-256.',
      );
    }
    return actual;
  }

  /// Requires a strict immutable versioned release tag such as
  /// `mihon-runtime-v1.0.0` or `mangrin-mihon-v1.0.0-rc.1`.
  ///
  /// Rejects mutable tags like `latest`, `main`, `master`, `nightly`, etc.
  static String validateImmutableReleaseTag(String tag) {
    final trimmed = tag.trim();
    final lower = trimmed.toLowerCase();
    if (trimmed.isEmpty ||
        _forbiddenTagTokens.contains(lower) ||
        !_immutableTagRe.hasMatch(trimmed)) {
      throw const PluginTrustException(
        TrustFailureCode.invalidReleaseTag,
        'Release tag must be an immutable versioned tag (for example, name-v1.0.0).',
      );
    }
    return trimmed;
  }

  /// Validates a strict semantic version string (`MAJOR.MINOR.PATCH` with
  /// optional `alpha.N` / `beta.N` / `rc.N`).
  static String validateVersion(String version) {
    final trimmed = version.trim();
    if (!_safeVersionRe.hasMatch(trimmed)) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'Version must be a valid semantic version (for example, 1.0.0).',
      );
    }
    return trimmed;
  }

  /// Validates that [sourceUrl] points to a public HTTPS GitHub repository and
  /// [buildWorkflowUrl] (when required) points to a GitHub Actions workflow/run
  /// under the same repository.
  static void validatePublicSourceProvenance({
    required String sourceUrl,
    String? buildWorkflowUrl,
    bool requireBuildWorkflow = false,
  }) {
    final sourceUri = Uri.tryParse(sourceUrl.trim());
    if (sourceUri == null ||
        sourceUri.scheme.toLowerCase() != 'https' ||
        sourceUri.host.toLowerCase() != 'github.com' ||
        sourceUri.userInfo.isNotEmpty ||
        sourceUri.hasPort ||
        sourceUri.pathSegments.length < 2 ||
        sourceUri.pathSegments[0].isEmpty ||
        sourceUri.pathSegments[1].isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.invalidSourceProvenance,
        'Source link must be a public HTTPS GitHub repository URL.',
      );
    }

    if (requireBuildWorkflow || (buildWorkflowUrl?.trim().isNotEmpty ?? false)) {
      final workflowUri = Uri.tryParse(buildWorkflowUrl?.trim() ?? '');
      if (workflowUri == null ||
          workflowUri.scheme.toLowerCase() != 'https' ||
          workflowUri.host.toLowerCase() != 'github.com' ||
          workflowUri.userInfo.isNotEmpty ||
          workflowUri.hasPort ||
          workflowUri.pathSegments.length < 4 ||
          workflowUri.pathSegments[0].toLowerCase() !=
              sourceUri.pathSegments[0].toLowerCase() ||
          workflowUri.pathSegments[1].toLowerCase() !=
              sourceUri.pathSegments[1].toLowerCase() ||
          workflowUri.pathSegments[2].toLowerCase() != 'actions') {
        throw const PluginTrustException(
          TrustFailureCode.invalidSourceProvenance,
          'Add-on build provenance must reference a GitHub Actions run or workflow in the same public repository.',
        );
      }
    }
  }

  SimplePublicKey _requirePublicKey() {
    final bytes = _officialPublicKeyBytes;
    if (bytes == null || bytes.isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.missingPublicKey,
        'Official signing public key is not configured in this build.',
      );
    }
    if (bytes.length != 32) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPublicKey,
        'Official Ed25519 public key must be exactly 32 bytes.',
      );
    }
    return SimplePublicKey(bytes, type: KeyPairType.ed25519);
  }

  Uint8List _decodeSignatureBase64(
    String signatureBase64,
    TrustFailureCode failureCode,
    String label,
  ) {
    final trimmed = signatureBase64.trim();
    if (trimmed.isEmpty) {
      throw PluginTrustException(failureCode, '$label signature is missing.');
    }
    try {
      final decoded = base64Decode(trimmed);
      if (decoded.length != 64) {
        throw PluginTrustException(
          failureCode,
          '$label Ed25519 signature must be 64 bytes.',
        );
      }
      return decoded;
    } on FormatException {
      throw PluginTrustException(
        failureCode,
        '$label signature is not valid base64.',
      );
    }
  }

  Future<bool> _verifyEd25519({
    required String canonicalMessage,
    required Uint8List signatureBytes,
    required SimplePublicKey publicKey,
  }) {
    final signature = Signature(signatureBytes, publicKey: publicKey);
    return _algorithm.verify(
      utf8.encode(canonicalMessage),
      signature: signature,
    );
  }

  /// Verifies an official plugin release's version, immutable release tag,
  /// public source URL, SHA-256 hash, and Ed25519 signature.
  Future<String> verifyOfficialPlugin(OfficialPluginEnvelope plugin) async {
    final publicKey = _requirePublicKey();
    final pluginId = plugin.pluginId.trim();
    if (pluginId.isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'Official plugin ID is missing.',
      );
    }
    validateVersion(plugin.version);
    validateImmutableReleaseTag(plugin.releaseTag);
    validatePublicSourceProvenance(sourceUrl: plugin.sourceUrl);

    final actualSha = verifySha256(
      plugin.artifactBytes,
      plugin.artifactSha256Hex,
    );
    final sigBytes = _decodeSignatureBase64(
      plugin.signatureBase64,
      TrustFailureCode.invalidPluginSignature,
      'Official plugin',
    );
    final ok = await _verifyEd25519(
      canonicalMessage: plugin.canonicalPayload(actualSha),
      signatureBytes: sigBytes,
      publicKey: publicKey,
    );
    if (!ok) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginSignature,
        'Official plugin signature verification failed.',
      );
    }
    return actualSha;
  }

  /// Verifies the full trust chain required to load the official Mihon native
  /// add-on.
  ///
  /// Refuses to issue a ticket unless ALL of the following pass:
  /// 1. [safeMode] is `false`.
  /// 2. Official plugin envelope passes SHA-256 + Ed25519 verification.
  /// 3. `(pluginId, addonId)` matches the sole official-only allowlist entry.
  /// 4. Add-on version, immutable release tag, and GitHub Actions public-source
  ///    provenance are valid.
  /// 5. Add-on bytes match `expectedSha256Hex` (constant-time SHA-256).
  /// 6. Add-on Ed25519 signature verifies over its canonical payload.
  /// 7. User [consent] explicitly matches `(addonId, version, sha256Hex)`.
  Future<VerifiedNativeAddonTicket> verifyNativeAddonPair({
    required OfficialPluginEnvelope officialPlugin,
    required NativeAddonEnvelope addon,
    required bool safeMode,
    required NativeAddonConsentRecord? consent,
  }) async {
    if (safeMode) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Native add-ons are disabled.',
      );
    }

    // Never trust a plugin ID without verifying the plugin's own signature first.
    await verifyOfficialPlugin(officialPlugin);

    if (addon.parentPluginId.trim() != officialPlugin.pluginId.trim() ||
        !NativeAddonPolicy.isAllowedPair(
          pluginId: officialPlugin.pluginId.trim(),
          addonId: addon.addonId.trim(),
        )) {
      throw const PluginTrustException(
        TrustFailureCode.addonNotAllowed,
        'Only the verified official Mihon plugin may load the official Mihon add-on.',
      );
    }

    final version = validateVersion(addon.version);
    final releaseTag = validateImmutableReleaseTag(addon.releaseTag);
    validatePublicSourceProvenance(
      sourceUrl: addon.sourceUrl,
      buildWorkflowUrl: addon.buildWorkflowUrl,
      requireBuildWorkflow: true,
    );

    final actualSha = verifySha256(addon.artifactBytes, addon.expectedSha256Hex);
    final sigBytes = _decodeSignatureBase64(
      addon.signatureBase64,
      TrustFailureCode.invalidAddonSignature,
      'Native add-on',
    );
    final publicKey = _requirePublicKey();
    final sigOk = await _verifyEd25519(
      canonicalMessage: addon.canonicalPayload(actualSha),
      signatureBytes: sigBytes,
      publicKey: publicKey,
    );
    if (!sigOk) {
      throw const PluginTrustException(
        TrustFailureCode.invalidAddonSignature,
        'Native add-on signature verification failed.',
      );
    }

    if (consent == null ||
        !consent.matches(
          addonId: addon.addonId.trim(),
          version: version,
          sha256Hex: actualSha,
        )) {
      throw const PluginTrustException(
        TrustFailureCode.consentRequired,
        'Full-access warning must be accepted for this add-on version before loading.',
      );
    }

    return VerifiedNativeAddonTicket.issue(
      addonId: addon.addonId.trim(),
      parentPluginId: officialPlugin.pluginId.trim(),
      version: version,
      platform: addon.platform.trim().toLowerCase(),
      format: addon.format,
      releaseTag: releaseTag,
      sourceUrl: addon.sourceUrl.trim(),
      buildWorkflowUrl: addon.buildWorkflowUrl.trim(),
      sha256Hex: actualSha,
      verifiedAtUtc: _now(),
    );
  }
}
