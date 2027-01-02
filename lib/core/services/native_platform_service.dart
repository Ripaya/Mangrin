import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Thin wrapper over the `manga.grin/native` Android platform channel.
/// Gracefully degrades to safe no-ops in unit tests and non-Android hosts.
class NativePlatformService {
  NativePlatformService._();

  static final NativePlatformService instance = NativePlatformService._();

  static const MethodChannel _channel = MethodChannel('manga.grin/native');
  static const EventChannel _volumeChannel =
      EventChannel('manga.grin/volume_keys');
  static const EventChannel _downloadActionsChannel =
      EventChannel('manga.grin/download_actions');
  static const EventChannel _notificationTapsChannel =
      EventChannel('manga.grin/notification_taps');

  Stream<String>? _volumeKeyStream;
  Stream<String>? _downloadActionStream;
  Stream<String>? _notificationTapStream;

  bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  /// Mode: `'default'`, `'shortEdges'`, or `'never'`.
  Future<void> setDisplayCutoutMode(String mode) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setDisplayCutoutMode', {'mode': mode});
    } catch (_) {}
  }

  Future<void> setVolumeKeysEnabled(bool enabled) async {
    if (!_isAndroid) return;
    try {
      await _channel
          .invokeMethod<void>('setVolumeKeysEnabled', {'enabled': enabled});
    } catch (_) {}
  }

  /// Broadcast stream emitting `'up'` or `'down'` when hardware volume keys
  /// are intercepted inside the reader.
  Stream<String> get volumeKeyEvents {
    if (!_isAndroid) return const Stream<String>.empty();
    _volumeKeyStream ??= _volumeChannel
        .receiveBroadcastStream()
        .where((e) => e is String && (e == 'up' || e == 'down'))
        .cast<String>();
    return _volumeKeyStream!;
  }

  /// Broadcast stream emitting `'pause'`, `'resume'`, or `'cancel'` when the
  /// user taps an action button on the background download notification.
  Stream<String> get downloadNotificationActions {
    if (!_isAndroid) return const Stream<String>.empty();
    _downloadActionStream ??= _downloadActionsChannel
        .receiveBroadcastStream()
        .where((e) =>
            e is String && (e == 'pause' || e == 'resume' || e == 'cancel'))
        .cast<String>();
    return _downloadActionStream!;
  }

  /// Broadcast stream emitting raw JSON payloads when the user taps a
  /// notification while the app is running.
  Stream<String> get notificationTapEvents {
    if (!_isAndroid) return const Stream<String>.empty();
    _notificationTapStream ??= _notificationTapsChannel
        .receiveBroadcastStream()
        .where((e) => e is String && e.isNotEmpty)
        .cast<String>();
    return _notificationTapStream!;
  }

  /// Returns and clears the notification payload that cold-started the app.
  Future<String?> consumeInitialNotificationPayload() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<String>(
        'consumeInitialNotificationPayload',
      );
      return (raw != null && raw.trim().isNotEmpty) ? raw : null;
    } catch (_) {
      return null;
    }
  }

  /// Returns and clears the last fatal native Java/Kotlin crash trace, if any.
  Future<String?> consumeLastNativeCrash() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<String>(
        'consumeLastNativeCrash',
      );
      return (raw != null && raw.trim().isNotEmpty) ? raw : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> isWifiConnected() async {
    if (!_isAndroid) return true;
    try {
      final result = await _channel.invokeMethod<bool>('isWifiConnected');
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<String> getSystemLanguageCode() async {
    try {
      if (_isAndroid) {
        final code =
            await _channel.invokeMethod<String>('getSystemLanguageCode');
        if (code != null && code.trim().isNotEmpty) {
          return code.trim().toLowerCase().split(RegExp(r'[-_]')).first;
        }
      }
    } catch (_) {}
    try {
      final loc = Platform.localeName.trim().toLowerCase();
      if (loc.isNotEmpty) {
        return loc.split(RegExp(r'[-_]')).first;
      }
    } catch (_) {}
    return 'en';
  }

  Future<bool> saveImageToGallery({
    required Uint8List bytes,
    required String fileName,
    String mimeType = 'image/jpeg',
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('saveImageToGallery', {
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> shareText(String text, {String? subject}) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'subject': ?subject,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> shareImageBytes({
    required Uint8List bytes,
    required String fileName,
    String mimeType = 'image/jpeg',
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('shareImageBytes', {
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> showNotification({
    required String channelId,
    required int id,
    required String title,
    required String body,
    String? groupKey,
    String? payload,
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('showNotification', {
        'channelId': channelId,
        'id': id,
        'title': title,
        'body': body,
        'groupKey': ?groupKey,
        'payload': ?payload,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateDownloadNotification({
    required String title,
    required String body,
    int progress = 0,
    int max = 0,
    bool indeterminate = false,
    bool paused = false,
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('updateDownloadNotification', {
        'title': title,
        'body': body,
        'progress': progress,
        'max': max,
        'indeterminate': indeterminate,
        'paused': paused,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelDownloadNotification() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('cancelDownloadNotification');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!_isAndroid) return true;
    try {
      final ok =
          await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return ok ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!_isAndroid) return false;
    try {
      final ok =
          await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Installed package metadata (`packageName`, `versionName`, `versionCode`,
  /// `firstInstallTimeMs`, `lastUpdateTimeMs`) on Android; `null` elsewhere.
  Future<Map<String, dynamic>?> getInstalledAppInfo() async {
    if (!_isAndroid) return null;
    try {
      final raw =
          await _channel.invokeMapMethod<String, dynamic>('getInstalledAppInfo');
      return raw;
    } catch (_) {
      return null;
    }
  }

  /// Returns `<cacheDir>/updates` guaranteed to match `file_paths.xml`.
  Future<String?> getUpdatesCacheDir() async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getUpdatesCacheDir');
    } catch (_) {
      return null;
    }
  }

  /// Reads `packageName`, `versionName`, and `versionCode` from a local APK.
  Future<Map<String, dynamic>?> inspectApkFile(String path) async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
        'inspectApkFile',
        {'path': path},
      );
    } catch (_) {
      return null;
    }
  }

  /// Opens the Android system installer for [path] (inside `<cacheDir>/updates`).
  /// Returns `'started'`, `'permission_required'`, or `'error:<msg>'`.
  Future<String> installApk(String path, {bool openSettings = true}) async {
    if (!_isAndroid) return 'error:APK install is only supported on Android';
    try {
      final status = await _channel.invokeMethod<String>(
        'installApk',
        {'path': path, 'openSettings': openSettings},
      );
      return status ?? 'error:Unknown installer result';
    } catch (e) {
      return 'error:$e';
    }
  }
}
