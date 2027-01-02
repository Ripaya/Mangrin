import '../repositories/app_preferences_repository.dart';
import 'content_plugin.dart';
import 'extension_bridge_plugin.dart';
import 'mangrin_mihon_plugin.dart';
import 'remote_bundle_plugin.dart';

/// Collective registry for all content plugins in Mangrin.
///
/// Screens and routers interact exclusively with [PluginRegistry] /
/// [ContentPlugin] instead of hardcoding specific plugin names or classes.
class PluginRegistry {
  PluginRegistry({List<ContentPlugin>? plugins})
      : _plugins = plugins ??
            [
              ExtensionBridgePlugin(),
              RemoteBundlePlugin(),
              MangrinMihonPlugin(),
            ];

  static final PluginRegistry shared = PluginRegistry();

  final List<ContentPlugin> _plugins;

  /// All registered plugins in default display order.
  List<ContentPlugin> get plugins => List.unmodifiable(_plugins);

  ContentPlugin? byId(String id) {
    for (final p in _plugins) {
      if (p.id == id) return p;
    }
    return null;
  }

  ContentPlugin? byPriority(PluginPriority priority) {
    for (final p in _plugins) {
      if (p.priorityKey == priority) return p;
    }
    return null;
  }

  /// Dynamic display name for the remote bundle plugin (for Settings/About).
  String get bundlePluginName => byId('bundle')?.displayName ?? 'Source Bundle';

  /// Dynamic display name for the extension bridge plugin.
  String get extensionPluginName =>
      byId('mihon')?.displayName ?? 'Extensions';

  /// Resolves the plugin that explicitly owns [sourceId], if prefixed.
  ContentPlugin? ownerOfSourceId(String? sourceId) {
    if (sourceId == null || sourceId.trim().isEmpty) return null;
    for (final p in _plugins) {
      if (p.ownsSourceId(sourceId)) return p;
    }
    return null;
  }

  /// Returns registered plugins ordered with the user's prioritized plugin
  /// first (defaults to [PluginPriority.mihon]).
  List<ContentPlugin> orderedFor(AppPreferencesRepository? prefs) {
    final priority = prefs?.pluginPriority ?? PluginPriority.mihon;
    final primary = <ContentPlugin>[];
    final rest = <ContentPlugin>[];
    for (final p in _plugins) {
      if (p.priorityKey == priority) {
        primary.add(p);
      } else {
        rest.add(p);
      }
    }
    return [...primary, ...rest];
  }

  /// Returns enabled plugins ordered by user priority.
  List<ContentPlugin> enabledOrderedFor(AppPreferencesRepository? prefs) =>
      orderedFor(prefs)
          .where((p) => p.isEnabled(prefs))
          .toList(growable: false);

  /// Initializes all currently enabled plugins without eagerly downloading
  /// runtimes for disabled plugins.
  Future<void> ensureEnabledReady(
    AppPreferencesRepository? prefs, {
    bool allowDownload = false,
  }) async {
    for (final plugin in enabledOrderedFor(prefs)) {
      await plugin.ensureReady(allowDownload: allowDownload);
    }
  }
}
