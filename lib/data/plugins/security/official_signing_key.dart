import 'dart:convert';
import 'dart:typed_data';

import 'plugin_trust_verifier.dart';

/// Base64-encoded 32-byte raw Ed25519 **public** key owned by Mangrin.
///
/// Corresponds to the owner's dedicated offline Ed25519 release-signing
/// keypair stored outside all repositories (`~/.keys/mangrin-ed25519.pkcs8.b64`
/// must stay strictly private to the owner).
///
/// NEVER place a private key here or anywhere in a repository or CI.
const String kOfficialEd25519PublicKeyBase64 =
    '4CFxLkC/ml/dtM8T4OvqtMnWzzdRbqzIPrh9t7FlMBc=';

/// Builds the shared [PluginTrustVerifier] using
/// [kOfficialEd25519PublicKeyBase64]. Returns an unconfigured fail-closed
/// verifier if the constant is empty or malformed.
PluginTrustVerifier createOfficialTrustVerifier() {
  final raw = kOfficialEd25519PublicKeyBase64.trim();
  if (raw.isEmpty) return PluginTrustVerifier.unconfigured;
  try {
    final decoded = Uint8List.fromList(base64Decode(raw));
    if (decoded.length != 32) return PluginTrustVerifier.unconfigured;
    return PluginTrustVerifier(officialPublicKeyBytes: decoded);
  } on FormatException {
    return PluginTrustVerifier.unconfigured;
  }
}
