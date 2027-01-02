// SPDX-License-Identifier: AGPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../security/java_runtime_pins.dart';
import '../security/plugin_trust_models.dart';
import '../security/plugin_trust_verifier.dart';

/// Pure-Dart desktop JVM sidecar launcher for Mangrin's official Mihon runtime
/// add-on (`mihon_runtime.jar`) on Linux, Windows, and macOS.
///
/// Written independently under AGPL-3.0 — does not copy `DartotsuExtensionBridge`
/// code and does not require Flutter native plugin registration on macOS.
///
/// Security invariants:
/// - Refuses to start when Safe mode is active.
/// - Requires a valid [VerifiedNativeAddonTicket] before spawning Java.
/// - Uses system Java (>= 17) when present, or downloads a Java runtime ONLY
///   when a pinned SHA-256 exists in [JavaRuntimePinRegistry] and matches the
///   downloaded bytes exactly.
/// - Rejects zip/tar path traversal entries when unpacking a JRE archive.
class DesktopJvmSidecar {
  DesktopJvmSidecar({
    required this.runtimeRootDir,
    JavaRuntimePinRegistry? jrePins,
    Dio? dio,
    this.minJavaMajorVersion = 17,
    this.callTimeout = const Duration(seconds: 45),
    this.maxHeapMb = 1024,
  })  : _jrePins = jrePins ?? JavaRuntimePinRegistry.officialTemurin21,
        _dio = dio ?? Dio();

  final Directory runtimeRootDir;
  final JavaRuntimePinRegistry _jrePins;
  final Dio _dio;
  final int minJavaMajorVersion;
  final Duration callTimeout;
  final int maxHeapMb;

  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  int _nextId = 1;
  bool _running = false;
  String? _loadedJarPath;
  String? _loadedVersion;
  String? _loadedSha256;

  bool get isRunning => _running && _process != null;
  String? get loadedVersion => _loadedVersion;
  String? get loadedSha256 => _loadedSha256;

  /// Resolves the current desktop [JavaRuntimePlatform], or `null` on mobile.
  static JavaRuntimePlatform? currentPlatform() {
    if (Platform.isLinux) {
      return Abi.current() == Abi.linuxArm64
          ? JavaRuntimePlatform.linuxArm64
          : JavaRuntimePlatform.linuxX64;
    }
    if (Platform.isWindows) {
      return Abi.current() == Abi.windowsArm64
          ? JavaRuntimePlatform.windowsArm64
          : JavaRuntimePlatform.windowsX64;
    }
    if (Platform.isMacOS) {
      return Abi.current() == Abi.macosArm64
          ? JavaRuntimePlatform.macosArm64
          : JavaRuntimePlatform.macosX64;
    }
    return null;
  }

  /// Parses the major version number from `java -version` output.
  static int? parseJavaMajorVersion(String output) {
    final m = RegExp(r'version "(\d+)(?:\.(\d+))?').firstMatch(output);
    if (m == null) return null;
    final first = int.tryParse(m.group(1) ?? '');
    if (first == 1) return int.tryParse(m.group(2) ?? '');
    return first;
  }

  /// Checks for a usable system `java` executable meeting [minJavaMajorVersion].
  Future<String?> findSystemJava() async {
    try {
      final res = await Process.run('java', ['-version'], runInShell: true);
      if (res.exitCode != 0) return null;
      final major = parseJavaMajorVersion('${res.stdout}\n${res.stderr}');
      if (major != null && major >= minJavaMajorVersion) return 'java';
    } catch (_) {}
    return null;
  }

  /// Locates an already-extracted pinned JRE executable, if any.
  Future<String?> findManagedJava(JavaRuntimePlatform platform) async {
    final dir = Directory(p.join(runtimeRootDir.path, 'jre', platform.id));
    if (!dir.existsSync()) return null;
    final targetName = Platform.isWindows ? 'java.exe' : 'java';
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File &&
          p.basename(entity.path).toLowerCase() == targetName &&
          p.basename(entity.parent.path).toLowerCase() == 'bin') {
        return entity.path;
      }
    }
    return null;
  }

  /// Ensures a verified Java runtime is available (system Java first, then
  /// pinned SHA-256 verified download). Fails closed when unpinned.
  Future<String> ensureVerifiedJava({JavaRuntimePlatform? platformOverride}) async {
    final system = await findSystemJava();
    if (system != null) return system;

    final platform = platformOverride ?? currentPlatform();
    if (platform == null) {
      throw const PluginTrustException(
        TrustFailureCode.platformUnsupported,
        'Desktop Java runtime is not supported on this platform.',
      );
    }

    final existing = await findManagedJava(platform);
    if (existing != null) return existing;

    // Fails closed if no pinned SHA-256 is configured for this platform.
    final pin = _jrePins.requirePin(platform);
    final resp = await _dio.getUri<List<int>>(
      Uri.parse(pin.downloadUrl),
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = resp.data;
    if (bytes == null || bytes.isEmpty) {
      throw const PluginTrustException(
        TrustFailureCode.javaRuntimeHashMismatch,
        'Downloaded Java runtime archive was empty.',
      );
    }
    _jrePins.verifyDownloadedArchive(platform: platform, bytes: bytes);

    final outDir = Directory(p.join(runtimeRootDir.path, 'jre', platform.id));
    if (outDir.existsSync()) outDir.deleteSync(recursive: true);
    outDir.createSync(recursive: true);

    final Archive archive;
    if (pin.downloadUrl.toLowerCase().endsWith('.zip')) {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } else {
      final tarBytes = const GZipDecoder().decodeBytes(bytes);
      archive = TarDecoder().decodeBytes(tarBytes);
    }
    await _extractArchiveSafely(archive, outDir);

    final javaBin = await findManagedJava(platform);
    if (javaBin == null) {
      throw const PluginTrustException(
        TrustFailureCode.hostError,
        'Verified Java runtime archive did not contain a java binary.',
      );
    }
    if (!Platform.isWindows) {
      await Process.run('chmod', ['0700', javaBin]);
    }
    return javaBin;
  }

  Future<void> _extractArchiveSafely(Archive archive, Directory outDir) async {
    final rootCanonical = p.normalize(p.absolute(outDir.path));
    for (final entry in archive) {
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized.startsWith('/') ||
          normalized.contains('..') ||
          entry.isSymbolicLink) {
        continue;
      }
      final destPath = p.normalize(p.join(rootCanonical, normalized));
      if (destPath != rootCanonical && !p.isWithin(rootCanonical, destPath)) {
        throw const PluginTrustException(
          TrustFailureCode.unsafePath,
          'Java runtime archive entry escaped target directory.',
        );
      }
      if (!entry.isFile) {
        Directory(destPath).createSync(recursive: true);
      } else {
        final outFile = File(destPath);
        if (!outFile.parent.existsSync()) {
          outFile.parent.createSync(recursive: true);
        }
        await outFile.writeAsBytes(entry.content as List<int>, flush: true);
      }
    }
  }

  /// Writes verified JAR bytes to app-private storage (owner-only read),
  /// re-verifies SHA-256, and starts the isolated JVM sidecar subprocess.
  Future<void> startVerified({
    required VerifiedNativeAddonTicket ticket,
    required List<int> jarBytes,
    required bool safeMode,
    String? javaExecutableOverride,
  }) async {
    if (safeMode) {
      throw const PluginTrustException(
        TrustFailureCode.safeModeActive,
        'Safe mode is enabled. Desktop add-on cannot start.',
      );
    }
    if (!NativeAddonPolicy.isAllowedPair(
      pluginId: ticket.parentPluginId,
      addonId: ticket.addonId,
    )) {
      throw const PluginTrustException(
        TrustFailureCode.addonNotAllowed,
        'Only the verified official Mihon add-on may run in the JVM sidecar.',
      );
    }
    if (ticket.format != NativeAddonFormat.desktopJar) {
      throw const PluginTrustException(
        TrustFailureCode.platformUnsupported,
        'Expected a desktop JAR artifact.',
      );
    }

    PluginTrustVerifier.verifySha256(jarBytes, ticket.sha256Hex);

    final jarDir = Directory(
      p.join(runtimeRootDir.path, 'addons', ticket.addonId, ticket.version),
    );
    if (!jarDir.existsSync()) jarDir.createSync(recursive: true);
    final jarFile = File(p.join(jarDir.path, '${ticket.addonId}.jar'));
    await jarFile.writeAsBytes(jarBytes, flush: true);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['0400', jarFile.path]);
    }

    final javaPath = javaExecutableOverride ?? await ensureVerifiedJava();
    final proc = await Process.start(javaPath, [
      '-Dfile.encoding=UTF-8',
      '-Xms64m',
      '-Xmx${maxHeapMb}m',
      if (Platform.isWindows) '-Djavax.net.ssl.trustStoreType=Windows-ROOT',
      '-jar',
      jarFile.path,
    ]);

    _process = proc;
    _loadedJarPath = jarFile.path;
    _loadedVersion = ticket.version;
    _loadedSha256 = ticket.sha256Hex;
    _running = true;

    _stdoutSub = proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_handleResponseLine);
    _stderrSub = proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((_) {});
    unawaited(proc.stdin.done.catchError((_) {}));
    unawaited(
      proc.exitCode.then((code) {
        if (!identical(_process, proc)) return;
        _running = false;
        _process = null;
        for (final c in _pending.values) {
          if (!c.isCompleted) {
            c.completeError(
              StateError('Mihon sidecar exited with code $code.'),
            );
          }
        }
        _pending.clear();
      }),
    );
  }

  void _handleResponseLine(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) return;
      final id = decoded['id'];
      if (id is! int) return;
      final completer = _pending.remove(id);
      if (completer == null || completer.isCompleted) return;
      completer.complete(Map<String, dynamic>.from(decoded));
    } catch (_) {}
  }

  /// Sends one JSON-lines RPC request to the running sidecar subprocess.
  Future<dynamic> call(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    final proc = _process;
    if (!_running || proc == null) {
      throw StateError('Mihon desktop sidecar is not running.');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;

    proc.stdin.writeln(
      jsonEncode({
        'id': id,
        'method': method,
        'args': args,
      }),
    );

    final resp = await completer.future.timeout(
      callTimeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('Sidecar call "$method" timed out.', callTimeout);
      },
    );
    if (resp['ok'] == true) return resp['data'];
    throw StateError(resp['error']?.toString() ?? 'Sidecar call failed.');
  }

  Future<void> stop() async {
    _running = false;
    final proc = _process;
    _process = null;
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('Mihon sidecar stopped.'));
      }
    }
    _pending.clear();
    if (proc != null) {
      try {
        proc.kill();
        await proc.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
  }

  String? get loadedJarPath => _loadedJarPath;
}
