import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/data/services/mahomi_service.dart';

void main() {
  test('mahomiErrorMessage explains keys_rotated without raw diagnostics', () {
    const error = MahomiSourceException(
      'keys_rotated',
      'MangaFire API signing keys rejected',
      httpStatus: 403,
      wafBlocked: true,
    );
    final message = mahomiErrorMessage(error);
    expect(message, contains('signing keys expired or rotated'));
    expect(message, contains('Refresh the Mahomi bundle in You → Plugins'));
    expect(message, isNot(contains('MahomiSourceException')));
    expect(message, isNot(contains('keys_rotated')));
    expect(message, isNot(contains('HTTP 403')));
  });

  test('mahomiErrorMessage keeps already-friendly key rotation copy', () {
    const error = MahomiSourceException(
      'key_retired',
      'MangaFire signing keys expired or rotated. '
          'Refresh the Mahomi bundle in You → Mahomi, or choose another source.',
    );
    expect(
      mahomiErrorMessage(error),
      'MangaFire signing keys expired or rotated. '
      'Refresh the Mahomi bundle in You → Mahomi, or choose another source.',
    );
  });

  test('mahomiErrorMessage humanizes DNS and network failures', () {
    const raw =
        "ClientException with SocketException: Failed host lookup: "
        "'m3z.mfcdn3.xyz' (OS Error: No address associated with hostname, "
        'errno = 7), uri=https://m3z.mfcdn3.xyz/mf/abc/h/p.jpg';
    final socketMessage = mahomiErrorMessage(
      const SocketException('Failed host lookup: m3z.mfcdn3.xyz'),
    );
    expect(socketMessage, contains("Server address couldn't be found"));
    expect(socketMessage, isNot(contains('m3z.mfcdn3.xyz')));

    const sourceError = MahomiSourceException('network_error', raw);
    final sourceMessage = mahomiErrorMessage(sourceError);
    expect(sourceMessage, contains("Server address couldn't be found"));
    expect(sourceMessage, isNot(contains('MahomiSourceException')));
    expect(sourceMessage, isNot(contains('network_error')));
    expect(sourceMessage, isNot(contains('m3z.mfcdn3.xyz')));
    expect(sourceMessage, isNot(contains('errno')));
  });

  test('mahomiErrorMessage surfaces challenge and state messages cleanly', () {
    const challenge = MahomiChallengeException(
      sourceId: 'mangafire',
      url: 'https://mangafire.to/',
      message:
          'Cloudflare / bot protection blocked Mahomi. Open WebView to verify.',
      isWaf: true,
    );
    expect(mahomiErrorMessage(challenge), contains('Open WebView'));
    expect(
      mahomiErrorMessage(StateError('No chapters returned')),
      'No chapters returned',
    );
  });
}
