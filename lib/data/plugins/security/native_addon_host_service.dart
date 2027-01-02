import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'official_signing_key.dart';
import 'plugin_trust_models.dart';
import 'plugin_trust_verifier.dart';

/// Host-side status returned by the native add-on loader.
class NativeAddonHostStatus {
  const NativeAddonHostStatus({
    required this.loaded,
    this.addonId,
    this.version,
    this.sha256Hex,
  });

  final bool loaded;
  final String? addonId;
  final String? version;
  final String? sha256Hex;

  factory NativeAddonHostStatus.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const NativeAddonHostStatus(loaded: false);
    return NativeAddonHostStatus(
      loaded: map['loaded'] == true,
      addonId: map['addonId'] as String?,
      version: map['version'] as String?,
      sha256Hex: map['sha256Hex'] as String?,
    );
  }
}

/// Thin platform-channel client for Mangrin's independent AGPL-3.0 native
/// add-on host (`manga.grin/native_addon_host`).
///
/// Completely separate from the existing built-in `DartotsuExtensionBridge`
/// (`aniyomiExtensionBridge`), so both can coexist without conflicts.
class NativeAddonHostService {
  NativeAddonHostService({
    required this._verifier,
    required this._isSafeMode,
    MethodChannel? channel,
    this._stagingDirProvider,
    this._isAndroidOverride,
  }) : _channel =
            channel ?? const MethodChannel(NativeAddonPolicy.hostMethodChannel);

  static final NativeAddonHostService shared = NativeAddonHostService(
    verifier: createOfficialTrustVerifier(),
    isSafeMode: () => false,
  );

  final PluginTrustVerifier _verifier;
  bool Function() _isSafeMode;
  final MethodChannel _channel;
  final Future<Directory> Function()? _stagingDirProvider;
  final bool? _isAndroidOverride;

  void bindSafeModeProvider(bool Function() provider) {
    _isSafeMode = provider;
  }

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;

  Future<Directory> _resolveStagingDir() async {
    final override = _stagingDirProvider;
    if (override != null) return override();
    final cache = await getTemporaryDirectory();
    final dir = Directory('${cache.path}/mangrin_addon_staging');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Verifies the full trust chain (safe mode off, official plugin signature,
  /// allowlist, provenance, add-on SHA-256, add-on signature, full-access
  /// consent), stages the verified bytes into app-private cache, and asks the
  /// Android native host to copy (owner-only readable), re-hash, and load it
  /// into an isolated class loader.
  Future<NativeAddonHostStatus> verifyAndLoad({
    required OfficialPluginEnvelope officialPlugin,
    required NativeAddonEnvelope addon,
    required NativeAddonConsentRecord? consent,
  }) async {
    final ticket = await _verifier.verifyNativeAddonPair(
      officialPlugin: officialPlugin,
      addon: addon,
      safeMode: _isSafeMode(),
      consent: consent,
    );

    if (!_isAndroid) {
      throw const PluginTrustException(
        TrustFailureCode.platformUnsupported,
        'Native add-on host loading is currently implemented for Android only; desktop JAR loading is pending step 2.',
      );
    }

    final stagingDir = await _resolveStagingDir();
    final safeName = '${ticket.addonId}_${ticket.version}.stage';
    final stagingFile = File('${stagingDir.path}/$safeName');
    try {
      await stagingFile.writeAsBytes(addon.artifactBytes, flush: true);
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'loadVerifiedAddon',
        {
          'addonId': ticket.addonId,
          'parentPluginId': ticket.parentPluginId,
          'version': ticket.version,
          'expectedSha256': ticket.sha256Hex,
          'stagingPath': stagingFile.path,
          'safeMode': _isSafeMode(),
        },
      );
      return NativeAddonHostStatus.fromMap(raw);
    } on PlatformException catch (e) {
      throw PluginTrustException(
        _mapPlatformCode(e.code),
        e.message ?? 'Native add-on host rejected the load request.',
      );
    } finally {
      if (stagingFile.existsSync()) {
        try {
          await stagingFile.delete();
        } catch (_) {}
      }
    }
  }

  Future<NativeAddonHostStatus> getStatus({
    String addonId = NativeAddonPolicy.officialMihonAddonId,
  }) async {
    if (!_isAndroid) return const NativeAddonHostStatus(loaded: false);
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'getStatus',
      {'addonId': addonId},
    );
    return NativeAddonHostStatus.fromMap(raw);
  }

  Future<void> unloadAddon({
    String addonId = NativeAddonPolicy.officialMihonAddonId,
  }) async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('unloadAddon', {'addonId': addonId});
  }

  Future<void> removeAddon({
    String addonId = NativeAddonPolicy.officialMihonAddonId,
  }) async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('removeAddon', {'addonId': addonId});
  }

  /// Invokes a method on the loaded official `mihon_runtime` add-on.
  ///
  /// Enforces Safe mode and the sole official-only plugin/add-on pair before
  /// crossing the platform channel.
  Future<String> invokeAddon({
    required String parentPluginId,
    required String addonId,
    required String method,
    required String argsJson,
  }) async {
    if (_isSafeMode()) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Native add-ons are disabled.',
      );
    }
    if (!NativeAddonPolicy.isAllowedPair(
      pluginId: parentPluginId,
      addonId: addonId,
    )) {
      throw const PluginTrustException(
        TrustFailureCode.addonNotAllowed,
        'Only the verified official Mihon plugin may invoke the official Mihon add-on.',
      );
    }
    if (!_isAndroid) {
      throw const PluginTrustException(
        TrustFailureCode.platformUnsupported,
        'Native host RPC is Android-only; desktop uses DesktopJvmSidecar.',
      );
    }
    try {
      final raw = await _channel.invokeMethod<String>(
        'invokeAddon',
        {
          'parentPluginId': parentPluginId,
          'addonId': addonId,
          'method': method,
          'argsJson': argsJson,
          'safeMode': _isSafeMode(),
        },
      );
      return raw ?? '{"ok":false,"error":"Empty host response"}';
    } on PlatformException catch (e) {
      throw PluginTrustException(
        _mapPlatformCode(e.code),
        e.message ?? 'Native add-on invocation failed.',
      );
    }
  }

  static TrustFailureCode _mapPlatformCode(String code) {
    switch (code) {
      case 'SAFE_MODE_ACTIVE':
        return TrustFailureCode.safeModeActive;
      case 'ADDON_NOT_ALLOWED':
        return TrustFailureCode.addonNotAllowed;
      case 'INVALID_SHA256':
        return TrustFailureCode.invalidSha256;
      case 'SHA256_MISMATCH':
        return TrustFailureCode.sha256Mismatch;
      case 'UNSAFE_PATH':
        return TrustFailureCode.unsafePath;
      default:
        return TrustFailureCode.hostError;
    }
  }
}
