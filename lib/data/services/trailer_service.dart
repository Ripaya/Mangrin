import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/media_item.dart';

class TrailerInfo {
  const TrailerInfo({
    required this.videoId,
    required this.title,
    required this.channel,
  });

  final String videoId;
  final String title;
  final String channel;

  Map<String, dynamic> toJson() => {
    'videoId': videoId,
    'title': title,
    'channel': channel,
  };

  factory TrailerInfo.fromJson(Map<String, dynamic> json) => TrailerInfo(
    videoId: json['videoId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    channel: json['channel']?.toString() ?? '',
  );
}

/// Discovers official manga/manhwa/webtoon/comic trailers on YouTube with
/// strict title matching (stop-word filtered, synonym-aware, noise-rejected)
/// and verified publisher prioritization. Caches confirmed hits persistently;
/// transient parse/network failures are never permanently poisoned on disk.
class TrailerService {
  TrailerService({http.Client? client, this._prefs})
    : _client = client ?? http.Client();

  static final TrailerService shared = TrailerService();

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// Whitelisted official publisher/studio channels (normalized substring match).
  static const List<String> officialChannels = [
    'tappytoon',
    'tapas',
    'bilibili comics',
    'image comics',
    'webtoon',
    'viz media',
    'vizmedia',
    'jump channel',
    'jumpchannel',
    'shonen jump',
    'shueisha',
    'manga plus',
    'kodansha',
    'k manga',
    'yen press',
    'seven seas',
    'square enix',
    'dark horse',
    'boom studios',
    'dc',
    'marvel',
    'lezhin',
    'manta',
    'pocket comics',
    'toomics',
    'mangamo',
    'crunchyroll',
    'netflix anime',
    'aniplex',
    'kadokawa',
    'toei',
    'mappa',
    'ufotable',
    'wit studio',
    'cloverworks',
    'madhouse',
    'a 1 pictures',
    'production i g',
  ];

  static const Set<String> _stopWords = {
    'the',
    'and',
    'for',
    'from',
    'with',
    'that',
    'this',
    'into',
    'over',
    'after',
    'before',
    'about',
    'you',
    'your',
    'our',
    'are',
    'was',
    'were',
    'has',
    'have',
    'had',
    'but',
    'not',
    'all',
    'new',
    'official',
    'trailer',
    'teaser',
    'promo',
    'manga',
    'manhwa',
    'manhua',
    'webtoon',
    'comic',
    'comics',
    'anime',
    'novel',
    'light',
    'part',
    'season',
    'vol',
    'volume',
    'chapter',
  };

  static const List<String> _noiseMarkers = [
    'reaction',
    'review',
    'explained',
    'recap',
    'summary',
    'theory',
    'tier list',
    'ranking',
    'amv',
    'edit',
    'shorts',
    'speedrun',
    'unboxing',
    'haul',
    'podcast',
    'fandub',
    'comic dub',
    'dubbed',
    'cover',
    'piano',
    'guitar',
    'karaoke',
    'ost',
    'soundtrack',
    'theme song',
    'chapter ',
  ];

  final http.Client _client;
  SharedPreferences? _prefs;
  final Map<String, TrailerInfo?> _memoryCache = {};
  final Map<String, Future<TrailerInfo?>> _inFlight = {};
  Future<void>? _cacheLoadFuture;

  Future<void> _ensureCacheLoaded() => _cacheLoadFuture ??= _loadCacheInternal();

  Future<void> _loadCacheInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.trailerCacheStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((k, v) {
        if (v is Map) {
          final info = TrailerInfo.fromJson(Map<String, dynamic>.from(v));
          if (info.videoId.isNotEmpty) _memoryCache[k.toString()] = info;
        }
      });
    } catch (_) {}
  }

  Future<void> _persistCache() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final trimmed = <String, dynamic>{};
      final keys = _memoryCache.entries
          .where((e) => e.value != null)
          .map((e) => e.key)
          .toList();
      final start = keys.length > 200 ? keys.length - 200 : 0;
      for (var i = start; i < keys.length; i++) {
        final k = keys[i];
        trimmed[k] = _memoryCache[k]!.toJson();
      }
      await _prefs!.setString(
        AppConstants.trailerCacheStorageKey,
        jsonEncode(trimmed),
      );
    } catch (_) {}
  }

  static String _normalize(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool isOfficialChannel(String rawChannel) {
    final norm = _normalize(rawChannel);
    if (norm.isEmpty) return false;
    return officialChannels.any(
      (c) =>
          norm == c ||
          norm == '$c official' ||
          norm == '$c channel' ||
          norm.startsWith('$c ') ||
          norm.endsWith(' $c'),
    );
  }

  static Set<String> _meaningfulWords(String norm) => norm
      .split(' ')
      .where((w) => w.length >= 2 && !_stopWords.contains(w))
      .toSet();

  static int? _scoreTitleMatch(String videoTitleNorm, List<String> targets) {
    var best = -1;
    for (final rawTarget in targets) {
      final tNorm = _normalize(rawTarget);
      if (tNorm.length < 2) continue;
      if (tNorm.length >= 4 &&
          RegExp(r'\b' + RegExp.escape(tNorm) + r'\b')
              .hasMatch(videoTitleNorm)) {
        best = best < 80 ? 80 : best;
        continue;
      }
      final words = _meaningfulWords(tNorm);
      if (words.isEmpty) continue;
      final vWords = videoTitleNorm.split(' ').toSet();
      final hits = words.where(vWords.contains).length;
      final ratio = hits / words.length;
      if (words.length == 1) {
        if (hits == 1) best = best < 70 ? 70 : best;
      } else if (hits >= 2 && ratio >= 0.72) {
        final s = (40 + ratio * 35).round();
        if (s > best) best = s;
      }
    }
    return best < 0 ? null : best;
  }

  static TrailerInfo? parseYoutubeSearchHtml(
    String html,
    String targetTitle, {
    List<String> alternateTitles = const [],
    String? formatHint,
  }) {
    final markerIdx = html.indexOf('var ytInitialData = ');
    if (markerIdx < 0) return null;
    final jsonStart = markerIdx + 'var ytInitialData = '.length;
    final scriptEnd = html.indexOf(';</script>', jsonStart);
    if (scriptEnd < 0 || scriptEnd - jsonStart > 5 * 1024 * 1024) return null;
    final jsonSlice = html.substring(jsonStart, scriptEnd).trim();
    if (!jsonSlice.startsWith('{')) return null;
    try {
      final data = jsonDecode(jsonSlice);
      final videos = <Map<String, dynamic>>[];
      void walk(dynamic node, int depth) {
        if (depth > 30 || videos.length >= 24) return;
        if (node is Map) {
          if (node.containsKey('videoRenderer') && node['videoRenderer'] is Map) {
            videos.add(Map<String, dynamic>.from(node['videoRenderer'] as Map));
            return;
          }
          for (final v in node.values) {
            walk(v, depth + 1);
          }
        } else if (node is List) {
          for (final v in node) {
            walk(v, depth + 1);
          }
        }
      }
      walk(data, 0);

      final targets = <String>[
        targetTitle,
        ...alternateTitles.where((t) => t.trim().isNotEmpty),
      ];
      TrailerInfo? bestInfo;
      var bestScore = -1;

      for (final vr in videos) {
        final videoId = vr['videoId']?.toString().trim() ?? '';
        if (!RegExp(r'^[a-zA-Z0-9_-]{6,20}$').hasMatch(videoId)) continue;
        final owner = _extractRunText(vr['ownerText'] ?? vr['longBylineText']);
        final vTitle = _extractRunText(vr['title']);
        final lower = vTitle.toLowerCase();
        final normTitle = _normalize(vTitle);

        final looksLikeTrailer = lower.contains('trailer') ||
            lower.contains('teaser') ||
            lower.contains('official pv') ||
            RegExp(r'\bpv\b').hasMatch(lower) ||
            lower.contains('promotional video');
        if (!looksLikeTrailer) continue;
        if (_noiseMarkers.any(lower.contains)) continue;

        final matchScore = _scoreTitleMatch(normTitle, targets);
        if (matchScore == null) continue;

        final official = isOfficialChannel(owner);
        var score = matchScore + (official ? 100 : 0);
        if (lower.contains('official trailer')) score += 20;
        if (lower.contains('official pv')) score += 16;
        if (formatHint != null &&
            formatHint.isNotEmpty &&
            normTitle.contains(formatHint)) {
          score += 12;
        }
        // Only accept non-whitelisted channels when title match is exact AND
        // the video explicitly labels itself an official trailer/PV.
        if (!official &&
            !(matchScore >= 80 &&
                (lower.contains('official trailer') ||
                    lower.contains('official pv')))) {
          continue;
        }

        if (score > bestScore) {
          bestScore = score;
          bestInfo = TrailerInfo(videoId: videoId, title: vTitle, channel: owner);
        }
      }
      return bestInfo;
    } catch (_) {}
    return null;
  }

  static String _extractRunText(dynamic field) {
    if (field is! Map) return '';
    if (field['simpleText'] is String) return field['simpleText'] as String;
    final runs = field['runs'];
    if (runs is List) {
      return runs
          .whereType<Map>()
          .map((r) => r['text']?.toString() ?? '')
          .join()
          .trim();
    }
    return '';
  }

  static String _formatHint(MediaFormat format) => switch (format) {
    MediaFormat.manga => 'manga',
    MediaFormat.manhwa => 'manhwa',
    MediaFormat.webtoon => 'webtoon',
    MediaFormat.comic => 'comic',
    MediaFormat.novel => 'novel',
  };

  /// Resolves an official YouTube trailer for [media], returning `null` if
  /// unavailable or offline. Deduplicates concurrent requests.
  Future<TrailerInfo?> findTrailer(MediaItem media) async {
    await _ensureCacheLoaded();
    if (_memoryCache.containsKey(media.id)) {
      return _memoryCache[media.id];
    }
    final existing = _inFlight[media.id];
    if (existing != null) return existing;

    final future = _fetchTrailer(media).whenComplete(() {
      _inFlight.remove(media.id);
    });
    _inFlight[media.id] = future;
    return future;
  }

  Future<TrailerInfo?> _queryYoutube(
    String query,
    String targetTitle, {
    required List<String> alternates,
    required String formatHint,
  }) async {
    final uri = Uri.https('www.youtube.com', '/results', {'search_query': query});
    final res = await _client
        .get(
          uri,
          headers: const {
            'User-Agent': _desktopUserAgent,
            'Accept-Language': 'en-US,en;q=0.9',
            'Cookie': 'CONSENT=YES+cb.20210328-17-p0.en+FX+999',
          },
        )
        .timeout(const Duration(seconds: 9));
    if (res.statusCode != 200) return null;
    if (!res.body.contains('var ytInitialData = ')) return null;
    return parseYoutubeSearchHtml(
      res.body,
      targetTitle,
      alternateTitles: alternates,
      formatHint: formatHint,
    );
  }

  Future<TrailerInfo?> _fetchTrailer(MediaItem media) async {
    final cleanTitle = media.title.trim();
    if (cleanTitle.isEmpty) return null;
    final formatHint = _formatHint(media.format);
    final alternates = <String>[
      if (media.subtitle != null && media.subtitle!.trim().isNotEmpty)
        media.subtitle!.trim(),
      ...media.synonyms,
    ];
    try {
      var info = await _queryYoutube(
        '$cleanTitle official trailer $formatHint',
        cleanTitle,
        alternates: alternates,
        formatHint: formatHint,
      );
      info ??= await _queryYoutube(
        '$cleanTitle official trailer',
        cleanTitle,
        alternates: alternates,
        formatHint: formatHint,
      );
      if (info != null) {
        _memoryCache[media.id] = info;
        unawaited(_persistCache());
      } else {
        // Keep session-only miss so we never hammer YouTube repeatedly during
        // one session, while allowing future sessions to retry.
        _memoryCache[media.id] = null;
      }
      return info;
    } catch (_) {
      return null;
    }
  }
}
