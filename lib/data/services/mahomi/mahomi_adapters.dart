import 'dart:convert';
import 'dart:typed_data';

import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';

/// Unified adapter interface so `MahomiService` talks natively to MangaFire,
/// MangaBall, MangaDex, and FanFox instead of forcing every source through
/// MangaFire's VRF/AES-GCM client.
abstract class MahomiAdapterClient {
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  });
  Future<EngineResult> getMetadata(String id);
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  });
  Future<EngineResult> getPages(String chapterId);
}

void _throwForBadStatus(String label, int status) {
  if (status >= 200 && status < 300) return;
  throw MahomiSourceException(
    status == 404
        ? 'not_found'
        : status == 403
        ? 'blocked'
        : status == 429
        ? 'rate_limited'
        : 'http_error',
    '$label HTTP $status',
    httpStatus: status,
  );
}

class MangafireAdapterClient implements MahomiAdapterClient {
  const MangafireAdapterClient(this._inner);
  final MangafireClient _inner;

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) => _inner.search(keyword: keyword, page: page, limit: limit);

  @override
  Future<EngineResult> getMetadata(String id) => _inner.getMetadata(id);

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) => _inner.getChapters(
    id,
    language: language,
    pageLimit: pageLimit,
    maxPages: maxPages,
  );

  @override
  Future<EngineResult> getPages(String chapterId) => _inner.getPages(chapterId);
}

class MangaballAdapterClient implements MahomiAdapterClient {
  MangaballAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;
  static const String _apiBase = 'https://api.mangaball.net/api/v1';

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Origin': origin,
    'Referer': '$origin/',
    'Accept': 'application/json',
  };

  String? _resolvePoster(Map<String, dynamic> raw) {
    final image = raw['image'] is Map
        ? Map<String, dynamic>.from(raw['image'] as Map)
        : const <String, dynamic>{};
    final cdn =
        (image['cdn_mangadex'] ??
                raw['cdn_mangadex'] ??
                image['cdn_mangaupdate'])
            ?.toString()
            .trim();
    if (cdn != null && cdn.startsWith('https://')) return cdn;
    final cover = image['cover'] is Map
        ? Map<String, dynamic>.from(image['cover'] as Map)
        : const <String, dynamic>{};
    final path = (cover['path'] ?? image['path'])?.toString().trim();
    if (path != null && path.isNotEmpty) {
      final norm = path.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      return norm.startsWith('https://') ? norm : '$origin/storage/$norm';
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(String url) async {
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
      timeoutMs: 10000,
    );
    _throwForBadStatus('MangaBall', res.status);
    final decoded = jsonDecode(res.text);
    if (decoded is! Map) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaBall returned unexpected JSON payload',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final url =
        '$_apiBase/title/search-advanced?keyword=${Uri.encodeQueryComponent(keyword)}&page=$page&limit=$limit';
    final parsed = await _getJson(url);
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList.whereType<Map>().map((e) {
      final raw = Map<String, dynamic>.from(e);
      final id = (raw['id'] ?? raw['_id'] ?? '').toString();
      final slug = raw['slug']?.toString();
      final titleUrl = slug != null && slug.isNotEmpty
          ? '$origin/title-detail/$id-$slug'
          : '$origin/title-detail/$id';
      return <String, dynamic>{
        'id': id,
        'slug': slug,
        'title': (raw['name'] ?? raw['title'] ?? '').toString().trim(),
        'url': titleUrl,
        'poster_url': _resolvePoster(raw),
        'year': raw['date_published'] is num
            ? (raw['date_published'] as num).toInt()
            : null,
        'latest_chapter': raw['latest_chapter'] is num
            ? raw['latest_chapter']
            : null,
      };
    }).toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final parsed = await _getJson(
      '$_apiBase/title/detail/${Uri.encodeComponent(id)}',
    );
    final raw = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final langs = raw['availableTranslatedLanguages'] is List
        ? (raw['availableTranslatedLanguages'] as List)
              .map((e) => e.toString())
              .toList()
        : const <String>[];
    return EngineResult(
      item: {
        'id': (raw['id'] ?? raw['_id'] ?? id).toString(),
        'title': (raw['name'] ?? raw['title'] ?? '').toString(),
        'poster_url': _resolvePoster(raw),
        'languages': langs,
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) async {
    final body = <String, dynamic>{'title_id': id, 'user_id': 'demo_user'};
    if (language.isNotEmpty && language != 'all') body['lang'] = language;
    final res = await http.fetch(
      Uri.parse('$_apiBase/chapter/chapter-listing-by-title-id'),
      method: 'POST',
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: Uint8List.fromList(utf8.encode(jsonEncode(body))),
    );
    _throwForBadStatus('MangaBall chapters', res.status);
    final decoded = jsonDecode(res.text);
    final parsed = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : const <String, dynamic>{};
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList
        .whereType<Map>()
        .map((e) {
          final raw = Map<String, dynamic>.from(e);
          final chId = (raw['id'] ?? raw['_id'] ?? '').toString();
          final lang = (raw['lang'] ?? raw['translatedLanguage'] ?? language)
              .toString();
          return <String, dynamic>{
            'id': chId,
            'url': chId.isNotEmpty ? '$origin/chapter-detail/$chId' : null,
            'number': raw['chapter_number'] ?? raw['number'],
            'name': raw['name'] ?? raw['title'],
            'volume': raw['volume'],
            'language': lang,
            'scanlator': extractScanlatorName(raw),
            'updated_at': raw['updated_at'] ?? raw['created_at'],
          };
        })
        .where((c) => (c['id']?.toString() ?? '').isNotEmpty)
        .toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final cleanId = chapterId.contains('/chapter-detail/')
        ? chapterId.split('/chapter-detail/').last.split(RegExp(r'[/?#]')).first
        : chapterId.trim();
    final parsed = await _getJson(
      '$_apiBase/chapter-detail?chapter_id=${Uri.encodeQueryComponent(cleanId)}&user_id=demo_user',
    );
    final data = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final chapter = data['chapter'] is Map
        ? Map<String, dynamic>.from(data['chapter'] as Map)
        : data;
    final rawPages = chapter['pages'] is List
        ? chapter['pages'] as List
        : const [];
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < rawPages.length; i++) {
      final entry = rawPages[i];
      var u = entry is Map
          ? (entry['url'] ?? entry['path'])?.toString()
          : entry?.toString();
      if (u == null) continue;
      u = u.trim().replaceAll('\\', '/');
      if (u.startsWith('//')) u = 'https:$u';
      if (!u.startsWith('https://')) continue;
      items.add({'index': i, 'page': i + 1, 'url': u});
    }
    return EngineResult(items: items);
  }
}

class MangadexAdapterClient implements MahomiAdapterClient {
  MangadexAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;
  static const String _apiBase = 'https://api.mangadex.org';

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Accept': 'application/json',
  };

  String? _pickTitle(Map<String, dynamic> attrs) {
    final title = attrs['title'];
    if (title is Map) {
      for (final k in const ['en', 'ja-ro', 'ja', 'ko-ro', 'zh-ro']) {
        final v = title[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      for (final v in title.values) {
        final s = v?.toString().trim();
        if (s != null && s.isNotEmpty) return s;
      }
    }
    return null;
  }

  String? _coverUrl(Map<String, dynamic> raw) {
    final id = raw['id']?.toString() ?? '';
    final rels = raw['relationships'];
    if (id.isEmpty || rels is! List) return null;
    for (final r in rels) {
      if (r is Map && r['type'] == 'cover_art') {
        final attrs = r['attributes'];
        final file = attrs is Map ? attrs['fileName']?.toString() : null;
        if (file != null && file.isNotEmpty) {
          return 'https://uploads.mangadex.org/covers/$id/$file';
        }
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(String url) async {
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
      timeoutMs: 10000,
    );
    _throwForBadStatus('MangaDex', res.status);
    final decoded = jsonDecode(res.text);
    if (decoded is! Map) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex returned unexpected JSON payload',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final offset = (page - 1) * limit;
    final url =
        '$_apiBase/manga?title=${Uri.encodeQueryComponent(keyword)}&limit=$limit&offset=$offset&includes[]=cover_art&contentRating[]=safe&contentRating[]=suggestive';
    final parsed = await _getJson(url);
    final rawList = parsed['data'] is List ? parsed['data'] as List : const [];
    final items = rawList.whereType<Map>().map((e) {
      final raw = Map<String, dynamic>.from(e);
      final attrs = raw['attributes'] is Map
          ? Map<String, dynamic>.from(raw['attributes'] as Map)
          : const <String, dynamic>{};
      final id = raw['id']?.toString() ?? '';
      return <String, dynamic>{
        'id': id,
        'slug': id,
        'title': _pickTitle(attrs) ?? id,
        'url': '$origin/title/$id',
        'poster_url': _coverUrl(raw),
        'year': attrs['year'] is num ? (attrs['year'] as num).toInt() : null,
        'latest_chapter': num.tryParse(attrs['lastChapter']?.toString() ?? ''),
      };
    }).toList();
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final parsed = await _getJson(
      '$_apiBase/manga/${Uri.encodeComponent(id)}?includes[]=cover_art',
    );
    final raw = parsed['data'] is Map
        ? Map<String, dynamic>.from(parsed['data'] as Map)
        : const <String, dynamic>{};
    final attrs = raw['attributes'] is Map
        ? Map<String, dynamic>.from(raw['attributes'] as Map)
        : const <String, dynamic>{};
    final langs = attrs['availableTranslatedLanguages'] is List
        ? (attrs['availableTranslatedLanguages'] as List)
              .map((e) => e.toString())
              .toList()
        : const <String>[];
    return EngineResult(
      item: {
        'id': (raw['id'] ?? id).toString(),
        'title': _pickTitle(attrs) ?? '',
        'poster_url': _coverUrl(raw),
        'languages': langs,
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 500,
    int maxPages = 10,
  }) async {
    final effLimit = pageLimit <= 200 ? 500 : pageLimit.clamp(1, 500);
    final cappedMaxPages = maxPages.clamp(1, 10);
    final langQuery = (language.isNotEmpty && language != 'all')
        ? '&translatedLanguage[]=${Uri.encodeQueryComponent(language)}'
        : '';

    List<Map<String, dynamic>> parseFeed(List rawList) {
      final parsedItems = <Map<String, dynamic>>[];
      for (final e in rawList) {
        if (e is! Map) continue;
        final raw = Map<String, dynamic>.from(e);
        final attrs = raw['attributes'] is Map
            ? Map<String, dynamic>.from(raw['attributes'] as Map)
            : const <String, dynamic>{};
        final rels = raw['relationships'] is List
            ? raw['relationships'] as List
            : const [];
        String? scanlator;
        for (final r in rels) {
          if (r is Map && r['type'] == 'scanlation_group') {
            final ra = r['attributes'];
            final name = ra is Map ? ra['name']?.toString().trim() : null;
            if (name != null && name.isNotEmpty) {
              scanlator = name;
              break;
            }
          }
        }
        final chId = raw['id']?.toString() ?? '';
        final ext = attrs['externalUrl']?.toString();
        final pages = attrs['pages'] is num
            ? (attrs['pages'] as num).toInt()
            : 0;
        parsedItems.add({
          'id': chId,
          'url': '$origin/chapter/$chId',
          'number': attrs['chapter'],
          'name': attrs['title'],
          'volume': attrs['volume'],
          'language': attrs['translatedLanguage'] ?? language,
          'scanlator': scanlator,
          'external_url': ext,
          'pages_count': pages,
          'updated_at': attrs['updatedAt'] ?? attrs['publishAt'],
        });
      }
      return parsedItems;
    }

    Future<Map<String, dynamic>> fetchPage(int pageIndex) {
      final offset = pageIndex * effLimit;
      final url =
          '$_apiBase/manga/${Uri.encodeComponent(id)}/feed?limit=$effLimit&offset=$offset&order[chapter]=desc$langQuery&includes[]=scanlation_group&contentRating[]=safe&contentRating[]=suggestive';
      return _getJson(url);
    }

    final firstParsed = await fetchPage(0);
    final firstRaw = firstParsed['data'] is List
        ? firstParsed['data'] as List
        : const [];
    final all = <Map<String, dynamic>>[...parseFeed(firstRaw)];
    final total = firstParsed['total'] is num
        ? (firstParsed['total'] as num).toInt()
        : null;

    if (firstRaw.length >= effLimit &&
        total != null &&
        total > firstRaw.length) {
      final totalPages = ((total + effLimit - 1) ~/ effLimit).clamp(
        1,
        cappedMaxPages,
      );
      if (totalPages > 1) {
        final extraPages = await Future.wait([
          for (var p = 1; p < totalPages; p++) fetchPage(p),
        ]);
        for (final pageJson in extraPages) {
          final rawList = pageJson['data'] is List
              ? pageJson['data'] as List
              : const [];
          all.addAll(parseFeed(rawList));
        }
      }
    }

    final hosted = all.where((c) {
      final ext = c['external_url']?.toString() ?? '';
      final pages = c['pages_count'] is int ? c['pages_count'] as int : 0;
      return ext.isEmpty && pages > 0;
    }).toList();
    return EngineResult(items: hosted.isNotEmpty ? hosted : all);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final parsed = await _getJson(
      '$_apiBase/at-home/server/${Uri.encodeComponent(chapterId.trim())}',
    );
    final base = (parsed['baseUrl'] ?? '').toString().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    if (!base.startsWith('https://')) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex at-home server returned invalid baseUrl',
      );
    }
    final ch = parsed['chapter'] is Map
        ? Map<String, dynamic>.from(parsed['chapter'] as Map)
        : const <String, dynamic>{};
    final hash = (ch['hash'] ?? '').toString().trim();
    if (hash.isEmpty || hash.contains('/') || hash.contains('..')) {
      throw const MahomiSourceException(
        'schema_error',
        'MangaDex at-home server returned invalid hash',
      );
    }
    final data = ch['data'] is List ? ch['data'] as List : const [];
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < data.length; i++) {
      final file = (data[i] ?? '').toString().trim();
      if (file.isEmpty || file.contains('/') || file.contains('..')) continue;
      items.add({
        'index': items.length,
        'page': items.length + 1,
        'url':
            '$base/data/${Uri.encodeComponent(hash)}/${Uri.encodeComponent(file)}',
      });
    }
    return EngineResult(items: items);
  }
}

class FanfoxAdapterClient implements MahomiAdapterClient {
  FanfoxAdapterClient({
    required this.origin,
    required this.http,
    required this.userAgentGetter,
  });

  final String origin;
  final HttpPolicy http;
  final String Function() userAgentGetter;

  Map<String, String> get _headers => {
    'User-Agent': userAgentGetter(),
    'Referer': '$origin/',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  };

  String _abs(String raw) {
    final t = raw.trim().replaceAll('&amp;', '&');
    if (t.startsWith('//')) return 'https:$t';
    if (t.startsWith('http')) return t;
    return '$origin/${t.replaceFirst(RegExp(r'^/+'), '')}';
  }

  String _chapterPath(String raw) {
    var s = raw.trim();
    if (s.contains('/roll_manga/')) s = s.split('/roll_manga/').last;
    if (s.contains('/manga/')) s = s.split('/manga/').last;
    s = s.split(RegExp(r'[?#]')).first.replaceAll(RegExp(r'^/+|/+$'), '');
    return s.replaceFirst(RegExp(r'/\d+\.html?$', caseSensitive: false), '');
  }

  @override
  Future<EngineResult> search({
    String keyword = '',
    int page = 1,
    int limit = 25,
  }) async {
    final q = Uri.encodeQueryComponent(keyword.trim()).replaceAll('%20', '+');
    final url = page > 1
        ? '$origin/search?k=$q&page=$page'
        : '$origin/search?k=$q';
    final res = await http.fetch(
      Uri.parse(url),
      method: 'GET',
      headers: _headers,
      timeoutMs: 10000,
    );
    _throwForBadStatus('FanFox search', res.status);
    final html = res.text;
    final items = <Map<String, dynamic>>[];
    final blockRe = RegExp(
      r'<a\s+href="([^"]*/manga/([^"/]+)[^"]*)"[^>]*>.*?<img[^>]*src="([^"]+)"[^>]*>.*?<p\s+class="title">([^<]+)</p>',
      caseSensitive: false,
      dotAll: true,
    );
    final seen = <String>{};
    for (final m in blockRe.allMatches(html)) {
      final slug = m.group(2)!.trim();
      if (!seen.add(slug)) continue;
      items.add({
        'id': slug,
        'slug': slug,
        'title': m.group(4)!.trim(),
        'url': '$origin/manga/$slug',
        'poster_url': _abs(m.group(3)!),
      });
      if (items.length >= limit) break;
    }
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getMetadata(String id) async {
    final slug = id.contains('/manga/')
        ? id.split('/manga/').last.split(RegExp(r'[/?#]')).first
        : id.trim();
    return EngineResult(
      item: {
        'id': slug,
        'title': slug,
        'url': '$origin/manga/$slug',
        'languages': const ['en'],
      },
    );
  }

  @override
  Future<EngineResult> getChapters(
    String id, {
    String language = 'en',
    int pageLimit = 200,
    int maxPages = 25,
  }) async {
    final slug = id.contains('/manga/')
        ? id.split('/manga/').last.split(RegExp(r'[/?#]')).first
        : id.trim();
    final res = await http.fetch(
      Uri.parse('$origin/manga/$slug'),
      method: 'GET',
      headers: _headers,
      timeoutMs: 10000,
    );
    _throwForBadStatus('FanFox chapters', res.status);
    final html = res.text;
    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    final chRe = RegExp(
      r'<a\s+href="([^"]*/manga/[^"]+/c(\d+(?:\.\d+)?)/1\.html)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final m in chRe.allMatches(html)) {
      final path = _chapterPath(m.group(1)!);
      if (!seen.add(path)) continue;
      final numStr = m.group(2)!;
      items.add({
        'id': path,
        'url': '$origin/manga/$path/1.html',
        'number': double.tryParse(numStr) ?? numStr,
        'name': 'Ch $numStr',
        'language': 'en',
        'scanlator': null,
        'updated_at': null,
      });
    }
    return EngineResult(items: items);
  }

  @override
  Future<EngineResult> getPages(String chapterId) async {
    final path = _chapterPath(chapterId);
    final rollRes = await http.fetch(
      Uri.parse('$origin/roll_manga/$path/1.html'),
      method: 'GET',
      headers: _headers,
      timeoutMs: 10000,
    );
    _throwForBadStatus('FanFox pages', rollRes.status);
    final rollRe = RegExp(r'data-original="([^"]+)"', caseSensitive: false);
    final items = <Map<String, dynamic>>[];
    for (final m in rollRe.allMatches(rollRes.text)) {
      final url = _abs(m.group(1)!);
      if (url.contains('MF-Loading') || url.contains('nopicture')) continue;
      items.add({'index': items.length, 'page': items.length + 1, 'url': url});
    }
    if (items.isNotEmpty) return EngineResult(items: items);

    // Fallback: split-page reader (/manga/{slug}/{chapter}/1.html, 2.html, ...)
    final firstPageUrl = '$origin/manga/$path/1.html';
    final p1 = await http.fetch(
      Uri.parse(firstPageUrl),
      method: 'GET',
      headers: _headers,
    );
    _throwForBadStatus('FanFox page 1', p1.status);
    final imgRe = RegExp(
      r'<img[^>]*id="image"[^>]*src="([^"]+)"',
      caseSensitive: false,
    );
    final selectBlock = RegExp(
      r'<select[^>]*page[^>]*>([\s\S]*?)</select>',
      caseSensitive: false,
    ).firstMatch(p1.text)?.group(1);
    final optRe = RegExp(r'<option[^>]*value="([^"]+)"', caseSensitive: false);
    final firstImg = imgRe.firstMatch(p1.text)?.group(1);
    if (firstImg != null) {
      items.add({'index': 0, 'page': 1, 'url': _abs(firstImg)});
    }
    final pageUrlSource = selectBlock ?? p1.text;
    final pageUrlRe = RegExp(r'/\d+\.html?(?:[?#]|$)', caseSensitive: false);
    final firstPageRe = RegExp(r'/1\.html?(?:[?#]|$)', caseSensitive: false);
    // Skip page 1 explicitly by URL pattern rather than `.skip(1)` so page 2
    // is never dropped when page 1 is absent from the `<select>` options.
    final pageUrls = optRe
        .allMatches(pageUrlSource)
        .map((m) => _abs(m.group(1)!))
        .where((u) => pageUrlRe.hasMatch(u) && !firstPageRe.hasMatch(u))
        .toSet()
        .take(199)
        .toList();
    for (var start = 0; start < pageUrls.length; start += 4) {
      final batch = pageUrls.skip(start).take(4).toList();
      final results = await Future.wait(
        batch.map((u) async {
          try {
            final pr = await http.fetch(
              Uri.parse(u),
              method: 'GET',
              headers: _headers,
              timeoutMs: 8000,
            );
            return imgRe.firstMatch(pr.text)?.group(1);
          } catch (_) {
            return null;
          }
        }),
      );
      for (final src in results) {
        if (src != null) {
          items.add({
            'index': items.length,
            'page': items.length + 1,
            'url': _abs(src),
          });
        }
      }
    }
    return EngineResult(items: items);
  }
}
