import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../../core/constants/app_constants.dart';
import '../../models/media_item.dart';
import 'vote_models.dart';

/// Optional keyless metadata enrichment callback returning extra cross-source
/// IDs (such as `idMal` and `externalLinks`) for a [MediaItem].
typedef CrossSourceMetadataFetcher = Future<MediaItem?> Function(
  MediaItem media,
);

/// Lazily resolves cross-source manga identifiers from existing [MediaItem]
/// metadata (and optionally keyless AniList metadata) using deterministic
/// priority: `anilist > mal > mu > kitsu > mangadex > fallback source:id`.
///
/// Guarantees that titles, cover URLs, chapter URLs, and extension names are
/// never emitted as canonical tags.
class VoteAliasResolver {
  VoteAliasResolver({
    this._httpClient,
    this._enricher,
  });

  final http.Client? _httpClient;
  final CrossSourceMetadataFetcher? _enricher;
  final Map<String, ResolvedMediaAliases> _sessionCache = {};

  static final RegExp _anilistUrlRe = RegExp(
    r'anilist\.co/manga/(\d+)',
    caseSensitive: false,
  );
  static final RegExp _malUrlRe = RegExp(
    r'myanimelist\.net/(?:manga/(\d+)|manga\.php\?[^#]*\bid=(\d+))',
    caseSensitive: false,
  );
  static final RegExp _muUrlRe = RegExp(
    r'(?:mangaupdates|baka-updates)\.com/(?:series/([a-z0-9]+)|series\.html\?[^#]*\bid=(\d+))',
    caseSensitive: false,
  );
  static final RegExp _kitsuUrlRe = RegExp(
    r'kitsu\.(?:io|app)/manga/([a-z0-9_-]+)',
    caseSensitive: false,
  );
  static final RegExp _mangadexUrlRe = RegExp(
    r'mangadex\.org/title/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})',
    caseSensitive: false,
  );
  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final RegExp _digitsRe = RegExp(r'^\d+$');
  static final RegExp _safeSegmentRe = RegExp(r'^[a-z0-9._-]+$');

  void clearCache() => _sessionCache.clear();

  /// Synchronously extracts all cross-source aliases already present on [media].
  ResolvedMediaAliases resolveLocal(MediaItem media) {
    final ids = _extractCanonicalMap(media);
    final ordered = <String>[
      if (ids['anilist'] != null) 'anilist:manga:${ids['anilist']}',
      if (ids['mal'] != null) 'mal:manga:${ids['mal']}',
      if (ids['mu'] != null) 'mu:manga:${ids['mu']}',
      if (ids['kitsu'] != null) 'kitsu:manga:${ids['kitsu']}',
      if (ids['mangadex'] != null) 'mangadex:manga:${ids['mangadex']}',
    ];

    if (ordered.isEmpty) {
      final fallback = _buildSafeFallback(media);
      if (fallback.isNotEmpty) ordered.add(fallback);
    }

    return ResolvedMediaAliases(
      primaryDTag: ordered.isEmpty ? '' : ordered.first,
      allITags: List.unmodifiable(ordered),
    );
  }

  /// Resolves aliases from local metadata first, lazily querying keyless
  /// AniList metadata only when cross-source links are missing and enrichment
  /// is enabled.
  Future<ResolvedMediaAliases> resolve(
    MediaItem media, {
    bool allowNetworkEnrichment = true,
  }) async {
    final cached = _sessionCache[media.id];
    if (cached != null && !cached.isEmpty) {
      // If caller now has richer local links (e.g. externalLinks hydrated later),
      // re-merge and refresh cache.
      final local = resolveLocal(media);
      final merged = _mergeAliases(local, cached);
      _sessionCache[media.id] = merged;
      return merged;
    }

    var aliases = resolveLocal(media);
    if (allowNetworkEnrichment && _shouldEnrich(media, aliases)) {
      final enriched = await _fetchEnrichedItem(media);
      if (enriched != null) {
        final enrichedAliases = resolveLocal(enriched);
        aliases = _mergeAliases(aliases, enrichedAliases);
      }
    }

    if (!aliases.isEmpty) {
      _sessionCache[media.id] = aliases;
    }
    return aliases;
  }

  bool _shouldEnrich(MediaItem media, ResolvedMediaAliases local) {
    final hasAniList = local.allITags.any((t) => t.startsWith('anilist:manga:'));
    final hasMal = local.allITags.any((t) => t.startsWith('mal:manga:'));
    final hasExtraLinks = local.allITags.any(
      (t) =>
          t.startsWith('mu:manga:') ||
          t.startsWith('kitsu:manga:') ||
          t.startsWith('mangadex:manga:'),
    );
    if (hasAniList && hasMal && hasExtraLinks) return false;
    if (media.externalLinks.isNotEmpty && hasAniList && hasMal) return false;
    return hasAniList || hasMal;
  }

  Future<MediaItem?> _fetchEnrichedItem(MediaItem media) async {
    if (_enricher != null) {
      try {
        return await _enricher(media).timeout(const Duration(seconds: 5));
      } catch (_) {
        return null;
      }
    }
    return _fetchAniListCrossSourceMetadata(media);
  }

  Future<MediaItem?> _fetchAniListCrossSourceMetadata(MediaItem media) async {
    final ids = _extractCanonicalMap(media);
    final aniListId = int.tryParse(ids['anilist'] ?? '');
    final malId = int.tryParse(ids['mal'] ?? '');
    if (aniListId == null && malId == null) return null;

    const query = '''
      query VoteAliasLookup(\$id: Int, \$idMal: Int) {
        Media(id: \$id, idMal: \$idMal, type: MANGA) {
          id
          idMal
          siteUrl
          externalLinks {
            site
            url
          }
        }
      }
    ''';

    final variables = <String, dynamic>{
      if (aniListId != null) 'id': aniListId else 'idMal': malId,
    };

    final ownsClient = _httpClient == null;
    final client = _httpClient ?? http.Client();
    try {
      final response = await client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
            body: jsonEncode({'query': query, 'variables': variables}),
          )
          .timeout(const Duration(seconds: 5));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (decoded is! Map) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final rawMedia = data['Media'];
      if (rawMedia is! Map) return null;
      final map = Map<String, dynamic>.from(rawMedia);
      final links = (map['externalLinks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => MediaExternalLink.fromJson(Map<String, dynamic>.from(e)))
          .where((l) => l.url.isNotEmpty)
          .toList(growable: false);
      final resolvedAniId = (map['id'] as num?)?.toInt();
      final resolvedMalId = (map['idMal'] as num?)?.toInt();
      return media.copyWith(
        idMal: resolvedMalId ?? media.idMal,
        externalLinks: [...media.externalLinks, ...links],
        siteUrl: map['siteUrl']?.toString() ?? media.siteUrl,
      )._withAniListId(resolvedAniId);
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  ResolvedMediaAliases _mergeAliases(
    ResolvedMediaAliases a,
    ResolvedMediaAliases b,
  ) {
    final buckets = <String, String>{};
    String? fallback;
    for (final tag in [...a.allITags, ...b.allITags]) {
      final parts = tag.split(':');
      if (parts.length == 3 && parts[1] == 'manga') {
        buckets.putIfAbsent(parts[0], () => tag);
      } else {
        fallback ??= tag;
      }
    }
    final ordered = <String>[
      if (buckets['anilist'] != null) buckets['anilist']!,
      if (buckets['mal'] != null) buckets['mal']!,
      if (buckets['mu'] != null) buckets['mu']!,
      if (buckets['kitsu'] != null) buckets['kitsu']!,
      if (buckets['mangadex'] != null) buckets['mangadex']!,
    ];
    if (ordered.isEmpty && fallback != null && fallback.isNotEmpty) {
      ordered.add(fallback);
    }
    return ResolvedMediaAliases(
      primaryDTag: ordered.isEmpty ? '' : ordered.first,
      allITags: List.unmodifiable(ordered),
    );
  }

  Map<String, String> _extractCanonicalMap(MediaItem media) {
    final out = <String, String>{};

    final rawSource = media.source.trim().toLowerCase();
    final rawId = media.id.trim();
    final strippedId = _stripSourcePrefix(rawId, rawSource);

    // 1. Structured fields.
    if (rawSource == 'anilist' && _digitsRe.hasMatch(strippedId)) {
      out['anilist'] = strippedId;
    } else if (rawId.toLowerCase().startsWith('anilist:')) {
      final candidate = rawId.substring('anilist:'.length).trim();
      if (_digitsRe.hasMatch(candidate)) {
        out['anilist'] = candidate;
      }
    }

    if (media.idMal != null && media.idMal! > 0) {
      out['mal'] = '${media.idMal}';
    } else if (rawSource == 'mal' && _digitsRe.hasMatch(strippedId)) {
      out['mal'] = strippedId;
    } else if (rawId.toLowerCase().startsWith('mal:')) {
      final candidate = rawId.substring('mal:'.length).trim();
      if (_digitsRe.hasMatch(candidate)) {
        out['mal'] = candidate;
      }
    }

    if (rawSource == 'mu' || rawSource == 'mangaupdates') {
      final norm = _normalizeMuId(strippedId);
      if (norm != null) out['mu'] = norm;
    } else if (rawId.toLowerCase().startsWith('mu:')) {
      final norm = _normalizeMuId(rawId.substring('mu:'.length).trim());
      if (norm != null) out['mu'] = norm;
    }

    if (rawSource == 'kitsu') {
      final norm = _normalizeKitsuId(strippedId);
      if (norm != null) out['kitsu'] = norm;
    } else if (rawId.toLowerCase().startsWith('kitsu:')) {
      final norm = _normalizeKitsuId(rawId.substring('kitsu:'.length).trim());
      if (norm != null) out['kitsu'] = norm;
    }

    if (rawSource == 'mangadex') {
      final norm = strippedId.toLowerCase();
      if (_uuidRe.hasMatch(norm)) out['mangadex'] = norm;
    } else if (rawId.toLowerCase().startsWith('mangadex:')) {
      final candidate = rawId.substring('mangadex:'.length).trim().toLowerCase();
      if (_uuidRe.hasMatch(candidate)) out['mangadex'] = candidate;
    }

    // 2. Parse siteUrl & externalLinks.
    final urls = <String>[
      if (media.siteUrl != null && media.siteUrl!.trim().isNotEmpty)
        media.siteUrl!.trim(),
      ...media.externalLinks.map((l) => l.url.trim()).where((u) => u.isNotEmpty),
    ];

    for (final url in urls) {
      if (!out.containsKey('anilist')) {
        final m = _anilistUrlRe.firstMatch(url);
        if (m != null) out['anilist'] = m.group(1)!;
      }
      if (!out.containsKey('mal')) {
        final m = _malUrlRe.firstMatch(url);
        final val = m?.group(1) ?? m?.group(2);
        if (val != null) out['mal'] = val;
      }
      if (!out.containsKey('mu')) {
        final m = _muUrlRe.firstMatch(url);
        final val = m?.group(1) ?? m?.group(2);
        if (val != null) {
          final norm = _normalizeMuId(val);
          if (norm != null) out['mu'] = norm;
        }
      }
      if (!out.containsKey('kitsu')) {
        final m = _kitsuUrlRe.firstMatch(url);
        if (m != null) {
          final norm = _normalizeKitsuId(m.group(1)!);
          if (norm != null) out['kitsu'] = norm;
        }
      }
      if (!out.containsKey('mangadex')) {
        final m = _mangadexUrlRe.firstMatch(url);
        if (m != null) out['mangadex'] = m.group(1)!.toLowerCase();
      }
    }

    return out;
  }

  static String _stripSourcePrefix(String id, String source) {
    final lowerId = id.toLowerCase();
    final prefix = '$source:';
    if (source.isNotEmpty && lowerId.startsWith(prefix)) {
      return id.substring(prefix.length).trim();
    }
    return id;
  }

  static String? _normalizeMuId(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty || !_safeSegmentRe.hasMatch(norm)) return null;
    return norm;
  }

  static String? _normalizeKitsuId(String raw) {
    final norm = raw.trim().toLowerCase();
    if (norm.isEmpty || !_safeSegmentRe.hasMatch(norm)) return null;
    return norm;
  }

  static bool _isLikelyExtensionSource(String source, String id) {
    final s = source.toLowerCase();
    final i = id.toLowerCase();
    return s.contains('mahomi') ||
        s.contains('mihon') ||
        s.contains('tachiyomi') ||
        s.contains('extension') ||
        s.contains('ext:') ||
        i.startsWith('mahomi:') ||
        i.startsWith('ext:');
  }

  static String _buildSafeFallback(MediaItem media) {
    final rawSource = media.source.trim().toLowerCase();
    final rawId = _stripSourcePrefix(media.id.trim(), rawSource).toLowerCase();

    // Never expose extension names, URLs, or titles inside Nostr tags.
    if (_isLikelyExtensionSource(rawSource, media.id) ||
        rawId.contains('http://') ||
        rawId.contains('https://') ||
        rawId.contains('/') ||
        rawId.contains(' ') ||
        rawSource.isEmpty ||
        !_safeSegmentRe.hasMatch(rawSource) ||
        rawId.isEmpty ||
        !_safeSegmentRe.hasMatch(rawId)) {
      final digest = sha256
          .convert(utf8.encode('${media.source}:${media.id}'))
          .toString()
          .substring(0, 16);
      return 'opaque:$digest';
    }

    return '$rawSource:$rawId';
  }
}

extension on MediaItem {
  MediaItem _withAniListId(int? aniListId) {
    if (aniListId == null || aniListId <= 0) return this;
    final current = siteUrl;
    if (current != null &&
        current.toLowerCase().contains('anilist.co/manga/$aniListId')) {
      return this;
    }
    return copyWith(siteUrl: 'https://anilist.co/manga/$aniListId');
  }
}
