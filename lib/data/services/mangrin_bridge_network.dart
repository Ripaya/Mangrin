import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Lightweight shared HTTP client & default browser User-Agent for Mangrin.
/// Replaces the former `dartotsu_extension_bridge` `BridgeNetwork`.
class MangrinBridgeNetwork {
  MangrinBridgeNetwork({
    String? userAgent,
    http.Client? client,
  })  : _userAgent = userAgent ?? defaultBrowserUserAgent,
        _customClient = client != null,
        _httpClient = client ?? _createClient(userAgent ?? defaultBrowserUserAgent);

  static final MangrinBridgeNetwork shared = MangrinBridgeNetwork();

  static const String defaultBrowserUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Duration _connectTimeout = Duration(seconds: 20);

  String _userAgent;
  final bool _customClient;
  http.Client _httpClient;

  String get userAgent => _userAgent;
  http.Client get httpClient => _httpClient;

  /// Updates the active User-Agent so subsequent HTTP requests match the exact
  /// native WebView User-Agent returned after site/challenge verification.
  void setUserAgent(String userAgent) {
    final trimmed = userAgent.trim();
    if (trimmed.isEmpty || trimmed == _userAgent) return;
    _userAgent = trimmed;
    if (!_customClient) {
      final previous = _httpClient;
      _httpClient = _createClient(_userAgent);
      previous.close();
    }
  }

  static IOClient _createClient(String userAgent) {
    final inner = HttpClient()
      ..connectionTimeout = _connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..userAgent = userAgent;
    return IOClient(inner);
  }
}
