import 'package:flutter/foundation.dart';

/// Machine-readable reason why plugin or native add-on verification/loading failed.
enum TrustFailureCode {
  safeModeActive,
  missingPublicKey,
  invalidPublicKey,
  invalidPluginManifest,
  invalidPluginSignature,
  addonNotAllowed,
  invalidReleaseTag,
  invalidSourceProvenance,
  missingSha256,
  invalidSha256,
  sha256Mismatch,
  invalidAddonSignature,
  addonVersionMismatch,
  consentRequired,
  unsafePath,
  platformUnsupported,
  hostError,
  javaRuntimeNotPinned,
  javaRuntimeHashMismatch,
}

/// Structured exception raised when any trust, provenance, consent, or safe-mode
/// gate rejects a plugin or native add-on.
class PluginTrustException implements Exception {
  const PluginTrustException(this.code, this.message);

  final TrustFailureCode code;
  final String message;

  @override
  String toString() => 'PluginTrustException(${code.name}): $message';
}

/// Immutable policy describing the sole official-only native add-on exception.
///
/// Community plugins may never request, invoke, or load native add-ons, and no
/// other native add-on ID is allowed by this policy.
class NativeAddonPolicy {
  const NativeAddonPolicy._();

  /// Official store Mihon JS plugin ID (distinct from the preloaded legacy
  /// built-in plugin `'mihon'` that uses `DartotsuExtensionBridge`).
  static const String officialMihonPluginId = 'mangrin_mihon';

  /// Sole allowed downloadable Kotlin/Java runtime add-on ID.
  static const String officialMihonAddonId = 'mihon_runtime';

  /// Dedicated platform channel (separate from `aniyomiExtensionBridge`).
  static const String hostMethodChannel = 'manga.grin/native_addon_host';

  static bool isAllowedPair({
    required String pluginId,
    required String addonId,
  }) {
    return pluginId == officialMihonPluginId && addonId == officialMihonAddonId;
  }
}

/// Supported artifact formats for the official Mihon runtime add-on.
enum NativeAddonFormat {
  androidApk('android_apk'),
  desktopJar('desktop_jar');

  const NativeAddonFormat(this.wireName);

  final String wireName;
}

/// Signed envelope for an official JavaScript plugin release.
@immutable
class OfficialPluginEnvelope {
  const OfficialPluginEnvelope({
    required this.pluginId,
    required this.version,
    required this.releaseTag,
    required this.sourceUrl,
    required this.artifactSha256Hex,
    required this.signatureBase64,
    required this.artifactBytes,
  });

  final String pluginId;
  final String version;
  final String releaseTag;
  final String sourceUrl;
  final String artifactSha256Hex;
  final String signatureBase64;
  final Uint8List artifactBytes;

  /// Canonical domain-separated bytes signed by the owner's Ed25519 key.
  String canonicalPayload(String verifiedSha256Hex) {
    return [
      'mangrin-official-plugin-v1',
      pluginId.trim(),
      version.trim(),
      releaseTag.trim(),
      verifiedSha256Hex.toLowerCase(),
    ].join('\n');
  }
}

/// Signed envelope for the official downloadable Kotlin/Java runtime add-on.
@immutable
class NativeAddonEnvelope {
  const NativeAddonEnvelope({
    required this.addonId,
    required this.parentPluginId,
    required this.version,
    required this.platform,
    required this.format,
    required this.releaseTag,
    required this.sourceUrl,
    required this.buildWorkflowUrl,
    required this.expectedSha256Hex,
    required this.signatureBase64,
    required this.artifactBytes,
  });

  final String addonId;
  final String parentPluginId;
  final String version;
  final String platform;
  final NativeAddonFormat format;
  final String releaseTag;
  final String sourceUrl;
  final String buildWorkflowUrl;
  final String expectedSha256Hex;
  final String signatureBase64;
  final Uint8List artifactBytes;

  /// Canonical domain-separated bytes signed by the owner's Ed25519 key.
  ///
  /// Binding the add-on ID, parent plugin ID, version, platform, format,
  /// release tag, and SHA-256 prevents replay across plugins, versions, or
  /// platforms.
  String canonicalPayload(String verifiedSha256Hex) {
    return [
      'mangrin-official-addon-v1',
      addonId.trim(),
      parentPluginId.trim(),
      version.trim(),
      platform.trim().toLowerCase(),
      format.wireName,
      releaseTag.trim(),
      verifiedSha256Hex.toLowerCase(),
    ].join('\n');
  }
}

/// Explicit user acceptance of the full-access warning, bound to the exact
/// add-on ID, version, and SHA-256 digest.
@immutable
class NativeAddonConsentRecord {
  const NativeAddonConsentRecord({
    required this.addonId,
    required this.version,
    required this.sha256Hex,
    required this.acceptedAtUtc,
  });

  final String addonId;
  final String version;
  final String sha256Hex;
  final DateTime acceptedAtUtc;

  bool matches({
    required String addonId,
    required String version,
    required String sha256Hex,
  }) {
    return this.addonId == addonId &&
        this.version == version &&
        this.sha256Hex.toLowerCase() == sha256Hex.toLowerCase();
  }
}

/// Proof returned by [PluginTrustVerifier.verifyNativeAddonPair] after every
/// required check passes (safe mode off, official plugin signature valid,
/// add-on allowlisted, provenance valid, SHA-256 valid, add-on signature valid,
/// and full-access consent granted).
@immutable
class VerifiedNativeAddonTicket {
  const VerifiedNativeAddonTicket._({
    required this.addonId,
    required this.parentPluginId,
    required this.version,
    required this.platform,
    required this.format,
    required this.releaseTag,
    required this.sourceUrl,
    required this.buildWorkflowUrl,
    required this.sha256Hex,
    required this.verifiedAtUtc,
  });

  final String addonId;
  final String parentPluginId;
  final String version;
  final String platform;
  final NativeAddonFormat format;
  final String releaseTag;
  final String sourceUrl;
  final String buildWorkflowUrl;
  final String sha256Hex;
  final DateTime verifiedAtUtc;

  static VerifiedNativeAddonTicket issue({
    required String addonId,
    required String parentPluginId,
    required String version,
    required String platform,
    required NativeAddonFormat format,
    required String releaseTag,
    required String sourceUrl,
    required String buildWorkflowUrl,
    required String sha256Hex,
    DateTime? verifiedAtUtc,
  }) {
    return VerifiedNativeAddonTicket._(
      addonId: addonId,
      parentPluginId: parentPluginId,
      version: version,
      platform: platform,
      format: format,
      releaseTag: releaseTag,
      sourceUrl: sourceUrl,
      buildWorkflowUrl: buildWorkflowUrl,
      sha256Hex: sha256Hex.toLowerCase(),
      verifiedAtUtc: (verifiedAtUtc ?? DateTime.now()).toUtc(),
    );
  }
}
