import 'dart:io';

import 'package:flutter/services.dart';

import '../../data/services/cookie_store.dart';
import '../../data/services/mangrin_bridge_network.dart';

/// Result returned from the standalone native Android `WebViewActivity`.
class NativeWebViewResult {
  const NativeWebViewResult({
    required this.completed,
    this.cookies = '',
    this.userAgent,
    this.finalUrl,
    this.cleared = false,
  });

  /// `true` when the user closed/finished the activity with a result payload.
  /// `false` when cancelled or unavailable on the current platform.
  final bool completed;
  final String cookies;
  final String? userAgent;
  final String? finalUrl;
  final bool cleared;
}

/// Dedicated Dart wrapper over `MethodChannel('com.mangrin/webview')`.
///
/// Launches the standalone native Android `WebViewActivity`, seeds optional
/// initial cookies from [CookieStore], and automatically syncs returned
/// cookies and the exact WebView `User-Agent` into [CookieStore] and
/// [MangrinBridgeNetwork].
class NativeWebViewService {
  NativeWebViewService._();

  static final NativeWebViewService instance = NativeWebViewService._();

  static const MethodChannel _channel = MethodChannel('com.mangrin/webview');

  bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Opens `WebViewActivity` at [url].
  ///
  /// When [cookieStore] is provided (defaults to [CookieStore.shared]),
  /// existing cookies for [url] are passed as initial cookies unless
  /// [initialCookies] is explicitly supplied, and returned cookies are synced
  /// back to both [url] and [finalUrl] (plus any [extraSyncUrls]).
  Future<NativeWebViewResult> openWebView({
    required String url,
    String? title,
    String? initialCookies,
    List<String> extraSyncUrls = const [],
    CookieStore? cookieStore,
    MangrinBridgeNetwork? bridgeNetwork,
  }) async {
    if (!_isAndroid) {
      return const NativeWebViewResult(completed: false);
    }

    final store = cookieStore ?? CookieStore.shared;
    final network = bridgeNetwork ?? MangrinBridgeNetwork.shared;

    await store.load();
    final seedCookies = initialCookies ?? store.cookieHeaderForUrl(url);

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'openWebView',
        {
          'url': url,
          if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
          if (seedCookies != null && seedCookies.trim().isNotEmpty)
            'initialCookies': seedCookies,
        },
      );
      if (res == null) {
        return const NativeWebViewResult(completed: false);
      }

      final cookies = (res['cookies'] as String? ?? '').trim();
      final userAgent = (res['userAgent'] as String?)?.trim();
      final finalUrl = (res['finalUrl'] as String?)?.trim();
      final cleared = res['cleared'] == true;

      if (cleared) {
        await store.clear(url: url);
        if (finalUrl != null && finalUrl.isNotEmpty) {
          await store.clear(url: finalUrl);
        }
        for (final extra in extraSyncUrls) {
          if (extra.trim().isNotEmpty) await store.clear(url: extra);
        }
      }

      if (cookies.isNotEmpty) {
        await store.setCookieHeader(url, cookies);
        if (finalUrl != null && finalUrl.isNotEmpty && finalUrl != url) {
          await store.setCookieHeader(finalUrl, cookies);
        }
        for (final extra in extraSyncUrls) {
          if (extra.trim().isNotEmpty && extra != url && extra != finalUrl) {
            await store.setCookieHeader(extra, cookies);
          }
        }
      }

      if (userAgent != null && userAgent.isNotEmpty) {
        network.setUserAgent(userAgent);
      }

      return NativeWebViewResult(
        completed: true,
        cookies: cookies,
        userAgent: (userAgent != null && userAgent.isNotEmpty) ? userAgent : null,
        finalUrl: (finalUrl != null && finalUrl.isNotEmpty) ? finalUrl : null,
        cleared: cleared,
      );
    } catch (_) {
      return const NativeWebViewResult(completed: false);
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

  Future<bool> clearCookies() async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('clearCookies');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
