import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'personalization_rulebook.dart';
import 'personalization_store_models.dart';

/// Pure, isolate-sendable input payload for full background recomputation.
class PersonalizationComputeInput {
  const PersonalizationComputeInput({
    required this.rulebook,
    required this.events,
    required this.candidates,
    required this.libraryRecords,
    required this.mutedTags,
    required this.tagExposureCounts,
    required this.explorationScale,
    required this.nowMs,
    this.initialWeights,
    this.useStoredWeights = false,
    this.storedShortTermTags = const {},
    this.storedLongTermTags = const {},
  });

  final PersonalizationRulebook rulebook;
  final List<InteractionEvent> events;
  final List<CandidateItem> candidates;
  final List<LibraryProfileRecord> libraryRecords;
  final List<String> mutedTags;
  final Map<String, int> tagExposureCounts;
  final double explorationScale;
  final int nowMs;

  /// Optional starting weights when caller wants to pass pre-initialized `w`.
  final List<double>? initialWeights;
  final bool useStoredWeights;
  final Map<String, double> storedShortTermTags;
  final Map<String, double> storedLongTermTags;
}

/// Output produced by [computePersonalizationSnapshot] inside [Isolate.run].
class PersonalizationComputeOutput {
  const PersonalizationComputeOutput({
    required this.modelState,
    required this.shelves,
    required this.effectiveWeights,
  });

  final UserModelState modelState;
  final List<RankedFeedShelf> shelves;
  final List<double> effectiveWeights;
}

/// Convenience wrapper executing [computePersonalizationSnapshot] inside a
/// background Dart isolate via [Isolate.run] so the UI stays at 60fps.
Future<PersonalizationComputeOutput> computePersonalizationInIsolate(
  PersonalizationComputeInput input,
) {
  return Isolate.run(() => computePersonalizationSnapshot(input));
}

/// Computes dynamic IDF cache across all `N` titles in [candidates] plus
/// [libraryRecords]:
/// `IDF(t) = ln((N + 1) / (df(t) + 1)) + 1.0`.
Map<String, double> computeDynamicIdf({
  required List<CandidateItem> candidates,
  required List<LibraryProfileRecord> libraryRecords,
}) {
  final docTags = <String, Set<String>>{};

  for (final c in candidates) {
    final set = docTags.putIfAbsent(c.titleId, () => <String>{});
    for (final t in c.normalizedTags) {
      if (t.isNotEmpty) set.add(t);
    }
  }
  for (final l in libraryRecords) {
    final set = docTags.putIfAbsent(l.titleId, () => <String>{});
    for (final raw in l.tags) {
      final t = normalizePersonalizationTag(raw);
      if (t.isNotEmpty) set.add(t);
    }
  }

  final n = docTags.length;
  if (n == 0) return const {};

  final df = <String, int>{};
  for (final tags in docTags.values) {
    for (final t in tags) {
      df[t] = (df[t] ?? 0) + 1;
    }
  }

  final idf = <String, double>{};
  for (final entry in df.entries) {
    idf[entry.key] = math.log((n + 1.0) / (entry.value + 1.0)) + 1.0;
  }
  return idf;
}

/// Returns IDF for [tag], using exact `df(t) = 0` fallback when unseen.
double idfLookup(String tag, Map<String, double> idfCache, int corpusSize) {
  final key = normalizePersonalizationTag(tag);
  final hit = idfCache[key];
  if (hit != null && hit.isFinite) return hit;
  return math.log((corpusSize + 1.0) / 1.0) + 1.0;
}

/// Computes exponential half-life decay factor:
/// `exp(-ln(2) * ageDays / halfLifeDays)`.
double exponentialHalfLifeDecay({
  required double ageDays,
  required double halfLifeDays,
}) {
  if (halfLifeDays <= 0 || ageDays <= 0) return 1.0;
  return math.exp(-math.ln2 * ageDays / halfLifeDays);
}

/// Rebuilds dual-decay taste vectors (`shortTermTags` and `longTermTags`) from
/// [events] using [idfCache] and the configured half-lives.
({Map<String, double> shortTerm, Map<String, double> longTerm})
    computeDualDecayTasteVectors({
  required List<InteractionEvent> events,
  required Map<String, double> idfCache,
  required int corpusSize,
  required int nowMs,
  required double shortHalfLifeDays,
  required double longHalfLifeDays,
  Map<String, List<String>> fallbackTagsByTitle = const {},
}) {
  final shortMap = <String, double>{};
  final longMap = <String, double>{};

  for (final ev in events) {
    final delta = PersonalizationSignals.tagDeltaFor(ev.eventType);
    if (delta == 0.0) continue;

    final tags = ev.tags.isNotEmpty
        ? ev.tags
        : (fallbackTagsByTitle[ev.titleId] ?? const <String>[]);
    if (tags.isEmpty) continue;

    final uniqueTags = tags
        .map(normalizePersonalizationTag)
        .where((t) => t.isNotEmpty)
        .toSet();
    if (uniqueTags.isEmpty) continue;

    final ageDays = math.max(
      0.0,
      (nowMs - ev.timestampMs) / Duration.millisecondsPerDay,
    );
    final shortDecay = exponentialHalfLifeDecay(
      ageDays: ageDays,
      halfLifeDays: shortHalfLifeDays,
    );
    final longDecay = exponentialHalfLifeDecay(
      ageDays: ageDays,
      halfLifeDays: longHalfLifeDays,
    );

    for (final t in uniqueTags) {
      final idf = idfLookup(t, idfCache, corpusSize);
      shortMap[t] = (shortMap[t] ?? 0.0) + (delta * shortDecay * idf);
      longMap[t] = (longMap[t] ?? 0.0) + (delta * longDecay * idf);
    }
  }

  // Drop floating-point dust after cancellations/reversals.
  shortMap.removeWhere((_, v) => v.abs() < 1e-12);
  longMap.removeWhere((_, v) => v.abs() < 1e-12);
  return (shortTerm: shortMap, longTerm: longMap);
}

/// Computes raw cosine similarity in `[-1.0, 1.0]` between two sparse maps.
double rawCosineSimilarity(Map<String, double> a, Map<String, double> b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  double dot = 0.0;
  double normASq = 0.0;
  double normBSq = 0.0;

  for (final v in a.values) {
    normASq += v * v;
  }
  for (final entry in b.entries) {
    final bv = entry.value;
    normBSq += bv * bv;
    final av = a[entry.key];
    if (av != null) dot += av * bv;
  }
  final denom = math.sqrt(normASq) * math.sqrt(normBSq) + 1e-9;
  return (dot / denom).clamp(-1.0, 1.0);
}

/// Builds a candidate's IDF-weighted tag vector `v_i[t] = IDF(t)`.
Map<String, double> buildCandidateTagVector(
  Iterable<String> tags,
  Map<String, double> idfCache,
  int corpusSize,
) {
  final out = <String, double>{};
  for (final raw in tags) {
    final t = normalizePersonalizationTag(raw);
    if (t.isNotEmpty && !out.containsKey(t)) {
      out[t] = idfLookup(t, idfCache, corpusSize);
    }
  }
  return out;
}

/// Maps cosine similarity between user taste vector [userVec] and candidate
/// vector [itemVec] to `[0.0, 1.0]` via `(cos + 1.0) / 2.0`.
double mappedCosineSimilarity(
  Map<String, double> userVec,
  Map<String, double> itemVec,
) {
  final cos = rawCosineSimilarity(userVec, itemVec);
  return ((cos + 1.0) / 2.0).clamp(0.0, 1.0);
}

/// Computes tag-to-tag cosine similarity between two candidates' IDF vectors.
double tagCosineSimilarity(
  Map<String, double> vecA,
  Map<String, double> vecB,
) {
  return rawCosineSimilarity(vecA, vecB).clamp(0.0, 1.0);
}

/// User-level aggregate context derived from positive library records.
class _UserHistoryStats {
  const _UserHistoryStats({
    required this.positiveAuthors,
    required this.medianChapters,
    required this.ongoingRatio,
    required this.completedRatio,
    required this.hasStatusHistory,
  });

  final Set<String> positiveAuthors;
  final double? medianChapters;
  final double ongoingRatio;
  final double completedRatio;
  final bool hasStatusHistory;

  static _UserHistoryStats fromRecords(List<LibraryProfileRecord> records) {
    final authors = <String>{};
    final chapters = <int>[];
    var ongoing = 0;
    var completed = 0;

    for (final rec in records) {
      if (!rec.positive) continue;
      for (final a in rec.authors) {
        final norm = normalizeCreatorName(a);
        if (norm.isNotEmpty) authors.add(norm);
      }
      if (rec.chapterCount != null && rec.chapterCount! > 0) {
        chapters.add(rec.chapterCount!);
      }
      final st = normalizePublishingStatusKey(rec.statusKey);
      if (st == 'ONGOING') ongoing++;
      if (st == 'COMPLETED') completed++;
    }

    double? median;
    if (chapters.isNotEmpty) {
      chapters.sort();
      final mid = chapters.length ~/ 2;
      median = chapters.length.isOdd
          ? chapters[mid].toDouble()
          : (chapters[mid - 1] + chapters[mid]) / 2.0;
    }

    final totalStatus = ongoing + completed;
    return _UserHistoryStats(
      positiveAuthors: authors,
      medianChapters: median,
      ongoingRatio: totalStatus > 0 ? ongoing / totalStatus : 0.5,
      completedRatio: totalStatus > 0 ? completed / totalStatus : 0.5,
      hasStatusHistory: totalStatus > 0,
    );
  }
}

/// Builds the exact 9-feature vector `x` (all entries clamped to `[0.0, 1.0]`):
/// - `x0`: `long_term_sim`
/// - `x1`: `short_term_sim`
/// - `x2`: `co_read_edge`
/// - `x3`: `nostr_ratio`
/// - `x4`: `creator_match`
/// - `x5`: `length_fit`
/// - `x6`: `status_fit`
/// - `x7`: `freshness`
/// - `x8`: `exploration_bonus`
List<double> buildFeatureVector({
  required CandidateItem candidate,
  required Map<String, double> itemTagVector,
  required Map<String, double> shortTermTags,
  required Map<String, double> longTermTags,
  required Set<String> positiveAuthors,
  required double? userMedianChapters,
  required double ongoingRatio,
  required double completedRatio,
  required bool hasStatusHistory,
  required Map<String, int> tagExposureCounts,
  required double explorationScale,
  required int nowMs,
}) {
  final x0 = mappedCosineSimilarity(longTermTags, itemTagVector);
  final x1 = mappedCosineSimilarity(shortTermTags, itemTagVector);
  final x2 = math.min(
    1.0,
    math.log(1.0 + math.max(0, candidate.coReadVotes)) / 5.0,
  );
  final up = math.max(0, candidate.nostrUpvotes);
  final down = math.max(0, candidate.nostrDownvotes);
  final x3 = (up + 1.0) / (up + down + 2.0);

  final normAuthor = normalizeCreatorName(candidate.author ?? '');
  final x4 = (normAuthor.isNotEmpty && positiveAuthors.contains(normAuthor))
      ? 1.0
      : 0.0;

  double x5 = 0.5;
  if (candidate.chapterCount != null &&
      candidate.chapterCount! > 0 &&
      userMedianChapters != null &&
      userMedianChapters > 0) {
    final diff = (candidate.chapterCount! - userMedianChapters).abs();
    final denom = math.max(50.0, userMedianChapters);
    x5 = 1.0 - math.min(1.0, diff / denom);
  }

  double x6 = 0.5;
  if (hasStatusHistory) {
    final st = normalizePublishingStatusKey(candidate.status);
    if (st == 'ONGOING') {
      x6 = ongoingRatio;
    } else if (st == 'COMPLETED') {
      x6 = completedRatio;
    }
  }

  final daysSinceFetched = math.max(
    0.0,
    (nowMs - candidate.fetchedAtMs) / Duration.millisecondsPerDay,
  );
  final x7 = math.exp(-daysSinceFetched / 14.0);

  final tags = candidate.normalizedTags;
  double avgExposure = 0.0;
  if (tags.isNotEmpty) {
    var sum = 0;
    for (final t in tags) {
      sum += tagExposureCounts[t] ?? 0;
    }
    avgExposure = sum / tags.length;
  }
  final x8 = (explorationScale * (1.0 / math.sqrt(1.0 + avgExposure)))
      .clamp(0.0, 1.0);

  return [
    x0.clamp(0.0, 1.0),
    x1.clamp(0.0, 1.0),
    x2.clamp(0.0, 1.0),
    x3.clamp(0.0, 1.0),
    x4.clamp(0.0, 1.0),
    x5.clamp(0.0, 1.0),
    x6.clamp(0.0, 1.0),
    x7.clamp(0.0, 1.0),
    x8.clamp(0.0, 1.0),
  ];
}

double dotProduct(List<double> a, List<double> b) {
  final len = math.min(a.length, b.length);
  var sum = 0.0;
  for (var i = 0; i < len; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}

/// Applies one exact online logistic SGD update:
/// `pred = 1 / (1 + exp(-dot(w, x)))`
/// `w[k] = clamp(w[k] + lr * ((y - pred) * x[k] - l2 * w[k]), -2.0, 3.0)`.
List<double> applyOnlineLogisticSgdStep({
  required List<double> weights,
  required List<double> features,
  required double targetY,
  required double learningRate,
  required double l2Regularization,
}) {
  final z = dotProduct(weights, features).clamp(-50.0, 50.0);
  final pred = 1.0 / (1.0 + math.exp(-z));
  final error = targetY - pred;
  return [
    for (var k = 0; k < weights.length; k++)
      (weights[k] +
              learningRate *
                  (error * features[k] - l2Regularization * weights[k]))
          .clamp(-2.0, 3.0),
  ];
}

/// Smoothly blends cold-start priors with learned weights:
/// `blend = min(1.0, totalEvents / whenEventsBelow)`
/// `effective_w[k] = (1 - blend) * defaultPriors[k] + blend * learned[k]`.
List<double> blendPriorAndLearnedWeights({
  required List<double> defaultPriors,
  required List<double> learnedWeights,
  required int totalEvents,
  required int whenEventsBelow,
}) {
  final denom = whenEventsBelow <= 0 ? 1 : whenEventsBelow;
  final blend = math.min(1.0, math.max(0, totalEvents) / denom);
  return [
    for (var k = 0; k < defaultPriors.length; k++)
      (1.0 - blend) * defaultPriors[k] + blend * learnedWeights[k],
  ];
}

/// Applies shelf-specific `ranking_mode` boosts to a copy of feature vector `x`.
List<double> applyShelfRankingModeBoost(
  List<double> features,
  String rankingMode,
) {
  final out = List<double>.from(features);
  switch (rankingMode) {
    case 'similarity_plus_edges':
      out[2] = out[2] * 1.35;
      break;
    case 'short_term_focus':
      out[1] = out[1] * 1.50;
      break;
    case 'high_nostr_and_taste':
      out[3] = out[3] * 1.40;
      break;
    case 'exploration_bonus':
      out[8] = out[8] * 2.00;
      break;
  }
  return out;
}

/// Candidate with precomputed score and tag vector for MMR reranking.
class ScoredMmrCandidate {
  const ScoredMmrCandidate({
    required this.item,
    required this.baseScore,
    required this.tagVector,
  });

  final RankedFeedItem item;
  final double baseScore;
  final Map<String, double> tagVector;
}

/// Maximal Marginal Relevance (MMR) diversity reranking:
/// 1. Pick the highest [ScoredMmrCandidate.baseScore] item first.
/// 2. Repeatedly pick the remaining item maximizing
///    `alpha * baseScore(i) - (1.0 - alpha) * max_{j in selected} tagCosineSim(i, j)`
///    until [limit] items are chosen.
List<RankedFeedItem> mmrRerank({
  required List<ScoredMmrCandidate> candidates,
  required double alpha,
  required int limit,
}) {
  if (candidates.isEmpty || limit <= 0) return const [];
  final clampedAlpha = alpha.clamp(0.0, 1.0);
  final remaining = List<ScoredMmrCandidate>.from(candidates);

  var bestFirstIdx = 0;
  var bestFirstScore = remaining[0].baseScore;
  for (var i = 1; i < remaining.length; i++) {
    if (remaining[i].baseScore > bestFirstScore) {
      bestFirstScore = remaining[i].baseScore;
      bestFirstIdx = i;
    }
  }

  final selected = <ScoredMmrCandidate>[remaining.removeAt(bestFirstIdx)];

  while (selected.length < limit && remaining.isNotEmpty) {
    var bestIdx = 0;
    var bestMmr = double.negativeInfinity;

    for (var i = 0; i < remaining.length; i++) {
      final cand = remaining[i];
      var maxSim = 0.0;
      for (final chosen in selected) {
        final sim = tagCosineSimilarity(cand.tagVector, chosen.tagVector);
        if (sim > maxSim) maxSim = sim;
      }
      final mmr =
          clampedAlpha * cand.baseScore - (1.0 - clampedAlpha) * maxSim;
      if (mmr > bestMmr) {
        bestMmr = mmr;
        bestIdx = i;
      }
    }

    selected.add(remaining.removeAt(bestIdx));
  }

  return [for (final s in selected) s.item];
}

String _displayTagLabel(String tagKey, Map<String, String> labels) {
  final raw = labels[tagKey];
  if (raw != null && raw.isNotEmpty) return raw;
  return tagKey
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

String _bestMatchingTag({
  required CandidateItem candidate,
  required Map<String, double> tasteVec,
  required Map<String, String> tagLabels,
}) {
  String bestKey = '';
  var bestVal = double.negativeInfinity;
  for (final norm in candidate.normalizedTags) {
    final v = tasteVec[norm] ?? 0.0;
    if (v > bestVal && v > 0.0) {
      bestVal = v;
      bestKey = norm;
    }
  }
  return bestKey.isEmpty ? '' : _displayTagLabel(bestKey, tagLabels);
}

({String feature, String reason}) explainRankedItem({
  required CandidateItem candidate,
  required List<double> effectiveWeights,
  required List<double> boostedFeatures,
  required Map<String, double> shortTermTags,
  required Map<String, double> longTermTags,
  required Map<String, String> tagLabels,
}) {
  var bestIdx = -1;
  var bestContribution = 0.0;
  for (var k = 0; k < PersonalizationRulebook.featureKeys.length; k++) {
    final contrib = effectiveWeights[k] * boostedFeatures[k];
    if (contrib > bestContribution) {
      bestContribution = contrib;
      bestIdx = k;
    }
  }

  if (bestIdx < 0) {
    return (
      feature: 'exploration_bonus',
      reason: 'Fresh pick outside your usual',
    );
  }

  final key = PersonalizationRulebook.featureKeys[bestIdx];
  final reason = switch (key) {
    'co_read_edge' =>
      (candidate.seedTitle != null && candidate.seedTitle!.trim().isNotEmpty)
          ? 'Because you liked ${candidate.seedTitle!.trim()}'
          : 'Popular with similar readers',
    'short_term_sim' => () {
        final topTag = _bestMatchingTag(
          candidate: candidate,
          tasteVec: shortTermTags,
          tagLabels: tagLabels,
        );
        return topTag.isNotEmpty
            ? 'Matches your recent $topTag streak'
            : 'Matches your recent reads';
      }(),
    'long_term_sim' => () {
        final topTag = _bestMatchingTag(
          candidate: candidate,
          tasteVec: longTermTags,
          tagLabels: tagLabels,
        );
        return topTag.isNotEmpty
            ? 'Matches your $topTag taste'
            : 'Matches your reading taste';
      }(),
    'nostr_ratio' => 'Highly upvoted by readers',
    'creator_match' =>
      (candidate.author != null && candidate.author!.trim().isNotEmpty)
          ? 'By ${candidate.author!.trim()}'
          : 'From a creator you liked',
    'length_fit' => 'Fits your preferred length',
    'status_fit' =>
      normalizePublishingStatusKey(candidate.status) == 'COMPLETED'
          ? 'Completed series you enjoy'
          : 'Ongoing series you enjoy',
    'freshness' => 'Recently discovered pick',
    'exploration_bonus' => 'Fresh pick outside your usual',
    _ => 'Fresh pick outside your usual',
  };

  return (feature: key, reason: reason);
}

String _resolveShelfTitle({
  required FeedShelfRule shelf,
  required List<RankedFeedItem> items,
  required Map<String, double> shortTermTags,
  required Map<String, String> tagLabels,
}) {
  switch (shelf.titleMode) {
    case 'dynamic_seed_title':
      for (final item in items) {
        final seed = item.seedTitle?.trim();
        if (seed != null && seed.isNotEmpty) {
          return 'Because You Read $seed';
        }
      }
      return 'Recommended For You';
    case 'dynamic_top_tag':
      final positive = shortTermTags.entries
          .where((e) => e.value > 0.0)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      if (positive.isNotEmpty) {
        return 'Your ${_displayTagLabel(positive.first.key, tagLabels)} Mood';
      }
      return 'Current Mood';
    case 'static_label':
    default:
      final label = shelf.label?.trim();
      if (label != null && label.isNotEmpty) return label;
      return shelf.id
          .split('_')
          .where((p) => p.isNotEmpty)
          .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
          .join(' ');
  }
}

/// Pure end-to-end scoring & ranking pass safe for execution in [Isolate.run].
PersonalizationComputeOutput computePersonalizationSnapshot(
  PersonalizationComputeInput input,
) {
  final rulebook = input.rulebook;
  final priors = rulebook.coldStartDefaults.priorVector;
  final idfCache = computeDynamicIdf(
    candidates: input.candidates,
    libraryRecords: input.libraryRecords,
  );
  final docIds = <String>{
    for (final c in input.candidates) c.titleId,
    for (final l in input.libraryRecords) l.titleId,
  };
  final corpusSize = docIds.length;

  final tagLabels = <String, String>{};
  final fallbackTagsByTitle = <String, List<String>>{};
  final candidateById = <String, CandidateItem>{};
  final tagVectors = <String, Map<String, double>>{};

  for (final c in input.candidates) {
    candidateById[c.titleId] = c;
    final tags = c.tags;
    final norms = <String>[];
    for (final raw in tags) {
      final norm = normalizePersonalizationTag(raw);
      if (norm.isNotEmpty) {
        tagLabels.putIfAbsent(norm, () => raw.trim());
        norms.add(norm);
      }
    }
    fallbackTagsByTitle[c.titleId] = norms;
    tagVectors[c.titleId] = buildCandidateTagVector(norms, idfCache, corpusSize);
  }
  for (final l in input.libraryRecords) {
    final norms = <String>[];
    for (final raw in l.tags) {
      final norm = normalizePersonalizationTag(raw);
      if (norm.isNotEmpty) {
        tagLabels.putIfAbsent(norm, () => raw.trim());
        norms.add(norm);
      }
    }
    fallbackTagsByTitle.putIfAbsent(l.titleId, () => norms);
  }

  final sortedEvents = List<InteractionEvent>.from(input.events)
    ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));

  final vectors = input.useStoredWeights
      ? (
          shortTerm: Map<String, double>.from(input.storedShortTermTags),
          longTerm: Map<String, double>.from(input.storedLongTermTags),
        )
      : computeDualDecayTasteVectors(
          events: sortedEvents,
          idfCache: idfCache,
          corpusSize: corpusSize,
          nowMs: input.nowMs,
          shortHalfLifeDays: rulebook.decayAndLearning.shortTermHalfLifeDays,
          longHalfLifeDays: rulebook.decayAndLearning.longTermHalfLifeDays,
          fallbackTagsByTitle: fallbackTagsByTitle,
        );

  final historyStats = _UserHistoryStats.fromRecords(input.libraryRecords);
  final explorationScale = input.explorationScale.clamp(0.2, 2.0);

  // Online logistic SGD weight learning replayed chronologically when not
  // reusing already-updated stored weights.
  List<double> learnedWeights = input.initialWeights != null &&
          input.initialWeights!.length == 9
      ? List<double>.from(input.initialWeights!)
      : List<double>.from(priors);

  if (!input.useStoredWeights && sortedEvents.isNotEmpty) {
    final runningShort = <String, double>{};
    final runningLong = <String, double>{};
    int? prevTsMs;
    final lr = rulebook.decayAndLearning.learningRate;
    final l2 = rulebook.decayAndLearning.l2Regularization;

    for (final ev in sortedEvents) {
      if (prevTsMs != null && ev.timestampMs > prevTsMs) {
        final stepDays =
            (ev.timestampMs - prevTsMs) / Duration.millisecondsPerDay;
        final sFactor = exponentialHalfLifeDecay(
          ageDays: stepDays,
          halfLifeDays: rulebook.decayAndLearning.shortTermHalfLifeDays,
        );
        final lFactor = exponentialHalfLifeDecay(
          ageDays: stepDays,
          halfLifeDays: rulebook.decayAndLearning.longTermHalfLifeDays,
        );
        runningShort.updateAll((_, v) => v * sFactor);
        runningLong.updateAll((_, v) => v * lFactor);
      }
      prevTsMs = ev.timestampMs;

      final cand = candidateById[ev.titleId];
      if (cand != null) {
        final itemVec = tagVectors[cand.titleId] ?? const <String, double>{};
        final x = buildFeatureVector(
          candidate: cand,
          itemTagVector: itemVec,
          shortTermTags: runningShort,
          longTermTags: runningLong,
          positiveAuthors: historyStats.positiveAuthors,
          userMedianChapters: historyStats.medianChapters,
          ongoingRatio: historyStats.ongoingRatio,
          completedRatio: historyStats.completedRatio,
          hasStatusHistory: historyStats.hasStatusHistory,
          tagExposureCounts: input.tagExposureCounts,
          explorationScale: explorationScale,
          nowMs: ev.timestampMs,
        );
        learnedWeights = applyOnlineLogisticSgdStep(
          weights: learnedWeights,
          features: x,
          targetY: ev.value.clamp(0.0, 1.0),
          learningRate: lr,
          l2Regularization: l2,
        );
      }

      // Advance running taste vectors after scoring the event so each step
      // avoids leaking the event's own tag delta into its own prediction.
      final delta = PersonalizationSignals.tagDeltaFor(ev.eventType);
      if (delta != 0.0) {
        final rawTags = ev.tags.isNotEmpty
            ? ev.tags
            : (fallbackTagsByTitle[ev.titleId] ?? const <String>[]);
        for (final t in rawTags.toSet()) {
          final idf = idfLookup(t, idfCache, corpusSize);
          runningShort[t] = (runningShort[t] ?? 0.0) + (delta * idf);
          runningLong[t] = (runningLong[t] ?? 0.0) + (delta * idf);
        }
      }
    }
  }

  final totalEvents = sortedEvents.length;
  final effectiveWeights = blendPriorAndLearnedWeights(
    defaultPriors: priors,
    learnedWeights: learnedWeights,
    totalEvents: totalEvents,
    whenEventsBelow: rulebook.coldStartDefaults.whenEventsBelow,
  );

  final libraryIds = <String>{
    for (final l in input.libraryRecords)
      if (l.inStack) l.titleId,
  };
  final mutedSet = input.mutedTags
      .map(normalizePersonalizationTag)
      .where((t) => t.isNotEmpty)
      .toSet();

  // Filter out library titles, dismissed titles, and titles with any muted tag.
  final eligible = <CandidateItem>[];
  final baseFeaturesById = <String, List<double>>{};
  for (final cand in input.candidates) {
    if (cand.dismissed) continue;
    if (libraryIds.contains(cand.titleId)) continue;
    final normTags = cand.normalizedTags;
    if (mutedSet.isNotEmpty && normTags.any(mutedSet.contains)) continue;
    eligible.add(cand);
    baseFeaturesById[cand.titleId] = buildFeatureVector(
      candidate: cand,
      itemTagVector: tagVectors[cand.titleId] ?? const <String, double>{},
      shortTermTags: vectors.shortTerm,
      longTermTags: vectors.longTerm,
      positiveAuthors: historyStats.positiveAuthors,
      userMedianChapters: historyStats.medianChapters,
      ongoingRatio: historyStats.ongoingRatio,
      completedRatio: historyStats.completedRatio,
      hasStatusHistory: historyStats.hasStatusHistory,
      tagExposureCounts: input.tagExposureCounts,
      explorationScale: explorationScale,
      nowMs: input.nowMs,
    );
  }

  final fatigueStep = rulebook.decayAndLearning.impressionFatigueStep;
  final maxFatigue = rulebook.decayAndLearning.maxFatigueImpressions;
  final rankedShelves = <RankedFeedShelf>[];

  for (final shelf in rulebook.feedShelves) {
    if (eligible.isEmpty) continue;
    final allowedSources = shelf.candidatePool.toSet();
    final sourceMatched = eligible
        .where((c) => allowedSources.contains(c.source))
        .toList(growable: false);
    final shelfPool = sourceMatched.isNotEmpty ? sourceMatched : eligible;

    final scored = <ScoredMmrCandidate>[];
    for (final cand in shelfPool) {
      final rawX = baseFeaturesById[cand.titleId]!;
      final boostedX = applyShelfRankingModeBoost(rawX, shelf.rankingMode);
      final fatiguePenalty =
          fatigueStep * math.min(maxFatigue, math.max(0, cand.impressionCount));
      final baseScore = dotProduct(effectiveWeights, boostedX) - fatiguePenalty;
      final explanation = explainRankedItem(
        candidate: cand,
        effectiveWeights: effectiveWeights,
        boostedFeatures: boostedX,
        shortTermTags: vectors.shortTerm,
        longTermTags: vectors.longTerm,
        tagLabels: tagLabels,
      );

      scored.add(
        ScoredMmrCandidate(
          item: RankedFeedItem(
            titleId: cand.titleId,
            source: cand.source,
            title: cand.title,
            score: baseScore,
            reason: explanation.reason,
            dominantFeature: explanation.feature,
            coverUrl: cand.coverUrl,
            tags: cand.tags,
            author: cand.author,
            status: cand.status,
            chapterCount: cand.chapterCount,
            seedTitle: cand.seedTitle,
            nostrUpvotes: cand.nostrUpvotes,
            nostrDownvotes: cand.nostrDownvotes,
            idMal: cand.idMal,
            bannerUrl: cand.bannerUrl,
            averageScore: cand.averageScore,
            formatName: cand.formatName,
            synopsis: cand.synopsis,
            siteUrl: cand.siteUrl,
          ),
          baseScore: baseScore,
          tagVector: tagVectors[cand.titleId] ?? const <String, double>{},
        ),
      );
    }

    final reranked = mmrRerank(
      candidates: scored,
      alpha: shelf.diversityAlpha,
      limit: shelf.limit,
    );
    if (reranked.isEmpty) continue;

    final shelfTitle = _resolveShelfTitle(
      shelf: shelf,
      items: reranked,
      shortTermTags: vectors.shortTerm,
      tagLabels: tagLabels,
    );
    rankedShelves.add(
      RankedFeedShelf(
        shelfId: shelf.id,
        shelfTitle: shelfTitle,
        itemsJson: jsonEncode([for (final item in reranked) item.toJson()]),
        computedAtMs: input.nowMs,
      ),
    );
  }

  final roundedShort = {
    for (final e in vectors.shortTerm.entries)
      e.key: double.parse(e.value.toStringAsFixed(6)),
  };
  final roundedLong = {
    for (final e in vectors.longTerm.entries)
      e.key: double.parse(e.value.toStringAsFixed(6)),
  };
  final roundedIdf = {
    for (final e in idfCache.entries)
      e.key: double.parse(e.value.toStringAsFixed(6)),
  };
  final roundedWeights = [
    for (final w in learnedWeights) double.parse(w.toStringAsFixed(6)),
  ];

  final state = UserModelState(
    weightsJson: jsonEncode(roundedWeights),
    shortTermTagsJson: jsonEncode(roundedShort),
    longTermTagsJson: jsonEncode(roundedLong),
    idfCacheJson: jsonEncode(roundedIdf),
    tagExposureCountsJson: jsonEncode(input.tagExposureCounts),
    mutedTagsJson: jsonEncode(mutedSet.toList()..sort()),
    totalEvents: totalEvents,
    explorationScale: explorationScale,
    updatedAtMs: input.nowMs,
  );

  return PersonalizationComputeOutput(
    modelState: state,
    shelves: rankedShelves,
    effectiveWeights: effectiveWeights,
  );
}
