import 'dart:async';
import 'dart:typed_data';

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
  final Map<String, Future<Uint8List>> _inFlight = {};
  final List<String> _insertOrder = [];
  int _storedBytes = 0;

  String? get activeChapterKey => _activeChapterKey;
  int get cachedPageCount => _bytes.length;
  int get storedBytes => _storedBytes;

  void activateChapter(String chapterKey) {
    if (_activeChapterKey == chapterKey) return;
    clear();
    _activeChapterKey = chapterKey;
  }

  Uint8List? peek(String url) => _bytes[url];

  void putBytes(String key, Uint8List data) {
    if (_bytes.containsKey(key)) return;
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
    final future = _download(page).then((bytes) {
      _inFlight.remove(key);
      if (_activeChapterKey == chapterAtStart) {
        putBytes(key, bytes);
      }
      return bytes;
    }).catchError((Object err, StackTrace st) {
      _inFlight.remove(key);
      throw err;
    });
    _inFlight[key] = future;
    return future;
  }

  void preloadAhead(List<PageUrl> pages, int currentIndex, {int count = 4}) {
    if (pages.isEmpty || count <= 0) return;
    final end = (currentIndex + count).clamp(0, pages.length - 1);
    for (var i = currentIndex; i <= end; i++) {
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
      throw Exception('Invalid page URL');
    }
    final isLocalProxy = uri.host == '127.0.0.1' || uri.host == 'localhost';
    final headers = <String, String>{
      if (!isLocalProxy && page.headers != null) ...page.headers!,
    };
    final client = _injectedClient ??
        (isLocalProxy
            ? http.Client()
            : MangrinBridgeNetwork.shared.httpClient);
    try {
      final response = await client
          .get(uri, headers: headers.isEmpty ? null : headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw Exception('Empty image response');
      }
      final processor = page.process;
      if (processor != null) {
        return await processor(bytes);
      }
      return bytes;
    } finally {
      if (_injectedClient == null && isLocalProxy) client.close();
    }
  }

  void clear() {
    _bytes.clear();
    _inFlight.clear();
    _insertOrder.clear();
    _storedBytes = 0;
  }
}
