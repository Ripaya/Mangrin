import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/utils/network_error_utils.dart';
import '../repositories/app_preferences_repository.dart';
import 'apk_manifest_inspector.dart';
import 'mahomi/mahomi_transports.dart';
import 'mahomi_service.dart';

/// Metadata about the currently installed app build (native Android when
/// available, otherwise `AppConstants`).
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    this.firstInstallTime,
    this.lastUpdateTime,
  });

  final String packageName;
  final String versionName;
  final int versionCode;
  final DateTime? firstInstallTime;
  final DateTime? lastUpdateTime;
}

/// Lightweight HEAD probe response for a remote Drive APK.
class RemoteApkProbe {
  const RemoteApkProbe({
    required this.resolvedUrl,
    this.lastModified,
    this.contentLength,
    this.acceptsRanges = false,
  });

  final Uri resolvedUrl;
  final DateTime? lastModified;
  final int? contentLength;
  final bool acceptsRanges;
}

/// Describes a newer Mangrin APK found on the configured Google Drive link.
class AppUpdateCandidate {
  const AppUpdateCandidate({
    required this.versionKey,
    required this.downloadUrl,
    this.versionName,
    this.versionCode,
    this.modifiedAt,
    this.sizeBytes,
    this.checkedFileContents = false,
    this.isIgnored = false,
  });

  final String versionKey;
  final Uri downloadUrl;
  final String? versionName;
  final int? versionCode;
  final DateTime? modifiedAt;
  final int? sizeBytes;
  final bool checkedFileContents;
  final bool isIgnored;

  String get displayLabel {
    if (versionName != null && versionName!.trim().isNotEmpty) {
      return 'v${versionName!.trim()}';
    }
    return 'New build';
  }

  AppUpdateCandidate copyWith({bool? isIgnored}) => AppUpdateCandidate(
        versionKey: versionKey,
        downloadUrl: downloadUrl,
        versionName: versionName,
        versionCode: versionCode,
        modifiedAt: modifiedAt,
        sizeBytes: sizeBytes,
        checkedFileContents: checkedFileContents,
        isIgnored: isIgnored ?? this.isIgnored,
      );
}

/// Describes a newer Mahomi module bundle (or an incompatibility warning when
/// `min_app_version` exceeds the installed Mangrin version).
class MahomiUpdateCandidate {
  const MahomiUpdateCandidate({
    required this.versionKey,
    required this.displayVersion,
    required this.bundleVersion,
    required this.minAppVersion,
    required this.requiresAppUpdate,
    required this.updatedAt,
    required this.bundle,
    this.isIgnored = false,
  });

  final String versionKey;
  final String displayVersion;
  final String bundleVersion;
  final String minAppVersion;
  final bool requiresAppUpdate;
  final String updatedAt;
  final MahomiBundle bundle;
  final bool isIgnored;

  String get versionLabel =>
      displayVersion.startsWith('v') ? displayVersion : 'v$displayVersion';

  MahomiUpdateCandidate copyWith({bool? isIgnored}) => MahomiUpdateCandidate(
        versionKey: versionKey,
        displayVersion: displayVersion,
        bundleVersion: bundleVersion,
        minAppVersion: minAppVersion,
        requiresAppUpdate: requiresAppUpdate,
        updatedAt: updatedAt,
        bundle: bundle,
        isIgnored: isIgnored ?? this.isIgnored,
      );
}

/// Result summary of installing an app APK update.
class AppInstallResult {
  const AppInstallResult({
    required this.ok,
    required this.status,
    required this.message,
  });

  final bool ok;
  /// `'started'`, `'permission_required'`, `'cancelled'`, or `'error'`.
  final String status;
  final String message;
}

/// Abstract transport used by [AppUpdateService] so unit tests can mock Drive
/// HEAD/Range/download and Mahomi bundle calls deterministically.
abstract class AppUpdateNetworkClient {
  Future<RemoteApkProbe?> probeDriveApk(Uri initialUrl);
  Future<Uint8List?> fetchRange(Uri url, int start, int end);
  Future<String?> downloadToFile({
    required Uri url,
    required String destinationPath,
    required void Function(double? progress) onProgress,
    required bool Function() isCancelled,
  });
  Future<String?> fetchMahomiBundleRaw();
}

/// Default HTTPS-only Google Drive client with allowlisted redirect handling
/// and virus-scan warning interstitial parsing.
class DriveAppUpdateNetworkClient implements AppUpdateNetworkClient {
  DriveAppUpdateNetworkClient({
    BundleHttpFetcher? bundleFetcher,
  }) : _bundleFetcher = bundleFetcher ?? FastDriveBundleFetcher();

  final BundleHttpFetcher _bundleFetcher;

  HttpClient _newHttpClient() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..idleTimeout = const Duration(seconds: 15);

  static Uri? resolveDriveDownloadUri(String fileIdOrUrl) {
    final base = buildGoogleDriveDownloadUrl(fileIdOrUrl);
    if (base == null) return null;
    final id = base.queryParameters['id'];
    if (id == null || id.isEmpty) return null;
    final rk = base.queryParameters['resourcekey'];
    return Uri.https('drive.usercontent.google.com', '/download', {
      'id': id,
      'export': 'download',
      'confirm': 't',
      if (rk != null && rk.isNotEmpty) 'resourcekey': rk,
    });
  }

  /// Parses Google Drive's virus-scan warning HTML form into a direct
  /// download URL containing `confirm` and `uuid` parameters.
  @visibleForTesting
  static Uri? parseDriveConfirmForm(String html, Uri fallbackUri) {
    if (html.isEmpty) return null;
    final actionMatch = RegExp(
      r'''<form[^>]*action=["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(html);
    final params = <String, String>{};
    for (final m in RegExp(
      r'''<input[^>]*type=["']hidden["'][^>]*>''',
      caseSensitive: false,
    ).allMatches(html)) {
      final tag = m.group(0) ?? '';
      final name = RegExp(
        r'''name=["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(tag)?.group(1);
      final value = RegExp(
        r'''value=["']([^"']*)["']''',
        caseSensitive: false,
      ).firstMatch(tag)?.group(1);
      if (name != null && name.isNotEmpty && value != null) {
        params[name] = value;
      }
    }
    if (params.isEmpty || !params.containsKey('id')) return null;
    final actionRaw = actionMatch?.group(1);
    final baseUri = actionRaw != null && actionRaw.isNotEmpty
        ? fallbackUri.resolve(actionRaw)
        : fallbackUri;
    if (baseUri.scheme.toLowerCase() != 'https' ||
        !isAllowedDriveHost(baseUri.host)) {
      return null;
    }
    return baseUri.replace(queryParameters: params);
  }

  Future<HttpClientResponse?> _sendWithRedirects(
    HttpClient client,
    String method,
    Uri startUri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    int maxRedirects = 5,
  }) async {
    var current = startUri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (current.scheme.toLowerCase() != 'https') {
        throw StateError('Refusing non-HTTPS update URL: $current');
      }
      if (isGoogleSignInHost(current.host)) {
        throw StateError('Google Drive link requires sign-in.');
      }
      if (!isAllowedDriveHost(current.host)) {
        throw StateError('Unexpected update redirect host: ${current.host}');
      }
      final req = await client.openUrl(method, current).timeout(timeout);
      req.followRedirects = false;
      req.headers.set('User-Agent', AppConstants.userAgent);
      req.headers.set('Cache-Control', 'no-cache');
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(timeout);
      final isRedirect = res.statusCode == 301 ||
          res.statusCode == 302 ||
          res.statusCode == 303 ||
          res.statusCode == 307 ||
          res.statusCode == 308;
      if (!isRedirect) return res;
      final loc = res.headers.value(HttpHeaders.locationHeader);
      await res.drain<void>();
      if (loc == null || loc.trim().isEmpty) return null;
      current = current.resolve(loc.trim());
    }
    return null;
  }

  static int? _parseContentRangeTotal(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(r'bytes\s+\d+-\d+/(\d+)', caseSensitive: false)
        .firstMatch(header.trim());
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  @override
  Future<RemoteApkProbe?> probeDriveApk(Uri initialUrl) async {
    final client = _newHttpClient();
    try {
      var target = initialUrl;
      var res = await _sendWithRedirects(client, 'HEAD', target);
      if (res == null) {
        throw const HttpException('Google Drive did not respond.');
      }

      // Google Drive's download endpoint frequently rejects HEAD with 400/403/405.
      // Fall back to a 1-byte Range GET before giving up.
      if (res.statusCode == 400 ||
          res.statusCode == 403 ||
          res.statusCode == 405 ||
          res.statusCode == 501) {
        await res.drain<void>();
        res = await _sendWithRedirects(
          client,
          'GET',
          target,
          headers: const {'Range': 'bytes=0-0'},
        );
        if (res == null) {
          throw const HttpException('Google Drive did not respond.');
        }
      }

      final contentType = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      if ((res.statusCode == 200 || res.statusCode == 206) &&
          contentType.contains('text/html')) {
        // Resolve virus-scan interstitial form once.
        final htmlBytes = await _readBounded(res, maxBytes: 128 * 1024);
        final next = parseDriveConfirmForm(
          String.fromCharCodes(htmlBytes),
          target,
        );
        if (next == null) {
          throw const HttpException(
            'Google Drive returned a warning page instead of the APK.',
          );
        }
        target = next;
        res = await _sendWithRedirects(
          client,
          'GET',
          target,
          headers: const {'Range': 'bytes=0-0'},
        );
        if (res == null) {
          throw const HttpException('Google Drive confirm redirect failed.');
        }
      }

      if (res.statusCode != 200 && res.statusCode != 206) {
        final code = res.statusCode;
        await res.drain<void>();
        throw HttpException('HTTP $code from Google Drive');
      }

      DateTime? lastModified;
      final rawMod = res.headers.value(HttpHeaders.lastModifiedHeader);
      if (rawMod != null && rawMod.trim().isNotEmpty) {
        try {
          lastModified = HttpDate.parse(rawMod.trim()).toUtc();
        } catch (_) {}
      }
      final rangeTotal = _parseContentRangeTotal(
        res.headers.value(HttpHeaders.contentRangeHeader),
      );
      final rawLen = res.headers.value(HttpHeaders.contentLengthHeader);
      final contentLength =
          rangeTotal ?? (rawLen != null ? int.tryParse(rawLen.trim()) : null);
      final acceptRanges = res.statusCode == 206 ||
          (res.headers.value(HttpHeaders.acceptRangesHeader) ?? '')
              .toLowerCase()
              .contains('bytes');
      final resolved = target;
      await res.drain<void>();
      return RemoteApkProbe(
        resolvedUrl: resolved,
        lastModified: lastModified,
        contentLength: contentLength,
        acceptsRanges: acceptRanges,
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<Uint8List?> fetchRange(Uri url, int start, int end) async {
    if (start < 0 || end < start) return null;
    final client = _newHttpClient();
    try {
      final res = await _sendWithRedirects(
        client,
        'GET',
        url,
        headers: {'Range': 'bytes=$start-$end'},
        timeout: const Duration(seconds: 12),
      );
      if (res == null) return null;
      if (res.statusCode != 206 && res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final maxBytes = (end - start + 1).clamp(1, 2 * 1024 * 1024);
      final bytes = await _readBounded(res, maxBytes: maxBytes);
      if (res.statusCode == 200 && bytes.length > maxBytes) {
        return Uint8List.sublistView(bytes, start, end + 1);
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String?> downloadToFile({
    required Uri url,
    required String destinationPath,
    required void Function(double? progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final client = _newHttpClient();
    IOSink? sink;
    final partFile = File('$destinationPath.part');
    try {
      var target = url;
      var res = await _sendWithRedirects(
        client,
        'GET',
        target,
        timeout: const Duration(seconds: 30),
      );
      if (res == null) return 'Could not reach download server.';

      final mime = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      if (res.statusCode == 200 && mime.contains('text/html')) {
        final htmlBytes = await _readBounded(res, maxBytes: 128 * 1024);
        final next = parseDriveConfirmForm(
          String.fromCharCodes(htmlBytes),
          target,
        );
        if (next == null) {
          return 'Google Drive returned a warning page instead of the APK.';
        }
        target = next;
        res = await _sendWithRedirects(
          client,
          'GET',
          target,
          timeout: const Duration(seconds: 30),
        );
        if (res == null) return 'Could not start APK download.';
      }

      if (res.statusCode != 200) {
        await res.drain<void>();
        return 'Download failed (HTTP ${res.statusCode}).';
      }

      final total = res.contentLength > 0 ? res.contentLength : null;
      final outFile = File(destinationPath);
      if (!await outFile.parent.exists()) {
        await outFile.parent.create(recursive: true);
      }
      if (await partFile.exists()) {
        await partFile.delete();
      }
      final outSink = partFile.openWrite();
      sink = outSink;
      var received = 0;
      await for (final chunk in res.timeout(const Duration(seconds: 45))) {
        if (isCancelled()) {
          await outSink.close();
          sink = null;
          if (await partFile.exists()) await partFile.delete();
          return 'cancelled';
        }
        outSink.add(chunk);
        received += chunk.length;
        onProgress(
          total != null && total > 0 ? (received / total).clamp(0.0, 1.0) : null,
        );
      }
      await outSink.flush();
      await outSink.close();
      sink = null;

      if (received < 100 * 1024) {
        if (await partFile.exists()) await partFile.delete();
        return 'Downloaded file was too small to be a valid APK.';
      }

      // Verify ZIP/APK magic header (`PK\x03\x04`).
      final raf = await partFile.open(mode: FileMode.read);
      final magic = await raf.read(4);
      await raf.close();
      if (magic.length < 4 ||
          magic[0] != 0x50 ||
          magic[1] != 0x4B ||
          magic[2] != 0x03 ||
          magic[3] != 0x04) {
        await partFile.delete();
        return 'Downloaded file is not a valid APK package.';
      }

      if (await outFile.exists()) {
        await outFile.delete();
      }
      await partFile.rename(outFile.path);
      onProgress(1.0);
      return null;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      return friendlyErrorMessage(
        e,
        fallback: 'Download failed. Please try again.',
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String?> fetchMahomiBundleRaw() async {
    final driveId = AppConstants.mahomiBundleDriveFileId;
    if (driveId.isEmpty) return null;
    var current = buildGoogleDriveDownloadUrl(
      driveId,
      resourceKey: AppConstants.mahomiBundleResourceKey.isEmpty
          ? null
          : AppConstants.mahomiBundleResourceKey,
      cacheBuster: DateTime.now().millisecondsSinceEpoch.toString(),
    );
    if (current == null) return null;

    for (var hop = 0; hop <= 5; hop++) {
      if (current!.scheme.toLowerCase() != 'https') {
        throw StateError('Refusing non-HTTPS Mahomi bundle URL.');
      }
      if (isGoogleSignInHost(current.host)) {
        throw StateError('Mahomi Drive link requires sign-in.');
      }
      if (!isAllowedDriveHost(current.host)) {
        throw StateError('Unexpected Mahomi redirect host: ${current.host}');
      }
      final res = await _bundleFetcher.get(
        current,
        headers: const {
          'Accept': 'application/json,text/plain;q=0.8,*/*;q=0.1',
          'Cache-Control': 'no-cache',
        },
        timeout: const Duration(seconds: 18),
      );
      final isRedirect = res.status == 301 ||
          res.status == 302 ||
          res.status == 303 ||
          res.status == 307 ||
          res.status == 308;
      if (isRedirect) {
        final loc = res.header('location');
        if (loc == null || loc.trim().isEmpty) return null;
        current = current.resolve(loc.trim());
        continue;
      }
      if (res.status != 200) {
        throw MahomiSourceException(
          'http_error',
          'Mahomi check failed (HTTP ${res.status})',
          httpStatus: res.status,
        );
      }
      final text = res.text;
      final trimmed = text.trimLeft();
      if (trimmed.isEmpty || trimmed.startsWith('<')) {
        throw const MahomiSourceException(
          'html_response',
          'Google Drive returned an HTML page instead of the Mahomi bundle.',
        );
      }
      return text;
    }
    return null;
  }

  Future<Uint8List> _readBounded(
    HttpClientResponse res, {
    required int maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 15))) {
      final remaining = maxBytes - builder.length;
      if (remaining <= 0) break;
      if (chunk.length > remaining) {
        builder.add(chunk.sublist(0, remaining));
        break;
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}

/// Coordinates auto-update and manual update checks for **both** the Mangrin
/// Android APK (Google Drive share link) and the Mahomi module bundle.
class AppUpdateService extends ChangeNotifier {
  AppUpdateService({
    AppUpdateNetworkClient? network,
    MahomiService? mahomi,
    Future<InstalledAppInfo> Function()? installedInfoLoader,
    Future<String?> Function()? updatesDirLoader,
    Future<Map<String, dynamic>?> Function(String path)? apkInspector,
    Future<String> Function(String path)? apkInstaller,
    this._mahomiApplier,
    DateTime Function()? clock,
    String? appDriveFileIdOrUrl,
  })  : _network = network ?? DriveAppUpdateNetworkClient(),
        _mahomi = mahomi ?? MahomiService.shared,
        _installedInfoLoader = installedInfoLoader ?? _defaultInstalledInfo,
        _updatesDirLoader =
            updatesDirLoader ?? NativePlatformService.instance.getUpdatesCacheDir,
        _apkInspector =
            apkInspector ?? NativePlatformService.instance.inspectApkFile,
        _apkInstaller =
            apkInstaller ?? NativePlatformService.instance.installApk,
        _clock = clock ?? DateTime.now,
        _appDriveFileIdOrUrl =
            appDriveFileIdOrUrl ?? AppConstants.appUpdateDriveFileId;

  static final AppUpdateService shared = AppUpdateService();

  final AppUpdateNetworkClient _network;
  final MahomiService _mahomi;
  final Future<InstalledAppInfo> Function() _installedInfoLoader;
  final Future<String?> Function() _updatesDirLoader;
  final Future<Map<String, dynamic>?> Function(String path) _apkInspector;
  final Future<String> Function(String path) _apkInstaller;
  final Future<BundleRefreshResult> Function()? _mahomiApplier;
  final DateTime Function() _clock;
  final String _appDriveFileIdOrUrl;

  bool _isChecking = false;
  bool _isDownloadingApp = false;
  bool _cancelDownloadRequested = false;
  bool _isUpdatingMahomi = false;
  double? _appDownloadProgress;
  String? _appCheckError;
  String? _mahomiCheckError;
  AppUpdateCandidate? _appUpdate;
  MahomiUpdateCandidate? _mahomiUpdate;
  int _checkRevision = 0;
  Future<void>? _activeCheck;

  bool get isChecking => _isChecking;
  bool get isDownloadingApp => _isDownloadingApp;
  bool get isUpdatingMahomi => _isUpdatingMahomi;
  double? get appDownloadProgress => _appDownloadProgress;
  String? get appCheckError => _appCheckError;
  String? get mahomiCheckError => _mahomiCheckError;
  AppUpdateCandidate? get appUpdate => _appUpdate;
  MahomiUpdateCandidate? get mahomiUpdate => _mahomiUpdate;
  int get checkRevision => _checkRevision;

  bool get hasActionableAppUpdate =>
      _appUpdate != null && !_appUpdate!.isIgnored;

  bool get hasActionableMahomiUpdate =>
      _mahomiUpdate != null &&
      (_mahomiUpdate!.requiresAppUpdate || !_mahomiUpdate!.isIgnored);

  bool get mahomiBlockedByAppVersion =>
      _mahomiUpdate?.requiresAppUpdate == true;

  bool get hasAnyActionableUpdate =>
      hasActionableAppUpdate || hasActionableMahomiUpdate;

  bool get hasCheckErrors =>
      (_appCheckError != null && _appCheckError!.isNotEmpty) ||
      (_mahomiCheckError != null && _mahomiCheckError!.isNotEmpty);

  /// Joins all non-empty update check failures so UI & notifications name every
  /// component that failed rather than dropping one silently.
  String? get combinedErrorSummary {
    final parts = <String>[
      if (_appCheckError != null && _appCheckError!.isNotEmpty) _appCheckError!,
      if (_mahomiCheckError != null && _mahomiCheckError!.isNotEmpty)
        _mahomiCheckError!,
    ];
    if (parts.isEmpty) return null;
    return parts.join('\n');
  }

  static Future<InstalledAppInfo> _defaultInstalledInfo() async {
    final map = await NativePlatformService.instance.getInstalledAppInfo();
    if (map != null) {
      final rawName = (map['versionName'] ?? '').toString().trim();
      final rawCode = map['versionCode'];
      final code = rawCode is num ? rawCode.toInt() : AppConstants.buildNumber;
      final firstMs = map['firstInstallTimeMs'];
      final lastMs = map['lastUpdateTimeMs'];
      return InstalledAppInfo(
        packageName: (map['packageName'] ?? AppConstants.appId).toString(),
        versionName: rawName.isNotEmpty ? rawName : AppConstants.appVersion,
        versionCode: code,
        firstInstallTime: firstMs is num && firstMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(firstMs.toInt(), isUtc: true)
            : null,
        lastUpdateTime: lastMs is num && lastMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(lastMs.toInt(), isUtc: true)
            : null,
      );
    }
    return const InstalledAppInfo(
      packageName: AppConstants.appId,
      versionName: AppConstants.appVersion,
      versionCode: AppConstants.buildNumber,
    );
  }

  /// Checks both the Mangrin Drive APK and the Mahomi bundle.
  /// When [respectInterval] is true, skips network calls if a recent check
  /// already ran within [AppConstants.appUpdateCheckInterval] (or if
  /// `prefs.autoUpdatesEnabled` is false).
  Future<void> checkAll({
    required AppPreferencesRepository prefs,
    bool force = false,
    bool respectInterval = false,
  }) {
    final existing = _activeCheck;
    if (existing != null) return existing;

    final now = _clock().toUtc();
    if (!force && respectInterval) {
      if (!prefs.autoUpdatesEnabled) return Future<void>.value();
      final last = prefs.lastUpdateCheckAt?.toUtc();
      if (last != null &&
          now.difference(last) < AppConstants.appUpdateCheckInterval) {
        return Future<void>.value();
      }
    }

    final future = _runCheckAll(prefs: prefs, force: force, now: now)
        .whenComplete(() => _activeCheck = null);
    _activeCheck = future;
    return future;
  }

  Future<void> _runCheckAll({
    required AppPreferencesRepository prefs,
    required bool force,
    required DateTime now,
  }) async {
    _isChecking = true;
    _appCheckError = null;
    _mahomiCheckError = null;
    notifyListeners();

    try {
      await Future.wait([
        _checkAppUpdateInner(prefs: prefs, force: force),
        if (prefs.mahomiEnabled)
          _checkMahomiUpdateInner(prefs: prefs, force: force),
      ]);
      // Only advance the auto-check interval when checks actually succeeded so
      // a transient network failure retries cleanly instead of stalling 6 hours.
      if (!hasCheckErrors) {
        await prefs.recordUpdateCheck(now);
      }
      _checkRevision++;
    } finally {
      _isChecking = false;
      notifyListeners();
    }
  }

  Future<void> _checkAppUpdateInner({
    required AppPreferencesRepository prefs,
    required bool force,
  }) async {
    try {
      final probeUri =
          DriveAppUpdateNetworkClient.resolveDriveDownloadUri(
            _appDriveFileIdOrUrl,
          );
      if (probeUri == null) {
        _appCheckError = 'Mangrin app update check failed: invalid update link.';
        return;
      }

      final installed = await _installedInfoLoader();
      final probe = await _network.probeDriveApk(probeUri);
      if (probe == null) {
        _appCheckError =
            'Mangrin app update check failed: Drive did not respond.';
        return;
      }

      final remoteMod = probe.lastModified?.toUtc();
      final remoteSize = probe.contentLength;
      final installedTime = installed.lastUpdateTime?.toUtc();
      final remoteModIso = remoteMod?.toIso8601String();

      final dateClearlyOlderOrSame = remoteMod != null &&
          installedTime != null &&
          !remoteMod.isAfter(installedTime);
      final sameCachedMeta = remoteModIso != null &&
          remoteModIso == prefs.lastDriveApkModifiedAt &&
          remoteSize != null &&
          remoteSize == prefs.lastDriveApkSizeBytes;

      final sizeChangedAtSameDate =
          remoteSize != null &&
          prefs.lastDriveApkSizeBytes != null &&
          remoteSize != prefs.lastDriveApkSizeBytes;

      // Primary check: Drive update date. If the Drive APK isn't newer than
      // our installed APK and the file size hasn't changed, skip reading bytes.
      if (dateClearlyOlderOrSame && !sizeChangedAtSameDate) {
        _appUpdate = null;
        return;
      }

      // Secondary check ("in some cases it checks the file itself"):
      // Inspect AndroidManifest.xml inside the remote APK via HTTP Range when
      // the Drive date is newer, missing, or the file size changed.
      String? versionKey;
      String? versionName;
      int? versionCode;
      var checkedContents = false;

      if (!force && sameCachedMeta && prefs.lastDriveApkVersionKey != null) {
        versionKey = prefs.lastDriveApkVersionKey;
        versionName = prefs.lastDriveApkVersionName;
        versionCode = prefs.lastDriveApkVersionCode;
        checkedContents = true;
      } else if (probe.acceptsRanges &&
          remoteSize != null &&
          remoteSize >= 22) {
        final manifest = await ApkManifestInspector.inspectRemote(
          totalBytes: remoteSize,
          fetchRange: (start, end) =>
              _network.fetchRange(probe.resolvedUrl, start, end),
        );
        if (manifest != null &&
            manifest.packageName == installed.packageName) {
          checkedContents = true;
          versionName = manifest.versionName;
          versionCode = manifest.versionCode;
          versionKey = manifest.versionKey;
          await prefs.recordDriveApkMetadata(
            modifiedAtIso: remoteModIso,
            sizeBytes: remoteSize,
            versionKey: versionKey,
            versionName: versionName,
            versionCode: versionCode,
          );
        }
      }

      if (checkedContents && versionName != null && versionCode != null) {
        final isNewer = versionCode > installed.versionCode ||
            compareAppVersions(versionName, installed.versionName) > 0;
        if (!isNewer) {
          _appUpdate = null;
          return;
        }
        final key = versionKey ?? '$versionName+$versionCode';
        _appUpdate = AppUpdateCandidate(
          versionKey: key,
          downloadUrl: probe.resolvedUrl,
          versionName: versionName,
          versionCode: versionCode,
          modifiedAt: remoteMod,
          sizeBytes: remoteSize,
          checkedFileContents: true,
          isIgnored: prefs.ignoredAppVersionKey == key,
        );
        return;
      }

      // Fallback when Range manifest inspection wasn't available: avoid
      // hallucinating updates from tiny Drive upload/clock skews.
      final cachedVersionAlreadyInstalled =
          prefs.lastDriveApkVersionCode != null &&
          prefs.lastDriveApkVersionCode! <= installed.versionCode &&
          remoteSize != null &&
          remoteSize == prefs.lastDriveApkSizeBytes;
      final sizeDiffersFromCached =
          remoteSize != null &&
          prefs.lastDriveApkSizeBytes != null &&
          remoteSize != prefs.lastDriveApkSizeBytes;
      final timestampLooksNewer =
          !cachedVersionAlreadyInstalled &&
          remoteMod != null &&
          installedTime != null &&
          remoteMod.isAfter(installedTime.add(const Duration(hours: 1))) &&
          (prefs.lastDriveApkSizeBytes == null ||
              remoteSize == null ||
              sizeDiffersFromCached);
      if (timestampLooksNewer) {
        final key =
            'drive:${remoteMod.millisecondsSinceEpoch}:${remoteSize ?? 0}';
        await prefs.recordDriveApkMetadata(
          modifiedAtIso: remoteModIso,
          sizeBytes: remoteSize,
        );
        _appUpdate = AppUpdateCandidate(
          versionKey: key,
          downloadUrl: probe.resolvedUrl,
          modifiedAt: remoteMod,
          sizeBytes: remoteSize,
          checkedFileContents: false,
          isIgnored: prefs.ignoredAppVersionKey == key,
        );
      } else {
        _appUpdate = null;
      }
    } catch (e) {
      final detail = friendlyErrorMessage(
        e,
        fallback: 'Drive could not be reached.',
      );
      _appCheckError = 'Mangrin app update check failed: $detail';
    }
  }

  Future<void> _checkMahomiUpdateInner({
    required AppPreferencesRepository prefs,
    required bool force,
  }) async {
    try {
      await _mahomi.ensureBundleLoaded();
      final installed = await _installedInfoLoader();
      final raw = await _network.fetchMahomiBundleRaw();
      if (raw == null || raw.trim().isEmpty) {
        _mahomiCheckError =
            'Mahomi update check failed: empty response from Drive.';
        return;
      }
      final decoded = tryParseJson(raw);
      if (decoded is! Map) {
        _mahomiCheckError =
            'Mahomi update check failed: invalid bundle response.';
        return;
      }
      // Validate schema + SHA-256 WITHOUT failing on min_app_version so we
      // can surface an explicit warning when a newer Mahomi needs a newer app.
      final validation = validateBundleJson(asJsonMap(decoded));
      if (!validation.ok || validation.bundle == null) {
        _mahomiCheckError =
            'Mahomi update check failed: bundle verification failed.';
        return;
      }

      final next = validation.bundle!;
      final current = _mahomi.activeBundle;
      final minApp = next.minAppVersion.trim();
      final requiresAppUpdate = minApp.isNotEmpty &&
          compareAppVersions(minApp, installed.versionName) > 0;
      final displayVersion = next.displayVersion.trim().isNotEmpty
          ? next.displayVersion.trim()
          : next.bundleVersion;
      final versionKey = displayVersion;

      // Always warn immediately when Mahomi requires a newer app version.
      if (requiresAppUpdate) {
        _mahomiUpdate = MahomiUpdateCandidate(
          versionKey: versionKey,
          displayVersion: displayVersion,
          bundleVersion: next.bundleVersion,
          minAppVersion: minApp,
          requiresAppUpdate: true,
          updatedAt: next.updatedAt,
          bundle: next,
          isIgnored: false,
        );
        return;
      }

      // First-ever sync: install silently so Mahomi works immediately.
      if (current == null) {
        final applier = _mahomiApplier ?? () => _mahomi.refreshBundle(force: true);
        await applier();
        _mahomiUpdate = null;
        return;
      }

      final versionCmp = compareAppVersions(
        displayVersion,
        current.displayVersion,
      );
      final hasNewerDisplayVersion =
          displayVersion != current.displayVersion &&
          (versionCmp > 0 || next.bundleSeq > current.bundleSeq);
      final sameVersionRebuilt =
          displayVersion == current.displayVersion &&
          (next.bundleSeq > current.bundleSeq ||
              (next.sha256.isNotEmpty &&
                  current.sha256.isNotEmpty &&
                  next.sha256 != current.sha256));

      if (hasNewerDisplayVersion) {
        _mahomiUpdate = MahomiUpdateCandidate(
          versionKey: versionKey,
          displayVersion: displayVersion,
          bundleVersion: next.bundleVersion,
          minAppVersion: minApp,
          requiresAppUpdate: false,
          updatedAt: next.updatedAt,
          bundle: next,
          isIgnored: prefs.ignoredMahomiVersionKey == versionKey,
        );
        return;
      }

      if (sameVersionRebuilt) {
        final seqKey = '$versionKey#${next.bundleSeq}';
        if (force) {
          _mahomiUpdate = MahomiUpdateCandidate(
            versionKey: seqKey,
            displayVersion: displayVersion,
            bundleVersion: next.bundleVersion,
            minAppVersion: minApp,
            requiresAppUpdate: false,
            updatedAt: next.updatedAt,
            bundle: next,
            isIgnored: prefs.ignoredMahomiVersionKey == seqKey,
          );
        } else if (prefs.autoUpdatesEnabled &&
            prefs.ignoredMahomiVersionKey != versionKey) {
          // Routine config/key refresh within the exact same Mahomi version.
          final applier =
              _mahomiApplier ?? () => _mahomi.refreshBundle(force: true);
          await applier();
          _mahomiUpdate = null;
        }
        return;
      }

      _mahomiUpdate = null;
    } catch (e) {
      final detail = friendlyErrorMessage(
        e,
        fallback: 'Could not reach Mahomi updates.',
      );
      _mahomiCheckError = 'Mahomi update check failed: $detail';
    }
  }

  /// Ignores the current pending Mangrin APK version.
  Future<void> ignoreAppUpdate(AppPreferencesRepository prefs) async {
    final pending = _appUpdate;
    if (pending == null) return;
    await prefs.setIgnoredAppVersionKey(pending.versionKey);
    _appUpdate = pending.copyWith(isIgnored: true);
    notifyListeners();
  }

  /// Ignores the current pending Mahomi version (blocked when incompatible
  /// with the current app version so the warning stays visible).
  Future<void> ignoreMahomiUpdate(AppPreferencesRepository prefs) async {
    final pending = _mahomiUpdate;
    if (pending == null || pending.requiresAppUpdate) return;
    await prefs.setIgnoredMahomiVersionKey(pending.versionKey);
    _mahomiUpdate = pending.copyWith(isIgnored: true);
    notifyListeners();
  }

  /// Cancels an active APK download.
  void cancelAppDownload() {
    if (!_isDownloadingApp) return;
    _cancelDownloadRequested = true;
    notifyListeners();
  }

  /// Downloads, validates (`packageName` & non-downgrade), and opens the
  /// Android installer for the pending Mangrin APK update.
  Future<AppInstallResult> downloadAndInstallAppUpdate({
    required AppPreferencesRepository prefs,
  }) async {
    final pending = _appUpdate;
    if (pending == null) {
      return const AppInstallResult(
        ok: false,
        status: 'error',
        message: 'No app update available.',
      );
    }
    if (_isDownloadingApp) {
      return const AppInstallResult(
        ok: false,
        status: 'error',
        message: 'Download already in progress.',
      );
    }

    final updatesDir = await _updatesDirLoader();
    if (updatesDir == null || updatesDir.isEmpty) {
      return const AppInstallResult(
        ok: false,
        status: 'error',
        message: 'APK installs work on Android devices only.',
      );
    }

    _isDownloadingApp = true;
    _cancelDownloadRequested = false;
    _appDownloadProgress = 0.0;
    notifyListeners();

    final apkPath = '$updatesDir/mangrin_update.apk';
    try {
      final err = await _network.downloadToFile(
        url: pending.downloadUrl,
        destinationPath: apkPath,
        onProgress: (p) {
          _appDownloadProgress = p;
          notifyListeners();
        },
        isCancelled: () => _cancelDownloadRequested,
      );
      if (err == 'cancelled') {
        return const AppInstallResult(
          ok: false,
          status: 'cancelled',
          message: 'Download cancelled.',
        );
      }
      if (err != null) {
        return AppInstallResult(ok: false, status: 'error', message: err);
      }

      final installed = await _installedInfoLoader();
      final apkInfo = await _apkInspector(apkPath);
      if (apkInfo != null) {
        final pkg = (apkInfo['packageName'] ?? '').toString().trim();
        final vName = (apkInfo['versionName'] ?? '').toString().trim();
        final vCode = (apkInfo['versionCode'] as num?)?.toInt();
        if (pkg.isNotEmpty && pkg != installed.packageName) {
          return AppInstallResult(
            ok: false,
            status: 'error',
            message: 'Downloaded APK belongs to "$pkg", not ${installed.packageName}.',
          );
        }
        if (vCode != null && vCode < installed.versionCode) {
          return AppInstallResult(
            ok: false,
            status: 'error',
            message: 'Downloaded build ($vName) is older than your installed app.',
          );
        }
        if (vName.isNotEmpty && vCode != null) {
          await prefs.recordDriveApkMetadata(
            modifiedAtIso: pending.modifiedAt?.toIso8601String(),
            sizeBytes: pending.sizeBytes,
            versionKey: '$vName+$vCode',
            versionName: vName,
            versionCode: vCode,
          );
        }
      }

      final installStatus = await _apkInstaller(apkPath);
      if (installStatus == 'started') {
        if (prefs.ignoredAppVersionKey == pending.versionKey) {
          await prefs.setIgnoredAppVersionKey(null);
        }
        return const AppInstallResult(
          ok: true,
          status: 'started',
          message: 'Installer opened — tap Install to finish.',
        );
      }
      if (installStatus == 'permission_required') {
        return const AppInstallResult(
          ok: false,
          status: 'permission_required',
          message: 'Allow installing unknown apps, then tap Update again.',
        );
      }
      return AppInstallResult(
        ok: false,
        status: 'error',
        message: installStatus.replaceFirst(RegExp(r'^error:'), ''),
      );
    } finally {
      _isDownloadingApp = false;
      _cancelDownloadRequested = false;
      _appDownloadProgress = null;
      notifyListeners();
    }
  }

  /// Applies a compatible Mahomi bundle update via [MahomiService].
  Future<({bool ok, String message})> applyMahomiUpdate({
    required AppPreferencesRepository prefs,
  }) async {
    final pending = _mahomiUpdate;
    if (pending == null) {
      return (ok: false, message: 'No Mahomi update available.');
    }
    if (pending.requiresAppUpdate) {
      return (
        ok: false,
        message:
            'Update Mangrin to v${pending.minAppVersion} or newer to keep using Mahomi.',
      );
    }
    if (_isUpdatingMahomi) {
      return (ok: false, message: 'Mahomi update already running.');
    }

    _isUpdatingMahomi = true;
    notifyListeners();
    try {
      final applier = _mahomiApplier ?? () => _mahomi.refreshBundle(force: true);
      final res = await applier();
      if (res.ok) {
        if (prefs.ignoredMahomiVersionKey == pending.versionKey) {
          await prefs.setIgnoredMahomiVersionKey(null);
        }
        _mahomiUpdate = null;
        return (
          ok: true,
          message: 'Mahomi updated to ${pending.versionLabel}.',
        );
      }
      return (
        ok: false,
        message: res.error != null
            ? friendlyErrorMessage(
                res.error!,
                fallback: 'Couldn’t update Mahomi right now.',
              )
            : 'Couldn’t update Mahomi right now.',
      );
    } finally {
      _isUpdatingMahomi = false;
      notifyListeners();
    }
  }
}
