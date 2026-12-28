import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/core/personalization/candidate_discovery_service.dart';
import 'package:mangrin/core/personalization/on_device_personalization_engine.dart';
import 'package:mangrin/core/personalization/personalization_math.dart';
import 'package:mangrin/core/personalization/personalization_rulebook.dart';
import 'package:mangrin/core/personalization/personalization_storage.dart';
import 'package:mangrin/core/personalization/personalization_store_models.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/voting/vote_models.dart';
import 'package:mangrin/features/home/widgets/personalized_shelves_section.dart';
import 'package:mangrin/features/you/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

CandidateItem _cand({
  required String id,
  required String title,
  String source = 'anilist_edges',
  List<String> tags = const [],
  String? author,
  String? status = 'ONGOING',
  int? chapters,
  int coReadVotes = 0,
  String? seedTitle,
  int up = 0,
  int down = 0,
  int fetchedAtMs = 1700000000000,
  int impressions = 0,
  bool dismissed = false,
}) {
  return CandidateItem(
    titleId: id,
    source: source,
    title: title,
    tagsJson: CandidateItem.encodeTags(tags),
    author: author,
    status: status,
    chapterCount: chapters,
    coReadVotes: coReadVotes,
    seedTitle: seedTitle,
    nostrUpvotes: up,
    nostrDownvotes: down,
    fetchedAtMs: fetchedAtMs,
    impressionCount: impressions,
    dismissed: dismissed,
  );
}

MediaItem _media({
  required String id,
  required String title,
  List<String> genres = const [],
  List<String> tags = const [],
  int? idMal,
  String? author,
  PublishingStatus status = PublishingStatus.releasing,
  int? totalChapters,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    idMal: idMal,
    format: MediaFormat.manga,
    publishingStatus: status,
    totalChapters: totalChapters,
    genres: genres,
    tags: tags,
    staff: author == null
        ? const []
        : [MediaStaffMember(name: author, role: 'Author')],
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Rulebook parser & safe fallbacks', () {
    test('parses full Mahomi bundle.json personalization object verbatim', () {
      final raw = <String, dynamic>{
        'schema_version': '1.0',
        'personalization': {
          'schema_version': 1,
          'sources': {
            'anilist_edges': {
              'enabled': true,
              'endpoint': 'https://graphql.anilist.co',
              'max_requests_per_min': 25,
              'cooldown_hours': 12,
              'fallback': 'jikan_mal',
            },
            'jikan_mal': {
              'enabled': true,
              'base_url': 'https://api.jikan.moe/v4',
              'max_requests_per_min': 45,
              'max_requests_per_sec': 2,
              'cooldown_hours': 24,
            },
            'nostr_votes': {
              'enabled': true,
              'relays': ['wss://relay.damus.io'],
              'primary_kind': 31700,
              'fallback_kind': 17,
              'lazy_fetch_only': true,
            },
            'extension_search': {
              'enabled': true,
              'max_tags_per_query': 3,
              'cooldown_hours': 6,
            },
          },
          'decay_and_learning': {
            'short_term_half_life_days': 7,
            'long_term_half_life_days': 90,
            'learning_rate': 0.04,
            'l2_regularization': 0.005,
            'impression_fatigue_step': 0.15,
            'max_fatigue_impressions': 4,
            'signal_targets': {
              'scroll_skip': 0,
              'nostr_downvote': 0,
              'early_drop': 0.1,
              'detail_tap': 0.35,
              'chapter_read': 0.7,
              'binge_session': 0.95,
              'favorite_or_complete': 1,
              'nostr_upvote': 1,
            },
          },
          'feed_shelves': [
            {
              'id': 'because_you_read',
              'title_mode': 'dynamic_seed_title',
              'candidate_pool': ['anilist_edges', 'jikan_mal'],
              'ranking_mode': 'similarity_plus_edges',
              'diversity_alpha': 0.78,
              'limit': 15,
            },
          ],
          'cold_start_defaults': {
            'when_events_below': 12,
            'seed_source': 'anilist_trending',
            'default_priors': {
              'long_term_sim': 0.3,
              'short_term_sim': 0.25,
              'co_read_edge': 0.2,
              'nostr_ratio': 0.1,
              'creator_match': 0.05,
              'length_fit': 0.03,
              'status_fit': 0.02,
              'freshness': 0.03,
              'exploration_bonus': 0.02,
            },
          },
        },
      };

      final rb = PersonalizationRulebook.fromBundleRaw(raw);
      expect(rb.schemaVersion, 1);
      expect(rb.sources.anilistEdges.maxRequestsPerMin, 25);
      expect(rb.sources.jikanMal.maxRequestsPerSec, 2);
      expect(rb.sources.nostrVotes.primaryKind, 31700);
      expect(rb.sources.nostrVotes.fallbackKind, 17);
      expect(rb.sources.extensionSearch.maxTagsPerQuery, 3);
      expect(rb.decayAndLearning.shortTermHalfLifeDays, 7.0);
      expect(rb.decayAndLearning.longTermHalfLifeDays, 90.0);
      expect(rb.decayAndLearning.learningRate, 0.04);
      expect(rb.decayAndLearning.l2Regularization, 0.005);
      expect(rb.decayAndLearning.targetFor('binge_session'), 0.95);
      expect(rb.decayAndLearning.targetFor('not_interested_dismiss'), 0.0);
      expect(rb.feedShelves, hasLength(1));
      expect(rb.feedShelves.first.diversityAlpha, 0.78);
      expect(rb.coldStartDefaults.whenEventsBelow, 12);
      expect(rb.coldStartDefaults.priorVector.first, 0.3);
    });

    test('older or malformed bundle.json safely falls back to built-in defaults', () {
      final fromNull = PersonalizationRulebook.fromBundleRaw(null);
      final fromOlder = PersonalizationRulebook.fromBundleRaw({
        'schema_version': '1.0',
      });
      final fromCorrupt = PersonalizationRulebook.fromBundleRaw({
        'personalization': {
          'schema_version': -5,
          'sources': 'broken',
          'decay_and_learning': {
            'short_term_half_life_days': 0,
            'learning_rate': 'NaN',
          },
          'feed_shelves': [
            {'missing_id': true},
          ],
          'cold_start_defaults': {
            'when_events_below': -3,
            'default_priors': {'long_term_sim': 'bad'},
          },
        },
      });

      for (final rb in [fromNull, fromOlder, fromCorrupt]) {
        expect(rb.decayAndLearning.shortTermHalfLifeDays, 7.0);
        expect(rb.decayAndLearning.longTermHalfLifeDays, 90.0);
        expect(rb.decayAndLearning.learningRate, 0.04);
        expect(rb.decayAndLearning.l2Regularization, 0.005);
        expect(rb.feedShelves, hasLength(4));
        expect(rb.coldStartDefaults.whenEventsBelow, 12);
        expect(rb.coldStartDefaults.priorVector[0], 0.30);
      }
    });
  });

  group('Storage round-trip for all four datasets', () {
    test('persists interaction_events, candidate_pool, user_model_state, ranked_feed_cache', () async {
      final storage = PersonalizationStorage();
      final event = InteractionEvent(
        id: 'e1',
        titleId: 'anilist:10',
        eventType: PersonalizationSignals.chapterRead,
        value: 0.7,
        timestampMs: 1700000100000,
        metadataJson: jsonEncode({'tags': ['fantasy']}),
      );
      final candidate = _cand(
        id: 'anilist:10',
        title: 'Test Title',
        tags: ['Fantasy', 'Magic'],
        author: 'A. Author',
        status: 'ONGOING',
        chapters: 42,
        coReadVotes: 15,
        seedTitle: 'Seed Book',
        up: 4,
        down: 1,
      );
      final state = UserModelState(
        weightsJson: jsonEncode([0.3, 0.25, 0.2, 0.1, 0.05, 0.03, 0.02, 0.03, 0.02]),
        shortTermTagsJson: jsonEncode({'fantasy': 1.25}),
        longTermTagsJson: jsonEncode({'fantasy': 1.40}),
        idfCacheJson: jsonEncode({'fantasy': 1.5}),
        tagExposureCountsJson: jsonEncode({'fantasy': 3}),
        mutedTagsJson: jsonEncode(['gore']),
        totalEvents: 5,
        explorationScale: 1.4,
        updatedAtMs: 1700000200000,
      );
      final shelf = RankedFeedShelf(
        shelfId: 'because_you_read',
        shelfTitle: 'Because You Read Seed Book',
        itemsJson: jsonEncode([
          const RankedFeedItem(
            titleId: 'anilist:10',
            source: 'anilist_edges',
            title: 'Test Title',
            score: 0.85,
            reason: 'Because you liked Seed Book',
            dominantFeature: 'co_read_edge',
          ).toJson(),
        ]),
        computedAtMs: 1700000300000,
      );

      await storage.saveEvents([event]);
      await storage.saveCandidates({'anilist:10': candidate});
      await storage.saveModelState(state);
      await storage.saveRankedShelves([shelf]);

      final sp = await SharedPreferences.getInstance();
      expect(sp.getString(AppConstants.persEventsStorageKey), isNotNull);
      expect(sp.getString(AppConstants.persCandidatesStorageKey), isNotNull);
      expect(sp.getString(AppConstants.persModelStateStorageKey), isNotNull);
      expect(sp.getString(AppConstants.persRankedCacheStorageKey), isNotNull);

      final loaded = await PersonalizationStorage(prefs: sp).loadAll();
      expect(loaded.events.single.titleId, 'anilist:10');
      expect(loaded.candidates['anilist:10']!.coReadVotes, 15);
      expect(loaded.candidates['anilist:10']!.seedTitle, 'Seed Book');
      expect(loaded.modelState.explorationScale, 1.4);
      expect(loaded.modelState.mutedTags, ['gore']);
      expect(loaded.rankedShelves.single.items.single.reason, 'Because you liked Seed Book');
    });
  });

  group('Exact scoring engine mathematics', () {
    test('dynamic TF-IDF matches ln((N + 1) / (df(t) + 1)) + 1.0', () {
      final candidates = [
        _cand(id: 'c1', title: 'A', tags: ['Action', 'Magic']),
        _cand(id: 'c2', title: 'B', tags: ['Action']),
      ];
      final library = [
        const LibraryProfileRecord(
          titleId: 'l1',
          title: 'C',
          tags: ['Action', 'Mystery'],
          authors: [],
          statusKey: 'releasing',
        ),
        // Duplicate ID of c1 should not double-count N or df.
        const LibraryProfileRecord(
          titleId: 'c1',
          title: 'A',
          tags: ['Action', 'Magic'],
          authors: [],
          statusKey: 'releasing',
        ),
      ];

      final idf = computeDynamicIdf(
        candidates: candidates,
        libraryRecords: library,
      );
      // N = 3 unique titles (c1, c2, l1); df(action) = 3, df(magic) = 1, df(mystery) = 1.
      expect(idf['action'], closeTo(math.log(4 / 4) + 1.0, 1e-12)); // 1.0
      expect(idf['magic'], closeTo(math.log(4 / 2) + 1.0, 1e-12)); // ln(2) + 1
      expect(idf['mystery'], closeTo(math.log(4 / 2) + 1.0, 1e-12));
      expect(idf['magic']!, greaterThan(idf['action']!));
    });

    test('dual-decay vectors and mapped cosine similarity use exact 7d/90d half-lives', () {
      final nowMs = DateTime(2026, 12, 28).millisecondsSinceEpoch;
      final sevenDaysAgoMs =
          nowMs - const Duration(days: 7).inMilliseconds;
      final ninetyDaysAgoMs =
          nowMs - const Duration(days: 90).inMilliseconds;

      final idf = {'mystery': 2.0, 'romance': 1.5};
      final events = [
        InteractionEvent(
          id: 'e1',
          titleId: 't1',
          eventType: PersonalizationSignals.favoriteOrComplete, // delta = +1.0
          value: 1.0,
          timestampMs: sevenDaysAgoMs,
          metadataJson: jsonEncode({'tags': ['mystery']}),
        ),
        InteractionEvent(
          id: 'e2',
          titleId: 't2',
          eventType: PersonalizationSignals.favoriteOrComplete, // delta = +1.0
          value: 1.0,
          timestampMs: ninetyDaysAgoMs,
          metadataJson: jsonEncode({'tags': ['romance']}),
        ),
      ];

      final vecs = computeDualDecayTasteVectors(
        events: events,
        idfCache: idf,
        corpusSize: 5,
        nowMs: nowMs,
        shortHalfLifeDays: 7.0,
        longHalfLifeDays: 90.0,
      );

      // After 7 days: short-term decays to 0.5; after 90 days: long-term decays to 0.5.
      expect(vecs.shortTerm['mystery'], closeTo(1.0 * 0.5 * 2.0, 1e-6));
      expect(vecs.longTerm['mystery'], closeTo(1.0 * math.exp(-math.ln2 * 7.0 / 90.0) * 2.0, 1e-6));
      expect(vecs.longTerm['romance'], closeTo(1.0 * 0.5 * 1.5, 1e-6));
      expect(vecs.shortTerm['romance'], closeTo(1.0 * math.exp(-math.ln2 * 90.0 / 7.0) * 1.5, 1e-6));

      // Cosine similarity mapped to [0, 1] via (cos + 1) / 2.
      final exactAlign = mappedCosineSimilarity(
        {'mystery': 1.0},
        {'mystery': 2.0},
      );
      final exactOpposite = mappedCosineSimilarity(
        {'mystery': -1.0},
        {'mystery': 2.0},
      );
      final orthogonal = mappedCosineSimilarity(
        {'mystery': 1.0},
        {'romance': 2.0},
      );
      expect(exactAlign, closeTo(1.0, 1e-6));
      expect(exactOpposite, closeTo(0.0, 1e-6));
      expect(orthogonal, closeTo(0.5, 1e-6));
    });

    test('online logistic SGD weight update matches formula and clamps to [-2.0, 3.0]', () {
      final w0 = PersonalizationRulebook.defaults.coldStartDefaults.priorVector;
      final x = [0.8, 0.9, 0.5, 0.7, 1.0, 0.6, 0.8, 0.9, 0.4];
      const lr = 0.04;
      const l2 = 0.005;
      const y = 1.0;

      final z = dotProduct(w0, x);
      final pred = 1.0 / (1.0 + math.exp(-z));
      final updated = applyOnlineLogisticSgdStep(
        weights: w0,
        features: x,
        targetY: y,
        learningRate: lr,
        l2Regularization: l2,
      );

      for (var k = 0; k < 9; k++) {
        final expected = (w0[k] + lr * ((y - pred) * x[k] - l2 * w0[k]))
            .clamp(-2.0, 3.0);
        expect(updated[k], closeTo(expected, 1e-12));
      }

      // Extreme weights clamp strictly to [-2.0, 3.0].
      final clampedHigh = applyOnlineLogisticSgdStep(
        weights: List<double>.filled(9, 2.999),
        features: List<double>.filled(9, 1.0),
        targetY: 1.0,
        learningRate: 1.0,
        l2Regularization: 0.0,
      );
      expect(clampedHigh.every((v) => v <= 3.0 && v >= -2.0), isTrue);
    });

    test('cold-start prior blending interpolates smoothly until whenEventsBelow', () {
      final priors = List<double>.filled(9, 0.2);
      final learned = List<double>.filled(9, 1.4);

      final zero = blendPriorAndLearnedWeights(
        defaultPriors: priors,
        learnedWeights: learned,
        totalEvents: 0,
        whenEventsBelow: 12,
      );
      final mid = blendPriorAndLearnedWeights(
        defaultPriors: priors,
        learnedWeights: learned,
        totalEvents: 6,
        whenEventsBelow: 12,
      );
      final full = blendPriorAndLearnedWeights(
        defaultPriors: priors,
        learnedWeights: learned,
        totalEvents: 20,
        whenEventsBelow: 12,
      );

      expect(zero.first, closeTo(0.2, 1e-12));
      expect(mid.first, closeTo(0.8, 1e-12)); // 0.5 * 0.2 + 0.5 * 1.4
      expect(full.first, closeTo(1.4, 1e-12));
    });

    test('MMR diversity reranking picks highest baseScore first then penalizes redundant tags', () {
      const a = RankedFeedItem(
        titleId: 'a',
        source: 's',
        title: 'A',
        score: 1.0,
        reason: 'r',
        dominantFeature: 'long_term_sim',
      );
      const b = RankedFeedItem(
        titleId: 'b',
        source: 's',
        title: 'B',
        score: 0.95,
        reason: 'r',
        dominantFeature: 'long_term_sim',
      );
      const c = RankedFeedItem(
        titleId: 'c',
        source: 's',
        title: 'C',
        score: 0.85,
        reason: 'r',
        dominantFeature: 'exploration_bonus',
      );

      final picked = mmrRerank(
        candidates: const [
          ScoredMmrCandidate(item: a, baseScore: 1.0, tagVector: {'action': 1.0}),
          ScoredMmrCandidate(item: b, baseScore: 0.95, tagVector: {'action': 1.0}),
          ScoredMmrCandidate(item: c, baseScore: 0.85, tagVector: {'slice': 1.0}),
        ],
        alpha: 0.5,
        limit: 3,
      );
      // With alpha=0.5:
      // 1st = 'a' (score 1.0)
      // 2nd: 'b' -> 0.5*0.95 - 0.5*1.0 = -0.025; 'c' -> 0.5*0.85 - 0.5*0.0 = 0.425 -> 'c' wins!
      expect(picked.map((e) => e.titleId).toList(), ['a', 'c', 'b']);
    });

    test('Isolate.run end-to-end scoring filters library/dismissed/muted and attaches explanations', () async {
      final nowMs = DateTime(2026, 12, 28).millisecondsSinceEpoch;
      final out = await computePersonalizationInIsolate(
        PersonalizationComputeInput(
          rulebook: PersonalizationRulebook.defaults,
          events: [
            InteractionEvent(
              id: 'e1',
              titleId: 'seed',
              eventType: PersonalizationSignals.bingeSession,
              value: 0.95,
              timestampMs: nowMs,
              metadataJson: jsonEncode({'tags': ['mystery']}),
            ),
          ],
          candidates: [
            _cand(
              id: 'in-lib',
              title: 'In Library',
              tags: ['Mystery'],
              coReadVotes: 100,
              fetchedAtMs: nowMs,
            ),
            _cand(
              id: 'dismissed-item',
              title: 'Dismissed',
              tags: ['Mystery'],
              dismissed: true,
              fetchedAtMs: nowMs,
            ),
            _cand(
              id: 'muted-item',
              title: 'Muted Gore',
              tags: ['Mystery', 'Gore'],
              fetchedAtMs: nowMs,
            ),
            _cand(
              id: 'good-edge',
              title: 'Good Edge',
              tags: ['Mystery', 'Sci-Fi', 'Thriller', 'Drama', 'Historical'],
              coReadVotes: 500,
              seedTitle: 'Pluto',
              fetchedAtMs: nowMs,
            ),
          ],
          libraryRecords: const [
            LibraryProfileRecord(
              titleId: 'in-lib',
              title: 'In Library',
              tags: ['Mystery'],
              authors: [],
              statusKey: 'releasing',
              inStack: true,
              positive: true,
            ),
          ],
          mutedTags: const ['gore'],
          tagExposureCounts: const {},
          explorationScale: 1.0,
          nowMs: nowMs,
        ),
      );

      expect(out.shelves, isNotEmpty);
      for (final shelf in out.shelves) {
        final ids = shelf.items.map((e) => e.titleId).toSet();
        expect(ids, contains('good-edge'));
        expect(ids, isNot(contains('in-lib')));
        expect(ids, isNot(contains('dismissed-item')));
        expect(ids, isNot(contains('muted-item')));
        expect(shelf.items.first.reason, isNotEmpty);
      }
      final edgeShelf = out.shelves.firstWhere((s) => s.shelfId == 'because_you_read');
      expect(edgeShelf.shelfTitle, 'Because You Read Pluto');
      expect(edgeShelf.items.first.reason, contains('Pluto'));
    });
  });

  group('Signal capture & Nostr vote reversal', () {
    test('scroll_skip fires on 3+ impressions without tap, binge_session on 3+ chapters, early_drop on 1-2 chapters', () async {
      final engine = OnDevicePersonalizationEngine(
        clock: () => DateTime(2026, 12, 28, 12),
      );
      await engine.load();

      final skipItem = _media(id: 'm-skip', title: 'Skip Me', genres: ['Drama']);
      await engine.recordImpression(skipItem);
      await engine.recordImpression(skipItem);
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.scrollSkip),
        isEmpty,
      );
      await engine.recordImpression(skipItem);
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.scrollSkip),
        hasLength(1),
      );
      // 4th impression must not duplicate scroll_skip.
      await engine.recordImpression(skipItem);
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.scrollSkip),
        hasLength(1),
      );

      // Early drop only fires for 1..2 chapters.
      final dropItem = _media(id: 'm-drop', title: 'Drop Me', genres: ['Horror']);
      await engine.recordEarlyDrop(dropItem, chaptersRead: 0);
      await engine.recordEarlyDrop(dropItem, chaptersRead: 10);
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.earlyDrop),
        isEmpty,
      );
      await engine.recordEarlyDrop(dropItem, chaptersRead: 2);
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.earlyDrop),
        hasLength(1),
      );

      // Binge session triggers on 3rd distinct chapter inside the same session.
      final bingeItem = _media(id: 'm-binge', title: 'Binge Me', genres: ['Mystery']);
      await engine.recordChapterRead(bingeItem, chapterKey: 'ch1', sessionId: 's1');
      await engine.recordChapterRead(bingeItem, chapterKey: 'ch2', sessionId: 's1');
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.bingeSession),
        isEmpty,
      );
      await engine.recordChapterRead(bingeItem, chapterKey: 'ch3', sessionId: 's1');
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.bingeSession),
        hasLength(1),
      );
    });

    test('Nostr upvote/downvote toggle-off and flip cleanly reverse exact prior tag delta', () async {
      final now = DateTime(2026, 12, 28, 12);
      final engine = OnDevicePersonalizationEngine(clock: () => now);
      await engine.load();

      final target = _media(
        id: 'anilist:77',
        title: 'Voted Manga',
        genres: ['Thriller'],
        tags: ['Psychological'],
      );
      await engine.upsertCandidatesFromMedia([target], recompute: false);

      // Upvote adds positive delta.
      await engine.recordNostrVote(target, TitleVote.up);
      final upShort = engine.modelState.shortTermTags['thriller']!;
      expect(upShort, greaterThan(0.0));
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.nostrUpvote),
        hasLength(1),
      );

      // Flipping to downvote reverses prior +delta cleanly and applies -delta.
      await engine.recordNostrVote(target, TitleVote.down);
      await engine.recomputeFeed(useIsolate: false);
      final downShort = engine.modelState.shortTermTags['thriller']!;
      expect(downShort, lessThan(0.0));
      expect(downShort, closeTo(-upShort, 1e-5));
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.nostrUpvote),
        isEmpty,
      );
      expect(
        engine.events.where((e) => e.eventType == PersonalizationSignals.nostrDownvote),
        hasLength(1),
      );

      // Toggling off restores exact zero vector and removes the vote event.
      await engine.recordNostrVote(target, TitleVote.none);
      await engine.recomputeFeed(useIsolate: false);
      expect(engine.modelState.shortTermTags['thriller'] ?? 0.0, closeTo(0.0, 1e-9));
      expect(engine.modelState.longTermTags['thriller'] ?? 0.0, closeTo(0.0, 1e-9));
      expect(engine.events, isEmpty);
    });

    test('resetTasteProfile clears user_model_state and interaction_events cleanly', () async {
      final engine = OnDevicePersonalizationEngine(
        clock: () => DateTime(2026, 12, 28, 12),
      );
      await engine.load();

      final target = _media(id: 'anilist:5', title: 'Fav', genres: ['Sci-Fi']);
      await engine.recordFavoriteOrComplete(target);
      await engine.recordNotInterested(target);
      expect(engine.events, isNotEmpty);

      await engine.resetTasteProfile();
      expect(engine.events, isEmpty);
      expect(engine.modelState.totalEvents, 0);
      expect(engine.modelState.shortTermTags, isEmpty);
      expect(engine.modelState.longTermTags, isEmpty);
      expect(engine.candidates['anilist:5']!.dismissed, isFalse);

      final sp = await SharedPreferences.getInstance();
      expect(sp.getString(AppConstants.persEventsStorageKey), isNull);
    });
  });

  group('CandidateDiscoveryService cooldowns, Jikan fallback & 429 backoff', () {
    test('falls back to Jikan v4 on AniList failure and respects HTTP 429 Retry-After / 60s default', () async {
      var now = DateTime(2026, 12, 28, 12);
      var jikanCalls = 0;
      var aniCalls = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'graphql.anilist.co') {
          aniCalls++;
          return http.Response('too many', 429, headers: {'retry-after': '90'});
        }
        if (request.url.host == 'api.jikan.moe') {
          jikanCalls++;
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'votes': 42,
                  'entry': {
                    'mal_id': 999,
                    'title': 'Jikan Fallback Hit',
                    'images': {
                      'jpg': {'large_image_url': 'https://img.example/999.jpg'},
                    },
                  },
                },
              ],
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response('', 404);
      });

      final discovery = CandidateDiscoveryService(
        httpClient: client,
        extensionSearcher: (tag) async => [
          _cand(
            id: 'ext:1',
            title: 'Ext $tag',
            source: 'extension_search',
            tags: [tag],
            fetchedAtMs: now.millisecondsSinceEpoch,
          ),
        ],
        clock: () => now,
        delay: (_) async {},
      );

      final result = await discovery.refresh(
        rulebook: PersonalizationRulebook.defaults,
        libraryRecords: const [
          LibraryProfileRecord(
            titleId: 'anilist:1',
            title: 'Seed One',
            tags: ['Mystery'],
            authors: [],
            statusKey: 'releasing',
            positive: true,
            idMal: 123,
            rating: 9.0,
          ),
        ],
        events: const [],
        existingCandidates: const {},
        shortTermTags: const {'mystery': 2.0},
        longTermTags: const {'mystery': 0.5},
        lastRefreshMs: const {},
        backoffUntilMs: const {},
      );

      expect(aniCalls, 1);
      expect(jikanCalls, 1);
      expect(result.candidates.any((c) => c.titleId == 'mal:999'), isTrue);
      expect(result.candidates.any((c) => c.titleId == 'ext:1'), isTrue);
      expect(
        result.updatedBackoffUntilMs['anilist_edges'],
        now.millisecondsSinceEpoch + 90000,
      );

      // Default 60s backoff when Retry-After header is absent.
      final defaultBackoff = CandidateDiscoveryService.parseRateLimitBackoff(
        http.Response('', 429),
      );
      expect(defaultBackoff, const Duration(seconds: 60));

      // Immediate re-run inside backoff/cooldown makes zero duplicate requests.
      await discovery.refresh(
        rulebook: PersonalizationRulebook.defaults,
        libraryRecords: const [
          LibraryProfileRecord(
            titleId: 'anilist:1',
            title: 'Seed One',
            tags: ['Mystery'],
            authors: [],
            statusKey: 'releasing',
            positive: true,
            idMal: 123,
            rating: 9.0,
          ),
        ],
        events: const [],
        existingCandidates: const {},
        shortTermTags: const {'mystery': 2.0},
        longTermTags: const {'mystery': 0.5},
        lastRefreshMs: result.updatedLastRefreshMs,
        backoffUntilMs: result.updatedBackoffUntilMs,
      );
      expect(aniCalls, 1);
      expect(jikanCalls, 1);
    });
  });

  group('UI integration widgets', () {
    testWidgets('PersonalizedShelvesSection renders reason label and Not interested dismisses item', (tester) async {
      final library = LibraryRepository();
      await library.load();
      final engine = OnDevicePersonalizationEngine(
        clock: () => DateTime(2026, 12, 28, 12),
      );
      await engine.load();

      await engine.upsertCandidatesFromMedia(
        [
          _media(
            id: 'anilist:301',
            title: 'Sample Pick',
            genres: ['Mystery'],
            status: PublishingStatus.releasing,
          ),
        ],
        recompute: false,
      );
      await engine.recomputeFeed(library: library, useIsolate: false);
      expect(engine.rankedShelves, isNotEmpty);

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: engine,
                builder: (_, _) => PersonalizedShelvesSection(
                  shelves: engine.rankedShelves,
                  library: library,
                  engine: engine,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Sample Pick'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pers_shelf_because_you_read')),
          matching: find.text('Sample Pick'),
        ),
        findsOneWidget,
      );
      final firstReason = engine.rankedShelves.first.items.first.reason;
      expect(find.text(firstReason), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('pers_dismiss_anilist:301')).first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(engine.candidates['anilist:301']!.dismissed, isTrue);
    });

    testWidgets('SettingsScreen exposes exploration slider, muted tags add/remove, and Reset Taste Profile', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final prefs = AppPreferencesRepository();
      final library = LibraryRepository();
      final engine = OnDevicePersonalizationEngine(
        clock: () => DateTime(2026, 12, 28, 12),
      );
      await Future.wait([prefs.load(), library.load(), engine.load()]);
      await engine.recordFavoriteOrComplete(
        _media(id: 'anilist:88', title: 'Liked', genres: ['Fantasy']),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: MangrinTheme.light(),
          home: SettingsScreen(
            prefs: prefs,
            library: library,
            personalizationEngine: engine,
          ),
        ),
      );
      await tester.pump();

      // Filter to Feed category so controls are immediately on-screen.
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Personalization');
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const ValueKey('exploration_slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('muted_tag_input')), findsOneWidget);
      expect(find.byKey(const ValueKey('reset_taste_profile_btn')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('muted_tag_input')), 'Horror');
      await tester.tap(find.byKey(const ValueKey('muted_tag_add_btn')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(engine.mutedTags, contains('horror'));
      expect(find.byKey(const ValueKey('muted_tag_chip_horror')), findsOneWidget);

      // Remove muted tag via chip delete icon.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('muted_tag_chip_horror')),
          matching: find.byType(Icon),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(engine.mutedTags, isNot(contains('horror')));

      // Slide Exploration toward Adventurous.
      await tester.drag(
        find.byKey(const ValueKey('exploration_slider')),
        const Offset(180, 0),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(engine.explorationScale, greaterThan(1.0));

      await tester.tap(find.byKey(const ValueKey('reset_taste_profile_btn')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(engine.events, isEmpty);
    });
  });
}
