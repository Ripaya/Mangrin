import 'dart:async';
import 'dart:convert';

import 'package:flutter_qjs_next/flutter_qjs_next.dart';

import '../security/plugin_trust_models.dart';
import 'extendable_slot.dart';
import 'plugin_manifest.dart';
import 'plugin_permission_bridge.dart';

/// Isolated JavaScript runtime for a single Mangrin plugin backed by
/// `flutter_qjs_next`'s worker-isolate engine ([JsIsolateRuntime]).
///
/// Guarantees:
/// - Memory limit (`32 MiB` default per plugin).
/// - Per-call timeout (`3 s` default) and optional cumulative execution budget.
/// - Runs on a separate Dart isolate so crashing or looping JS never freezes
///   or crashes the app UI isolate.
/// - Only functions for granted permissions are registered inside the runtime.
/// - Refuses to start when Safe mode is active.
class JsPluginRuntime {
  JsPluginRuntime({
    required this.manifest,
    required this.scriptSource,
    required Set<PluginPermission> grantedPermissions,
    required this.isOfficialVerified,
    required this._storage,
    ExtendableSlotRegistry? slotRegistry,
    this.mihonBridge,
    this.memoryLimitBytes = defaultMemoryLimitBytes,
    this.callTimeout = defaultCallTimeout,
    this.executionBudget,
    this.onClipboardWrite,
    this.onLinkOpen,
    this.onShare,
    this.onNotify,
    this.onUiAction,
  })  : _grantedPermissions = Set.unmodifiable(grantedPermissions),
        _slotRegistry = slotRegistry ?? ExtendableSlotRegistry.shared;

  static const int defaultMemoryLimitBytes = 32 * 1024 * 1024;
  static const Duration defaultCallTimeout = Duration(seconds: 3);

  final PluginManifest manifest;
  final String scriptSource;
  final Set<PluginPermission> _grantedPermissions;
  final bool isOfficialVerified;
  final PluginStorageAdapter _storage;
  final ExtendableSlotRegistry _slotRegistry;
  final VerifiedMihonBridgeHandler? mihonBridge;
  final int memoryLimitBytes;
  final Duration callTimeout;
  final Duration? executionBudget;
  final Future<void> Function(String text)? onClipboardWrite;
  final Future<bool> Function(String url)? onLinkOpen;
  final Future<void> Function(String text)? onShare;
  final Future<void> Function(String title, String body)? onNotify;
  final Future<void> Function(String actionId)? onUiAction;

  JsIsolateRuntime? _runtime;
  bool _started = false;
  bool _disposed = false;

  Set<PluginPermission> get effectivePermissions =>
      PluginPermissionBridge.effectivePermissions(
        requested: manifest.permissions.toSet(),
        userGranted: _grantedPermissions,
        isOfficialVerified: isOfficialVerified,
      );

  bool get isStarted => _started && !_disposed && _runtime != null;
  bool get isDisposed => _disposed;

  /// Boots the isolated QuickJS runtime and evaluates the plugin script.
  Future<void> start({required bool safeMode}) async {
    if (safeMode) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Plugins are disabled.',
      );
    }
    if (_disposed) {
      throw StateError('Plugin runtime "${manifest.id}" is disposed.');
    }
    if (_started) return;

    final perms = effectivePermissions;
    final webApis = PluginPermissionBridge.buildWebApis(
      manifest: manifest,
      effectivePerms: perms,
      isOfficialVerified: isOfficialVerified,
    );
    final hostFunctions = PluginPermissionBridge.buildHostFunctions(
      manifest: manifest,
      effectivePerms: perms,
      isOfficialVerified: isOfficialVerified,
      storage: _storage,
      slotRegistry: _slotRegistry,
      mihonBridge: mihonBridge,
      onClipboardWrite: onClipboardWrite,
      onLinkOpen: onLinkOpen,
      onShare: onShare,
      onNotify: onNotify,
      onUiAction: onUiAction,
    );

    final runtime = JsIsolateRuntime(
      memoryLimit: memoryLimitBytes,
      callTimeout: callTimeout,
      executionBudget: executionBudget,
      webApis: webApis,
      hostFunctions: hostFunctions,
    );
    _runtime = runtime;

    try {
      await runtime.eval(
        scriptSource,
        sourceUrl: 'plugin:${manifest.id}/${manifest.entry}',
      );
      _started = true;
    } catch (e) {
      await _safeDisposeRuntime(runtime);
      _runtime = null;
      _started = false;
      rethrow;
    }
  }

  /// Calls an exported function on `globalThis.MangrinPlugin[method]` with
  /// JSON-serializable [args], returning the decoded JSON result.
  Future<dynamic> call(
    String method, [
    List<Object?> args = const [],
  ]) async {
    if (!isStarted || _runtime == null) {
      throw StateError('Plugin runtime "${manifest.id}" is not running.');
    }
    final methodJson = jsonEncode(method);
    final argsJson = jsonEncode(args);
    final expr = '''
(async () => {
  const api = globalThis.MangrinPlugin;
  if (!api || typeof api[$methodJson] !== 'function') {
    throw new Error('Missing plugin method: ' + $methodJson);
  }
  const res = await api[$methodJson](...$argsJson);
  return JSON.stringify(res === undefined ? null : res);
})()
''';
    final raw = await _runtime!.eval(expr);
    if (raw == null) return null;
    if (raw is String) {
      return raw.trim().isEmpty ? null : jsonDecode(raw);
    }
    return raw;
  }

  /// Evaluates a raw expression inside the sandbox (primarily for tests and
  /// diagnostics).
  Future<dynamic> evalDebug(String code) async {
    if (!isStarted || _runtime == null) {
      throw StateError('Plugin runtime "${manifest.id}" is not running.');
    }
    return _runtime!.eval(code);
  }

  /// Interrupts a looping or hung plugin immediately.
  void interrupt([String reason = 'interrupted']) {
    _runtime?.interrupt(reason);
  }

  Future<void> _safeDisposeRuntime(JsIsolateRuntime runtime) async {
    try {
      await runtime.dispose(grace: const Duration(milliseconds: 250));
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _started = false;
    _slotRegistry.clearForPlugin(manifest.id);
    final rt = _runtime;
    _runtime = null;
    if (rt != null) {
      await _safeDisposeRuntime(rt);
    }
  }
}
