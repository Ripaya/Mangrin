import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';

import '../../../core/constants/app_constants.dart';
import '../cookie_store.dart';

/// Fast Google Drive HTTP fetcher with persistent connection reuse, gzip
/// compression, and no-cache headers so newer `bundle.json` releases load
/// quickly and reliably.
class FastDriveBundleFetcher implements BundleHttpFetcher {
  FastDriveBundleFetcher()
    : _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..idleTimeout = const Duration(seconds: 15)
        ..autoUncompress = true;

  final HttpClient _client;

  @override
  Future<BundleHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    final request = await _client.getUrl(url).timeout(timeout);
    request.followRedirects = false;
    request.headers.set('Cache-Control', 'no-cache, no-store, must-revalidate');
    request.headers.set('Pragma', 'no-cache');
    request.headers.set('Accept-Encoding', 'gzip');
    request.headers.set('User-Agent', AppConstants.userAgent);
    headers.forEach((k, v) => request.headers.set(k, v));

    final response = await request.close().timeout(timeout);
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        await response
            .detachSocket()
            .then((socket) => socket.destroy())
            .catchError((_) {});
        throw MahomiSourceException(
          'response_too_large',
          'Bundle exceeded $maxBytes bytes',
          httpStatus: response.statusCode,
        );
      }
    }
    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = values.join(', ');
    });
    return BundleHttpResponse(
      status: response.statusCode,
      headers: responseHeaders,
      body: builder.takeBytes(),
    );
  }
}

/// Wraps [IoHttpTransport] to inject persisted cookies & capture `Set-Cookie`
/// responses automatically across all Mahomi API requests.
class CookieAwareTransport implements HttpTransport {
  CookieAwareTransport({
    required this.cookieStore,
    required this.userAgentGetter,
  });

  final CookieStore cookieStore;
  final String Function() userAgentGetter;
  final IoHttpTransport _inner = IoHttpTransport();

  @override
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    final effectiveHeaders = Map<String, String>.from(headers);
    final hasCookie = effectiveHeaders.keys.any(
      (k) => k.toLowerCase() == 'cookie',
    );
    if (!hasCookie) {
      final cookie = cookieStore.cookieHeaderForUrl(url.toString());
      if (cookie != null && cookie.isNotEmpty) {
        effectiveHeaders['Cookie'] = cookie;
      }
    }
    if (!effectiveHeaders.keys.any((k) => k.toLowerCase() == 'user-agent')) {
      effectiveHeaders['User-Agent'] = userAgentGetter();
    }

    final response = await _inner.send(
      method,
      url,
      headers: effectiveHeaders,
      body: body,
      timeout: timeout,
      maxBytes: maxBytes,
    );

    final setCookie = response.header('set-cookie');
    if (setCookie != null && setCookie.isNotEmpty) {
      unawaited(
        cookieStore.setCookieHeaders(url.toString(), setCookie.split('\n')),
      );
    }
    return response;
  }
}
