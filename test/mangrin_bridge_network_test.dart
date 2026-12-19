import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/data/services/mangrin_bridge_network.dart';

String? _header(http.BaseRequest request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value;
  }
  return null;
}

void main() {
  group('MangrinBridgeNetwork', () {
    test('sends a browser User-Agent by default', () async {
      http.BaseRequest? seen;
      final network = MangrinBridgeNetwork(
        client: MockClient((request) async {
          seen = request;
          return http.Response('ok', 200);
        }),
      );

      final response = await network.httpClient.get(
        Uri.parse('https://raw.githubusercontent.com/example/repo/main/index.json'),
      );

      expect(response.statusCode, 200);
      expect(network.userAgent, MangrinBridgeNetwork.defaultBrowserUserAgent);
      expect(
        _header(seen!, 'user-agent'),
        MangrinBridgeNetwork.defaultBrowserUserAgent,
      );
    });

    test('respects a caller-provided User-Agent', () async {
      http.BaseRequest? seen;
      final network = MangrinBridgeNetwork(
        userAgent: 'MangrinTest/1.0',
        client: MockClient((request) async {
          seen = request;
          return http.Response('ok', 200);
        }),
      );

      await network.httpClient.get(
        Uri.parse('https://example.com/'),
        headers: {'user-agent': 'ExtensionAgent/2.0'},
      );

      expect(_header(seen!, 'user-agent'), 'ExtensionAgent/2.0');
    });

    test('stores response cookies and sends them on later requests', () async {
      final requests = <http.BaseRequest>[];
      final network = MangrinBridgeNetwork(
        client: MockClient((request) async {
          requests.add(request);
          if (requests.length == 1) {
            return http.Response(
              'first',
              200,
              headers: {
                'set-cookie':
                    'sid=abc; Path=/; Expires=Wed, 09 Jun 2027 10:18:14 GMT, '
                    'theme=dark; Path=/',
              },
            );
          }
          return http.Response('second', 200);
        }),
      );

      await network.httpClient.get(Uri.parse('https://example.com/one'));

      final stored = await network.getCookies('https://example.com/two');
      final decoded = (jsonDecode(stored!) as List).cast<Map<String, dynamic>>();
      expect(
        decoded,
        containsAll([
          {'name': 'sid', 'value': 'abc'},
          {'name': 'theme', 'value': 'dark'},
        ]),
      );

      await network.httpClient.get(
        Uri.parse('https://example.com/two'),
        headers: {'User-Agent': 'Custom/1.0'},
      );

      expect(_header(requests.last, 'cookie'), 'sid=abc; theme=dark');
      expect(_header(requests.last, 'user-agent'), 'Custom/1.0');
    });

    test('does not override an explicit Cookie header', () async {
      http.BaseRequest? seen;
      final network = MangrinBridgeNetwork(
        client: MockClient((request) async {
          seen = request;
          return http.Response('ok', 200);
        }),
      );
      await network.setCookies('https://example.com/', ['sid=stored']);

      await network.httpClient.get(
        Uri.parse('https://example.com/'),
        headers: {'Cookie': 'sid=caller'},
      );

      expect(_header(seen!, 'cookie'), 'sid=caller');
    });

    test('setCookies adds and clears cookies from the shared jar', () async {
      http.BaseRequest? seen;
      final network = MangrinBridgeNetwork(
        client: MockClient((request) async {
          seen = request;
          return http.Response('ok', 200);
        }),
      );

      await network.setCookies('https://example.com/a', ['a=1; Path=/']);
      await network.setCookies('https://example.com/b', ['b=2; Path=/']);
      await network.httpClient.get(Uri.parse('https://example.com/'));
      expect(_header(seen!, 'cookie'), 'a=1; b=2');

      await network.setCookies('https://example.com/', ['a=; Max-Age=0']);
      final stored =
          (jsonDecode((await network.getCookies('https://example.com/'))!)
                  as List)
              .cast<Map<String, dynamic>>();
      expect(stored, [
        {'name': 'b', 'value': '2'},
      ]);
    });

    test('uses a separate download client when provided', () async {
      var regularCalls = 0;
      var downloadCalls = 0;
      final network = MangrinBridgeNetwork(
        client: MockClient((_) async {
          regularCalls++;
          return http.Response('regular', 200);
        }),
        downloadClient: MockClient((_) async {
          downloadCalls++;
          return http.Response('download', 200);
        }),
      );

      final regular = await network.httpClient.get(
        Uri.parse('https://example.com/index.json'),
      );
      final download = await network.downloadClient.get(
        Uri.parse('https://example.com/plugin.apk'),
      );

      expect(regular.body, 'regular');
      expect(download.body, 'download');
      expect(regularCalls, 1);
      expect(downloadCalls, 1);
    });
  });
}
