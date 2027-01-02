import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../security/plugin_trust_models.dart';
import '../security/plugin_trust_verifier.dart';
import 'plugin_manifest.dart';

/// Result of installing a verified plugin zip package.
class PluginInstallResult {
  const PluginInstallResult({
    required this.manifest,
    required this.installDir,
    required this.scriptSource,
    required this.sha256Hex,
    required this.isOfficialVerified,
    required this.newlyRequestedPermissions,
  });

  final PluginManifest manifest;
  final Directory installDir;
  final String scriptSource;
  final String sha256Hex;
  final bool isOfficialVerified;
  final List<PluginPermission> newlyRequestedPermissions;

  bool get requiresPermissionReapproval =>
      newlyRequestedPermissions.isNotEmpty;
}

/// Safely verifies and extracts plugin zip packages while rejecting zip-slip
/// traversal, symlinks, and decompression bombs.
class PluginZipInstaller {
  PluginZipInstaller({
    required this.pluginsRootDir,
    required this.verifier,
    this.maxArchiveBytes = 20 * 1024 * 1024,
    this.maxExtractedBytes = 64 * 1024 * 1024,
    this.maxEntries = 512,
  });

  final Directory pluginsRootDir;
  final PluginTrustVerifier verifier;
  final int maxArchiveBytes;
  final int maxExtractedBytes;
  final int maxEntries;

  /// Validates that a zip entry name cannot escape [destRoot].
  static String validateEntryPath(String rawName, String destRoot) {
    final normalized = rawName.replaceAll('\\', '/');
    if (rawName.contains('\\') ||
        normalized.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(normalized) ||
        normalized.contains('\x00')) {
      throw PluginTrustException(
        TrustFailureCode.unsafePath,
        'Plugin archive contains an unsafe path entry: "$rawName".',
      );
    }
    final segments = normalized.split('/');
    if (segments.any((s) => s == '..')) {
      throw PluginTrustException(
        TrustFailureCode.unsafePath,
        'Plugin archive attempts path traversal: "$rawName".',
      );
    }
    final rootCanonical = p.normalize(p.absolute(destRoot));
    final targetCanonical = p.normalize(p.join(rootCanonical, normalized));
    if (targetCanonical != rootCanonical &&
        !p.isWithin(rootCanonical, targetCanonical)) {
      throw PluginTrustException(
        TrustFailureCode.unsafePath,
        'Plugin archive entry escapes target folder: "$rawName".',
      );
    }
    return targetCanonical;
  }

  /// Verifies SHA-256 (and Ed25519 signature when [requireOfficialSignature]
  /// is true), extracts safely into `<pluginsRootDir>/<pluginId>/<version>/`,
  /// and parses `manifest.json` + entry script.
  Future<PluginInstallResult> installFromZipBytes({
    required List<int> zipBytes,
    required String expectedPluginId,
    required String expectedVersion,
    required String expectedSha256Hex,
    required bool requireOfficialSignature,
    String? releaseTag,
    String? sourceUrl,
    String? signatureBase64,
    Set<PluginPermission> previouslyGrantedPermissions = const {},
  }) async {
    if (zipBytes.length > maxArchiveBytes) {
      throw const PluginTrustException(
        TrustFailureCode.unsafePath,
        'Plugin archive exceeds maximum allowed size.',
      );
    }

    final actualSha = PluginTrustVerifier.verifySha256(
      zipBytes,
      expectedSha256Hex,
    );

    var officialVerified = false;
    if (requireOfficialSignature) {
      await verifier.verifyOfficialPlugin(
        OfficialPluginEnvelope(
          pluginId: expectedPluginId,
          version: expectedVersion,
          releaseTag: releaseTag ?? '',
          sourceUrl: sourceUrl ?? '',
          artifactSha256Hex: actualSha,
          signatureBase64: signatureBase64 ?? '',
          artifactBytes: Uint8List.fromList(zipBytes),
        ),
      );
      officialVerified = true;
    }

    final archive = ZipDecoder().decodeBytes(zipBytes, verify: true);
    if (archive.length > maxEntries) {
      throw const PluginTrustException(
        TrustFailureCode.unsafePath,
        'Plugin archive contains too many files.',
      );
    }

    // Read manifest first in memory before creating target directory.
    ArchiveFile? manifestFile;
    for (final entry in archive) {
      if (entry.isFile &&
          entry.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '') ==
              'manifest.json') {
        manifestFile = entry;
        break;
      }
    }
    if (manifestFile == null) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'Plugin package is missing manifest.json.',
      );
    }
    final manifestText = utf8.decode(manifestFile.content as List<int>);
    final manifest = PluginManifest.parse(manifestText);
    if (manifest.id != expectedPluginId || manifest.version != expectedVersion) {
      throw const PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'Plugin manifest ID or version does not match index entry.',
      );
    }
    if (!manifest.hasCompatibleApiVersion) {
      throw PluginTrustException(
        TrustFailureCode.invalidPluginManifest,
        'Plugin requires plugin API v${manifest.apiVersion}, but this app supports v$kMangrinPluginApiVersion.',
      );
    }

    final destDir = Directory(
      p.join(pluginsRootDir.path, manifest.id, manifest.version),
    );
    final tmpDir = Directory('${destDir.path}.tmp');
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    tmpDir.createSync(recursive: true);

    try {
      var totalWritten = 0;
      for (final entry in archive) {
        final rawName = entry.name;
        if (entry.isSymbolicLink) {
          throw PluginTrustException(
            TrustFailureCode.unsafePath,
            'Plugin archive contains a forbidden symbolic link: "$rawName".',
          );
        }
        final targetPath = validateEntryPath(rawName, tmpDir.path);
        if (!entry.isFile) {
          Directory(targetPath).createSync(recursive: true);
          continue;
        }
        final data = entry.content as List<int>;
        totalWritten += data.length;
        if (totalWritten > maxExtractedBytes) {
          throw const PluginTrustException(
            TrustFailureCode.unsafePath,
            'Extracted plugin exceeds maximum allowed size.',
          );
        }
        final outFile = File(targetPath);
        if (!outFile.parent.existsSync()) {
          outFile.parent.createSync(recursive: true);
        }
        await outFile.writeAsBytes(data, flush: true);
      }

      final entryFile = File(validateEntryPath(manifest.entry, tmpDir.path));
      if (!entryFile.existsSync()) {
        throw PluginTrustException(
          TrustFailureCode.invalidPluginManifest,
          'Plugin entry script "${manifest.entry}" is missing.',
        );
      }
      final scriptSource = await entryFile.readAsString();

      if (destDir.existsSync()) {
        destDir.deleteSync(recursive: true);
      }
      if (!destDir.parent.existsSync()) {
        destDir.parent.createSync(recursive: true);
      }
      await tmpDir.rename(destDir.path);

      final addedPerms = newlyRequestedPermissions(
        previous: previouslyGrantedPermissions,
        next: manifest.permissions,
      );

      return PluginInstallResult(
        manifest: manifest,
        installDir: destDir,
        scriptSource: scriptSource,
        sha256Hex: actualSha,
        isOfficialVerified: officialVerified,
        newlyRequestedPermissions: addedPerms,
      );
    } catch (_) {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      rethrow;
    }
  }
}
