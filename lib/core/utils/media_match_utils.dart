import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:dartotsu_extension_bridge/toolkit.dart' as toolkit;

/// Returns the index of the search result whose title best matches [targets],
/// or -1 when no result is a confident match.
///
/// [targets] should be ordered by priority (primary title first, then subtitle
/// and synonyms). Equal scores prefer the result matching the higher-priority
/// target and then the earliest search result.
///
/// A single result with a weak score is still accepted when it is at least
/// loosely related, because some extensions translate titles while returning
/// only one search result for the query.
int bestMediaMatchIndex(
  List<DMedia> results,
  Iterable<String?> targets, {
  int minRatio = 45,
}) {
  final cleanTargets = targets
      .whereType<String>()
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (results.isEmpty || cleanTargets.isEmpty) return -1;

  var bestIndex = -1;
  var bestScore = -1;
  var bestTargetPriority = cleanTargets.length;
  for (var i = 0; i < results.length; i++) {
    final title = results[i].title?.trim() ?? '';
    if (title.isEmpty) continue;
    var scoreForResult = 0;
    var targetPriority = cleanTargets.length;
    for (var t = 0; t < cleanTargets.length; t++) {
      final score = toolkit.titleRatio(title, cleanTargets[t]);
      if (score > scoreForResult) {
        scoreForResult = score;
        targetPriority = t;
      }
    }
    if (scoreForResult > bestScore ||
        (scoreForResult == bestScore &&
            targetPriority < bestTargetPriority)) {
      bestScore = scoreForResult;
      bestTargetPriority = targetPriority;
      bestIndex = i;
    }
  }
  if (bestIndex < 0) return -1;
  if (bestScore >= minRatio) return bestIndex;
  if (results.length == 1 && bestScore >= 20) return bestIndex;
  return -1;
}
