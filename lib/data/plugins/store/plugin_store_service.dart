import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../runtime/desktop_jvm_sidecar.dart';
import '../runtime/extendable_slot.dart';
import '../runtime/js_plugin_runtime.dart';
import '../runtime/plugin_manifest.dart';
import '../runtime/plugin_permission_bridge.dart';
import '../runtime/plugin_zip_installer.dart';
import '../security/native_addon_host_service.dart';
import '../security/official_signing_key.dart';
import '../security/plugin_trust_models.dart';
import '../security/plugin_trust_verifier.dart';
import 'plugin_store_models.dart';

/// Manages fetching official/community plugin indexes (using `dio`), lazy
/// README/CHANGELOG fetches, verified download/install/update/remove, paired
/// official Mihon add-on verification & loading, runtime lifecycle, safe mode,
/// and disabled-version enforcement.
///
/// Security invariants:
/// - **No unsigned bypass in release mode** (fails closed whenever the owner's
///   Ed25519 public key is not configured).
/// - Every paired native add-on load re-verifies the official plugin's Ed25519
///   signature, allowlist, immutable release tag, public GitHub Actions
///   provenance, add-on SHA-256, add-on Ed25519 signature, full-access user
///   consent, and Safe mode.
/// - Community plugins can never appear or install unless the verified official
///   community store plugin (`mangrin_community_store`) is installed, and they
///   can never receive official status or official-only permissions.
/// - Safe mode prevents starting any JS plugin runtime or native add-on.
class PluginStoreService extends ChangeNotifier {
  PluginStoreService({
    Dio? dio,
    PluginTrustVerifier? verifier,
    ExtendableSlotRegistry? slotRegistry,
    NativeAddonHostService? addonHost,
    this._desktopSidecar,
    this.officialIndexUrl = defaultOfficialIndexUrl,
    bool Function()? isSafeMode,
    this._supportDirProvider,
    this._prefs,
    this._isAndroidOverride,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 40),
                followRedirects: true,
                maxRedirects: 5,
              ),
            ),
        _verifier = verifier ?? createOfficialTrustVerifier(),
        _slotRegistry = slotRegistry ?? ExtendableSlotRegistry.shared,
        _addonHost = addonHost ?? NativeAddonHostService.shared,
        _isSafeMode = isSafeMode ?? (() => false);

  static final PluginStoreService shared = PluginStoreService();

  /// Official index URL on GitHub (published only once the owner approves
  /// creating/pushing the remote repository).
  static const String defaultOfficialIndexUrl =
      'https://raw.githubusercontent.com/Ripaya/Mangrin-Plugins/main/index.json';

  static const String communityStorePluginId = 'mangrin_community_store';
  static const String _storageKey = 'mangrin_js_plugins_registry_v1';

  final Dio _dio;
  final PluginTrustVerifier _verifier;
  final ExtendableSlotRegistry _slotRegistry;
  final NativeAddonHostService _addonHost;
  DesktopJvmSidecar? _desktopSidecar;
  final String officialIndexUrl;
  bool Function() _isSafeMode;
  final Future<Directory> Function()? _supportDirProvider;
  SharedPreferences? _prefs;
  final bool? _isAndroidOverride;

  bool get _isAndroid => _isAndroidOverride ?? Platform.isAndroid;
  bool get _isDesktop =>
      !_isAndroid && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  bool _loaded = false;
  bool _loadingIndex = false;
  String? _lastError;
  PluginStoreIndex? _officialIndex;
  final Map<String, InstalledPluginRecord> _installed = {};
  final Map<String, JsPluginRuntime> _runtimes = {};
  final Map<String, String> _readmeCache = {};
  final Map<String, String> _changelogCache = {};

  bool get isLoaded => _loaded;
  bool get isLoadingIndex => _loadingIndex;
  String? get lastError => _lastError;
  PluginStoreIndex? get officialIndex => _officialIndex;
  List<InstalledPluginRecord> get installedPlugins =>
      List.unmodifiable(_installed.values);
  bool get hasConfiguredSigningKey => _verifier.hasConfiguredPublicKey;
  bool get isCommunityStoreInstalled =>
      _installed[communityStorePluginId]?.isOfficialVerified == true;
  bool get isSafeModeActive => _isSafeMode();
  NativeAddonHostService get addonHost => _addonHost;
  DesktopJvmSidecar? get desktopSidecar => _desktopSidecar;

  /// Attaches the persisted app Safe mode flag provider (called once at
  /// startup from `main.dart` and by `MahomiScreen`).
  void bindSafeModeProvider(bool Function() provider) {
    _isSafeMode = provider;
    _addonHost.bindSafeModeProvider(provider);
  }

  InstalledPluginRecord? installedById(String id) => _installed[id];
  JsPluginRuntime? runtimeFor(String id) => _runtimes[id];

  /// Validates that [rawUrl] uses HTTPS without embedded credentials.
  static Uri requireHttpsUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.invalidSourceProvenance,
        'Plugin downloads must use HTTPS without embedded credentials.',
      );
    }
    return uri;
  }

  Future<Directory> _resolveSupportDir() async {
    final override = _supportDirProvider;
    if (override != null) return override();
    return getApplicationSupportDirectory();
  }

  Future<Directory> _pluginsDir() async {
    final root = await _resolveSupportDir();
    final dir = Directory(p.join(root.path, 'mangrin_js_plugins'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<Directory> _pluginDataDir() async {
    final root = await _resolveSupportDir();
    final dir = Directory(p.join(root.path, 'mangrin_js_plugin_data'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<Directory> _verifiedAddonsCacheDir() async {
    final root = await _resolveSupportDir();
    final dir = Directory(p.join(root.path, 'mangrin_verified_addons'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<DesktopJvmSidecar> _ensureDesktopSidecar() async {
    final existing = _desktopSidecar;
    if (existing != null) return existing;
    final root = await _resolveSupportDir();
    final created = DesktopJvmSidecar(
      runtimeRootDir: Directory(p.join(root.path, 'mangrin_desktop_jvm')),
      dio: _dio,
    );
    _desktopSidecar = created;
    return created;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final rec = InstalledPluginRecord.fromJson(
                Map<String, dynamic>.from(item),
              );
              _installed[rec.manifest.id] = rec;
            }
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final payload = jsonEncode(
        _installed.values.map((r) => r.toJson()).toList(growable: false),
      );
      await _prefs!.setString(_storageKey, payload);
    } catch (_) {}
  }

  /// Fetches the official `index.json` using `dio`.
  Future<PluginStoreIndex> fetchOfficialIndex({String? urlOverride}) async {
    _loadingIndex = true;
    _lastError = null;
    notifyListeners();
    try {
      final uri = requireHttpsUrl(urlOverride ?? officialIndexUrl);
      final response = await _dio.getUri<String>(
        uri,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data ?? '';
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException('Official plugin index must be a JSON object.');
      }
      final index = PluginStoreIndex.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      _officialIndex = index;
      // Disable any installed version revoked by the index.
      for (final rec in _installed.values.toList()) {
        if (index.isVersionDisabled(rec.manifest.id, rec.manifest.version)) {
          await stopPlugin(rec.manifest.id);
          _installed[rec.manifest.id] = rec.copyWith(enabled: false);
        }
      }
      await _persist();
      return index;
    } catch (e) {
      _lastError = e is PluginTrustException
          ? e.message
          : 'Could not load official plugin store index.';
      rethrow;
    } finally {
      _loadingIndex = false;
      notifyListeners();
    }
  }

  /// Lazily fetches a plugin's README text when the user opens its details.
  Future<String?> fetchReadme(PluginIndexEntry entry) async {
    final url = entry.readmeUrl;
    if (url == null || url.trim().isEmpty) return null;
    final key = '${entry.id}@${entry.version}';
    if (_readmeCache.containsKey(key)) return _readmeCache[key];
    final response = await _dio.getUri<String>(
      requireHttpsUrl(url),
      options: Options(responseType: ResponseType.plain),
    );
    final text = response.data;
    if (text != null) _readmeCache[key] = text;
    return text;
  }

  /// Lazily fetches a plugin's CHANGELOG text when the user opens its details.
  Future<String?> fetchChangelog(PluginIndexEntry entry) async {
    final url = entry.changelogUrl;
    if (url == null || url.trim().isEmpty) return null;
    final key = '${entry.id}@${entry.version}';
    if (_changelogCache.containsKey(key)) return _changelogCache[key];
    final response = await _dio.getUri<String>(
      requireHttpsUrl(url),
      options: Options(responseType: ResponseType.plain),
    );
    final text = response.data;
    if (text != null) _changelogCache[key] = text;
    return text;
  }

  /// Downloads bytes over HTTPS using `dio`.
  Future<Uint8List> downloadBytes(String rawUrl) async {
    final uri = requireHttpsUrl(rawUrl);
    final response = await _dio.getUri<List<int>>(
      uri,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.hostError,
        'Downloaded file was empty.',
      );
    }
    return Uint8List.fromList(data);
  }

  String _platformKey() => _isAndroid ? 'android' : 'desktop';

  NativeAddonFormat _addonFormatFor(String platformKey) =>
      platformKey == 'android'
          ? NativeAddonFormat.androidApk
          : NativeAddonFormat.desktopJar;

  /// Installs or updates an official plugin after verifying SHA-256 hash and
  /// Ed25519 signature. If the plugin declares a paired official-only native
  /// add-on, also downloads, verifies the full pair + full-access consent, and
  /// loads the add-on before marking the plugin installed.
  Future<InstalledPluginRecord> installOfficialPlugin({
    required PluginIndexEntry entry,
    required Set<PluginPermission> approvedPermissions,
    NativeAddonConsentRecord? addonConsent,
    Uint8List? preDownloadedZipBytes,
    Uint8List? preDownloadedAddonBytes,
  }) async {
    await load();
    if (_isSafeMode()) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Installing or loading plugins is blocked.',
      );
    }
    if (entry.disabled ||
        (_officialIndex?.isVersionDisabled(entry.id, entry.version) ?? false)) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'This plugin version has been disabled in the official index.',
      );
    }

    final zipBytes = preDownloadedZipBytes ?? await downloadBytes(entry.downloadUrl);
    final prev = _installed[entry.id];
    final installer = PluginZipInstaller(
      pluginsRootDir: await _pluginsDir(),
      verifier: _verifier,
    );

    final result = await installer.installFromZipBytes(
      zipBytes: zipBytes,
      expectedPluginId: entry.id,
      expectedVersion: entry.version,
      expectedSha256Hex: entry.sha256Hex,
      requireOfficialSignature: true,
      releaseTag: entry.releaseTag,
      sourceUrl: entry.sourceUrl,
      signatureBase64: entry.signatureBase64,
      previouslyGrantedPermissions: prev?.grantedPermissions ?? const {},
    );

    // Enforce permission re-approval if an update asks for any new permission.
    final added = newlyRequestedPermissions(
      previous: prev?.grantedPermissions ?? const {},
      next: result.manifest.permissions,
    );
    final missingApproval = added
        .where((perm) => !approvedPermissions.contains(perm))
        .toList();
    if (missingApproval.isNotEmpty) {
      throw PluginTrustException(
        TrustFailureCode.consentRequired,
        'Approve the new permissions before updating "${entry.name}".',
      );
    }

    // Persist exact signed plugin package zip so subsequent restarts can
    // re-verify the plugin signature before ever loading the native add-on.
    final savedZipFile = File(p.join(result.installDir.path, 'package.zip'));
    await savedZipFile.writeAsBytes(zipBytes, flush: true);

    String? savedAddonPath;
    String? savedAddonPlatform;
    String? savedAddonSha;
    final addonDesc = entry.nativeAddon ?? result.manifest.nativeAddon;
    if (addonDesc != null) {
      final platformKey = _platformKey();
      final artifact = addonDesc.artifacts[platformKey];
      if (artifact == null) {
        throw PluginTrustException(
          TrustFailureCode.platformUnsupported,
          'No verified add-on artifact is published for $platformKey yet.',
        );
      }
      final addonBytes =
          preDownloadedAddonBytes ?? await downloadBytes(artifact.downloadUrl);

      final pluginEnvelope = OfficialPluginEnvelope(
        pluginId: result.manifest.id,
        version: result.manifest.version,
        releaseTag: entry.releaseTag,
        sourceUrl: entry.sourceUrl,
        artifactSha256Hex: result.sha256Hex,
        signatureBase64: entry.signatureBase64,
        artifactBytes: zipBytes,
      );
      final addonEnvelope = NativeAddonEnvelope(
        addonId: addonDesc.addonId,
        parentPluginId: result.manifest.id,
        version: addonDesc.version,
        platform: platformKey,
        format: _addonFormatFor(platformKey),
        releaseTag: addonDesc.releaseTag,
        sourceUrl: addonDesc.sourceUrl,
        buildWorkflowUrl: addonDesc.buildWorkflowUrl,
        expectedSha256Hex: artifact.sha256Hex,
        signatureBase64: artifact.signatureBase64,
        artifactBytes: addonBytes,
      );

      // Verify full pair + allowlist + provenance + SHA-256 + Ed25519 + consent
      // + Safe mode BEFORE writing any add-on artifact to disk.
      final ticket = await _verifier.verifyNativeAddonPair(
        officialPlugin: pluginEnvelope,
        addon: addonEnvelope,
        safeMode: _isSafeMode(),
        consent: addonConsent,
      );

      if (_isAndroid) {
        await _addonHost.verifyAndLoad(
          officialPlugin: pluginEnvelope,
          addon: addonEnvelope,
          consent: addonConsent,
        );
      } else if (_isDesktop) {
        final sidecar = await _ensureDesktopSidecar();
        await sidecar.startVerified(
          ticket: ticket,
          jarBytes: addonBytes,
          safeMode: _isSafeMode(),
        );
      } else {
        throw const PluginTrustException(
          TrustFailureCode.platformUnsupported,
          'Native add-on is not supported on this platform.',
        );
      }

      // Persist verified artifact copy for restart re-verification.
      final addonsDir = await _verifiedAddonsCacheDir();
      final ext = platformKey == 'android' ? 'apk' : 'jar';
      final addonFile = File(
        p.join(addonsDir.path, '${ticket.addonId}_${ticket.version}.$ext'),
      );
      await addonFile.writeAsBytes(addonBytes, flush: true);
      savedAddonPath = addonFile.path;
      savedAddonPlatform = platformKey;
      savedAddonSha = ticket.sha256Hex;
    }

    final rec = InstalledPluginRecord(
      manifest: result.manifest,
      installPath: result.installDir.path,
      sha256Hex: result.sha256Hex,
      isOfficialVerified: result.isOfficialVerified,
      enabled: true,
      grantedPermissions: Set.unmodifiable(
        result.manifest.permissions.where(approvedPermissions.contains),
      ),
      isCommunity: false,
      releaseTag: entry.releaseTag,
      signatureBase64: entry.signatureBase64,
      addonConsent: addonConsent,
      addonArtifactPath: savedAddonPath,
      addonPlatform: savedAddonPlatform,
      addonSha256Hex: savedAddonSha,
      nativeAddon: addonDesc,
    );
    _installed[entry.id] = rec;
    await _persist();
    notifyListeners();
    return rec;
  }

  /// Re-verifies and loads an already-installed official native add-on (e.g.
  /// after app restart). Fails closed if Safe mode is active, any signature or
  /// hash fails, or consent no longer matches.
  Future<void> ensureAddonLoaded(String pluginId) async {
    await load();
    if (_isSafeMode()) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Native add-ons are disabled.',
      );
    }
    final rec = _installed[pluginId];
    if (rec == null || !rec.enabled || !rec.isOfficialVerified) {
      throw const PluginTrustException(
        TrustFailureCode.addonNotAllowed,
        'Official plugin is not installed or verified.',
      );
    }
    final addonDesc = rec.nativeAddon ?? rec.manifest.nativeAddon;
    final platformKey = _platformKey();
    final artifact = addonDesc?.artifacts[platformKey];
    if (addonDesc == null || artifact == null) {
      throw const PluginTrustException(
        TrustFailureCode.platformUnsupported,
        'No verified add-on artifact is configured for this platform.',
      );
    }

    if (_isAndroid) {
      final status = await _addonHost.getStatus(addonId: addonDesc.addonId);
      if (status.loaded &&
          status.version == addonDesc.version &&
          status.sha256Hex?.toLowerCase() == artifact.sha256Hex.toLowerCase()) {
        return;
      }
    } else if (_isDesktop && _desktopSidecar?.isRunning == true) {
      if (_desktopSidecar!.loadedVersion == addonDesc.version &&
          _desktopSidecar!.loadedSha256?.toLowerCase() ==
              artifact.sha256Hex.toLowerCase()) {
        return;
      }
    }

    final zipFile = File(p.join(rec.installPath, 'package.zip'));
    final addonFile = rec.addonArtifactPath != null
        ? File(rec.addonArtifactPath!)
        : null;
    if (!zipFile.existsSync() || addonFile == null || !addonFile.existsSync()) {
      throw const PluginTrustException(
        TrustFailureCode.hostError,
        'Verified plugin or add-on files are missing; reinstall required.',
      );
    }

    final zipBytes = await zipFile.readAsBytes();
    final addonBytes = await addonFile.readAsBytes();
    final pluginEnvelope = OfficialPluginEnvelope(
      pluginId: rec.manifest.id,
      version: rec.manifest.version,
      releaseTag: rec.releaseTag ?? '',
      sourceUrl: rec.manifest.sourceUrl,
      artifactSha256Hex: rec.sha256Hex,
      signatureBase64: rec.signatureBase64 ?? '',
      artifactBytes: zipBytes,
    );
    final addonEnvelope = NativeAddonEnvelope(
      addonId: addonDesc.addonId,
      parentPluginId: rec.manifest.id,
      version: addonDesc.version,
      platform: platformKey,
      format: _addonFormatFor(platformKey),
      releaseTag: addonDesc.releaseTag,
      sourceUrl: addonDesc.sourceUrl,
      buildWorkflowUrl: addonDesc.buildWorkflowUrl,
      expectedSha256Hex: artifact.sha256Hex,
      signatureBase64: artifact.signatureBase64,
      artifactBytes: addonBytes,
    );

    final ticket = await _verifier.verifyNativeAddonPair(
      officialPlugin: pluginEnvelope,
      addon: addonEnvelope,
      safeMode: _isSafeMode(),
      consent: rec.addonConsent,
    );

    if (_isAndroid) {
      await _addonHost.verifyAndLoad(
        officialPlugin: pluginEnvelope,
        addon: addonEnvelope,
        consent: rec.addonConsent,
      );
    } else if (_isDesktop) {
      final sidecar = await _ensureDesktopSidecar();
      await sidecar.startVerified(
        ticket: ticket,
        jarBytes: addonBytes,
        safeMode: _isSafeMode(),
      );
    }
  }

  /// Forwards a verified RPC call from the official `mangrin_mihon` plugin to
  /// either the Android `NativeAddonHost` or the desktop `DesktopJvmSidecar`.
  Future<String> invokeVerifiedMihonAddon(String method, String argsJson) async {
    if (_isSafeMode()) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Native add-ons are disabled.',
      );
    }
    await ensureAddonLoaded(NativeAddonPolicy.officialMihonPluginId);
    if (_isAndroid) {
      return _addonHost.invokeAddon(
        parentPluginId: NativeAddonPolicy.officialMihonPluginId,
        addonId: NativeAddonPolicy.officialMihonAddonId,
        method: method,
        argsJson: argsJson,
      );
    }
    if (_isDesktop) {
      final sidecar = _desktopSidecar;
      if (sidecar == null || !sidecar.isRunning) {
        throw const PluginTrustException(
          TrustFailureCode.hostError,
          'Desktop Mihon sidecar is not running.',
        );
      }
      final decodedArgs = argsJson.trim().isEmpty
          ? const <String, Object?>{}
          : Map<String, Object?>.from(jsonDecode(argsJson) as Map);
      try {
        final data = await sidecar.call(method, decodedArgs);
        return jsonEncode({'ok': true, 'data': data});
      } catch (e) {
        return jsonEncode({'ok': false, 'error': e.toString()});
      }
    }
    throw const PluginTrustException(
      TrustFailureCode.platformUnsupported,
      'Mihon runtime add-on is not supported on this platform.',
    );
  }

  /// Starts an installed plugin in its own isolated QuickJS worker isolate.
  ///
  /// Refuses to start when Safe mode is active or if the version is disabled
  /// in the official index.
  Future<JsPluginRuntime> startPlugin(
    String pluginId, {
    VerifiedMihonBridgeHandler? mihonBridge,
  }) async {
    await load();
    if (_isSafeMode()) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Plugins are disabled.',
      );
    }
    final rec = _installed[pluginId];
    if (rec == null) {
      throw StateError('Plugin "$pluginId" is not installed.');
    }
    if (!rec.enabled) {
      throw StateError('Plugin "$pluginId" is disabled.');
    }
    if (_officialIndex?.isVersionDisabled(pluginId, rec.manifest.version) ??
        false) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'This plugin version is disabled in the official index.',
      );
    }
    final existing = _runtimes[pluginId];
    if (existing != null && existing.isStarted) return existing;

    final entryFile = File(p.join(rec.installPath, rec.manifest.entry));
    if (!entryFile.existsSync()) {
      throw StateError('Plugin entry script missing for "$pluginId".');
    }
    final scriptSource = await entryFile.readAsString();
    final storage = FilePluginStorageAdapter(await _pluginDataDir());

    final runtime = JsPluginRuntime(
      manifest: rec.manifest,
      scriptSource: scriptSource,
      grantedPermissions: rec.grantedPermissions,
      isOfficialVerified: rec.isOfficialVerified && !rec.isCommunity,
      storage: storage,
      slotRegistry: _slotRegistry,
      mihonBridge: (rec.isOfficialVerified &&
              !rec.isCommunity &&
              pluginId == NativeAddonPolicy.officialMihonPluginId)
          ? (mihonBridge ?? invokeVerifiedMihonAddon)
          : null,
    );
    await runtime.start(safeMode: _isSafeMode());
    _runtimes[pluginId] = runtime;
    return runtime;
  }

  Future<void> stopPlugin(String pluginId) async {
    final rt = _runtimes.remove(pluginId);
    if (rt != null) {
      await rt.dispose();
    } else {
      _slotRegistry.clearForPlugin(pluginId);
    }
    if (pluginId == NativeAddonPolicy.officialMihonPluginId) {
      if (_isAndroid) {
        try {
          await _addonHost.unloadAddon();
        } catch (_) {}
      }
      await _desktopSidecar?.stop();
    }
  }

  Future<void> stopAll() async {
    final ids = _runtimes.keys.toList();
    for (final id in ids) {
      await stopPlugin(id);
    }
    if (_isAndroid) {
      try {
        await _addonHost.unloadAddon();
      } catch (_) {}
    }
    await _desktopSidecar?.stop();
  }

  Future<void> setPluginEnabled(String pluginId, bool enabled) async {
    await load();
    final rec = _installed[pluginId];
    if (rec == null) return;
    _installed[pluginId] = rec.copyWith(enabled: enabled);
    if (!enabled) {
      await stopPlugin(pluginId);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> removePlugin(String pluginId) async {
    await load();
    await stopPlugin(pluginId);
    final rec = _installed.remove(pluginId);
    if (rec != null) {
      final dir = Directory(rec.installPath);
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
      if (rec.addonArtifactPath != null) {
        final addonFile = File(rec.addonArtifactPath!);
        if (addonFile.existsSync()) {
          try {
            addonFile.deleteSync();
          } catch (_) {}
        }
      }
      if (pluginId == NativeAddonPolicy.officialMihonPluginId && _isAndroid) {
        try {
          await _addonHost.removeAddon();
        } catch (_) {}
      }
    }
    await _persist();
    notifyListeners();
  }

  /// Records accepted full-access consent for the official Mihon add-on.
  Future<void> saveAddonConsent(
    String pluginId,
    NativeAddonConsentRecord consent,
  ) async {
    await load();
    final rec = _installed[pluginId];
    if (rec == null) return;
    _installed[pluginId] = rec.copyWith(addonConsent: consent);
    await _persist();
    notifyListeners();
  }
}
