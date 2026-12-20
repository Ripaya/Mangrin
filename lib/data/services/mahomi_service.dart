import 'dart:async';
import 'dart:convert';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:mahomi_plugin/mahomi_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/media_match_utils.dart';
import '../models/media_item.dart';
import 'mangrin_bridge_network.dart';

/// Bridges Mahomi's native Dart `mangafire` client into Mangrin's existing
/// `ChaptersScreen` and `ReaderScreen` models without requiring installed APKs.
///
/// Targets the `twins` branch of `Ripaya/Mahomi` so all active Mahomi ↔ Mangrin
/// updates stay aligned.
class MahomiService extends ChangeNotifier {
  MahomiService();

  static final MahomiService shared = MahomiService();

  static const String targetBranch = 'twins';
  static const String _keysJsDelivr =
      'https://cdn.jsdelivr.net/gh/Ripaya/Mahomi@$targetBranch/data/sources/mangafire/keys.json';
  static const String _keysRaw =
      'https://raw.githubusercontent.com/Ripaya/Mahomi/$targetBranch/data/sources/mangafire/keys.json';
  static const String _keysPages =
      'https://ripaya.github.io/Mahomi/data/sources/mangafire/keys.json';
  static const String _origin = 'https://mangafire.to';

  late final HttpPolicy _http = HttpPolicy(
    transport: IoHttpTransport(),
  );
  late final _FallbackKeyProvider _keyProvider = _FallbackKeyProvider(
    http: _http,
    urls: const [_keysJsDelivr, _keysRaw, _keysPages],
  );
  late final MangafireClient _client = MangafireClient(
    origin: _origin,
    http: _http,
    keyProvider: _keyProvider,
    headers: const {
      'User-Agent': MangrinBridgeNetwork.defaultBrowserUserAgent,
    },
  );

  /// Lightweight `Source` descriptor representing Mahomi (`mangafire`).
  Source createMahomiSource() => Source(
        id: 'mahomi:mangafire',
        name: 'Mahomi',
        baseUrl: _origin,
        lang: 'en',
        itemType: ItemType.manga,
      );

  /// Searches MangaFire via Mahomi for [media] and returns normalized chapters.
  Future<({Source source, List<DEpisode> chapters})> loadChaptersForMedia(
    MediaItem media,
  ) async {
    final queries = <String>[];
    void addQuery(String? raw) {
      final q = raw?.trim() ?? '';
      if (q.isNotEmpty && !queries.contains(q)) queries.add(q);
    }

    addQuery(media.title);
    addQuery(media.subtitle);
    for (final s in media.synonyms.take(2)) {
      addQuery(s);
    }

    final targetTitles = <String?>[
      media.title,
      media.subtitle,
      ...media.synonyms,
    ];

    String? matchedId;
    String? matchedSlug;
    String? matchedUrl;

    for (final q in queries) {
      final res = await _client
          .search(keyword: q, page: 1, limit: 20)
          .timeout(const Duration(seconds: 15));
      final items = res.items;
      if (items.isEmpty) continue;

      final candidates = items
          .map(
            (item) => DMedia(
              title: (item['title'] ?? '').toString(),
              url: (item['url'] ?? item['id'] ?? '').toString(),
            ),
          )
          .toList();
      final idx = bestMediaMatchIndex(candidates, targetTitles);
      if (idx < 0) continue;

      final chosen = items[idx];
      matchedId = chosen['id']?.toString();
      matchedSlug = chosen['slug']?.toString();
      matchedUrl = chosen['url']?.toString();
      break;
    }

    if (matchedId == null || matchedId.isEmpty) {
      throw StateError('Title not found in Mahomi');
    }

    final chaptersRes = await _client
        .getChapters(
          matchedId,
          language: 'en',
          pageLimit: 200,
          maxPages: 20,
        )
        .timeout(const Duration(seconds: 20));
    final rawChapters = chaptersRes.items;
    if (rawChapters.isEmpty) {
      throw StateError('No chapters returned by Mahomi');
    }

    final baseUrl = (matchedUrl != null && matchedUrl.isNotEmpty)
        ? matchedUrl.replaceAll(RegExp(r'/$'), '')
        : '$_origin/title/$matchedId${matchedSlug != null && matchedSlug.isNotEmpty ? '-$matchedSlug' : ''}';

    final chapters = rawChapters.map((raw) {
      final id = raw['id']?.toString() ?? '';
      final number = raw['number']?.toString() ?? '';
      final name = raw['name']?.toString();
      final label = (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : (number.isNotEmpty ? 'Chapter $number' : 'Chapter');
      final chapterUrl = id.isNotEmpty ? '$baseUrl/chapter/$id' : baseUrl;
      return DEpisode(
        episodeNumber: number,
        name: label,
        url: chapterUrl,
        dateUpload: raw['updated_at']?.toString(),
      );
    }).toList();

    return (source: createMahomiSource(), chapters: chapters);
  }

  /// Extracts chapter ID from either a raw ID or canonical URL like
  /// `https://mangafire.to/title/l33-narutoo/chapter/4o2kq5`.
  static String extractChapterId(String rawUrlOrId) {
    final trimmed = rawUrlOrId.trim();
    final idx = trimmed.lastIndexOf('/chapter/');
    if (idx >= 0) {
      final tail = trimmed.substring(idx + '/chapter/'.length);
      return tail.split(RegExp(r'[/?#]')).first;
    }
    return trimmed;
  }

  Future<List<PageUrl>> getChapterPages(DEpisode episode) async {
    final chapterId = extractChapterId(episode.url ?? episode.episodeNumber);
    if (chapterId.isEmpty) {
      throw StateError('Invalid Mahomi chapter ID');
    }
    final res = await _client
        .getPages(chapterId)
        .timeout(const Duration(seconds: 20));
    final rawPages = res.items;
    const headers = <String, String>{
      'Referer': '$_origin/',
      'User-Agent': MangrinBridgeNetwork.defaultBrowserUserAgent,
      'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    };
    return rawPages
        .map((p) => (p['url'] ?? '').toString().trim())
        .where((u) => u.startsWith('http://') || u.startsWith('https://'))
        .map((u) => PageUrl(u, headers: headers))
        .toList();
  }
}

class _FallbackKeyProvider implements MangafireKeyProvider {
  _FallbackKeyProvider({
    required this.http,
    required this.urls,
  });

  final HttpPolicy http;
  final List<String> urls;
  static const Duration _ttl = Duration(minutes: 5);
  MangafireKeys? _cached;
  DateTime? _fetchedAt;

  @override
  Future<MangafireKeys> ensure() async {
    final c = _cached;
    final t = _fetchedAt;
    if (c != null && t != null && DateTime.now().difference(t) < _ttl) {
      return c;
    }
    return refresh();
  }

  @override
  Future<MangafireKeys> refresh() async {
    Object? lastError;
    for (final rawUrl in urls) {
      try {
        final uri = Uri.parse(rawUrl).replace(
          queryParameters: {
            '_': DateTime.now().millisecondsSinceEpoch.toString(),
          },
        );
        final resp = await http.fetch(
          uri,
          headers: const {'Accept': 'application/json'},
          timeoutMs: 12000,
          retries: 1,
        );
        if (resp.status == 200) {
          final json = jsonDecode(utf8.decode(resp.body)) as Map<String, dynamic>;
          final keys = MangafireKeys.fromJson(json);
          _cached = keys;
          _fetchedAt = DateTime.now();
          return keys;
        }
        lastError = MahomiSourceException(
          'http_error',
          'Keys fetch failed (${resp.status}) from $rawUrl',
        );
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ??
        const MahomiSourceException(
          'network_error',
          'Unable to fetch Mahomi keys',
        );
  }
}
