import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Result returned from the native in-app Cloudflare / bot challenge WebView.
class WebViewChallengeResult {
  const WebViewChallengeResult({
    required this.solved,
    this.cookies = '',
    this.userAgent,
  });

  final bool solved;
  final String cookies;
  final String? userAgent;
}

/// Thin wrapper over the `manga.grin/native` Android platform channel.
/// Gracefully degrades to safe no-ops in unit tests and non-Android hosts.
class NativePlatformService {
  NativePlatformService._();

  static final NativePlatformService instance = NativePlatformService._();

  static const MethodChannel _channel = MethodChannel('manga.grin/native');
  static const EventChannel _volumeChannel =
      EventChannel('manga.grin/volume_keys');

  Stream<String>? _volumeKeyStream;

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

  Future<WebViewChallengeResult> openChallengeWebView({
    required String url,
    String? userAgent,
    String title = 'Verify Connection',
  }) async {
    if (!_isAndroid) {
      return const WebViewChallengeResult(solved: false);
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'openChallengeWebView',
        {
          'url': url,
          'title': title,
          if (userAgent != null && userAgent.isNotEmpty) 'userAgent': userAgent,
        },
      );
      if (res == null) return const WebViewChallengeResult(solved: false);
      return WebViewChallengeResult(
        solved: res['solved'] == true,
        cookies: res['cookies'] as String? ?? '',
        userAgent: res['userAgent'] as String?,
      );
    } catch (_) {
      return const WebViewChallengeResult(solved: false);
    }
  }

  Future<String> getCookiesForUrl(String url) async {
    if (!_isAndroid) return '';
    try {
      return await _channel
              .invokeMethod<String>('getCookiesForUrl', {'url': url}) ??
          '';
    } catch (_) {
      return '';
    }
  }

  Future<void> clearWebViewCookies() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('clearWebViewCookies');
    } catch (_) {}
  }
}
