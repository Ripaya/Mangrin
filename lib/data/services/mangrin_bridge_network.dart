import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// [BridgeNetwork] implementation for Mangrin.
///
/// Supplies the extension bridge with a plain, correctly configured
/// `dart:io` HTTP client instead of letting it fall back to its own
/// `connectionFactory`. That fallback returns an unencrypted `Socket` for
/// HTTPS URLs, which is why GitHub, repository, and plugin requests used to
/// fail with an invalid-request-method error even though the device had
/// working internet.
class MangrinBridgeNetwork extends BridgeNetwork {
  MangrinBridgeNetwork({
    String? userAgent,
    http.Client? client,
    http.Client? downloadClient,
  }) : _userAgent = userAgent ?? defaultBrowserUserAgent,
       _injectedClient = client,
       _injectedDownloadClient = downloadClient;

  /// Chrome-on-Android User-Agent used for repositories, extension requests,
  /// and downloads so sites that serve browser content or check Cloudflare
  /// see a consistent, normal browser session.
  static const String defaultBrowserUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  final String _userAgent;
  final http.Client? _injectedClient;
  final http.Client? _injectedDownloadClient;
  final Map<String, Map<String, String>> _cookies = {};

  static const Duration _connectTimeout = Duration(seconds: 20);

  late final http.Client _httpClient = _SessionClient(
    _injectedClient ?? _createClient(_userAgent),
    _userAgent,
    _cookies,
  );

  late final http.Client _downloadClient = _SessionClient(
    _injectedDownloadClient ?? _injectedClient ?? _createClient(_userAgent),
    _userAgent,
    _cookies,
  );

  static IOClient _createClient(String userAgent) {
    final inner = HttpClient()
      ..connectionTimeout = _connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..userAgent = userAgent;
    return IOClient(inner);
  }

  @override
  http.Client get httpClient => _httpClient;

  @override
  http.Client get downloadClient => _downloadClient;

  @override
  String? get userAgent => _userAgent;

  @override
  String? get proxy => null;

  @override
  String? get dns => null;

  @override
  Future<String?> getCookies(String url) async {
    final host = _hostOf(url);
    final store = _cookies[host];
    if (store == null || store.isEmpty) return null;
    return jsonEncode([
      for (final entry in store.entries)
        {'name': entry.key, 'value': entry.value},
    ]);
  }

  @override
  Future<void> setCookies(String url, List<String> cookies) async {
    final store = _cookies.putIfAbsent(_hostOf(url), () => {});
    for (final raw in cookies) {
      final first = raw.split(';').first.trim();
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final name = first.substring(0, eq).trim();
      final value = first.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty) {
        store.remove(name);
      } else {
        store[name] = value;
      }
    }
  }

  static String _hostOf(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed != null && parsed.host.isNotEmpty) return parsed.host;
    return url;
  }
}

/// Adds the app User-Agent and shared cookies to requests that don't already
/// carry them, and records `Set-Cookie` response headers in the shared jar.
class _SessionClient extends http.BaseClient {
  _SessionClient(this._inner, this._userAgent, this._cookies);

  final http.Client _inner;
  final String _userAgent;
  final Map<String, Map<String, String>> _cookies;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final lowerHeaders = {
      for (final key in request.headers.keys) key.toLowerCase(),
    };
    if (!lowerHeaders.contains('user-agent')) {
      request.headers['User-Agent'] = _userAgent;
    }
    if (!lowerHeaders.contains('cookie')) {
      final cookie = _cookieHeader(request.url.host);
      if (cookie != null) request.headers['Cookie'] = cookie;
    }

    final response = await _inner.send(request);
    _storeResponseCookies(
      request.url.host,
      _headerValue(response.headers, 'set-cookie'),
    );
    return response;
  }

  static String? _headerValue(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  String? _cookieHeader(String host) {
    final store = _cookies[host];
    if (store == null || store.isEmpty) return null;
    return store.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  void _storeResponseCookies(String host, String? header) {
    if (header == null || header.isEmpty) return;
    final store = _cookies.putIfAbsent(host, () => {});
    // Split combined Set-Cookie headers only where a new `name=` cookie starts,
    // keeping commas inside Expires dates intact.
    final parts = header.split(
      RegExp(r',(?=\s*[!#$%&\x27*+\-.^_`|~0-9A-Za-z]+=)'),
    );
    for (final part in parts) {
      final first = part.split(';').first.trim();
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final name = first.substring(0, eq).trim();
      final value = first.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty) {
        store.remove(name);
      } else {
        store[name] = value;
      }
    }
  }

  @override
  void close() {}
}
