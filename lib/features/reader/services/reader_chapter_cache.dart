import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../../../core/utils/network_error_utils.dart';
import '../../../data/models/source_models.dart';

import 'package:http/http.dart' as http;

import '../../../data/services/mangrin_bridge_network.dart';

/// In-memory page byte cache with multi-chapter LRU retention.
///
/// Keeps fetched pages for the active chapter plus recently visited/prefetched
/// chapters so paging backward/forward and chapter transitions are instant.
/// Memory stays bounded by [maxBytes] (global LRU across all chapters) and
/// [maxChapters] (least-recently-used chapters are dropped first).
class ReaderChapterCache {
  ReaderChapterCache({
    this.maxBytes = 96 * 1024 * 1024, // 96 MB soft cap across chapters
    this.maxChapters = 3,
    http.Client? client,
  }) : _injectedClient = client;

  final int maxBytes;
  final int maxChapters;
  final http.Client? _injectedClient;

  String? _activeChapterKey;
  final LinkedHashSet<String> _chapterOrder = LinkedHashSet<String>();
  final Map<String, LinkedHashSet<String>> _chapterPages = {};
  final LinkedHashMap<String, _CachedPage> _pages =
      LinkedHashMap<String, _CachedPage>();
  final Map<String, double> _aspectRatios = {};
  final Map<String, Future<Uint8List>> _inFlight = {};
  int _storedBytes = 0;

  String? get activeChapterKey => _activeChapterKey;
  int get cachedPageCount => _pages.length;
  int get storedBytes => _storedBytes;
  int get retainedChapterCount => _chapterOrder.length;

  double? aspectRatioFor(String url) => _aspectRatios[url.trim()];

  void putAspectRatio(String url, double ratio) {
    if (ratio.isFinite && ratio > 0.05 && ratio < 20.0) {
      _aspectRatios[url.trim()] = ratio;
    }
  }

  String _composite(String chapterKey, String url) => '$chapterKey\u0000$url';

  void _ensureChapter(String chapterKey) {
    final isNew = !_chapterOrder.contains(chapterKey);
    if (!isNew) _chapterOrder.remove(chapterKey);
    _chapterOrder.add(chapterKey);
    _chapterPages.putIfAbsent(chapterKey, () => LinkedHashSet<String>());
    final limit = maxChapters < 1 ? 1 : maxChapters;
    while (_chapterOrder.length > limit) {
      final oldest = _chapterOrder.first;
      if (oldest == _activeChapterKey || oldest == chapterKey) {
        // Keep the active/target chapter even if maxChapters is tiny.
        if (_chapterOrder.length == 1) break;
        final next = _chapterOrder.elementAt(1);
        _evictChapter(next);
        continue;
      }
      _evictChapter(oldest);
    }
  }

  void _evictChapter(String chapterKey) {
    final pageKeys = _chapterPages.remove(chapterKey);
    if (pageKeys != null) {
      for (final url in pageKeys.toList(growable: false)) {
        final composite = _composite(chapterKey, url);
        final removed = _pages.remove(composite);
        if (removed != null) _storedBytes -= removed.bytes.length;
      }
    }
    _chapterOrder.remove(chapterKey);
  }

  void _removePage(String composite) {
    final removed = _pages.remove(composite);
    if (removed == null) return;
    _storedBytes -= removed.bytes.length;
    final pageSet = _chapterPages[removed.chapterKey];
    if (pageSet != null) {
      pageSet.remove(removed.url);
    }
  }

  /// Marks the chapter/page most recently used without changing the active
  /// chapter selection.
  void _touchPage(String composite) {
    final page = _pages.remove(composite);
    if (page == null) return;
    _pages[composite] = page;
    final pageSet = _chapterPages[page.chapterKey];
    if (pageSet != null) {
      pageSet.remove(page.url);
      pageSet.add(page.url);
    }
  }

  void activateChapter(String chapterKey) {
    if (_activeChapterKey == chapterKey) {
      _ensureChapter(chapterKey);
      return;
    }
    _activeChapterKey = chapterKey;
    _ensureChapter(chapterKey);
  }

  Uint8List? peek(String url) {
    final trimmed = url.trim();
    final active = _activeChapterKey;
    if (active != null) {
      final activePage = _pages[_composite(active, trimmed)];
      if (activePage != null) return activePage.bytes;
    }
    for (final chapter in _chapterOrder) {
      if (chapter == active) continue;
      final page = _pages[_composite(chapter, trimmed)];
      if (page != null) return page.bytes;
    }
    return null;
  }

  Uint8List? peekInChapter(String chapterKey, String url) =>
      _pages[_composite(chapterKey, url.trim())]?.bytes;

  void putBytes(String key, Uint8List data) {
    final chapter = _activeChapterKey ?? '';
    _putBytesForChapter(chapter, key, data);
  }

  void _putBytesForChapter(String chapterKey, String key, Uint8List data) {
    final trimmed = key.trim();
    if (trimmed.isEmpty || data.length > maxBytes) return;
    final composite = _composite(chapterKey, trimmed);
    if (_pages.containsKey(composite)) return;
    _ensureChapter(chapterKey);
    // Re-check after ensure (chapter eviction could have occurred).
    if (!_chapterPages.containsKey(chapterKey)) return;
    while (_storedBytes + data.length > maxBytes && _pages.isNotEmpty) {
      _removePage(_pages.keys.first);
    }
    if (_storedBytes + data.length > maxBytes) return;
    _pages[composite] = _CachedPage(chapterKey, trimmed, data);
    _chapterPages[chapterKey]!.add(trimmed);
    _storedBytes += data.length;
  }

  Future<Uint8List> getOrFetch(PageUrl page, {String? chapterKey}) {
    final key = page.url.trim();
    final chapter =
        (chapterKey ?? _activeChapterKey ?? '').trim();
    final composite = _composite(chapter, key);
    final cached = _pages[composite];
    if (cached != null) {
      _touchPage(composite);
      return Future<Uint8List>.value(cached.bytes);
    }

    final pending = _inFlight[composite];
    if (pending != null) return pending;

    _ensureChapter(chapter);
    final chapterAtStart = chapter;
    late final Future<Uint8List> future;
    future = _download(page).then(
      (bytes) {
        if (identical(_inFlight[composite], future)) {
          _inFlight.remove(composite);
        }
        if (_chapterPages.containsKey(chapterAtStart)) {
          _putBytesForChapter(chapterAtStart, key, bytes);
        }
        return bytes;
      },
      onError: (Object err, StackTrace st) {
        if (identical(_inFlight[composite], future)) {
          _inFlight.remove(composite);
        }
        Error.throwWithStackTrace(err, st);
      },
    );
    _inFlight[composite] = future;
    return future;
  }

  void preloadAhead(
    List<PageUrl> pages,
    int currentIndex, {
    int count = 4,
    String? chapterKey,
  }) {
    if (pages.isEmpty || count <= 0) return;
    final start = (currentIndex - 1).clamp(0, pages.length - 1);
    final end = (currentIndex + count).clamp(0, pages.length - 1);
    final resolvedChapter =
        (chapterKey ?? _activeChapterKey ?? '').trim();
    for (var i = start; i <= end; i++) {
      final p = pages[i];
      final composite = _composite(resolvedChapter, p.url.trim());
      if (_pages.containsKey(composite) || _inFlight.containsKey(composite)) {
        continue;
      }
      unawaited(
        getOrFetch(p, chapterKey: resolvedChapter).then(
          (_) {},
          onError: (_) {},
        ),
      );
    }
  }

  /// Starts fetching the first [maxPages] pages for another chapter without
  /// activating it, so advancing to that chapter feels instant.
  void prefetchChapter(
    String chapterKey,
    List<PageUrl> pages, {
    int maxPages = 6,
  }) {
    if (pages.isEmpty || maxPages <= 0) return;
    final key = chapterKey.trim();
    if (key.isEmpty) return;
    _ensureChapter(key);
    final limit = pages.length < maxPages ? pages.length : maxPages;
    for (var i = 0; i < limit; i++) {
      final page = pages[i];
      final composite = _composite(key, page.url.trim());
      if (_pages.containsKey(composite) || _inFlight.containsKey(composite)) {
        continue;
      }
      unawaited(
        getOrFetch(page, chapterKey: key).then((_) {}, onError: (_) {}),
      );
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
    _activeChapterKey = null;
    _chapterOrder.clear();
    _chapterPages.clear();
    _pages.clear();
    _aspectRatios.clear();
    _inFlight.clear();
    _storedBytes = 0;
  }
}

class _CachedPage {
  const _CachedPage(this.chapterKey, this.url, this.bytes);

  final String chapterKey;
  final String url;
  final Uint8List bytes;
}
