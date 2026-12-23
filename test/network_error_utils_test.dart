import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/core/utils/network_error_utils.dart';

void main() {
  test('friendlyErrorMessage hides raw DNS/SocketException diagnostics', () {
    const raw =
        'ClientException with SocketException: Failed host lookup: '
        "'m3z.mfcdn3.xyz' (OS Error: No address associated with hostname, "
        'errno = 7), uri=https://m3z.mfcdn3.xyz/mf/abc/h/p.jpg';
    final message = friendlyErrorMessage(Exception(raw));
    expect(message, contains("Server address couldn't be found"));
    expect(message, isNot(contains('m3z.mfcdn3.xyz')));
    expect(message, isNot(contains('ClientException')));
    expect(message, isNot(contains('SocketException')));
    expect(message, isNot(contains('errno')));
    expect(message, isNot(contains('uri=')));
  });

  test('friendlyErrorMessage maps typed transport exceptions', () {
    expect(
      friendlyErrorMessage(
        const SocketException('Failed host lookup: example.invalid'),
      ),
      contains("Server address couldn't be found"),
    );
    expect(
      friendlyErrorMessage(TimeoutException('Timed out')),
      contains('timed out'),
    );
    expect(
      friendlyErrorMessage(
        http.ClientException(
          'Connection closed before full header was received',
        ),
      ),
      contains('interrupted'),
    );
    expect(
      friendlyErrorMessage(HandshakeException('Handshake error')),
      contains('Secure connection failed'),
    );
  });

  test('fetchPageBytesWithRetry retries transient client failures', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) {
        throw http.ClientException(
          "Failed host lookup: 'm3z.mfcdn3.xyz'",
          request.url,
        );
      }
      return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
    });

    final bytes = await fetchPageBytesWithRetry(
      client: client,
      uri: Uri.parse('https://m3z.mfcdn3.xyz/page.jpg'),
      delay: (_) async {},
    );

    expect(calls, 2);
    expect(bytes, equals(Uint8List.fromList([1, 2, 3])));
  });

  test(
    'fetchPageBytesWithRetry retries 5xx then reports friendly failure',
    () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('server error', 503);
      });

      Object? caught;
      try {
        await fetchPageBytesWithRetry(
          client: client,
          uri: Uri.parse('https://cdn.example/page.jpg'),
          delay: (_) async {},
        );
      } catch (e) {
        caught = e;
      }

      expect(calls, 3);
      expect(caught, isA<NetworkRequestException>());
      final err = caught! as NetworkRequestException;
      expect(err.kind, NetworkErrorKind.server);
      expect(err.message, contains('temporarily unavailable'));
      expect(err.toString(), isNot(contains('HTTP 503')));
    },
  );

  test('fetchPageBytesWithRetry does not retry permanent 404', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('missing', 404);
    });

    await expectLater(
      fetchPageBytesWithRetry(
        client: client,
        uri: Uri.parse('https://cdn.example/missing.jpg'),
        delay: (_) async {},
      ),
      throwsA(
        isA<NetworkRequestException>()
            .having((e) => e.kind, 'kind', NetworkErrorKind.notFound)
            .having((e) => e.retryable, 'retryable', isFalse)
            .having(
              (e) => e.message,
              'message',
              contains('no longer available'),
            ),
      ),
    );
    expect(calls, 1);
  });

  test('fetchPageBytesWithRetry rejects HTML challenge pages', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response(
        '<!DOCTYPE html><html><body>Just a moment...</body></html>',
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      );
    });

    await expectLater(
      fetchPageBytesWithRetry(
        client: client,
        uri: Uri.parse('https://cdn.example/page.jpg'),
        delay: (_) async {},
      ),
      throwsA(
        isA<NetworkRequestException>()
            .having((e) => e.kind, 'kind', NetworkErrorKind.invalidResponse)
            .having((e) => e.message, 'message', contains('web page')),
      ),
    );
    expect(calls, 1);
  });
}
