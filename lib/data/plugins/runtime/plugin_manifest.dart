import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Current Mangrin plugin API version (versioned from the first release).
const int kMangrinPluginApiVersion = 1;

/// All permissions defined in `MANGRIN_PLUGIN_SPEC.md` §5.
///
/// Official-only permissions can only ever be granted to plugins whose exact
/// release version passes Ed25519 signature verification — never from a
/// manifest field, repository URL, or community manager.
enum PluginPermission {
  // Standard permissions (any plugin, approved on install)
  uiButton('ui.button', 'Add buttons or menu items'),
  uiPopup('ui.popup', 'Show popups or dialogs'),
  uiComponent('ui.component', 'Add cards, sections, or interactive panels'),
  uiScreen('ui.screen', 'Add new screens'),
  uiSettings('ui.settings', 'Add settings pages'),
  uiModify('ui.modify', 'Hide, move, or replace parts of extendable screens'),
  theme('theme', 'Change app colours'),
  style('style', 'Change fonts and spacing'),
  layout('layout', 'Change screen layout'),
  readerRead('reader.read', 'See the currently open chapter and page'),
  readerControl('reader.control', 'Turn pages or change reading mode'),
  readerOverlay('reader.overlay', 'Draw layers over reader pages'),
  readerImage('reader.image', 'Process page images'),
  libraryRead('library.read', 'Read your library'),
  libraryWrite('library.write', 'Add, edit, or remove library items'),
  historyRead('history.read', 'Read your history and reading progress'),
  historyWrite('history.write', 'Change your history and reading progress'),
  sourceFetch('source.fetch', 'Fetch chapters and page images'),
  catalogFetch('catalog.fetch', 'Browse and search source catalogs'),
  network('network', 'Connect to the declared websites only'),
  storage('storage', 'Save the plugin\'s own settings and data'),
  fileImport('file.import', 'Import files you pick'),
  fileExport('file.export', 'Export files you pick'),
  clipboardWrite('clipboard.write', 'Copy text to the clipboard'),
  share('share', 'Open the share sheet'),
  linkOpen('link.open', 'Open links outside the app'),
  notify('notify', 'Show notifications'),
  background('background', 'Run scheduled background work'),
  download('download', 'Save chapters for offline reading'),
  pluginConnect('plugin.connect', 'Use features offered by other plugins'),

  // Official-only permissions
  uiOverride('ui.override', 'Replace screens or navigation', officialOnly: true),
  coreExtend('core.extend', 'Extend listed built-in features', officialOnly: true),
  contentRegister('content.register', 'Register new media types', officialOnly: true),
  networkAny('network.any', 'Connect to any website', officialOnly: true),
  dataBackup('data.backup', 'Export or restore app data', officialOnly: true),
  pluginManage('plugin.manage', 'Install, update, or remove plugins with confirmation', officialOnly: true),
  updateUrgent('update.urgent', 'Mark an update as urgent without forcing it', officialOnly: true);

  const PluginPermission(
    this.wireName,
    this.description, {
    this.officialOnly = false,
  });

  final String wireName;
  final String description;
  final bool officialOnly;

  static final Map<String, PluginPermission> _byWire = {
    for (final p in PluginPermission.values) p.wireName: p,
  };

  static PluginPermission? tryParse(String raw) => _byWire[raw.trim()];
}

/// SPDX license identifiers accepted as AGPL-3.0 compatible per spec §11.
/// GPL-2.0-only is intentionally excluded.
const Set<String> kAgplCompatibleLicenses = {
  'MIT',
  'Apache-2.0',
  'BSD-2-Clause',
  'BSD-3-Clause',
  'ISC',
  'MPL-2.0',
  'LGPL-3.0',
  'LGPL-3.0-only',
  'LGPL-3.0-or-later',
  'GPL-3.0',
  'GPL-3.0-only',
  'GPL-3.0-or-later',
  'AGPL-3.0',
  'AGPL-3.0-only',
  'AGPL-3.0-or-later',
  'Unlicense',
  'CC0-1.0',
};

/// Per-platform downloadable artifact descriptor for the official-only Mihon
/// native add-on inside a plugin manifest.
@immutable
class ManifestAddonArtifact {
  const ManifestAddonArtifact({
    required this.platform,
    required this.format,
    required this.downloadUrl,
    required this.sha256Hex,
    required this.signatureBase64,
    this.sizeBytes,
  });

  final String platform;
  final String format;
  final String downloadUrl;
  final String sha256Hex;
  final String signatureBase64;
  final int? sizeBytes;

  factory ManifestAddonArtifact.fromJson(
    String platform,
    Map<String, dynamic> json,
  ) {
    final format = (json['format'] as String?)?.trim() ?? '';
    final url = (json['url'] as String?)?.trim() ?? '';
    final sha = (json['sha256'] as String?)?.trim().toLowerCase() ?? '';
    final sig = (json['signature'] as String?)?.trim() ?? '';
    final size = json['sizeBytes'];
    if (format.isEmpty || url.isEmpty || sha.isEmpty || sig.isEmpty) {
      throw FormatException(
        'Invalid add-on artifact entry for platform "$platform".',
      );
    }
    return ManifestAddonArtifact(
      platform: platform.trim().toLowerCase(),
      format: format,
      downloadUrl: url,
      sha256Hex: sha,
      signatureBase64: sig,
      sizeBytes: size is num ? size.toInt() : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'format': format,
        'url': downloadUrl,
        'sha256': sha256Hex,
        'signature': signatureBase64,
        if (sizeBytes != null) 'sizeBytes': sizeBytes,
      };
}

/// Optional metadata describing the paired official-only native add-on.
@immutable
class ManifestAddonDescriptor {
  const ManifestAddonDescriptor({
    required this.addonId,
    required this.version,
    required this.releaseTag,
    required this.sourceUrl,
    required this.buildWorkflowUrl,
    required this.artifacts,
  });

  final String addonId;
  final String version;
  final String releaseTag;
  final String sourceUrl;
  final String buildWorkflowUrl;
  final Map<String, ManifestAddonArtifact> artifacts;

  factory ManifestAddonDescriptor.fromJson(Map<String, dynamic> json) {
    final addonId = (json['id'] as String?)?.trim() ?? '';
    final version = (json['version'] as String?)?.trim() ?? '';
    final releaseTag = (json['releaseTag'] as String?)?.trim() ?? '';
    final sourceUrl = (json['sourceUrl'] as String?)?.trim() ?? '';
    final buildWorkflowUrl = (json['buildWorkflowUrl'] as String?)?.trim() ?? '';
    final rawArtifacts = json['artifacts'];
    if (addonId.isEmpty ||
        version.isEmpty ||
        releaseTag.isEmpty ||
        sourceUrl.isEmpty ||
        buildWorkflowUrl.isEmpty ||
        rawArtifacts is! Map) {
      throw const FormatException('Invalid nativeAddon metadata in manifest.');
    }
    final parsed = <String, ManifestAddonArtifact>{};
    for (final entry in rawArtifacts.entries) {
      if (entry.value is Map) {
        final key = entry.key.toString().trim().toLowerCase();
        parsed[key] = ManifestAddonArtifact.fromJson(
          key,
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    return ManifestAddonDescriptor(
      addonId: addonId,
      version: version,
      releaseTag: releaseTag,
      sourceUrl: sourceUrl,
      buildWorkflowUrl: buildWorkflowUrl,
      artifacts: Map.unmodifiable(parsed),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': addonId,
        'version': version,
        'releaseTag': releaseTag,
        'sourceUrl': sourceUrl,
        'buildWorkflowUrl': buildWorkflowUrl,
        'artifacts': {
          for (final entry in artifacts.entries) entry.key: entry.value.toJson(),
        },
      };
}

/// Parsed `manifest.json` per `MANGRIN_PLUGIN_SPEC.md` §7.
@immutable
class PluginManifest {
  const PluginManifest({
    required this.id,
    required this.name,
    required this.description,
    required this.author,
    required this.version,
    required this.apiVersion,
    required this.minAppVersion,
    required this.permissions,
    required this.networkDomains,
    required this.category,
    required this.tags,
    required this.license,
    required this.sourceUrl,
    this.entry = 'main.js',
    this.icon = 'icon.png',
    this.coreExtendTargets = const [],
    this.releaseTag,
    this.nativeAddon,
  });

  final String id;
  final String name;
  final String description;
  final String author;
  final String version;
  final int apiVersion;
  final String minAppVersion;
  final List<PluginPermission> permissions;
  final List<String> networkDomains;
  final String category;
  final List<String> tags;
  final String license;
  final String sourceUrl;
  final String entry;
  final String icon;
  final List<String> coreExtendTargets;
  final String? releaseTag;
  final ManifestAddonDescriptor? nativeAddon;

  static final RegExp _idRe = RegExp(r'^[a-z][a-z0-9_]{2,48}$');

  bool get requestsOfficialPermissions =>
      permissions.any((p) => p.officialOnly);

  bool get hasCompatibleApiVersion => apiVersion == kMangrinPluginApiVersion;

  bool get hasAgplCompatibleLicense =>
      kAgplCompatibleLicenses.contains(license.trim());

  /// Parses raw JSON text into a validated [PluginManifest].
  static PluginManifest parse(String jsonText) {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map) {
      throw const FormatException('manifest.json must be a JSON object.');
    }
    return PluginManifest.fromJson(Map<String, dynamic>.from(decoded));
  }

  factory PluginManifest.fromJson(Map<String, dynamic> json) {
    String reqStr(String key) {
      final v = (json[key] as String?)?.trim() ?? '';
      if (v.isEmpty) {
        throw FormatException('manifest.json is missing required "$key".');
      }
      return v;
    }

    final id = reqStr('id');
    if (!_idRe.hasMatch(id)) {
      throw FormatException(
        'Invalid plugin id "$id". Use lowercase letters, digits, and underscores.',
      );
    }

    final apiRaw = json['apiVersion'];
    final apiVersion = apiRaw is num ? apiRaw.toInt() : 0;
    if (apiVersion <= 0) {
      throw const FormatException('manifest.json requires positive apiVersion.');
    }

    final rawPerms = json['permissions'];
    final perms = <PluginPermission>[];
    if (rawPerms is List) {
      for (final item in rawPerms) {
        final parsed = PluginPermission.tryParse(item.toString());
        if (parsed == null) {
          throw FormatException('Unknown permission "$item" in manifest.json.');
        }
        if (!perms.contains(parsed)) perms.add(parsed);
      }
    }

    final rawDomains = json['networkDomains'];
    final domains = <String>[
      if (rawDomains is List)
        for (final d in rawDomains)
          if (d.toString().trim().isNotEmpty) d.toString().trim().toLowerCase(),
    ];

    final rawTags = json['tags'];
    final tags = <String>[
      if (rawTags is List)
        for (final t in rawTags)
          if (t.toString().trim().isNotEmpty) t.toString().trim(),
    ];

    final rawExtendTargets = json['coreExtendTargets'];
    final coreExtendTargets = <String>[
      if (rawExtendTargets is List)
        for (final t in rawExtendTargets)
          if (t.toString().trim().isNotEmpty) t.toString().trim(),
    ];

    final entry = ((json['entry'] as String?)?.trim().isNotEmpty == true)
        ? (json['entry'] as String).trim()
        : 'main.js';
    final icon = ((json['icon'] as String?)?.trim().isNotEmpty == true)
        ? (json['icon'] as String).trim()
        : 'icon.png';

    // Reject path traversal in manifest entry/icon paths.
    for (final rel in [entry, icon]) {
      if (rel.startsWith('/') || rel.contains('\\') || rel.contains('..')) {
        throw FormatException('Unsafe relative path "$rel" in manifest.json.');
      }
    }

    ManifestAddonDescriptor? nativeAddon;
    if (json['nativeAddon'] is Map) {
      nativeAddon = ManifestAddonDescriptor.fromJson(
        Map<String, dynamic>.from(json['nativeAddon'] as Map),
      );
    }

    return PluginManifest(
      id: id,
      name: reqStr('name'),
      description: reqStr('description'),
      author: reqStr('author'),
      version: reqStr('version'),
      apiVersion: apiVersion,
      minAppVersion: reqStr('minAppVersion'),
      permissions: List.unmodifiable(perms),
      networkDomains: List.unmodifiable(domains),
      category: reqStr('category'),
      tags: List.unmodifiable(tags),
      license: reqStr('license'),
      sourceUrl: reqStr('sourceUrl'),
      entry: entry,
      icon: icon,
      coreExtendTargets: List.unmodifiable(coreExtendTargets),
      releaseTag: (json['releaseTag'] as String?)?.trim(),
      nativeAddon: nativeAddon,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'author': author,
        'version': version,
        'apiVersion': apiVersion,
        'minAppVersion': minAppVersion,
        'permissions': permissions.map((p) => p.wireName).toList(),
        'networkDomains': networkDomains,
        'category': category,
        'tags': tags,
        'license': license,
        'sourceUrl': sourceUrl,
        'entry': entry,
        'icon': icon,
        if (coreExtendTargets.isNotEmpty)
          'coreExtendTargets': coreExtendTargets,
        if (releaseTag != null && releaseTag!.isNotEmpty)
          'releaseTag': releaseTag,
        if (nativeAddon != null) 'nativeAddon': nativeAddon!.toJson(),
      };
}

/// Checks if a new manifest requests permissions not present in [previous].
List<PluginPermission> newlyRequestedPermissions({
  required Iterable<PluginPermission> previous,
  required Iterable<PluginPermission> next,
}) {
  final prevSet = previous.toSet();
  return [
    for (final p in next)
      if (!prevSet.contains(p)) p,
  ];
}
