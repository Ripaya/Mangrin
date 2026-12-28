import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../../data/models/media_format.dart';
import '../../data/models/media_item.dart';
import '../../data/models/publishing_status.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/voting/nostr_vote_service.dart';
import '../constants/app_constants.dart';
import 'personalization_rulebook.dart';
import 'personalization_store_models.dart';

/// Optional extension search hook used by [CandidateDiscoveryService] so tests
/// remain completely offline/hermetic.
typedef ExtensionTagSearchFn = Future<List<CandidateItem>> Function(String tag);

/// Result of a background/idle candidate refresh cycle.
class CandidateDiscoveryResult {
  const CandidateDiscoveryResult({
    this.candidates = const [],
    this.updatedVotes = const {},
    this.updatedLastRefreshMs = const {},
    this.updatedBackoffUntilMs = const {},
    this.fetchedFrom = const [],
  });

  final List<CandidateItem> candidates;
  final Map<String, ({int upvotes, int downvotes})> updatedVotes;
  final Map<String, int> updatedLastRefreshMs;
  final Map<String, int> updatedBackoffUntilMs;
  final List<String> fetchedFrom;
}

/// Fetches raw, unranked candidates from:
/// (a) AniList GraphQL recommendations (falling back to Jikan v4 on failure, or
///     AniList trending during cold start),
/// (b) installed extension search using the user's top rising tags, and
/// (c) lazy Nostr kind `31700` / kind `17` vote counts for items already in
///     `candidate_pool`.
///
/// Respects rulebook cooldowns, per-minute/per-second rate limits, and backs
/// off 60s (or `Retry-After`) on HTTP 429 responses.
class CandidateDiscoveryService {
  CandidateDiscoveryService({
    http.Client? httpClient,
    this._extensionSearcher,
    this._voteService,
    DateTime Function()? clock,
    Future<void> Function(Duration)? delay,
  })  : _httpClient = httpClient ?? http.Client(),
        _clock = clock ?? DateTime.now,
        _delay = delay ?? Future<void>.delayed;

  final http.Client _httpClient;
  final ExtensionTagSearchFn? _extensionSearcher;
  final NostrVoteService? _voteService;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _delay;

  final Map<String, int> _lastRequestMs = {};

  static const String _recommendationsQuery = r'''
    query MangaRecommendations($id: Int) {
      Media(id: $id, type: MANGA) {
        id
        title { romaji english }
        recommendations(sort: RATING_DESC, perPage: 10) {
          nodes {
            rating
            mediaRecommendation {
              id
              idMal
              title { romaji english }
              coverImage { large }
              genres
              tags { name }
              status
              chapters
              averageScore
              bannerImage
              staff(perPage: 4) { nodes { name { full } } }
            }
          }
        }
      }
    }
  ''';

  static const String _trendingQuery = r'''
    query ColdStartTrendingManga {
      Page(page: 1, perPage: 20) {
        media(type: MANGA, sort: TRENDING_DESC, isAdult: false) {
          id
          idMal
          title { romaji english }
          coverImage { large }
          genres
          tags { name }
          status
          chapters
          averageScore
          bannerImage
          staff(perPage: 4) { nodes { name { full } } }
        }
      }
    }
  ''';

  /// Parses HTTP `429` backoff duration using `Retry-After` seconds header or
  /// defaulting to 60 seconds.
  static Duration parseRateLimitBackoff(http.Response response) {
    final raw = response.headers['retry-after']?.trim();
    final parsed = int.tryParse(raw ?? '');
    if (parsed != null && parsed > 0) {
      return Duration(seconds: parsed.clamp(1, 3600));
    }
    return const Duration(seconds: 60);
  }

  bool _isEligibleSource({
    required String sourceId,
    required bool enabled,
    required double cooldownHours,
    required bool forceRefresh,
    required Map<String, int> lastRefreshMs,
    required Map<String, int> backoffUntilMs,
    required int nowMs,
  }) {
    if (!enabled) return false;
    final backoffUntil = backoffUntilMs[sourceId] ?? 0;
    if (nowMs < backoffUntil) return false;
    if (forceRefresh) return true;
    final last = lastRefreshMs[sourceId] ?? 0;
    final cooldownMs = (cooldownHours * Duration.millisecondsPerHour).round();
    return nowMs - last >= cooldownMs;
  }

  Future<void> _paceRequest({
    required String sourceId,
    required int maxPerMin,
    int? maxPerSec,
  }) async {
    var minSpacingMs = maxPerMin > 0 ? (60000 / maxPerMin).ceil() : 0;
    if (maxPerSec != null && maxPerSec > 0) {
      minSpacingMs = math.max(minSpacingMs, (1000 / maxPerSec).ceil());
    }
    if (minSpacingMs <= 0) return;
    final prev = _lastRequestMs[sourceId] ?? 0;
    final now = _clock().millisecondsSinceEpoch;
    final waitMs = minSpacingMs - (now - prev);
    if (waitMs > 0) {
      await _delay(Duration(milliseconds: waitMs));
    }
    _lastRequestMs[sourceId] = _clock().millisecondsSinceEpoch;
  }

  Future<CandidateDiscoveryResult> refresh({
    required PersonalizationRulebook rulebook,
    required List<LibraryProfileRecord> libraryRecords,
    required List<InteractionEvent> events,
    required Map<String, CandidateItem> existingCandidates,
    required Map<String, double> shortTermTags,
    required Map<String, double> longTermTags,
    required Map<String, int> lastRefreshMs,
    required Map<String, int> backoffUntilMs,
    bool forceRefresh = false,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    final nextLastRefresh = Map<String, int>.from(lastRefreshMs);
    final nextBackoff = Map<String, int>.from(backoffUntilMs);
    final discovered = <CandidateItem>[];
    final updatedVotes = <String, ({int upvotes, int downvotes})>{};
    final fetchedFrom = <String>[];

    final anilistRule = rulebook.sources.anilistEdges;
    final jikanRule = rulebook.sources.jikanMal;
    final extRule = rulebook.sources.extensionSearch;
    final nostrRule = rulebook.sources.nostrVotes;

    final seeds = _pickTopSeeds(
      libraryRecords: libraryRecords,
      events: events,
      existingCandidates: existingCandidates,
    );

    // (a) AniList GraphQL recommendations (with cold-start trending + Jikan v4 fallback).
    final canAniList = _isEligibleSource(
      sourceId: 'anilist_edges',
      enabled: anilistRule.enabled,
      cooldownHours: anilistRule.cooldownHours,
      forceRefresh: forceRefresh,
      lastRefreshMs: nextLastRefresh,
      backoffUntilMs: nextBackoff,
      nowMs: nowMs,
    );
    final canJikan = _isEligibleSource(
      sourceId: 'jikan_mal',
      enabled: jikanRule.enabled,
      cooldownHours: jikanRule.cooldownHours,
      forceRefresh: forceRefresh,
      lastRefreshMs: nextLastRefresh,
      backoffUntilMs: nextBackoff,
      nowMs: nowMs,
    );

    if (canAniList) {
      var aniOk = false;
      if (seeds.isEmpty) {
        final trending = await _fetchAniListTrending(
          rule: anilistRule,
          backoffUntilMs: nextBackoff,
          nowMs: nowMs,
        );
        if (trending.isNotEmpty) {
          discovered.addAll(trending);
          aniOk = true;
        }
      } else {
        for (final seed in seeds) {
          // Stop hitting AniList if a 429 put it into backoff mid-batch.
          if (_clock().millisecondsSinceEpoch <
              (nextBackoff['anilist_edges'] ?? 0)) {
            if (canJikan && seed.idMal != null && seed.idMal! > 0) {
              final jikanItems = await _fetchJikanRecommendations(
                seed: seed,
                rule: jikanRule,
                backoffUntilMs: nextBackoff,
              );
              if (jikanItems.isNotEmpty) {
                discovered.addAll(jikanItems);
                nextLastRefresh['jikan_mal'] = _clock().millisecondsSinceEpoch;
                if (!fetchedFrom.contains('jikan_mal')) {
                  fetchedFrom.add('jikan_mal');
                }
              }
            }
            continue;
          }

          final aniListId = _parseAniListId(seed.titleId);
          List<CandidateItem> recs = const [];
          if (aniListId != null) {
            recs = await _fetchAniListRecommendations(
              aniListId: aniListId,
              seedTitle: seed.title,
              rule: anilistRule,
              backoffUntilMs: nextBackoff,
            );
          }

          if (recs.isNotEmpty) {
            discovered.addAll(recs);
            aniOk = true;
          } else if (canJikan && seed.idMal != null && seed.idMal! > 0) {
            final jikanItems = await _fetchJikanRecommendations(
              seed: seed,
              rule: jikanRule,
              backoffUntilMs: nextBackoff,
            );
            if (jikanItems.isNotEmpty) {
              discovered.addAll(jikanItems);
              nextLastRefresh['jikan_mal'] = _clock().millisecondsSinceEpoch;
              if (!fetchedFrom.contains('jikan_mal')) {
                fetchedFrom.add('jikan_mal');
              }
            }
          }
        }
      }

      if (aniOk) {
        nextLastRefresh['anilist_edges'] = _clock().millisecondsSinceEpoch;
        fetchedFrom.add('anilist_edges');
      }
    }

    // (b) Installed extension search using top rising tags.
    final canExt = _isEligibleSource(
      sourceId: 'extension_search',
      enabled: extRule.enabled,
      cooldownHours: extRule.cooldownHours,
      forceRefresh: forceRefresh,
      lastRefreshMs: nextLastRefresh,
      backoffUntilMs: nextBackoff,
      nowMs: _clock().millisecondsSinceEpoch,
    );
    if (canExt) {
      final risingTags = _pickRisingTags(
        shortTermTags: shortTermTags,
        longTermTags: longTermTags,
        limit: extRule.maxTagsPerQuery,
      );
      if (risingTags.isNotEmpty) {
        final extItems = await _fetchFromExtensions(risingTags);
        if (extItems.isNotEmpty) {
          discovered.addAll(extItems);
          nextLastRefresh['extension_search'] = _clock().millisecondsSinceEpoch;
          fetchedFrom.add('extension_search');
        }
      }
    }

    // (c) Lazy Nostr kind 31700 / kind 17 vote count lookup ONLY for items
    // currently in candidate_pool.
    if (nostrRule.enabled && nostrRule.lazyFetchOnly) {
      final mergedPool = <String, CandidateItem>{...existingCandidates};
      for (final c in discovered) {
        mergedPool.putIfAbsent(c.titleId, () => c);
      }
      final targets = mergedPool.values
          .where((c) => !c.dismissed)
          .toList()
        ..sort((a, b) => b.fetchedAtMs.compareTo(a.fetchedAtMs));
      final votes = await _fetchLazyNostrVotes(
        targets.take(12).toList(growable: false),
      );
      if (votes.isNotEmpty) {
        updatedVotes.addAll(votes);
        fetchedFrom.add('nostr_votes');
      }
    }

    return CandidateDiscoveryResult(
      candidates: discovered,
      updatedVotes: updatedVotes,
      updatedLastRefreshMs: nextLastRefresh,
      updatedBackoffUntilMs: nextBackoff,
      fetchedFrom: fetchedFrom,
    );
  }

  /// Selects up to 5 top recently binged, upvoted, or positively rated seeds.
  List<({String titleId, String title, int? idMal})> _pickTopSeeds({
    required List<LibraryProfileRecord> libraryRecords,
    required List<InteractionEvent> events,
    required Map<String, CandidateItem> existingCandidates,
  }) {
    final scores = <String, ({double score, String title, int? idMal})>{};
    final libById = {for (final r in libraryRecords) r.titleId: r};

    for (final ev in events) {
      double weight = switch (ev.eventType) {
        PersonalizationSignals.bingeSession => 4.0,
        PersonalizationSignals.nostrUpvote => 3.5,
        PersonalizationSignals.favoriteOrComplete => 3.0,
        PersonalizationSignals.chapterRead => 1.5,
        _ => 0.0,
      };
      if (weight <= 0) continue;
      final lib = libById[ev.titleId];
      final cand = existingCandidates[ev.titleId];
      final title = lib?.title ?? cand?.title ?? '';
      if (title.isEmpty) continue;
      final idMal = lib?.idMal ?? cand?.idMal;
      final prev = scores[ev.titleId];
      scores[ev.titleId] = (
        score: (prev?.score ?? 0.0) + weight,
        title: title,
        idMal: idMal ?? prev?.idMal,
      );
    }

    for (final rec in libraryRecords) {
      if (!rec.positive) continue;
      final bonus = (rec.rating ?? 7.0) / 5.0;
      final prev = scores[rec.titleId];
      scores[rec.titleId] = (
        score: (prev?.score ?? 0.0) + bonus,
        title: rec.title,
        idMal: rec.idMal ?? prev?.idMal,
      );
    }

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.score.compareTo(a.value.score));
    return sorted
        .take(5)
        .map(
          (e) => (
            titleId: e.key,
            title: e.value.title,
            idMal: e.value.idMal,
          ),
        )
        .toList(growable: false);
  }

  List<String> _pickRisingTags({
    required Map<String, double> shortTermTags,
    required Map<String, double> longTermTags,
    required int limit,
  }) {
    if (shortTermTags.isEmpty || limit <= 0) return const [];
    final scored = shortTermTags.entries
        .where((e) => e.value > 0.0)
        .map(
          (e) => (
            tag: e.key,
            rise: e.value - (longTermTags[e.key] ?? 0.0) * 0.5,
          ),
        )
        .toList()
      ..sort((a, b) => b.rise.compareTo(a.rise));
    return scored.take(limit).map((e) => e.tag).toList(growable: false);
  }

  Future<List<CandidateItem>> _fetchAniListTrending({
    required AniListEdgesSourceRule rule,
    required Map<String, int> backoffUntilMs,
    required int nowMs,
  }) async {
    try {
      await _paceRequest(
        sourceId: 'anilist_edges',
        maxPerMin: rule.maxRequestsPerMin,
      );
      final resp = await _httpClient
          .post(
            Uri.parse(rule.endpoint),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
            body: jsonEncode({'query': _trendingQuery}),
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 429) {
        final wait = parseRateLimitBackoff(resp);
        backoffUntilMs['anilist_edges'] =
            _clock().millisecondsSinceEpoch + wait.inMilliseconds;
        return const [];
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
      final list = (((decoded as Map?)?['data'] as Map?)?['Page']
          as Map?)?['media'];
      if (list is! List) return const [];
      return [
        for (final raw in list)
          if (raw is Map)
            ?_candidateFromAniListMedia(
              Map<String, dynamic>.from(raw),
              source: 'anilist_edges',
              fetchedAtMs: nowMs,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<CandidateItem>> _fetchAniListRecommendations({
    required int aniListId,
    required String seedTitle,
    required AniListEdgesSourceRule rule,
    required Map<String, int> backoffUntilMs,
  }) async {
    try {
      await _paceRequest(
        sourceId: 'anilist_edges',
        maxPerMin: rule.maxRequestsPerMin,
      );
      final resp = await _httpClient
          .post(
            Uri.parse(rule.endpoint),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
            body: jsonEncode({
              'query': _recommendationsQuery,
              'variables': {'id': aniListId},
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 429) {
        final wait = parseRateLimitBackoff(resp);
        backoffUntilMs['anilist_edges'] =
            _clock().millisecondsSinceEpoch + wait.inMilliseconds;
        return const [];
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
      final nodes = ((((decoded as Map?)?['data'] as Map?)?['Media']
          as Map?)?['recommendations'] as Map?)?['nodes'];
      if (nodes is! List) return const [];
      final fetchedAtMs = _clock().millisecondsSinceEpoch;
      final out = <CandidateItem>[];
      for (final node in nodes) {
        if (node is! Map) continue;
        final rating = ((node['rating'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30);
        final mediaRec = node['mediaRecommendation'];
        if (mediaRec is! Map) continue;
        final parsed = _candidateFromAniListMedia(
          Map<String, dynamic>.from(mediaRec),
          source: 'anilist_edges',
          fetchedAtMs: fetchedAtMs,
          coReadVotes: rating,
          seedTitle: seedTitle,
        );
        if (parsed != null) out.add(parsed);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<CandidateItem>> _fetchJikanRecommendations({
    required ({String titleId, String title, int? idMal}) seed,
    required JikanMalSourceRule rule,
    required Map<String, int> backoffUntilMs,
  }) async {
    final malId = seed.idMal;
    if (malId == null || malId <= 0) return const [];
    if (_clock().millisecondsSinceEpoch < (backoffUntilMs['jikan_mal'] ?? 0)) {
      return const [];
    }
    try {
      await _paceRequest(
        sourceId: 'jikan_mal',
        maxPerMin: rule.maxRequestsPerMin,
        maxPerSec: rule.maxRequestsPerSec,
      );
      final uri = Uri.parse('${rule.baseUrl}/manga/$malId/recommendations');
      final resp = await _httpClient
          .get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': AppConstants.userAgent,
            },
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 429) {
        final wait = parseRateLimitBackoff(resp);
        backoffUntilMs['jikan_mal'] =
            _clock().millisecondsSinceEpoch + wait.inMilliseconds;
        return const [];
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
      final data = (decoded as Map?)?['data'];
      if (data is! List) return const [];
      final fetchedAtMs = _clock().millisecondsSinceEpoch;
      final out = <CandidateItem>[];
      for (final raw in data.take(12)) {
        if (raw is! Map) continue;
        final entry = raw['entry'];
        if (entry is! Map) continue;
        final idMalEntry = (entry['mal_id'] as num?)?.toInt();
        final title = entry['title']?.toString().trim() ?? '';
        if (idMalEntry == null || title.isEmpty) continue;
        final images = entry['images'] as Map?;
        final jpg = images?['jpg'] as Map?;
        final coverUrl =
            (jpg?['large_image_url'] ?? jpg?['image_url'])?.toString();
        final votes = ((raw['votes'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30);
        out.add(
          CandidateItem(
            titleId: 'mal:$idMalEntry',
            source: 'jikan_mal',
            title: title,
            coverUrl: coverUrl,
            tagsJson: '[]',
            coReadVotes: votes,
            seedTitle: seed.title,
            fetchedAtMs: fetchedAtMs,
            idMal: idMalEntry,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<CandidateItem>> _fetchFromExtensions(List<String> tags) async {
    final searcher = _extensionSearcher ?? _defaultMahomiTagSearch;
    final out = <CandidateItem>[];
    final seen = <String>{};
    for (final tag in tags) {
      try {
        final items = await searcher(tag);
        for (final item in items) {
          if (seen.add(item.titleId)) {
            out.add(item);
          }
        }
      } catch (_) {
        // Extension search is strictly best-effort.
      }
    }
    return out;
  }

  Future<List<CandidateItem>> _defaultMahomiTagSearch(String tag) async {
    final mahomi = MahomiService.shared;
    if (mahomi.activeBundle == null || mahomi.isMahomiRemotelyDisabled) {
      return const [];
    }
    final probe = MediaItem(
      id: 'tag:$tag',
      source: 'extension_search',
      title: tag,
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.unknown,
    );
    final hits = await mahomi.searchCandidatesForMedia(
      probe,
      customQuery: tag,
      strictSource: false,
      searchAllSources: false,
    );
    final nowMs = _clock().millisecondsSinceEpoch;
    return [
      for (final hit in hits.take(8))
        CandidateItem(
          titleId: '${hit.sourceId ?? 'mahomi'}:${hit.id}',
          source: 'extension_search',
          title: hit.title,
          coverUrl: hit.posterUrl,
          tagsJson: CandidateItem.encodeTags([tag]),
          chapterCount: hit.latestChapter?.toInt(),
          fetchedAtMs: nowMs,
          siteUrl: hit.url,
        ),
    ];
  }

  Future<Map<String, ({int upvotes, int downvotes})>> _fetchLazyNostrVotes(
    List<CandidateItem> candidates,
  ) async {
    final voteService = _voteService;
    if (voteService == null || candidates.isEmpty) return const {};
    final out = <String, ({int upvotes, int downvotes})>{};
    for (final cand in candidates) {
      try {
        final tally = await voteService.fetchVotes(
          cand.toMediaItem(),
          allowNetworkEnrichment: false,
        );
        out[cand.titleId] = (
          upvotes: tally.upvotes,
          downvotes: tally.downvotes,
        );
      } catch (_) {
        // Never fail candidate refresh on relay timeouts.
      }
    }
    return out;
  }

  CandidateItem? _candidateFromAniListMedia(
    Map<String, dynamic> raw, {
    required String source,
    required int fetchedAtMs,
    int coReadVotes = 0,
    String? seedTitle,
  }) {
    final id = (raw['id'] as num?)?.toInt();
    if (id == null) return null;
    final titleMap = raw['title'] is Map ? raw['title'] as Map : const {};
    final english = titleMap['english']?.toString().trim() ?? '';
    final romaji = titleMap['romaji']?.toString().trim() ?? '';
    final title = english.isNotEmpty ? english : romaji;
    if (title.isEmpty) return null;

    final cover = raw['coverImage'] is Map ? raw['coverImage'] as Map : const {};
    final coverUrl = cover['large']?.toString();
    final genres = (raw['genres'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty);
    final tags = (raw['tags'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => e['name']?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty);
    final staffNodes = (raw['staff'] is Map ? (raw['staff'] as Map)['nodes'] : null);
    String? author;
    if (staffNodes is List) {
      for (final node in staffNodes) {
        if (node is Map && node['name'] is Map) {
          final full = (node['name'] as Map)['full']?.toString().trim() ?? '';
          if (full.isNotEmpty) {
            author = full;
            break;
          }
        }
      }
    }
    final rawScore = (raw['averageScore'] as num?)?.toDouble();

    return CandidateItem(
      titleId: 'anilist:$id',
      source: source,
      title: title,
      coverUrl: coverUrl,
      tagsJson: CandidateItem.encodeTags([...genres, ...tags]),
      author: author,
      status: normalizePublishingStatusKey(raw['status']?.toString()),
      chapterCount: (raw['chapters'] as num?)?.toInt(),
      coReadVotes: coReadVotes,
      seedTitle: seedTitle,
      fetchedAtMs: fetchedAtMs,
      idMal: (raw['idMal'] as num?)?.toInt(),
      bannerUrl: raw['bannerImage']?.toString(),
      averageScore: rawScore != null ? rawScore / 10.0 : null,
      formatName: MediaFormat.manga.name,
    );
  }

  int? _parseAniListId(String titleId) {
    if (titleId.startsWith('anilist:')) {
      return int.tryParse(titleId.substring('anilist:'.length));
    }
    return int.tryParse(titleId);
  }
}
