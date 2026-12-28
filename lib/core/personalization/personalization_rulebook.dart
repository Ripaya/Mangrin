/// Typed declarative personalization rulebook parsed from Mahomi's
/// `bundle.json` top-level `"personalization"` object.
///
/// Every field falls back cleanly to built-in defaults matching Mahomi's schema
/// so the app never crashes when an older or malformed `bundle.json` is cached.
class PersonalizationRulebook {
  const PersonalizationRulebook({
    this.schemaVersion = 1,
    this.sources = const PersonalizationSourcesConfig(),
    this.decayAndLearning = const DecayAndLearningRule(),
    this.feedShelves = defaultFeedShelves,
    this.coldStartDefaults = const ColdStartDefaultsRule(),
  });

  final int schemaVersion;
  final PersonalizationSourcesConfig sources;
  final DecayAndLearningRule decayAndLearning;
  final List<FeedShelfRule> feedShelves;
  final ColdStartDefaultsRule coldStartDefaults;

  /// Canonical ordered feature names matching the 9-element feature vector `x`.
  static const List<String> featureKeys = [
    'long_term_sim',
    'short_term_sim',
    'co_read_edge',
    'nostr_ratio',
    'creator_match',
    'length_fit',
    'status_fit',
    'freshness',
    'exploration_bonus',
  ];

  static const Map<String, double> defaultPriorMap = {
    'long_term_sim': 0.30,
    'short_term_sim': 0.25,
    'co_read_edge': 0.20,
    'nostr_ratio': 0.10,
    'creator_match': 0.05,
    'length_fit': 0.03,
    'status_fit': 0.02,
    'freshness': 0.03,
    'exploration_bonus': 0.02,
  };

  static const Map<String, double> defaultSignalTargets = {
    'scroll_skip': 0.0,
    'nostr_downvote': 0.0,
    'not_interested_dismiss': 0.0,
    'early_drop': 0.1,
    'detail_tap': 0.35,
    'chapter_read': 0.7,
    'binge_session': 0.95,
    'favorite_or_complete': 1.0,
    'nostr_upvote': 1.0,
  };

  static const List<FeedShelfRule> defaultFeedShelves = [
    FeedShelfRule(
      id: 'because_you_read',
      titleMode: 'dynamic_seed_title',
      candidatePool: ['anilist_edges', 'jikan_mal'],
      rankingMode: 'similarity_plus_edges',
      diversityAlpha: 0.78,
      limit: 15,
    ),
    FeedShelfRule(
      id: 'current_mood',
      titleMode: 'dynamic_top_tag',
      candidatePool: ['extension_search', 'anilist_edges'],
      rankingMode: 'short_term_focus',
      diversityAlpha: 0.72,
      limit: 15,
    ),
    FeedShelfRule(
      id: 'hidden_gems',
      titleMode: 'static_label',
      label: 'Hidden Gems For You',
      candidatePool: ['anilist_edges', 'extension_search'],
      rankingMode: 'high_nostr_and_taste',
      diversityAlpha: 0.70,
      limit: 12,
    ),
    FeedShelfRule(
      id: 'fresh_discovery',
      titleMode: 'static_label',
      label: 'Outside Your Usual',
      candidatePool: ['extension_search', 'anilist_edges'],
      rankingMode: 'exploration_bonus',
      diversityAlpha: 0.58,
      limit: 10,
    ),
  ];

  static const PersonalizationRulebook defaults = PersonalizationRulebook();

  /// Safely extracts and parses `"personalization"` from a raw `bundle.json` map.
  factory PersonalizationRulebook.fromBundleRaw(Map<String, dynamic>? bundleRaw) {
    if (bundleRaw == null) return PersonalizationRulebook.defaults;
    return PersonalizationRulebook.fromJson(bundleRaw['personalization']);
  }

  /// Safely parses a `"personalization"` JSON object with field-level fallbacks.
  factory PersonalizationRulebook.fromJson(dynamic raw) {
    if (raw is! Map) return PersonalizationRulebook.defaults;
    final map = Map<String, dynamic>.from(raw);

    final schemaVersion = _readPositiveInt(map['schema_version'], 1);
    final sources = PersonalizationSourcesConfig.fromJson(map['sources']);
    final decay = DecayAndLearningRule.fromJson(map['decay_and_learning']);

    final rawShelves = map['feed_shelves'];
    final shelves = <FeedShelfRule>[];
    if (rawShelves is List) {
      final seenIds = <String>{};
      for (final entry in rawShelves) {
        final parsed = FeedShelfRule.fromJson(entry);
        if (parsed != null && seenIds.add(parsed.id)) {
          shelves.add(parsed);
        }
      }
    }

    final coldStart = ColdStartDefaultsRule.fromJson(map['cold_start_defaults']);

    return PersonalizationRulebook(
      schemaVersion: schemaVersion,
      sources: sources,
      decayAndLearning: decay,
      feedShelves: shelves.isNotEmpty
          ? List.unmodifiable(shelves)
          : defaultFeedShelves,
      coldStartDefaults: coldStart,
    );
  }

  Map<String, dynamic> toJson() => {
        'schema_version': schemaVersion,
        'sources': sources.toJson(),
        'decay_and_learning': decayAndLearning.toJson(),
        'feed_shelves': [for (final s in feedShelves) s.toJson()],
        'cold_start_defaults': coldStartDefaults.toJson(),
      };
}

class PersonalizationSourcesConfig {
  const PersonalizationSourcesConfig({
    this.anilistEdges = const AniListEdgesSourceRule(),
    this.jikanMal = const JikanMalSourceRule(),
    this.nostrVotes = const NostrVotesSourceRule(),
    this.extensionSearch = const ExtensionSearchSourceRule(),
  });

  final AniListEdgesSourceRule anilistEdges;
  final JikanMalSourceRule jikanMal;
  final NostrVotesSourceRule nostrVotes;
  final ExtensionSearchSourceRule extensionSearch;

  factory PersonalizationSourcesConfig.fromJson(dynamic raw) {
    if (raw is! Map) return const PersonalizationSourcesConfig();
    final map = Map<String, dynamic>.from(raw);
    return PersonalizationSourcesConfig(
      anilistEdges: AniListEdgesSourceRule.fromJson(map['anilist_edges']),
      jikanMal: JikanMalSourceRule.fromJson(map['jikan_mal']),
      nostrVotes: NostrVotesSourceRule.fromJson(map['nostr_votes']),
      extensionSearch: ExtensionSearchSourceRule.fromJson(
        map['extension_search'],
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'anilist_edges': anilistEdges.toJson(),
        'jikan_mal': jikanMal.toJson(),
        'nostr_votes': nostrVotes.toJson(),
        'extension_search': extensionSearch.toJson(),
      };
}

class AniListEdgesSourceRule {
  const AniListEdgesSourceRule({
    this.enabled = true,
    this.endpoint = 'https://graphql.anilist.co',
    this.maxRequestsPerMin = 25,
    this.cooldownHours = 12.0,
    this.fallback = 'jikan_mal',
  });

  final bool enabled;
  final String endpoint;
  final int maxRequestsPerMin;
  final double cooldownHours;
  final String fallback;

  factory AniListEdgesSourceRule.fromJson(dynamic raw) {
    if (raw is! Map) return const AniListEdgesSourceRule();
    final map = Map<String, dynamic>.from(raw);
    return AniListEdgesSourceRule(
      enabled: _readBool(map['enabled'], true),
      endpoint: _readUrl(map['endpoint'], 'https://graphql.anilist.co'),
      maxRequestsPerMin: _readPositiveInt(map['max_requests_per_min'], 25),
      cooldownHours: _readNonNegativeDouble(map['cooldown_hours'], 12.0),
      fallback: _readNonEmptyString(map['fallback'], 'jikan_mal'),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'endpoint': endpoint,
        'max_requests_per_min': maxRequestsPerMin,
        'cooldown_hours': cooldownHours,
        'fallback': fallback,
      };
}

class JikanMalSourceRule {
  const JikanMalSourceRule({
    this.enabled = true,
    this.baseUrl = 'https://api.jikan.moe/v4',
    this.maxRequestsPerMin = 45,
    this.maxRequestsPerSec = 2,
    this.cooldownHours = 24.0,
  });

  final bool enabled;
  final String baseUrl;
  final int maxRequestsPerMin;
  final int maxRequestsPerSec;
  final double cooldownHours;

  factory JikanMalSourceRule.fromJson(dynamic raw) {
    if (raw is! Map) return const JikanMalSourceRule();
    final map = Map<String, dynamic>.from(raw);
    return JikanMalSourceRule(
      enabled: _readBool(map['enabled'], true),
      baseUrl: _readUrl(map['base_url'], 'https://api.jikan.moe/v4'),
      maxRequestsPerMin: _readPositiveInt(map['max_requests_per_min'], 45),
      maxRequestsPerSec: _readPositiveInt(map['max_requests_per_sec'], 2),
      cooldownHours: _readNonNegativeDouble(map['cooldown_hours'], 24.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'base_url': baseUrl,
        'max_requests_per_min': maxRequestsPerMin,
        'max_requests_per_sec': maxRequestsPerSec,
        'cooldown_hours': cooldownHours,
      };
}

class NostrVotesSourceRule {
  const NostrVotesSourceRule({
    this.enabled = true,
    this.relays = const [
      'wss://relay.damus.io',
      'wss://nos.lol',
      'wss://relay.snort.social',
    ],
    this.primaryKind = 31700,
    this.fallbackKind = 17,
    this.lazyFetchOnly = true,
  });

  final bool enabled;
  final List<String> relays;
  final int primaryKind;
  final int fallbackKind;
  final bool lazyFetchOnly;

  factory NostrVotesSourceRule.fromJson(dynamic raw) {
    if (raw is! Map) return const NostrVotesSourceRule();
    final map = Map<String, dynamic>.from(raw);
    final rawRelays = map['relays'];
    final relays = <String>[];
    if (rawRelays is List) {
      for (final item in rawRelays) {
        final s = item?.toString().trim() ?? '';
        if (s.startsWith('wss://') || s.startsWith('ws://')) {
          relays.add(s);
        }
      }
    }
    return NostrVotesSourceRule(
      enabled: _readBool(map['enabled'], true),
      relays: relays.isNotEmpty
          ? List.unmodifiable(relays)
          : const NostrVotesSourceRule().relays,
      primaryKind: _readPositiveInt(map['primary_kind'], 31700),
      fallbackKind: _readPositiveInt(map['fallback_kind'], 17),
      lazyFetchOnly: _readBool(map['lazy_fetch_only'], true),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'relays': relays,
        'primary_kind': primaryKind,
        'fallback_kind': fallbackKind,
        'lazy_fetch_only': lazyFetchOnly,
      };
}

class ExtensionSearchSourceRule {
  const ExtensionSearchSourceRule({
    this.enabled = true,
    this.maxTagsPerQuery = 3,
    this.cooldownHours = 6.0,
  });

  final bool enabled;
  final int maxTagsPerQuery;
  final double cooldownHours;

  factory ExtensionSearchSourceRule.fromJson(dynamic raw) {
    if (raw is! Map) return const ExtensionSearchSourceRule();
    final map = Map<String, dynamic>.from(raw);
    return ExtensionSearchSourceRule(
      enabled: _readBool(map['enabled'], true),
      maxTagsPerQuery: _readPositiveInt(map['max_tags_per_query'], 3).clamp(1, 10),
      cooldownHours: _readNonNegativeDouble(map['cooldown_hours'], 6.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'max_tags_per_query': maxTagsPerQuery,
        'cooldown_hours': cooldownHours,
      };
}

class DecayAndLearningRule {
  const DecayAndLearningRule({
    this.shortTermHalfLifeDays = 7.0,
    this.longTermHalfLifeDays = 90.0,
    this.learningRate = 0.04,
    this.l2Regularization = 0.005,
    this.impressionFatigueStep = 0.15,
    this.maxFatigueImpressions = 4,
    this.signalTargets = PersonalizationRulebook.defaultSignalTargets,
  });

  final double shortTermHalfLifeDays;
  final double longTermHalfLifeDays;
  final double learningRate;
  final double l2Regularization;
  final double impressionFatigueStep;
  final int maxFatigueImpressions;
  final Map<String, double> signalTargets;

  double targetFor(String eventType) =>
      signalTargets[eventType] ??
      PersonalizationRulebook.defaultSignalTargets[eventType] ??
      0.5;

  factory DecayAndLearningRule.fromJson(dynamic raw) {
    if (raw is! Map) return const DecayAndLearningRule();
    final map = Map<String, dynamic>.from(raw);
    final mergedTargets = Map<String, double>.from(
      PersonalizationRulebook.defaultSignalTargets,
    );
    final rawTargets = map['signal_targets'];
    if (rawTargets is Map) {
      for (final entry in rawTargets.entries) {
        final v = _readDouble(entry.value);
        if (v != null && v.isFinite) {
          mergedTargets[entry.key.toString().trim()] = v.clamp(0.0, 1.0);
        }
      }
    }
    return DecayAndLearningRule(
      shortTermHalfLifeDays: _readPositiveDouble(
        map['short_term_half_life_days'],
        7.0,
      ),
      longTermHalfLifeDays: _readPositiveDouble(
        map['long_term_half_life_days'],
        90.0,
      ),
      learningRate: _readPositiveDouble(map['learning_rate'], 0.04)
          .clamp(0.0001, 1.0),
      l2Regularization: _readNonNegativeDouble(
        map['l2_regularization'],
        0.005,
      ).clamp(0.0, 1.0),
      impressionFatigueStep: _readNonNegativeDouble(
        map['impression_fatigue_step'],
        0.15,
      ).clamp(0.0, 2.0),
      maxFatigueImpressions: _readNonNegativeInt(
        map['max_fatigue_impressions'],
        4,
      ).clamp(0, 50),
      signalTargets: Map.unmodifiable(mergedTargets),
    );
  }

  Map<String, dynamic> toJson() => {
        'short_term_half_life_days': shortTermHalfLifeDays,
        'long_term_half_life_days': longTermHalfLifeDays,
        'learning_rate': learningRate,
        'l2_regularization': l2Regularization,
        'impression_fatigue_step': impressionFatigueStep,
        'max_fatigue_impressions': maxFatigueImpressions,
        'signal_targets': signalTargets,
      };
}

class FeedShelfRule {
  const FeedShelfRule({
    required this.id,
    required this.titleMode,
    this.label,
    this.candidatePool = const ['anilist_edges', 'extension_search'],
    this.rankingMode = 'similarity_plus_edges',
    this.diversityAlpha = 0.72,
    this.limit = 12,
  });

  final String id;
  final String titleMode;
  final String? label;
  final List<String> candidatePool;
  final String rankingMode;
  final double diversityAlpha;
  final int limit;

  static FeedShelfRule? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = _readNonEmptyString(map['id'], '');
    if (id.isEmpty) return null;
    final titleMode = _readNonEmptyString(map['title_mode'], 'static_label');
    final labelRaw = map['label']?.toString().trim();
    final label = (labelRaw == null || labelRaw.isEmpty) ? null : labelRaw;
    final rawPool = map['candidate_pool'];
    final pool = <String>[];
    if (rawPool is List) {
      for (final item in rawPool) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) pool.add(s);
      }
    }
    return FeedShelfRule(
      id: id,
      titleMode: titleMode,
      label: label,
      candidatePool: pool.isNotEmpty
          ? List.unmodifiable(pool)
          : const ['anilist_edges', 'extension_search'],
      rankingMode: _readNonEmptyString(
        map['ranking_mode'],
        'similarity_plus_edges',
      ),
      diversityAlpha: (_readDouble(map['diversity_alpha']) ?? 0.72)
          .clamp(0.0, 1.0),
      limit: _readPositiveInt(map['limit'], 12).clamp(1, 50),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title_mode': titleMode,
        if (label != null) 'label': label,
        'candidate_pool': candidatePool,
        'ranking_mode': rankingMode,
        'diversity_alpha': diversityAlpha,
        'limit': limit,
      };
}

class ColdStartDefaultsRule {
  const ColdStartDefaultsRule({
    this.whenEventsBelow = 12,
    this.seedSource = 'anilist_trending',
    this.defaultPriors = PersonalizationRulebook.defaultPriorMap,
  });

  final int whenEventsBelow;
  final String seedSource;
  final Map<String, double> defaultPriors;

  List<double> get priorVector => [
        for (final key in PersonalizationRulebook.featureKeys)
          defaultPriors[key] ??
              PersonalizationRulebook.defaultPriorMap[key] ??
              0.0,
      ];

  factory ColdStartDefaultsRule.fromJson(dynamic raw) {
    if (raw is! Map) return const ColdStartDefaultsRule();
    final map = Map<String, dynamic>.from(raw);
    final mergedPriors = Map<String, double>.from(
      PersonalizationRulebook.defaultPriorMap,
    );
    final rawPriors = map['default_priors'];
    if (rawPriors is Map) {
      for (final entry in rawPriors.entries) {
        final v = _readDouble(entry.value);
        if (v != null && v.isFinite) {
          mergedPriors[entry.key.toString().trim()] = v.clamp(-2.0, 3.0);
        }
      }
    }
    return ColdStartDefaultsRule(
      whenEventsBelow: _readPositiveInt(map['when_events_below'], 12),
      seedSource: _readNonEmptyString(map['seed_source'], 'anilist_trending'),
      defaultPriors: Map.unmodifiable(mergedPriors),
    );
  }

  Map<String, dynamic> toJson() => {
        'when_events_below': whenEventsBelow,
        'seed_source': seedSource,
        'default_priors': defaultPriors,
      };
}

bool _readBool(dynamic v, bool fallback) => v is bool ? v : fallback;

int _readPositiveInt(dynamic v, int fallback) {
  final n = v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));
  return (n != null && n > 0) ? n : fallback;
}

int _readNonNegativeInt(dynamic v, int fallback) {
  final n = v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));
  return (n != null && n >= 0) ? n : fallback;
}

double? _readDouble(dynamic v) {
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : null;
  }
  final parsed = double.tryParse(v?.toString() ?? '');
  return (parsed != null && parsed.isFinite) ? parsed : null;
}

double _readPositiveDouble(dynamic v, double fallback) {
  final d = _readDouble(v);
  return (d != null && d > 0) ? d : fallback;
}

double _readNonNegativeDouble(dynamic v, double fallback) {
  final d = _readDouble(v);
  return (d != null && d >= 0) ? d : fallback;
}

String _readNonEmptyString(dynamic v, String fallback) {
  if (v is! String) return fallback;
  final trimmed = v.trim();
  return trimmed.isEmpty ? fallback : trimmed;
}

String _readUrl(dynamic v, String fallback) {
  final s = _readNonEmptyString(v, fallback);
  final uri = Uri.tryParse(s);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
    return fallback;
  }
  return s.replaceAll(RegExp(r'/+$'), '');
}
