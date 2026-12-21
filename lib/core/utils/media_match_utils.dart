import '../../data/models/source_models.dart';

/// Produces normalized search query variants for tricky manga titles
/// (stripping edition tags, punctuation, brackets, colons, etc.) so searches
/// find titles even when providers format titles slightly differently.
List<String> buildSearchQueryVariants(Iterable<String?> rawTitles) {
  final out = <String>[];
  void add(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.length < 2) return;
    final lower = trimmed.toLowerCase();
    if (!out.any((e) => e.toLowerCase() == lower)) {
      out.add(trimmed);
    }
  }

  for (final raw in rawTitles) {
    if (raw == null) continue;
    final cleaned = raw.trim();
    if (cleaned.isEmpty) continue;
    add(cleaned);

    // Strip parenthetical / bracketed suffixes like "(Official)" or "[Colored]".
    final noBrackets = cleaned
        .replaceAll(RegExp(r'\s*[\(\[\{][^\)\]\}]*[\)\]\}]'), '')
        .trim();
    if (noBrackets != cleaned) add(noBrackets);

    // Split on colon/dash subtitle separator ("Title: Subtitle" -> "Title").
    final head = noBrackets.split(RegExp(r'\s*[:\-–—]\s*')).first.trim();
    if (head.length >= 3 && head != noBrackets) add(head);

    // Strip noisy punctuation/symbols.
    final alphaNum = noBrackets
        .replaceAll(RegExp(r"['’`.,!?/\\:;~*]"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (alphaNum != noBrackets) add(alphaNum);
  }
  return out.take(6).toList(growable: false);
}

/// Lightweight Levenshtein-based title similarity ratio (0–100), replacing
/// `dartotsu_extension_bridge/toolkit.dart`.
int _simpleSimilarity(String a, String b) {
  if (a == b) return 100;
  if (a.isEmpty || b.isEmpty) return 0;
  final m = a.length;
  final n = b.length;
  var prev = List<int>.generate(n + 1, (j) => j);
  var curr = List<int>.filled(n + 1, 0);
  for (var i = 1; i <= m; i++) {
    curr[0] = i;
    for (var j = 1; j <= n; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final del = prev[j] + 1;
      final ins = curr[j - 1] + 1;
      final sub = prev[j - 1] + cost;
      curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  final maxLen = m > n ? m : n;
  return (((maxLen - prev[n]) / maxLen) * 100).round().clamp(0, 100);
}

/// Normalizes a title string for relaxed token/exact matching.
String _normalizeTitle(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r"['’`.,!?/\\:;~*+\-–—_\(\)\[\]\{\}]"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Ranked candidate score combining toolkit `titleRatio`, exact/prefix boosts,
/// and token Jaccard overlap so short/translated titles rank accurately.
int scoreTitleMatch(String candidate, Iterable<String?> targets) {
  final cleanCandidate = _normalizeTitle(candidate);
  if (cleanCandidate.isEmpty) return 0;
  final candTokens = cleanCandidate.split(' ').where((t) => t.isNotEmpty).toSet();

  var best = 0;
  for (final rawTarget in targets) {
    if (rawTarget == null) continue;
    final target = _normalizeTitle(rawTarget);
    if (target.isEmpty) continue;
    if (cleanCandidate == target) return 100;

    var score = _simpleSimilarity(cleanCandidate, target);
    if (cleanCandidate.contains(target) || target.contains(cleanCandidate)) {
      final minLen = cleanCandidate.length < target.length
          ? cleanCandidate.length
          : target.length;
      final maxLen = cleanCandidate.length > target.length
          ? cleanCandidate.length
          : target.length;
      if (maxLen > 0) {
        final containment = ((minLen / maxLen) * 92).round();
        if (containment > score) score = containment;
      }
    }
    final targetTokens = target.split(' ').where((t) => t.isNotEmpty).toSet();
    if (candTokens.isNotEmpty && targetTokens.isNotEmpty) {
      final inter = candTokens.intersection(targetTokens).length;
      final union = candTokens.union(targetTokens).length;
      if (union > 0) {
        final jaccard = ((inter / union) * 96).round();
        if (jaccard > score) score = jaccard;
      }
    }
    if (score > best) best = score;
  }
  return best.clamp(0, 100);
}

/// Returns candidate indices sorted from best match to worst with their scores.
List<({int index, int score})> rankMediaMatches(
  List<DMedia> results,
  Iterable<String?> targets,
) {
  final cleanTargets = targets
      .whereType<String>()
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (results.isEmpty || cleanTargets.isEmpty) return const [];

  final ranked = <({int index, int score, int priority})>[];
  for (var i = 0; i < results.length; i++) {
    final title = results[i].title?.trim() ?? '';
    if (title.isEmpty) continue;
    var bestScore = 0;
    var bestPriority = cleanTargets.length;
    for (var t = 0; t < cleanTargets.length; t++) {
      final s = scoreTitleMatch(title, [cleanTargets[t]]);
      if (s > bestScore) {
        bestScore = s;
        bestPriority = t;
      }
    }
    ranked.add((index: i, score: bestScore, priority: bestPriority));
  }

  ranked.sort((a, b) {
    final s = b.score.compareTo(a.score);
    if (s != 0) return s;
    final p = a.priority.compareTo(b.priority);
    if (p != 0) return p;
    return a.index.compareTo(b.index);
  });

  return ranked
      .map((r) => (index: r.index, score: r.score))
      .toList(growable: false);
}

/// Returns the index of the search result whose title best matches [targets],
/// or -1 when no result is a confident match.
int bestMediaMatchIndex(
  List<DMedia> results,
  Iterable<String?> targets, {
  int minRatio = 45,
}) {
  final ranked = rankMediaMatches(results, targets);
  if (ranked.isEmpty) return -1;
  final top = ranked.first;
  if (top.score >= minRatio) return top.index;
  if (results.length == 1 && top.score >= 20) return top.index;
  return -1;
}
