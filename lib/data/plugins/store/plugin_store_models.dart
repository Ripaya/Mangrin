import 'package:flutter/foundation.dart';

import '../runtime/plugin_manifest.dart';
import '../security/plugin_trust_models.dart';

/// Describes one plugin entry in a store `index.json`.
@immutable
class PluginIndexEntry {
  const PluginIndexEntry({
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
    required this.releaseTag,
    required this.downloadUrl,
    required this.sha256Hex,
    required this.signatureBase64,
    this.readmeUrl,
    this.changelogUrl,
    this.iconUrl,
    this.nativeAddon,
    this.disabled = false,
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
  final String releaseTag;
  final String downloadUrl;
  final String sha256Hex;
  final String signatureBase64;
  final String? readmeUrl;
  final String? changelogUrl;
  final String? iconUrl;
  final ManifestAddonDescriptor? nativeAddon;
  final bool disabled;

  factory PluginIndexEntry.fromJson(Map<String, dynamic> json) {
    final perms = <PluginPermission>[];
    if (json['permissions'] is List) {
      for (final raw in json['permissions'] as List) {
        final parsed = PluginPermission.tryParse(raw.toString());
        if (parsed != null && !perms.contains(parsed)) {
          perms.add(parsed);
        }
      }
    }
    return PluginIndexEntry(
      id: (json['id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      description: (json['description'] as String?)?.trim() ?? '',
      author: (json['author'] as String?)?.trim() ?? '',
      version: (json['version'] as String?)?.trim() ?? '',
      apiVersion: (json['apiVersion'] as num?)?.toInt() ?? 0,
      minAppVersion: (json['minAppVersion'] as String?)?.trim() ?? '0.0.0',
      permissions: List.unmodifiable(perms),
      networkDomains: List.unmodifiable([
        if (json['networkDomains'] is List)
          for (final d in json['networkDomains'] as List)
            d.toString().trim().toLowerCase(),
      ]),
      category: (json['category'] as String?)?.trim() ?? 'general',
      tags: List.unmodifiable([
        if (json['tags'] is List)
          for (final t in json['tags'] as List) t.toString().trim(),
      ]),
      license: (json['license'] as String?)?.trim() ?? '',
      sourceUrl: (json['sourceUrl'] as String?)?.trim() ?? '',
      releaseTag: (json['releaseTag'] as String?)?.trim() ?? '',
      downloadUrl: (json['downloadUrl'] as String?)?.trim() ?? '',
      sha256Hex: (json['sha256'] as String?)?.trim().toLowerCase() ?? '',
      signatureBase64: (json['signature'] as String?)?.trim() ?? '',
      readmeUrl: (json['readmeUrl'] as String?)?.trim(),
      changelogUrl: (json['changelogUrl'] as String?)?.trim(),
      iconUrl: (json['iconUrl'] as String?)?.trim(),
      nativeAddon: json['nativeAddon'] is Map
          ? ManifestAddonDescriptor.fromJson(
              Map<String, dynamic>.from(json['nativeAddon'] as Map),
            )
          : null,
      disabled: json['disabled'] == true,
    );
  }
}

/// Parsed store `index.json` with disabled-version kill-switch support.
@immutable
class PluginStoreIndex {
  const PluginStoreIndex({
    required this.schemaVersion,
    required this.generatedAt,
    required this.plugins,
    required this.disabledVersions,
    this.indexSignatureBase64,
  });

  final int schemaVersion;
  final String generatedAt;
  final List<PluginIndexEntry> plugins;
  /// Map of `pluginId -> Set<version>` disabled via the signed official index.
  final Map<String, Set<String>> disabledVersions;
  final String? indexSignatureBase64;

  bool isVersionDisabled(String pluginId, String version) {
    final set = disabledVersions[pluginId];
    return set != null && set.contains(version);
  }

  factory PluginStoreIndex.fromJson(Map<String, dynamic> json) {
    final rawPlugins = json['plugins'];
    final plugins = <PluginIndexEntry>[];
    if (rawPlugins is List) {
      for (final item in rawPlugins) {
        if (item is Map) {
          final entry = PluginIndexEntry.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (entry.id.isNotEmpty) plugins.add(entry);
        }
      }
    }

    final disabled = <String, Set<String>>{};
    final rawDisabled = json['disabledVersions'];
    if (rawDisabled is Map) {
      for (final entry in rawDisabled.entries) {
        if (entry.value is List) {
          disabled[entry.key.toString()] = {
            for (final v in entry.value as List) v.toString().trim(),
          };
        }
      }
    }

    return PluginStoreIndex(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      generatedAt: (json['generatedAt'] as String?)?.trim() ?? '',
      plugins: List.unmodifiable(plugins),
      disabledVersions: Map.unmodifiable(disabled),
      indexSignatureBase64: (json['signature'] as String?)?.trim(),
    );
  }
}

/// Persisted state for an installed JS plugin.
@immutable
class InstalledPluginRecord {
  const InstalledPluginRecord({
    required this.manifest,
    required this.installPath,
    required this.sha256Hex,
    required this.isOfficialVerified,
    required this.enabled,
    required this.grantedPermissions,
    required this.isCommunity,
    this.releaseTag,
    this.signatureBase64,
    this.addonConsent,
    this.addonArtifactPath,
    this.addonPlatform,
    this.addonSha256Hex,
    this.nativeAddon,
  });

  final PluginManifest manifest;
  final String installPath;
  final String sha256Hex;
  final bool isOfficialVerified;
  final bool enabled;
  final Set<PluginPermission> grantedPermissions;
  final bool isCommunity;
  final String? releaseTag;
  final String? signatureBase64;
  final NativeAddonConsentRecord? addonConsent;
  final String? addonArtifactPath;
  final String? addonPlatform;
  final String? addonSha256Hex;
  final ManifestAddonDescriptor? nativeAddon;

  InstalledPluginRecord copyWith({
    PluginManifest? manifest,
    String? installPath,
    String? sha256Hex,
    bool? isOfficialVerified,
    bool? enabled,
    Set<PluginPermission>? grantedPermissions,
    bool? isCommunity,
    String? releaseTag,
    String? signatureBase64,
    NativeAddonConsentRecord? addonConsent,
    bool clearAddonConsent = false,
    String? addonArtifactPath,
    String? addonPlatform,
    String? addonSha256Hex,
    ManifestAddonDescriptor? nativeAddon,
  }) {
    return InstalledPluginRecord(
      manifest: manifest ?? this.manifest,
      installPath: installPath ?? this.installPath,
      sha256Hex: sha256Hex ?? this.sha256Hex,
      isOfficialVerified: isOfficialVerified ?? this.isOfficialVerified,
      enabled: enabled ?? this.enabled,
      grantedPermissions: grantedPermissions ?? this.grantedPermissions,
      isCommunity: isCommunity ?? this.isCommunity,
      releaseTag: releaseTag ?? this.releaseTag,
      signatureBase64: signatureBase64 ?? this.signatureBase64,
      addonConsent:
          clearAddonConsent ? null : (addonConsent ?? this.addonConsent),
      addonArtifactPath: addonArtifactPath ?? this.addonArtifactPath,
      addonPlatform: addonPlatform ?? this.addonPlatform,
      addonSha256Hex: addonSha256Hex ?? this.addonSha256Hex,
      nativeAddon: nativeAddon ?? this.nativeAddon,
    );
  }

  Map<String, dynamic> toJson() => {
        'manifest': manifest.toJson(),
        'installPath': installPath,
        'sha256Hex': sha256Hex,
        'isOfficialVerified': isOfficialVerified,
        'enabled': enabled,
        'grantedPermissions':
            grantedPermissions.map((p) => p.wireName).toList(),
        'isCommunity': isCommunity,
        if (releaseTag != null) 'releaseTag': releaseTag,
        if (signatureBase64 != null) 'signatureBase64': signatureBase64,
        if (addonArtifactPath != null) 'addonArtifactPath': addonArtifactPath,
        if (addonPlatform != null) 'addonPlatform': addonPlatform,
        if (addonSha256Hex != null) 'addonSha256Hex': addonSha256Hex,
        if (nativeAddon != null) 'nativeAddon': nativeAddon!.toJson(),
        if (addonConsent != null)
          'addonConsent': {
            'addonId': addonConsent!.addonId,
            'version': addonConsent!.version,
            'sha256Hex': addonConsent!.sha256Hex,
            'acceptedAtUtc': addonConsent!.acceptedAtUtc.toIso8601String(),
          },
      };

  factory InstalledPluginRecord.fromJson(Map<String, dynamic> json) {
    final manifest = PluginManifest.fromJson(
      Map<String, dynamic>.from(json['manifest'] as Map),
    );
    final perms = <PluginPermission>{};
    if (json['grantedPermissions'] is List) {
      for (final p in json['grantedPermissions'] as List) {
        final parsed = PluginPermission.tryParse(p.toString());
        if (parsed != null) perms.add(parsed);
      }
    }
    NativeAddonConsentRecord? consent;
    if (json['addonConsent'] is Map) {
      final map = Map<String, dynamic>.from(json['addonConsent'] as Map);
      consent = NativeAddonConsentRecord(
        addonId: (map['addonId'] as String?) ?? '',
        version: (map['version'] as String?) ?? '',
        sha256Hex: (map['sha256Hex'] as String?) ?? '',
        acceptedAtUtc: DateTime.tryParse(
              (map['acceptedAtUtc'] as String?) ?? '',
            )?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    }
    return InstalledPluginRecord(
      manifest: manifest,
      installPath: (json['installPath'] as String?) ?? '',
      sha256Hex: (json['sha256Hex'] as String?) ?? '',
      isOfficialVerified: json['isOfficialVerified'] == true,
      enabled: json['enabled'] == true,
      grantedPermissions: Set.unmodifiable(perms),
      isCommunity: json['isCommunity'] == true,
      releaseTag: json['releaseTag'] as String?,
      signatureBase64: json['signatureBase64'] as String?,
      addonConsent: consent,
      addonArtifactPath: json['addonArtifactPath'] as String?,
      addonPlatform: json['addonPlatform'] as String?,
      addonSha256Hex: json['addonSha256Hex'] as String?,
      nativeAddon: json['nativeAddon'] is Map
          ? ManifestAddonDescriptor.fromJson(
              Map<String, dynamic>.from(json['nativeAddon'] as Map),
            )
          : null,
    );
  }
}
