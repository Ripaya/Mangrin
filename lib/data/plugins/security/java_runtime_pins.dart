import 'package:flutter/foundation.dart';

import 'plugin_trust_models.dart';
import 'plugin_trust_verifier.dart';

/// Desktop platforms that may download a verified Java runtime for the future
/// Mihon desktop JAR add-on.
enum JavaRuntimePlatform {
  linuxX64('linux-x64'),
  linuxArm64('linux-arm64'),
  windowsX64('windows-x64'),
  windowsArm64('windows-arm64'),
  macosX64('macos-x64'),
  macosArm64('macos-arm64');

  const JavaRuntimePlatform(this.id);

  final String id;
}

/// Pinned Java runtime download descriptor for a single desktop platform.
@immutable
class JavaRuntimePin {
  const JavaRuntimePin({
    required this.platform,
    required this.majorVersion,
    required this.releaseTag,
    required this.downloadUrl,
    required this.sha256Hex,
  });

  final JavaRuntimePlatform platform;
  final int majorVersion;
  final String releaseTag;
  final String downloadUrl;
  final String sha256Hex;

  static const Set<String> _allowedHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'api.adoptium.net',
  };

  /// Validates the pin itself: HTTPS official host, non-mutable versioned tag,
  /// supported Java major version (>= 17), and well-formed 64-hex SHA-256.
  void validate() {
    if (majorVersion < 17) {
      throw const PluginTrustException(
        TrustFailureCode.javaRuntimeNotPinned,
        'Java runtime version must be 17 or newer.',
      );
    }
    final uri = Uri.tryParse(downloadUrl.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.userInfo.isNotEmpty ||
        !_allowedHosts.contains(uri.host.toLowerCase())) {
      throw const PluginTrustException(
        TrustFailureCode.invalidSourceProvenance,
        'Java runtime download URL must use HTTPS from an approved Adoptium/GitHub host.',
      );
    }
    final tag = releaseTag.trim().toLowerCase();
    if (tag.isEmpty ||
        tag == 'latest' ||
        tag == 'main' ||
        tag == 'master' ||
        tag == 'nightly' ||
        !RegExp(r'^jdk-\d+(?:\.\d+)*(?:\+\d+)?$').hasMatch(releaseTag.trim())) {
      throw const PluginTrustException(
        TrustFailureCode.invalidReleaseTag,
        'Java runtime release tag must be an immutable version tag (for example, jdk-21.0.6+7).',
      );
    }
    PluginTrustVerifier.normalizeSha256Hex(sha256Hex);
  }
}

/// Fail-closed registry holding pinned SHA-256 checksums for every Java runtime
/// download per platform.
///
/// Ships unpinned by default so no unverified or fabricated checksums are ever
/// committed; downloading or extracting a JRE fails closed until real pins are
/// provided for the target platform.
class JavaRuntimePinRegistry {
  const JavaRuntimePinRegistry({
    this._pins = const {},
  });

  static const JavaRuntimePinRegistry unpinned = JavaRuntimePinRegistry();

  /// Official immutable Eclipse Temurin 21 JRE pins fetched from
  /// `https://api.adoptium.net/v3/assets/latest/21/hotspot` on 2027-01-02.
  ///
  /// Update these pins together with an app release when adopting newer
  /// Temurin security patches.
  static const JavaRuntimePinRegistry officialTemurin21 =
      JavaRuntimePinRegistry(
    pins: {
      JavaRuntimePlatform.linuxX64: JavaRuntimePin(
        platform: JavaRuntimePlatform.linuxX64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.13.1+2',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_x64_linux_hotspot_21.0.13.1_2.tar.gz',
        sha256Hex:
            '18f44fab9065217f3ba61d0eef8a7b5f3c3713aa7293001b0d4ac10ede3850f0',
      ),
      JavaRuntimePlatform.linuxArm64: JavaRuntimePin(
        platform: JavaRuntimePlatform.linuxArm64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.13.1+2',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_aarch64_linux_hotspot_21.0.13.1_2.tar.gz',
        sha256Hex:
            '52bc58323d9266538a6361a3cf8365fc1186dd9510d7f33f623681c4aabb7e72',
      ),
      JavaRuntimePlatform.windowsX64: JavaRuntimePin(
        platform: JavaRuntimePlatform.windowsX64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.13.1+2',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_x64_windows_hotspot_21.0.13.1_2.zip',
        sha256Hex:
            'e15ee1e54a5a3b38027a09cedfa87bc3348d7dd3ce50866dd3d9671d7fffc6c1',
      ),
      JavaRuntimePlatform.windowsArm64: JavaRuntimePin(
        platform: JavaRuntimePlatform.windowsArm64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.12.1+1',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.12.1%2B1/OpenJDK21U-jre_aarch64_windows_hotspot_21.0.12.1_1.zip',
        sha256Hex:
            'e82cc17e0bf89a25b0b0ed106d072f2ea420587d0a6870534b71b1dce3ae28c3',
      ),
      JavaRuntimePlatform.macosX64: JavaRuntimePin(
        platform: JavaRuntimePlatform.macosX64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.13.1+2',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_x64_mac_hotspot_21.0.13.1_2.tar.gz',
        sha256Hex:
            '10cee6ba4cd83fd4613a3f0bb3ef9dddd68c68d5f3ccfcc7e456707c9e1eafe0',
      ),
      JavaRuntimePlatform.macosArm64: JavaRuntimePin(
        platform: JavaRuntimePlatform.macosArm64,
        majorVersion: 21,
        releaseTag: 'jdk-21.0.13.1+2',
        downloadUrl:
            'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_aarch64_mac_hotspot_21.0.13.1_2.tar.gz',
        sha256Hex:
            '848feb1906c7de79de4f8391636042193fbd46eff86e26299506c4656f62c260',
      ),
    },
  );

  final Map<JavaRuntimePlatform, JavaRuntimePin> _pins;

  /// Returns and validates the pinned runtime entry for [platform].
  JavaRuntimePin requirePin(JavaRuntimePlatform platform) {
    final pin = _pins[platform];
    if (pin == null) {
      throw PluginTrustException(
        TrustFailureCode.javaRuntimeNotPinned,
        'No pinned SHA-256 checksum is configured for Java runtime on ${platform.id}.',
      );
    }
    pin.validate();
    return pin;
  }

  /// Verifies downloaded Java archive [bytes] against the pinned SHA-256 for
  /// [platform]. Throws [PluginTrustException] if unpinned or mismatched.
  JavaRuntimePin verifyDownloadedArchive({
    required JavaRuntimePlatform platform,
    required List<int> bytes,
  }) {
    final pin = requirePin(platform);
    final actual = PluginTrustVerifier.computeSha256Hex(bytes);
    if (!PluginTrustVerifier.constantTimeEquals(
      actual,
      pin.sha256Hex.trim().toLowerCase(),
    )) {
      throw PluginTrustException(
        TrustFailureCode.javaRuntimeHashMismatch,
        'Java runtime archive checksum did not match the pinned SHA-256 for ${platform.id}.',
      );
    }
    return pin;
  }
}
