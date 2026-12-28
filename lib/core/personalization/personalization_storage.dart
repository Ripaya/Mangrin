import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import 'personalization_rulebook.dart';
import 'personalization_store_models.dart';

/// Persisted snapshot of all four on-device personalization datasets plus
/// lightweight discovery cooldown/backoff and active Nostr vote metadata.
class PersonalizationPersistedData {
  const PersonalizationPersistedData({
    required this.events,
    required this.candidates,
    required this.modelState,
    required this.rankedShelves,
    this.sourceLastRefreshMs = const {},
    this.sourceBackoffUntilMs = const {},
    this.activeVoteDeltas = const {},
    this.skipLoggedIds = const {},
  });

  final List<InteractionEvent> events;
  final Map<String, CandidateItem> candidates;
  final UserModelState modelState;
  final List<RankedFeedShelf> rankedShelves;
  final Map<String, int> sourceLastRefreshMs;
  final Map<String, int> sourceBackoffUntilMs;
  final Map<String, ActiveNostrVoteDelta> activeVoteDeltas;
  final Set<String> skipLoggedIds;
}

/// Persists the four on-device personalization datasets in [SharedPreferences]
/// (Mangrin's existing local persistence layer, JSON serialized offline-first).
class PersonalizationStorage {
  PersonalizationStorage({this._prefs});

  SharedPreferences? _prefs;

  static const int maxInteractionEvents = 2000;
  static const int maxActiveCandidates = 400;
  static const int maxDismissedCandidates = 500;

  Future<SharedPreferences> _ensurePrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<PersonalizationPersistedData> loadAll({
    PersonalizationRulebook rulebook = PersonalizationRulebook.defaults,
  }) async {
    final prefs = await _ensurePrefs();
    final events = _loadEvents(prefs);
    final candidates = _loadCandidates(prefs);
    final modelState = _loadModelState(prefs, rulebook);
    final shelves = _loadRankedShelves(prefs);
    final meta = _loadMeta(prefs);

    return PersonalizationPersistedData(
      events: events,
      candidates: candidates,
      modelState: modelState,
      rankedShelves: shelves,
      sourceLastRefreshMs: meta.lastRefreshMs,
      sourceBackoffUntilMs: meta.backoffUntilMs,
      activeVoteDeltas: meta.activeVoteDeltas,
      skipLoggedIds: meta.skipLoggedIds,
    );
  }

  List<InteractionEvent> _loadEvents(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(AppConstants.persEventsStorageKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .map(InteractionEvent.fromJson)
          .whereType<InteractionEvent>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  Map<String, CandidateItem> _loadCandidates(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(AppConstants.persCandidatesStorageKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! List) return {};
      final out = <String, CandidateItem>{};
      for (final item in decoded) {
        final c = CandidateItem.fromJson(item);
        if (c != null) out[c.titleId] = c;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  UserModelState _loadModelState(
    SharedPreferences prefs,
    PersonalizationRulebook rulebook,
  ) {
    try {
      final raw = prefs.getString(AppConstants.persModelStateStorageKey);
      if (raw == null || raw.isEmpty) {
        return UserModelState.initial(rulebook: rulebook);
      }
      return UserModelState.fromJson(jsonDecode(raw), rulebook: rulebook);
    } catch (_) {
      return UserModelState.initial(rulebook: rulebook);
    }
  }

  List<RankedFeedShelf> _loadRankedShelves(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(AppConstants.persRankedCacheStorageKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .map(RankedFeedShelf.fromJson)
          .whereType<RankedFeedShelf>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  ({
    Map<String, int> lastRefreshMs,
    Map<String, int> backoffUntilMs,
    Map<String, ActiveNostrVoteDelta> activeVoteDeltas,
    Set<String> skipLoggedIds,
  }) _loadMeta(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(AppConstants.persMetaStorageKey);
      if (raw == null || raw.isEmpty) {
        return (
          lastRefreshMs: <String, int>{},
          backoffUntilMs: <String, int>{},
          activeVoteDeltas: <String, ActiveNostrVoteDelta>{},
          skipLoggedIds: <String>{},
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return (
          lastRefreshMs: <String, int>{},
          backoffUntilMs: <String, int>{},
          activeVoteDeltas: <String, ActiveNostrVoteDelta>{},
          skipLoggedIds: <String>{},
        );
      }
      final lastRefresh = <String, int>{};
      if (decoded['last_refresh_ms'] is Map) {
        for (final e in (decoded['last_refresh_ms'] as Map).entries) {
          final v = (e.value as num?)?.toInt();
          if (v != null) lastRefresh[e.key.toString()] = v;
        }
      }
      final backoff = <String, int>{};
      if (decoded['backoff_until_ms'] is Map) {
        for (final e in (decoded['backoff_until_ms'] as Map).entries) {
          final v = (e.value as num?)?.toInt();
          if (v != null) backoff[e.key.toString()] = v;
        }
      }
      final votes = <String, ActiveNostrVoteDelta>{};
      if (decoded['active_vote_deltas'] is Map) {
        for (final e in (decoded['active_vote_deltas'] as Map).entries) {
          final rec = ActiveNostrVoteDelta.fromJson(e.value);
          if (rec != null) votes[e.key.toString()] = rec;
        }
      }
      final skipped = <String>{
        if (decoded['skip_logged_ids'] is List)
          for (final id in decoded['skip_logged_ids'] as List)
            if (id.toString().trim().isNotEmpty) id.toString().trim(),
      };
      return (
        lastRefreshMs: lastRefresh,
        backoffUntilMs: backoff,
        activeVoteDeltas: votes,
        skipLoggedIds: skipped,
      );
    } catch (_) {
      return (
        lastRefreshMs: <String, int>{},
        backoffUntilMs: <String, int>{},
        activeVoteDeltas: <String, ActiveNostrVoteDelta>{},
        skipLoggedIds: <String>{},
      );
    }
  }

  Future<void> saveEvents(List<InteractionEvent> events) async {
    try {
      final prefs = await _ensurePrefs();
      final pruned = events.length <= maxInteractionEvents
          ? events
          : events.sublist(events.length - maxInteractionEvents);
      await prefs.setString(
        AppConstants.persEventsStorageKey,
        jsonEncode([for (final e in pruned) e.toJson()]),
      );
    } catch (_) {}
  }

  Future<void> saveCandidates(Map<String, CandidateItem> candidates) async {
    try {
      final prefs = await _ensurePrefs();
      final active = candidates.values.where((c) => !c.dismissed).toList()
        ..sort((a, b) => b.fetchedAtMs.compareTo(a.fetchedAtMs));
      final dismissed = candidates.values.where((c) => c.dismissed).toList()
        ..sort(
          (a, b) => (b.lastShownAtMs ?? b.fetchedAtMs)
              .compareTo(a.lastShownAtMs ?? a.fetchedAtMs),
        );
      final kept = [
        ...active.take(maxActiveCandidates),
        ...dismissed.take(maxDismissedCandidates),
      ];
      await prefs.setString(
        AppConstants.persCandidatesStorageKey,
        jsonEncode([for (final c in kept) c.toJson()]),
      );
    } catch (_) {}
  }

  Future<void> saveModelState(UserModelState state) async {
    try {
      final prefs = await _ensurePrefs();
      await prefs.setString(
        AppConstants.persModelStateStorageKey,
        jsonEncode(state.toJson()),
      );
    } catch (_) {}
  }

  Future<void> saveRankedShelves(List<RankedFeedShelf> shelves) async {
    try {
      final prefs = await _ensurePrefs();
      await prefs.setString(
        AppConstants.persRankedCacheStorageKey,
        jsonEncode([for (final s in shelves) s.toJson()]),
      );
    } catch (_) {}
  }

  Future<void> saveMeta({
    required Map<String, int> sourceLastRefreshMs,
    required Map<String, int> sourceBackoffUntilMs,
    required Map<String, ActiveNostrVoteDelta> activeVoteDeltas,
    required Set<String> skipLoggedIds,
  }) async {
    try {
      final prefs = await _ensurePrefs();
      await prefs.setString(
        AppConstants.persMetaStorageKey,
        jsonEncode({
          'last_refresh_ms': sourceLastRefreshMs,
          'backoff_until_ms': sourceBackoffUntilMs,
          'active_vote_deltas': {
            for (final e in activeVoteDeltas.entries) e.key: e.value.toJson(),
          },
          'skip_logged_ids': skipLoggedIds.take(500).toList(),
        }),
      );
    } catch (_) {}
  }

  /// Clears `user_model_state` and `interaction_events` cleanly (plus active
  /// vote delta tracking and ranked cache) for "Reset Taste Profile".
  Future<void> clearModelAndEvents() async {
    try {
      final prefs = await _ensurePrefs();
      await Future.wait([
        prefs.remove(AppConstants.persEventsStorageKey),
        prefs.remove(AppConstants.persModelStateStorageKey),
        prefs.remove(AppConstants.persRankedCacheStorageKey),
      ]);
    } catch (_) {}
  }

  /// Clears all four personalization datasets and metadata completely.
  Future<void> clearAll() async {
    try {
      final prefs = await _ensurePrefs();
      await Future.wait([
        prefs.remove(AppConstants.persEventsStorageKey),
        prefs.remove(AppConstants.persCandidatesStorageKey),
        prefs.remove(AppConstants.persModelStateStorageKey),
        prefs.remove(AppConstants.persRankedCacheStorageKey),
        prefs.remove(AppConstants.persMetaStorageKey),
      ]);
    } catch (_) {}
  }
}
