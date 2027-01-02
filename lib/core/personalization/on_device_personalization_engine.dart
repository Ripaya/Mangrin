import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/voting/nostr_vote_service.dart';
import '../../data/services/voting/vote_models.dart';
import 'candidate_discovery_service.dart';
import 'personalization_math.dart';
import 'personalization_rulebook.dart';
import 'personalization_storage.dart';
import 'personalization_store_models.dart';

/// Modular on-device personalization engine coordinating:
/// 1. Mahomi `bundle.json` declarative rulebook parsing with safe fallbacks
/// 2. Persistent storage of the 4 datasets (`interaction_events`,
///    `candidate_pool`, `user_model_state`, `ranked_feed_cache`)
/// 3. Non-blocking behavioral signal capture (incl. `scroll_skip`,
///    `early_drop`, `binge_session`, `not_interested_dismiss`, and exact
///    Nostr vote delta reversal)
/// 4. Background [Isolate.run] TF-IDF + dual-decay cosine + 9-feature online
///    logistic SGD + MMR diversity ranking with explainability
/// 5. Cooldown/rate-limit-respecting candidate discovery.
class OnDevicePersonalizationEngine extends ChangeNotifier {
  OnDevicePersonalizationEngine({
    SharedPreferences? prefs,
    PersonalizationStorage? storage,
    CandidateDiscoveryService? discovery,
    PersonalizationRulebook rulebook = PersonalizationRulebook.defaults,
    DateTime Function()? clock,
  })  : _storage = storage ?? PersonalizationStorage(prefs: prefs),
        _discovery = discovery ??
            CandidateDiscoveryService(
              voteService: NostrVoteService.shared,
              clock: clock,
            ),
        _rulebook = rulebook,
        _clock = clock ?? DateTime.now,
        _modelState = UserModelState.initial(rulebook: rulebook);

  static final OnDevicePersonalizationEngine shared =
      OnDevicePersonalizationEngine();

  final PersonalizationStorage _storage;
  final CandidateDiscoveryService _discovery;
  final DateTime Function() _clock;

  PersonalizationRulebook _rulebook;
  String? _lastAppliedBundleVersion;
  bool _loaded = false;
  Future<void>? _loadFuture;

  List<InteractionEvent> _events = [];
  Map<String, CandidateItem> _candidates = {};
  UserModelState _modelState;
  List<RankedFeedShelf> _rankedShelves = const [];
  Map<String, int> _sourceLastRefreshMs = {};
  Map<String, int> _sourceBackoffUntilMs = {};
  Map<String, ActiveNostrVoteDelta> _activeVoteDeltas = {};
  Set<String> _skipLoggedIds = {};

  // Per-reader-session chapter finish counter for binge_session detection.
  final Map<String, Set<String>> _sessionChapters = {};
  final Set<String> _sessionBingeLogged = {};

  int _eventSeq = 0;
  int _tasteResetEpoch = 0;
  bool _recomputing = false;
  bool _recomputePending = false;
  bool _refreshingCandidates = false;
  LibraryRepository? _lastLibrary;

  PersonalizationRulebook get rulebook => _rulebook;
  List<InteractionEvent> get events => List.unmodifiable(_events);
  Map<String, CandidateItem> get candidates => Map.unmodifiable(_candidates);
  UserModelState get modelState => _modelState;
  List<RankedFeedShelf> get rankedShelves => List.unmodifiable(_rankedShelves);
  List<String> get mutedTags => _modelState.mutedTags;
  double get explorationScale => _modelState.explorationScale;
  int get tasteResetEpoch => _tasteResetEpoch;
  bool get isLoaded => _loaded;
  bool get isRefreshing => _refreshingCandidates;

  /// Loads all four datasets from local persistence. Performs zero network I/O.
  Future<void> load({MahomiBundle? bundle}) {
    if (bundle != null) {
      applyBundle(bundle, recompute: false);
    }
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      final data = await _storage.loadAll(rulebook: _rulebook);
      _events = List<InteractionEvent>.from(data.events);
      _candidates = Map<String, CandidateItem>.from(data.candidates);
      _modelState = data.modelState;
      _rankedShelves = List<RankedFeedShelf>.from(data.rankedShelves);
      _sourceLastRefreshMs = Map<String, int>.from(data.sourceLastRefreshMs);
      _sourceBackoffUntilMs = Map<String, int>.from(data.sourceBackoffUntilMs);
      _activeVoteDeltas = Map<String, ActiveNostrVoteDelta>.from(
        data.activeVoteDeltas,
      );
      _skipLoggedIds = Set<String>.from(data.skipLoggedIds);
    } catch (_) {
      // Never block startup on corrupt personalization state.
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  /// Updates the active rulebook from a loaded/refreshed [MahomiBundle] without
  /// modifying Mahomi files. Falls back safely on older bundles.
  void applyBundle(MahomiBundle? bundle, {bool recompute = true}) {
    final versionKey = bundle?.bundleVersion ?? 'default';
    if (versionKey == _lastAppliedBundleVersion && _loaded) return;
    _lastAppliedBundleVersion = versionKey;
    _rulebook = PersonalizationRulebook.fromBundleRaw(bundle?.raw);
    if (recompute && _loaded && _candidates.isNotEmpty) {
      unawaited(recomputeFeed(library: _lastLibrary));
    }
  }

  /// Explicitly applies a raw JSON `"personalization"` object (useful for tests).
  void applyRulebook(PersonalizationRulebook rulebook) {
    _rulebook = rulebook;
    _lastAppliedBundleVersion = 'custom';
    notifyListeners();
  }

  /// Converts a [LibraryRepository]'s entries into isolate-sendable summaries.
  static List<LibraryProfileRecord> summarizeLibrary(LibraryRepository? library) {
    if (library == null) return const [];
    return [
      for (final entry in library.allRecords)
        LibraryProfileRecord(
          titleId: entry.id,
          title: entry.media.title,
          tags: [...entry.media.genres, ...entry.media.tags],
          authors: [for (final s in entry.media.staff) s.name],
          statusKey: entry.media.publishingStatus.name,
          chapterCount: entry.media.totalChapters,
          positive: entry.inStack
              ? (entry.status != ReadingStatus.dropped &&
                  (entry.rating == null || entry.rating! >= 6.0))
              : (entry.chaptersRead > 0 &&
                  entry.status != ReadingStatus.dropped),
          inStack: entry.inStack,
          idMal: entry.media.idMal,
          rating: entry.rating,
          updatedAtMs: entry.updatedAt.millisecondsSinceEpoch,
        ),
    ];
  }

  /// Seeds or merges local [MediaItem]s (e.g., Home feeds already fetched by
  /// `MetadataRepository`) into `candidate_pool` without network calls.
  Future<void> upsertCandidatesFromMedia(
    List<MediaItem> items, {
    String source = 'anilist_edges',
    LibraryRepository? library,
    bool recompute = true,
  }) async {
    if (items.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    var changed = false;
    for (final media in items) {
      if (media.id.isEmpty || media.title.trim().isEmpty) continue;
      final incoming = CandidateItem.fromMediaItem(
        media,
        source: source,
        fetchedAtMs: nowMs,
      );
      final existing = _candidates[incoming.titleId];
      if (existing == null) {
        _candidates[incoming.titleId] = incoming;
        changed = true;
      } else {
        final merged = existing.mergeRemote(incoming);
        _candidates[incoming.titleId] = merged;
        changed = true;
      }
    }
    if (!changed) return;
    if (library != null) _lastLibrary = library;
    await _storage.saveCandidates(_candidates);
    if (recompute) {
      await recomputeFeed(library: library ?? _lastLibrary);
    } else {
      notifyListeners();
    }
  }

  String _nextEventId(int nowMs) => '${nowMs}_${++_eventSeq}';

  List<String> _normalizedTagsFor(MediaItem media) {
    final seen = <String>{};
    for (final raw in [...media.genres, ...media.tags]) {
      final norm = normalizePersonalizationTag(raw);
      if (norm.isNotEmpty) seen.add(norm);
    }
    return seen.toList(growable: false);
  }

  CandidateItem _ensureCandidate(MediaItem media, int nowMs) {
    final existing = _candidates[media.id];
    if (existing != null) return existing;
    final created = CandidateItem.fromMediaItem(
      media,
      source: 'anilist_edges',
      fetchedAtMs: nowMs,
    );
    _candidates[media.id] = created;
    return created;
  }

  /// Applies an incremental dual-decay tag delta + online logistic SGD step
  /// immediately so in-memory state stays live before the next isolate rebuild.
  ({Map<String, double> shortApplied, Map<String, double> longApplied})
      _applyIncrementalEvent({
    required CandidateItem candidate,
    required String eventType,
    required double targetY,
    required int nowMs,
    required bool updateSgd,
  }) {
    final tags = candidate.normalizedTags;
    final idfCache = _modelState.idfCache;
    final corpusSize = math.max(1, _candidates.length);
    final shortTags = Map<String, double>.from(_modelState.shortTermTags);
    final longTags = Map<String, double>.from(_modelState.longTermTags);
    final shortApplied = <String, double>{};
    final longApplied = <String, double>{};

    final delta = PersonalizationSignals.tagDeltaFor(eventType);
    if (delta != 0.0 && tags.isNotEmpty) {
      // Decay at event age 0ms is 1.0.
      for (final t in tags) {
        final idf = idfLookup(t, idfCache, corpusSize);
        final step = delta * 1.0 * idf;
        shortTags[t] = (shortTags[t] ?? 0.0) + step;
        longTags[t] = (longTags[t] ?? 0.0) + step;
        shortApplied[t] = step;
        longApplied[t] = step;
      }
    }

    var nextWeights = _modelState.weights;
    if (updateSgd) {
      final itemVec = buildCandidateTagVector(tags, idfCache, corpusSize);
      final x = buildFeatureVector(
        candidate: candidate,
        itemTagVector: itemVec,
        shortTermTags: _modelState.shortTermTags,
        longTermTags: _modelState.longTermTags,
        positiveAuthors: const {},
        userMedianChapters: null,
        ongoingRatio: 0.5,
        completedRatio: 0.5,
        hasStatusHistory: false,
        tagExposureCounts: _modelState.tagExposureCounts,
        explorationScale: _modelState.explorationScale,
        nowMs: nowMs,
      );
      nextWeights = applyOnlineLogisticSgdStep(
        weights: nextWeights,
        features: x,
        targetY: targetY,
        learningRate: _rulebook.decayAndLearning.learningRate,
        l2Regularization: _rulebook.decayAndLearning.l2Regularization,
      );
    }

    _modelState = _modelState.copyWith(
      weightsJson: jsonEncode(nextWeights),
      shortTermTagsJson: jsonEncode(shortTags),
      longTermTagsJson: jsonEncode(longTags),
      totalEvents: _events.length,
      updatedAtMs: nowMs,
    );
    return (shortApplied: shortApplied, longApplied: longApplied);
  }

  Future<void> _logEventInternal({
    required MediaItem media,
    required String eventType,
    bool enabled = true,
    bool incognito = false,
    Map<String, dynamic>? extraMeta,
    bool markDismissed = false,
    LibraryRepository? library,
    bool scheduleRecompute = true,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    final candidate = _ensureCandidate(media, nowMs);
    if (markDismissed) {
      _candidates[media.id] = candidate.copyWith(
        dismissed: true,
        lastShownAtMs: nowMs,
      );
    }
    final targetY = _rulebook.decayAndLearning.targetFor(eventType);
    final tags = _normalizedTagsFor(media);
    final event = InteractionEvent(
      id: _nextEventId(nowMs),
      titleId: media.id,
      eventType: eventType,
      value: targetY,
      timestampMs: nowMs,
      metadataJson: jsonEncode({
        'tags': tags,
        ...?extraMeta,
      }),
    );
    _events.add(event);
    _applyIncrementalEvent(
      candidate: _candidates[media.id]!,
      eventType: eventType,
      targetY: targetY,
      nowMs: nowMs,
      updateSgd: true,
    );
    if (library != null) _lastLibrary = library;
    notifyListeners();
    unawaited(_storage.saveEvents(_events));
    unawaited(_storage.saveCandidates(_candidates));
    unawaited(_storage.saveModelState(_modelState));
    if (scheduleRecompute) {
      unawaited(recomputeFeed(library: _lastLibrary));
    }
  }

  /// Tracks a feed impression for [media]. After 3+ impressions without a tap,
  /// logs `scroll_skip` (`y=0.0, tag_delta=-0.15`) once for that title.
  Future<void> recordImpression(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    final nowMs = _clock().millisecondsSinceEpoch;
    final cand = _ensureCandidate(media, nowMs);
    final nextCount = cand.impressionCount + 1;
    _candidates[media.id] = cand.copyWith(
      impressionCount: nextCount,
      lastShownAtMs: nowMs,
    );

    final exposures = Map<String, int>.from(_modelState.tagExposureCounts);
    for (final t in cand.normalizedTags) {
      exposures[t] = (exposures[t] ?? 0) + 1;
    }
    _modelState = _modelState.copyWith(
      tagExposureCountsJson: jsonEncode(exposures),
      updatedAtMs: nowMs,
    );

    if (nextCount >= 3 && !_skipLoggedIds.contains(media.id)) {
      _skipLoggedIds.add(media.id);
      await _logEventInternal(
        media: media,
        eventType: PersonalizationSignals.scrollSkip,
        enabled: enabled,
        incognito: incognito,
        extraMeta: {'impression_count': nextCount},
        library: library,
      );
      unawaited(_persistMeta());
    } else {
      unawaited(_storage.saveCandidates(_candidates));
      unawaited(_storage.saveModelState(_modelState));
    }
  }

  /// Logs opening a title's details (`detail_tap`: `y=0.35, tag_delta=+0.2`).
  Future<void> recordDetailTap(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();
    // Tapping clears pending skip eligibility so tapped titles aren't penalized.
    _skipLoggedIds.remove(media.id);
    final existing = _candidates[media.id];
    if (existing != null && existing.impressionCount > 0) {
      _candidates[media.id] = existing.copyWith(
        impressionCount: 0,
        lastShownAtMs: _clock().millisecondsSinceEpoch,
      );
    }
    await _logEventInternal(
      media: media,
      eventType: PersonalizationSignals.detailTap,
      enabled: enabled,
      incognito: incognito,
      library: library,
    );
    unawaited(_persistMeta());
  }

  /// Logs finishing a chapter (`chapter_read`: `y=0.7, tag_delta=+0.4`).
  /// When 3+ distinct chapters of the same title are finished inside one
  /// [sessionId], also logs `binge_session` (`y=0.95, tag_delta=+0.8`).
  Future<void> recordChapterRead(
    MediaItem media, {
    String? chapterKey,
    String sessionId = 'default',
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    await _logEventInternal(
      media: media,
      eventType: PersonalizationSignals.chapterRead,
      enabled: enabled,
      incognito: incognito,
      extraMeta: {
        if (chapterKey != null && chapterKey.isNotEmpty) 'chapter': chapterKey,
        'session': sessionId,
      },
      library: library,
    );

    final bucketKey = '$sessionId::${media.id}';
    final seen = _sessionChapters.putIfAbsent(bucketKey, () => <String>{});
    final token = (chapterKey != null && chapterKey.isNotEmpty)
        ? chapterKey
        : 'ch_${seen.length + 1}';
    seen.add(token);
    if (seen.length >= 3 && _sessionBingeLogged.add(bucketKey)) {
      await _logEventInternal(
        media: media,
        eventType: PersonalizationSignals.bingeSession,
        enabled: enabled,
        incognito: incognito,
        extraMeta: {'session_chapters': seen.length, 'session': sessionId},
        library: library,
      );
    }
  }

  /// Logs dropping/stopping a title after 1 to 2 chapters
  /// (`early_drop`: `y=0.1, tag_delta=-0.4`).
  Future<void> recordEarlyDrop(
    MediaItem media, {
    required double chaptersRead,
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    if (chaptersRead < 1.0 || chaptersRead > 2.0) return;
    await _logEventInternal(
      media: media,
      eventType: PersonalizationSignals.earlyDrop,
      enabled: enabled,
      incognito: incognito,
      extraMeta: {'chapters_read': chaptersRead},
      library: library,
    );
  }

  /// Logs completing or strongly favoriting a title
  /// (`favorite_or_complete`: `y=1.0, tag_delta=+1.0`).
  Future<void> recordFavoriteOrComplete(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    await _logEventInternal(
      media: media,
      eventType: PersonalizationSignals.favoriteOrComplete,
      enabled: enabled,
      incognito: incognito,
      library: library,
    );
  }

  /// Logs "Not interested" (`not_interested_dismiss`: `y=0.0, tag_delta=-0.8`)
  /// and marks `dismissed = true` in `candidate_pool`.
  Future<void> recordNotInterested(
    MediaItem media, {
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    await _logEventInternal(
      media: media,
      eventType: PersonalizationSignals.notInterestedDismiss,
      enabled: enabled,
      incognito: incognito,
      markDismissed: true,
      library: library,
    );
  }

  /// Applies a Nostr upvote/downvote or unvote, cleanly reversing the exact
  /// previous tag delta (and removing the previous vote event) before applying
  /// the new vote so toggling off or flipping never drifts.
  Future<void> recordNostrVote(
    MediaItem media,
    TitleVote vote, {
    bool enabled = true,
    bool incognito = false,
    LibraryRepository? library,
  }) async {
    if (!enabled || incognito || media.id.isEmpty) return;
    if (!_loaded) await load();

    final prev = _activeVoteDeltas[media.id];
    if (prev != null && prev.direction == vote.direction) {
      // Idempotent duplicate vote.
      return;
    }

    // 1. Cleanly reverse previous vote delta and drop previous active vote event.
    if (prev != null) {
      final shortTags = Map<String, double>.from(_modelState.shortTermTags);
      final longTags = Map<String, double>.from(_modelState.longTermTags);
      for (final e in prev.shortDeltas.entries) {
        final next = (shortTags[e.key] ?? 0.0) - e.value;
        if (next.abs() < 1e-12) {
          shortTags.remove(e.key);
        } else {
          shortTags[e.key] = next;
        }
      }
      for (final e in prev.longDeltas.entries) {
        final next = (longTags[e.key] ?? 0.0) - e.value;
        if (next.abs() < 1e-12) {
          longTags.remove(e.key);
        } else {
          longTags[e.key] = next;
        }
      }
      _events.removeWhere((e) => e.id == prev.eventId);
      _activeVoteDeltas.remove(media.id);
      _modelState = _modelState.copyWith(
        shortTermTagsJson: jsonEncode(shortTags),
        longTermTagsJson: jsonEncode(longTags),
        totalEvents: _events.length,
        updatedAtMs: _clock().millisecondsSinceEpoch,
      );
    }

    // 2. Apply new vote if not unvoting.
    if (vote != TitleVote.none) {
      final nowMs = _clock().millisecondsSinceEpoch;
      final candidate = _ensureCandidate(media, nowMs);
      final eventType = vote == TitleVote.up
          ? PersonalizationSignals.nostrUpvote
          : PersonalizationSignals.nostrDownvote;
      final targetY = _rulebook.decayAndLearning.targetFor(eventType);
      final tags = _normalizedTagsFor(media);
      final eventId = _nextEventId(nowMs);
      _events.add(
        InteractionEvent(
          id: eventId,
          titleId: media.id,
          eventType: eventType,
          value: targetY,
          timestampMs: nowMs,
          metadataJson: jsonEncode({'tags': tags}),
        ),
      );
      final applied = _applyIncrementalEvent(
        candidate: candidate,
        eventType: eventType,
        targetY: targetY,
        nowMs: nowMs,
        updateSgd: true,
      );
      _activeVoteDeltas[media.id] = ActiveNostrVoteDelta(
        eventId: eventId,
        direction: vote.direction,
        shortDeltas: applied.shortApplied,
        longDeltas: applied.longApplied,
        tags: tags,
        timestampMs: nowMs,
      );
    }

    if (library != null) _lastLibrary = library;
    notifyListeners();
    await Future.wait([
      _storage.saveEvents(_events),
      _storage.saveModelState(_modelState),
      _persistMeta(),
    ]);
    unawaited(recomputeFeed(library: _lastLibrary));
  }

  /// Controls `exploration_scale` in `[0.2, 2.0]` (Safe to Adventurous).
  Future<void> setExplorationScale(
    double value, {
    LibraryRepository? library,
  }) async {
    if (!_loaded) await load();
    final clamped = value.clamp(0.2, 2.0);
    if ((_modelState.explorationScale - clamped).abs() < 1e-6) return;
    _modelState = _modelState.copyWith(
      explorationScale: clamped,
      updatedAtMs: _clock().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _storage.saveModelState(_modelState);
    await recomputeFeed(library: library ?? _lastLibrary);
  }

  Future<void> addMutedTag(String rawTag, {LibraryRepository? library}) async {
    if (!_loaded) await load();
    final tag = normalizePersonalizationTag(rawTag);
    if (tag.isEmpty) return;
    final current = _modelState.mutedTags;
    if (current.contains(tag)) return;
    final next = [...current, tag]..sort();
    _modelState = _modelState.copyWith(
      mutedTagsJson: jsonEncode(next),
      updatedAtMs: _clock().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _storage.saveModelState(_modelState);
    await recomputeFeed(library: library ?? _lastLibrary);
  }

  Future<void> removeMutedTag(String rawTag, {LibraryRepository? library}) async {
    if (!_loaded) await load();
    final tag = normalizePersonalizationTag(rawTag);
    final next = _modelState.mutedTags.where((t) => t != tag).toList();
    if (next.length == _modelState.mutedTags.length) return;
    _modelState = _modelState.copyWith(
      mutedTagsJson: jsonEncode(next),
      updatedAtMs: _clock().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _storage.saveModelState(_modelState);
    await recomputeFeed(library: library ?? _lastLibrary);
  }

  /// Clears `user_model_state` and `interaction_events` cleanly, resets
  /// active vote deltas and session binge counters, and recomputes cold-start
  /// shelves from any cached candidates.
  Future<void> resetTasteProfile({LibraryRepository? library}) async {
    if (!_loaded) await load();
    _events.clear();
    _activeVoteDeltas.clear();
    _skipLoggedIds.clear();
    _sessionChapters.clear();
    _sessionBingeLogged.clear();
    _modelState = UserModelState.initial(
      rulebook: _rulebook,
      updatedAtMs: _clock().millisecondsSinceEpoch,
    );
    _tasteResetEpoch++;
    _rankedShelves = const [];
    // Clear impression counts so fresh cold-start shelves aren't fatigued.
    _candidates = {
      for (final e in _candidates.entries)
        e.key: e.value.copyWith(impressionCount: 0, dismissed: false),
    };
    await _storage.clearModelAndEvents();
    await _persistMeta();
    await _storage.saveCandidates(_candidates);
    notifyListeners();
    if (_candidates.isNotEmpty) {
      await recomputeFeed(library: library ?? _lastLibrary);
    }
  }

  /// Recomputes all shelves from current datasets inside [Isolate.run]
  /// (coalescing concurrent calls so rapid UI events never spawn duplicate work).
  Future<void> recomputeFeed({
    LibraryRepository? library,
    bool useIsolate = true,
  }) async {
    if (!_loaded) await load();
    if (library != null) _lastLibrary = library;
    if (_recomputing) {
      _recomputePending = true;
      return;
    }
    _recomputing = true;
    try {
      final input = PersonalizationComputeInput(
        rulebook: _rulebook,
        events: List<InteractionEvent>.from(_events),
        candidates: _candidates.values.toList(growable: false),
        libraryRecords: summarizeLibrary(_lastLibrary),
        mutedTags: _modelState.mutedTags,
        tagExposureCounts: _modelState.tagExposureCounts,
        explorationScale: _modelState.explorationScale,
        nowMs: _clock().millisecondsSinceEpoch,
      );
      final output = useIsolate
          ? await computePersonalizationInIsolate(input)
          : computePersonalizationSnapshot(input);
      _modelState = output.modelState;
      _rankedShelves = output.shelves;
      await Future.wait([
        _storage.saveModelState(_modelState),
        _storage.saveRankedShelves(_rankedShelves),
      ]);
      notifyListeners();
    } catch (_) {
      // Keep previous cached shelves intact if isolate computation fails.
    } finally {
      _recomputing = false;
      if (_recomputePending) {
        _recomputePending = false;
        unawaited(recomputeFeed(library: _lastLibrary, useIsolate: useIsolate));
      }
    }
  }

  /// Runs cooldown-aware background candidate discovery and recomputes ranked
  /// shelves in an isolate.
  Future<CandidateDiscoveryResult?> refreshCandidatesAndRank({
    required LibraryRepository library,
    bool forceRefresh = false,
  }) async {
    if (!_loaded) await load();
    if (_refreshingCandidates) return null;
    _refreshingCandidates = true;
    _lastLibrary = library;
    try {
      final result = await _discovery.refresh(
        rulebook: _rulebook,
        libraryRecords: summarizeLibrary(library),
        events: _events,
        existingCandidates: _candidates,
        shortTermTags: _modelState.shortTermTags,
        longTermTags: _modelState.longTermTags,
        lastRefreshMs: _sourceLastRefreshMs,
        backoffUntilMs: _sourceBackoffUntilMs,
        forceRefresh: forceRefresh,
      );

      _sourceLastRefreshMs = result.updatedLastRefreshMs;
      _sourceBackoffUntilMs = result.updatedBackoffUntilMs;

      for (final incoming in result.candidates) {
        final existing = _candidates[incoming.titleId];
        _candidates[incoming.titleId] = existing == null
            ? incoming
            : existing.mergeRemote(incoming);
      }
      for (final entry in result.updatedVotes.entries) {
        final existing = _candidates[entry.key];
        if (existing != null) {
          _candidates[entry.key] = existing.copyWith(
            nostrUpvotes: entry.value.upvotes,
            nostrDownvotes: entry.value.downvotes,
          );
        }
      }

      await Future.wait([
        _storage.saveCandidates(_candidates),
        _persistMeta(),
      ]);
      if (_candidates.isNotEmpty) {
        await recomputeFeed(library: library);
      }
      return result;
    } catch (_) {
      return null;
    } finally {
      _refreshingCandidates = false;
    }
  }

  Future<void> _persistMeta() => _storage.saveMeta(
        sourceLastRefreshMs: _sourceLastRefreshMs,
        sourceBackoffUntilMs: _sourceBackoffUntilMs,
        activeVoteDeltas: _activeVoteDeltas,
        skipLoggedIds: _skipLoggedIds,
      );
}
