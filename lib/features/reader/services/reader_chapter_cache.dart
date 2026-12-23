import 'dart:async';
import 'dart:typed_data';

import '../../../core/utils/network_error_utils.dart';
import '../../../data/models/source_models.dart';

import 'package:http/http.dart' as http;

import '../../../data/services/mangrin_bridge_network.dart';

/// In-memory page byte cache bound to the currently open chapter.
///
/// Keeps every fetched page of the active chapter resident in memory so
/// scrolling back and forth is instantaneous (zero re-fetching). When the user
/// switches to another chapter, [activateChapter] clears the previous chapter's
/// bytes immediately to keep RAM usage predictable.
class ReaderChapterCache {
  ReaderChapterCache({
    this.maxBytes = 96 * 1024 * 1024, // 96 MB soft cap per active chapter
    http.Client? client,
  }) : _injectedClient = client;

  final int maxBytes;
  final http.Client? _injectedClient;

  String? _activeChapterKey;
  final Map<String, Uint8List> _bytes = {};
  final Map<String, double> _aspectRatios = {};
  final Map<String, Future<Uint8List>> _inFlight = {};
  final List<String> _insertOrder = [];
  int _storedBytes = 0;

  String? get activeChapterKey => _activeChapterKey;
  int get cachedPageCount => _bytes.length;
  int get storedBytes => _storedBytes;

  double? aspectRatioFor(String url) => _aspectRatios[url.trim()];

  void putAspectRatio(String url, double ratio) {
    if (ratio.isFinite && ratio > 0.05 && ratio < 20.0) {
      _aspectRatios[url.trim()] = ratio;
    }
  }

  void activateChapter(String chapterKey) {
    if (_activeChapterKey == chapterKey) return;
    clear();
    _activeChapterKey = chapterKey;
  }

  Uint8List? peek(String url) => _bytes[url];

  void putBytes(String key, Uint8List data) {
    if (_bytes.containsKey(key) || data.length > maxBytes) return;
    while (_storedBytes + data.length > maxBytes && _insertOrder.isNotEmpty) {
      final oldest = _insertOrder.removeAt(0);
      final removed = _bytes.remove(oldest);
      if (removed != null) _storedBytes -= removed.length;
    }
    _bytes[key] = data;
    _insertOrder.add(key);
    _storedBytes += data.length;
  }

  Future<Uint8List> getOrFetch(PageUrl page) {
    final key = page.url.trim();
    final cached = _bytes[key];
    if (cached != null) return Future<Uint8List>.value(cached);

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final chapterAtStart = _activeChapterKey;
    late final Future<Uint8List> future;
    future = _download(page).then(
      (bytes) {
        if (identical(_inFlight[key], future)) {
          _inFlight.remove(key);
        }
        if (_activeChapterKey == chapterAtStart) {
          putBytes(key, bytes);
        }
        return bytes;
      },
      onError: (Object err, StackTrace st) {
        if (identical(_inFlight[key], future)) {
          _inFlight.remove(key);
        }
        Error.throwWithStackTrace(err, st);
      },
    );
    _inFlight[key] = future;
    return future;
  }

  void preloadAhead(List<PageUrl> pages, int currentIndex, {int count = 4}) {
    if (pages.isEmpty || count <= 0) return;
    final start = (currentIndex - 1).clamp(0, pages.length - 1);
    final end = (currentIndex + count).clamp(0, pages.length - 1);
    for (var i = start; i <= end; i++) {
      final p = pages[i];
      if (_bytes.containsKey(p.url.trim()) ||
          _inFlight.containsKey(p.url.trim())) {
        continue;
      }
      unawaited(getOrFetch(p).then((_) {}, onError: (_) {}));
    }
  }

  Future<Uint8List> _download(PageUrl page) async {
    final rawUrl = page.url.trim();
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) {
      throw const NetworkRequestException(
        'This page has an invalid link.',
        kind: NetworkErrorKind.badUrl,
        retryable: false,
      );
    }
    final isLocalProxy = uri.host == '127.0.0.1' || uri.host == 'localhost';
    final headers = <String, String>{
      if (!isLocalProxy && page.headers != null) ...page.headers!,
    };
    final client =
        _injectedClient ??
        (isLocalProxy ? http.Client() : MangrinBridgeNetwork.shared.httpClient);
    try {
      return await fetchPageBytesWithRetry(
        client: client,
        uri: uri,
        headers: headers.isEmpty ? null : headers,
        process: page.process,
        timeout: const Duration(seconds: 25),
        maxAttempts: isLocalProxy ? 1 : 3,
      );
    } finally {
      if (_injectedClient == null && isLocalProxy) client.close();
    }
  }

  void clear() {
    _bytes.clear();
    _aspectRatios.clear();
    _inFlight.clear();
    _insertOrder.clear();
    _storedBytes = 0;
  }
}
