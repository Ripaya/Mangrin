import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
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

/// Discovers official manga/manhwa/webtoon trailers on YouTube strictly from
/// verified publisher channels and caches results persistently so repeat
/// visits are instant.
class TrailerService {
  TrailerService({http.Client? client, this._prefs})
      : _client = client ?? http.Client();

  static final TrailerService shared = TrailerService();

  /// Whitelisted official publisher channels (normalized lowercase matching).
  static const List<String> officialChannels = [
    'tappytoon',
    'tapas',
    'bilibili comics',
    'image comics',
    'webtoon',
    'webtoonofficial',
    'viz media',
    'vizmedia',
    'jump channel',
    'jumpchannel',
    'shonen jump',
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
        } else {
          _memoryCache[k.toString()] = null;
        }
      });
    } catch (_) {}
  }

  Future<void> _persistCache() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final trimmed = <String, dynamic>{};
      final keys = _memoryCache.keys.toList();
      final start = keys.length > 200 ? keys.length - 200 : 0;
      for (var i = start; i < keys.length; i++) {
        final k = keys[i];
        trimmed[k] = _memoryCache[k]?.toJson();
      }
      await _prefs!.setString(
        AppConstants.trailerCacheStorageKey,
        jsonEncode(trimmed),
      );
    } catch (_) {}
  }

  static bool isOfficialChannel(String rawChannel) {
    final norm = rawChannel
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.isEmpty) return false;
    return officialChannels.any(
      (c) => norm == c || norm == '$c official' || norm == '$c channel',
    );
  }

  static TrailerInfo? parseYoutubeSearchHtml(String html, String targetTitle) {
    final markerIdx = html.indexOf('var ytInitialData = ');
    if (markerIdx < 0) return null;
    final jsonStart = markerIdx + 'var ytInitialData = '.length;
    final scriptEnd = html.indexOf(';</script>', jsonStart);
    if (scriptEnd < 0 || scriptEnd - jsonStart > 4 * 1024 * 1024) return null;
    final jsonSlice = html.substring(jsonStart, scriptEnd).trim();
    if (!jsonSlice.startsWith('{')) return null;
    try {
      final data = jsonDecode(jsonSlice);
      final videos = <Map<String, dynamic>>[];
      void walk(dynamic node, int depth) {
        if (depth > 28 || videos.length >= 16) return;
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

      final titleWords = targetTitle
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3)
          .toSet();

      for (final vr in videos) {
        final videoId = vr['videoId']?.toString().trim() ?? '';
        if (!RegExp(r'^[a-zA-Z0-9_-]{6,20}$').hasMatch(videoId)) continue;
        final owner = _extractRunText(vr['ownerText'] ?? vr['longBylineText']);
        if (!isOfficialChannel(owner)) continue;
        final vTitle = _extractRunText(vr['title']);
        final lower = vTitle.toLowerCase();
        final looksLikeTrailer = lower.contains('trailer') ||
            lower.contains('teaser') ||
            lower.contains('official pv') ||
            RegExp(r'\bpv\b').hasMatch(lower) ||
            lower.contains('promo');
        if (!looksLikeTrailer) continue;
        if (titleWords.isNotEmpty) {
          final hitCount = titleWords.where(lower.contains).length;
          if (hitCount == 0) continue;
        }
        return TrailerInfo(videoId: videoId, title: vTitle, channel: owner);
      }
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

  Future<TrailerInfo?> _fetchTrailer(MediaItem media) async {
    final cleanTitle = media.title.trim();
    if (cleanTitle.isEmpty) return null;
    try {
      final query = '$cleanTitle official trailer manga webtoon';
      final uri = Uri.https('www.youtube.com', '/results', {'search_query': query});
      final res = await _client.get(
        uri,
        headers: {
          'User-Agent': AppConstants.userAgent,
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final info = parseYoutubeSearchHtml(res.body, cleanTitle);
      _memoryCache[media.id] = info;
      unawaited(_persistCache());
      return info;
    } catch (_) {
      return null;
    }
  }
}
