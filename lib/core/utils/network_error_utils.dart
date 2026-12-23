import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// High-level category for network and page-image failures.
enum NetworkErrorKind {
  offline,
  hostUnreachable,
  timeout,
  interrupted,
  tls,
  server,
  notFound,
  blocked,
  invalidResponse,
  badUrl,
  unknown,
}

/// User-safe network failure. [toString] intentionally returns only the
/// friendly [message] so raw `SocketException` / `ClientException` diagnostics
/// (hostnames, OS errno values, request URIs) never leak into the UI.
class NetworkRequestException implements Exception {
  const NetworkRequestException(
    this.message, {
    this.kind = NetworkErrorKind.unknown,
    this.retryable = true,
    this.statusCode,
    this.cause,
  });

  final String message;
  final NetworkErrorKind kind;
  final bool retryable;
  final int? statusCode;
  final Object? cause;

  @override
  String toString() => message;
}

const List<String> _hostLookupMarkers = [
  'failed host lookup',
  'no address associated with hostname',
  'nodename nor servname',
  'name or service not known',
  'temporary failure in name resolution',
  'errno = 7',
];

({NetworkErrorKind kind, String message})? _classifyNetworkText(String text) {
  final lower = text.toLowerCase();
  if (_hostLookupMarkers.any(lower.contains)) {
    return (
      kind: NetworkErrorKind.hostUnreachable,
      message: "Server address couldn't be found. Check your connection and try again.",
    );
  }
  if (lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('timeoutexception')) {
    return (
      kind: NetworkErrorKind.timeout,
      message: 'Connection timed out. Check your connection and try again.',
    );
  }
  if (lower.contains('network is unreachable') ||
      lower.contains('network is down') ||
      lower.contains('network unreachable') ||
      lower.contains('no internet') ||
      lower.contains('internet connection appears to be offline') ||
      lower.contains('offline')) {
    return (
      kind: NetworkErrorKind.offline,
      message: 'No internet connection. Check your connection and try again.',
    );
  }
  if (lower.contains('handshake') ||
      lower.contains('certificate') ||
      lower.contains('tls') ||
      lower.contains('ssl')) {
    return (
      kind: NetworkErrorKind.tls,
      message: 'Secure connection failed. Please try again.',
    );
  }
  if (lower.contains('connection reset') ||
      lower.contains('connection closed') ||
      lower.contains('connection refused') ||
      lower.contains('connection aborted') ||
      lower.contains('connection terminated') ||
      lower.contains('broken pipe') ||
      lower.contains('no route to host')) {
    return (
      kind: NetworkErrorKind.interrupted,
      message: 'Connection was interrupted. Please try again.',
    );
  }
  if (lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('socketerror') ||
      lower.contains('httpexception') ||
      lower.contains('os error') ||
      lower.contains('network_error') ||
      lower.contains('network error')) {
    return (
      kind: NetworkErrorKind.interrupted,
      message: 'Network request failed. Check your connection and try again.',
    );
  }
  return null;
}

bool _looksTechnical(String raw) {
  final lower = raw.toLowerCase();
  return lower.contains('exception') ||
      lower.contains('socket') ||
      lower.contains('os error') ||
      lower.contains('errno') ||
      lower.contains('uri=https://') ||
      lower.contains('uri=http://') ||
      lower.contains('stack trace') ||
      lower.contains('mahomisourceexception') ||
      lower.contains('bad state:');
}

/// Returns true when [error] is (or wraps) a network transport failure.
bool isNetworkError(Object error) {
  if (error is NetworkRequestException ||
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException ||
      error is HttpException ||
      error is http.ClientException) {
    return true;
  }
  return _classifyNetworkText(error.toString()) != null;
}

/// Translates any error into concise, human-readable copy suitable for
/// snackbars, inline error states, and download queue rows.
String friendlyErrorMessage(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is NetworkRequestException) return error.message;

  if (error is SocketException) {
    final text = '${error.message} ${error.osError?.message ?? ''}';
    return _classifyNetworkText(text)?.message ??
        'Network request failed. Check your connection and try again.';
  }
  if (error is TimeoutException) {
    return 'Connection timed out. Check your connection and try again.';
  }
  if (error is HandshakeException || error is TlsException) {
    return 'Secure connection failed. Please try again.';
  }
  if (error is HttpException) {
    return _classifyNetworkText(error.message)?.message ??
        'Network request failed. Check your connection and try again.';
  }
  if (error is http.ClientException) {
    return _classifyNetworkText(error.message)?.message ??
        'Network request failed. Check your connection and try again.';
  }
  if (error is FormatException) {
    final msg = error.message.trim();
    return msg.isEmpty ? fallback : msg;
  }
  if (error is StateError) {
    final msg = error.message.trim();
    return msg.isEmpty ? fallback : msg;
  }

  final raw = error
      .toString()
      .trim()
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .trim();
  final network = _classifyNetworkText(raw);
  if (network != null) return network.message;
  if (raw.isEmpty || _looksTechnical(raw)) return fallback;
  return raw;
}

/// Wraps an underlying transport error into a user-safe [NetworkRequestException].
NetworkRequestException _wrapNetworkException(Object error) {
  if (error is NetworkRequestException) return error;
  if (isNetworkError(error)) {
    final text = error is SocketException
        ? '${error.message} ${error.osError?.message ?? ''}'
        : error is http.ClientException
        ? error.message
        : error is HttpException
        ? error.message
        : error.toString();
    final classified = _classifyNetworkText(text);
    return NetworkRequestException(
      classified?.message ??
          friendlyErrorMessage(
            error,
            fallback: 'Network request failed. Please try again.',
          ),
      kind: classified?.kind ?? NetworkErrorKind.interrupted,
      retryable: true,
      cause: error,
    );
  }
  return NetworkRequestException(
    friendlyErrorMessage(
      error,
      fallback: 'Could not load this page. Please try again.',
    ),
    kind: NetworkErrorKind.unknown,
    retryable: true,
    cause: error,
  );
}

String _httpStatusMessage(int status) {
  if (status == 401 || status == 403) {
    return 'The image server blocked this request. Try another source.';
  }
  if (status == 404 || status == 410) {
    return 'This page image is no longer available on this source.';
  }
  if (status == 408 || status == 504) {
    return 'The image server took too long to respond. Please try again.';
  }
  if (status == 429) {
    return 'The image server is busy. Please try again in a moment.';
  }
  if (status >= 500) {
    return 'The image server is temporarily unavailable. Please try again.';
  }
  return 'The image server returned an error (HTTP $status).';
}

NetworkErrorKind _httpStatusKind(int status) {
  if (status == 401 || status == 403) return NetworkErrorKind.blocked;
  if (status == 404 || status == 410) return NetworkErrorKind.notFound;
  if (status == 408 || status == 429 || status >= 500) {
    return NetworkErrorKind.server;
  }
  return NetworkErrorKind.invalidResponse;
}

bool _looksLikeHtmlPayload(Uint8List bytes) {
  if (bytes.isEmpty) return false;
  final sampleLength = bytes.length < 512 ? bytes.length : 512;
  final head = String.fromCharCodes(bytes.sublist(0, sampleLength))
      .trimLeft()
      .toLowerCase();
  return head.startsWith('<!doctype html') ||
      head.startsWith('<html') ||
      head.startsWith('<head') ||
      head.startsWith('<body');
}

/// Fetches page/image bytes with bounded retries for transient transport
/// failures and retryable HTTP statuses. All failures are surfaced as
/// [NetworkRequestException] with friendly copy and a `retryable` flag.
Future<Uint8List> fetchPageBytesWithRetry({
  required http.Client client,
  required Uri uri,
  Map<String, String>? headers,
  Future<Uint8List> Function(Uint8List bytes)? process,
  Duration timeout = const Duration(seconds: 20),
  int maxAttempts = 3,
  Future<void> Function(Duration) delay = Future<void>.delayed,
}) async {
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw const NetworkRequestException(
      'This page has an invalid link.',
      kind: NetworkErrorKind.badUrl,
      retryable: false,
    );
  }
  final attempts = maxAttempts < 1 ? 1 : maxAttempts;
  for (var attempt = 1; attempt <= attempts; attempt++) {
    try {
      final response = await client.get(uri, headers: headers).timeout(timeout);
      final status = response.statusCode;
      if (status < 200 || status >= 300) {
        final retryable =
            status == 408 || status == 425 || status == 429 || status >= 500;
        throw NetworkRequestException(
          _httpStatusMessage(status),
          kind: _httpStatusKind(status),
          retryable: retryable,
          statusCode: status,
        );
      }

      final contentType = (response.headers['content-type'] ?? '')
          .toLowerCase();
      if (contentType.contains('text/html') ||
          contentType.contains('application/json')) {
        throw const NetworkRequestException(
          'The image server returned a web page instead of an image. Try another source.',
          kind: NetworkErrorKind.invalidResponse,
          retryable: false,
        );
      }

      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw const NetworkRequestException(
          'The server returned an empty image. Please try again.',
          kind: NetworkErrorKind.invalidResponse,
          retryable: true,
        );
      }
      if (_looksLikeHtmlPayload(bytes)) {
        throw const NetworkRequestException(
          'The image server returned a web page instead of an image. Try another source.',
          kind: NetworkErrorKind.invalidResponse,
          retryable: false,
        );
      }

      if (process == null) return bytes;
      try {
        return await process(bytes);
      } catch (e) {
        throw NetworkRequestException(
          'The page image could not be decoded. Try again or switch source.',
          kind: NetworkErrorKind.invalidResponse,
          retryable: false,
          cause: e,
        );
      }
    } on NetworkRequestException catch (error) {
      if (!error.retryable || attempt >= attempts) rethrow;
    } catch (error) {
      final wrapped = _wrapNetworkException(error);
      if (!wrapped.retryable || attempt >= attempts) throw wrapped;
    }
    await delay(Duration(milliseconds: 450 * attempt));
  }
  throw const NetworkRequestException(
    'Could not load this page. Please try again.',
    kind: NetworkErrorKind.unknown,
    retryable: true,
  );
}
