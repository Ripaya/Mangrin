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
        _httpClient = client ?? _createClient(userAgent ?? defaultBrowserUserAgent);

  static final MangrinBridgeNetwork shared = MangrinBridgeNetwork();

  static const String defaultBrowserUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Duration _connectTimeout = Duration(seconds: 20);

  final String _userAgent;
  final http.Client _httpClient;

  String get userAgent => _userAgent;
  http.Client get httpClient => _httpClient;

  static IOClient _createClient(String userAgent) {
    final inner = HttpClient()
      ..connectionTimeout = _connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..userAgent = userAgent;
    return IOClient(inner);
  }
}
