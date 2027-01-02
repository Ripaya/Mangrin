import 'dart:convert';
import 'dart:io';

import 'package:flutter_qjs_next/flutter_qjs_next.dart';

import '../security/plugin_trust_models.dart';
import 'extendable_slot.dart';
import 'plugin_manifest.dart';

/// Sandboxed key-value storage scoped strictly to a single plugin outside its
/// package folder (so updates preserve settings and data).
abstract interface class PluginStorageAdapter {
  Future<String?> get(String pluginId, String key);
  Future<void> set(String pluginId, String key, String value);
  Future<void> remove(String pluginId, String key);
  Future<List<String>> keys(String pluginId);
}

/// File-backed [PluginStorageAdapter] storing one JSON file per plugin under
/// `<rootDir>/<pluginId>/storage.json`.
class FilePluginStorageAdapter implements PluginStorageAdapter {
  FilePluginStorageAdapter(this._rootDir);

  final Directory _rootDir;
  final Map<String, Map<String, String>> _cache = {};

  static final RegExp _safeIdRe = RegExp(r'^[a-z][a-z0-9_]{2,48}$');

  File _fileFor(String pluginId) {
    if (!_safeIdRe.hasMatch(pluginId)) {
      throw ArgumentError('Unsafe plugin id: $pluginId');
    }
    return File('${_rootDir.path}/$pluginId/storage.json');
  }

  Future<Map<String, String>> _load(String pluginId) async {
    final cached = _cache[pluginId];
    if (cached != null) return cached;
    final file = _fileFor(pluginId);
    final map = <String, String>{};
    if (file.existsSync()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            map[entry.key.toString()] = entry.value.toString();
          }
        }
      } catch (_) {}
    }
    _cache[pluginId] = map;
    return map;
  }

  Future<void> _save(String pluginId, Map<String, String> map) async {
    final file = _fileFor(pluginId);
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(map), flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<String?> get(String pluginId, String key) async =>
      (await _load(pluginId))[key];

  @override
  Future<void> set(String pluginId, String key, String value) async {
    final map = await _load(pluginId);
    map[key] = value;
    await _save(pluginId, map);
  }

  @override
  Future<void> remove(String pluginId, String key) async {
    final map = await _load(pluginId);
    if (map.remove(key) != null) {
      await _save(pluginId, map);
    }
  }

  @override
  Future<List<String>> keys(String pluginId) async =>
      (await _load(pluginId)).keys.toList(growable: false);
}

/// Optional in-memory [PluginStorageAdapter] for tests.
class MemoryPluginStorageAdapter implements PluginStorageAdapter {
  final Map<String, Map<String, String>> _data = {};

  @override
  Future<String?> get(String pluginId, String key) async =>
      _data[pluginId]?[key];

  @override
  Future<void> set(String pluginId, String key, String value) async {
    _data.putIfAbsent(pluginId, () => {})[key] = value;
  }

  @override
  Future<void> remove(String pluginId, String key) async {
    _data[pluginId]?.remove(key);
  }

  @override
  Future<List<String>> keys(String pluginId) async =>
      _data[pluginId]?.keys.toList(growable: false) ?? const [];
}

/// Callback invoked by the official verified `mangrin_mihon` JS plugin when
/// forwarding commands to the verified `mihon_runtime` native add-on.
typedef VerifiedMihonBridgeHandler = Future<String> Function(
  String method,
  String jsonArgs,
);

/// Builds the exact QuickJS `JsWebApis` and `hostFunctions` map for a single
/// plugin.
///
/// Security invariant: functions for ungranted permissions are **never**
/// registered in the runtime. There is no backdoor to network, storage, UI,
/// or the Mihon native add-on.
class PluginPermissionBridge {
  const PluginPermissionBridge._();

  /// Effective permissions after stripping official-only permissions when the
  /// plugin is NOT cryptographically verified as official.
  static Set<PluginPermission> effectivePermissions({
    required Set<PluginPermission> requested,
    required Set<PluginPermission> userGranted,
    required bool isOfficialVerified,
  }) {
    final allowed = <PluginPermission>{};
    for (final p in requested) {
      if (!userGranted.contains(p)) continue;
      if (p.officialOnly && !isOfficialVerified) continue;
      allowed.add(p);
    }
    return Set.unmodifiable(allowed);
  }

  /// Checks whether [url] is permitted under the plugin's declared
  /// [networkDomains] or official-only `network.any` permission.
  ///
  /// Called on the initial request AND every redirect hop by `flutter_qjs_next`.
  static bool isUrlAllowed(
    Uri url, {
    required Set<PluginPermission> grantedPermissions,
    required List<String> declaredDomains,
    required bool isOfficialVerified,
  }) {
    final scheme = url.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return false;
    if (url.userInfo.isNotEmpty) return false;
    final host = url.host.trim().toLowerCase();
    if (host.isEmpty) return false;

    if (isOfficialVerified &&
        grantedPermissions.contains(PluginPermission.networkAny)) {
      return true;
    }
    if (!grantedPermissions.contains(PluginPermission.network)) {
      return false;
    }
    for (final raw in declaredDomains) {
      final domain = raw.trim().toLowerCase();
      if (domain.isEmpty) continue;
      if (domain.startsWith('*.')) {
        final suffix = domain.substring(2);
        if (suffix.isNotEmpty && (host == suffix || host.endsWith('.$suffix'))) {
          return true;
        }
      } else if (host == domain) {
        return true;
      }
    }
    return false;
  }

  /// Builds `JsWebApis` with `fetch` enabled **only** if `network` or
  /// verified official `network.any` is granted.
  static JsWebApis buildWebApis({
    required PluginManifest manifest,
    required Set<PluginPermission> effectivePerms,
    required bool isOfficialVerified,
    int maxResponseBytes = 16 * 1024 * 1024,
    int maxRedirects = 5,
    Duration connectionTimeout = const Duration(seconds: 20),
  }) {
    final hasNetwork = effectivePerms.contains(PluginPermission.network) ||
        (isOfficialVerified &&
            effectivePerms.contains(PluginPermission.networkAny));
    return JsWebApis(
      modules: const {
        JsWebModule.core,
        JsWebModule.encoding,
        JsWebModule.url,
        JsWebModule.crypto,
      },
      fetch: hasNetwork
          ? JsFetchOptions(
              allowUrl: (url) => isUrlAllowed(
                url,
                grantedPermissions: effectivePerms,
                declaredDomains: manifest.networkDomains,
                isOfficialVerified: isOfficialVerified,
              ),
              maxResponseBytes: maxResponseBytes,
              maxRedirects: maxRedirects,
              connectionTimeout: connectionTimeout,
            )
          : null,
    );
  }

  /// Builds the exact host-function map bound inside the plugin's isolated
  /// QuickJS runtime. Only granted capabilities appear here.
  static Map<String, Function> buildHostFunctions({
    required PluginManifest manifest,
    required Set<PluginPermission> effectivePerms,
    required bool isOfficialVerified,
    required PluginStorageAdapter storage,
    required ExtendableSlotRegistry slotRegistry,
    VerifiedMihonBridgeHandler? mihonBridge,
    Future<void> Function(String text)? onClipboardWrite,
    Future<bool> Function(String url)? onLinkOpen,
    Future<void> Function(String text)? onShare,
    Future<void> Function(String title, String body)? onNotify,
    Future<void> Function(String actionId)? onUiAction,
  }) {
    final fns = <String, Function>{};
    final pid = manifest.id;

    if (effectivePerms.contains(PluginPermission.storage)) {
      fns['mangrin_storage_get'] = (String key) async {
        return await storage.get(pid, key);
      };
      fns['mangrin_storage_set'] = (String key, String value) async {
        await storage.set(pid, key, value);
        return true;
      };
      fns['mangrin_storage_remove'] = (String key) async {
        await storage.remove(pid, key);
        return true;
      };
      fns['mangrin_storage_keys'] = () async {
        return jsonEncode(await storage.keys(pid));
      };
    }

    final canUi = effectivePerms.contains(PluginPermission.uiButton) ||
        effectivePerms.contains(PluginPermission.uiComponent) ||
        effectivePerms.contains(PluginPermission.uiSettings) ||
        effectivePerms.contains(PluginPermission.uiScreen) ||
        effectivePerms.contains(PluginPermission.uiPopup);
    if (canUi) {
      fns['mangrin_ui_register'] = (String slotId, String descriptorJson) {
        final decoded = jsonDecode(descriptorJson);
        if (decoded is! Map) return false;
        final contribution = PluginSlotContribution.fromMap(
          pluginId: pid,
          slotId: slotId,
          map: Map<String, dynamic>.from(decoded),
        );
        if (contribution == null) return false;
        final requiredPerm = switch (contribution.kind) {
          'button' => PluginPermission.uiButton,
          'badge' => PluginPermission.uiComponent,
          'section' => PluginPermission.uiSettings,
          _ => PluginPermission.uiComponent,
        };
        if (!effectivePerms.contains(requiredPerm) &&
            !effectivePerms.contains(PluginPermission.uiComponent)) {
          return false;
        }
        return slotRegistry.register(
          contribution: contribution,
          onAction: onUiAction,
        );
      };
      fns['mangrin_ui_clear'] = () {
        slotRegistry.clearForPlugin(pid);
        return true;
      };
    }

    if (effectivePerms.contains(PluginPermission.clipboardWrite) &&
        onClipboardWrite != null) {
      fns['mangrin_clipboard_write'] = (String text) async {
        await onClipboardWrite(text);
        return true;
      };
    }

    if (effectivePerms.contains(PluginPermission.linkOpen) &&
        onLinkOpen != null) {
      fns['mangrin_link_open'] = (String url) async {
        final uri = Uri.tryParse(url.trim());
        if (uri == null ||
            (uri.scheme.toLowerCase() != 'https' &&
                uri.scheme.toLowerCase() != 'http')) {
          return false;
        }
        return onLinkOpen(url.trim());
      };
    }

    if (effectivePerms.contains(PluginPermission.share) && onShare != null) {
      fns['mangrin_share'] = (String text) async {
        await onShare(text);
        return true;
      };
    }

    if (effectivePerms.contains(PluginPermission.notify) && onNotify != null) {
      fns['mangrin_notify'] = (String title, String body) async {
        await onNotify(title, body);
        return true;
      };
    }

    // Sole official-only native add-on bridge: strictly restricted to the
    // cryptographically verified official `mangrin_mihon` plugin AND only when
    // the caller supplied an active verified handler.
    if (isOfficialVerified &&
        pid == NativeAddonPolicy.officialMihonPluginId &&
        mihonBridge != null) {
      fns['mangrin_mihon_bridge'] = (String method, String argsJson) async {
        return mihonBridge(method, argsJson);
      };
    }

    return fns;
  }
}
