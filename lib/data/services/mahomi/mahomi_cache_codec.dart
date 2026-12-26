import '../../models/source_models.dart';
import 'mahomi_models.dart';

/// Pure JSON serialization helpers used by [MahomiResponseCache] for chapter
/// lists, search candidates, and resolved page URL lists.
Map<String, dynamic> encodeMahomiLoadResult(MahomiLoadResult r) => {
  'source': {
    'id': r.source.id,
    'name': r.source.name,
    'baseUrl': r.source.baseUrl,
    'lang': r.source.lang,
  },
  'language': r.language,
  'availableLanguages': r.availableLanguages,
  'scanlators': r.scanlators,
  'matchedId': r.matchedId,
  'matchedTitle': r.matchedTitle,
  'matchedUrl': r.matchedUrl,
  'matchedSlug': r.matchedSlug,
  'usedFallbackProvider': r.usedFallbackProvider,
  'primaryScanlator': r.primaryScanlator,
  'primaryScanlatorMaxChapter': r.primaryScanlatorMaxChapter,
  'continuationScanlators': r.continuationScanlators,
  'scanlatorChapterCounts': r.scanlatorChapterCounts,
  'confirmedChapterCount': r.confirmedChapterCount,
  'sourceChapterCount': r.sourceChapterCount,
  'chapterCountFromSource': r.chapterCountFromSource,
  'confirmedByAniList': r.confirmedByAniList,
  'anilistConfirmedNoCount': r.anilistConfirmedNoCount,
  'chapters': r.chapters
      .map(
        (c) => {
          'episodeNumber': c.episodeNumber,
          'name': c.name,
          'url': c.url,
          'scanlator': c.scanlator,
          'language': c.language,
          'dateUpload': c.dateUpload,
          'altScanlators': c.altScanlators,
        },
      )
      .toList(growable: false),
};

MahomiLoadResult? decodeMahomiLoadResult(Object? raw) {
  if (raw is! Map) return null;
  final sourceRaw = raw['source'];
  final chaptersRaw = raw['chapters'];
  final matchedId = raw['matchedId']?.toString() ?? '';
  if (sourceRaw is! Map || chaptersRaw is! List || matchedId.isEmpty) {
    return null;
  }
  final chapters = <DEpisode>[];
  for (final item in chaptersRaw) {
    if (item is! Map) continue;
    chapters.add(
      DEpisode(
        episodeNumber: item['episodeNumber']?.toString() ?? '',
        name: item['name']?.toString(),
        url: item['url']?.toString(),
        scanlator: item['scanlator']?.toString(),
        language: item['language']?.toString(),
        dateUpload: item['dateUpload']?.toString(),
        altScanlators: (item['altScanlators'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
      ),
    );
  }
  if (chapters.isEmpty) return null;
  final counts = <String, int>{};
  final rawCounts = raw['scanlatorChapterCounts'];
  if (rawCounts is Map) {
    rawCounts.forEach((k, v) {
      if (v is num) counts[k.toString()] = v.toInt();
    });
  }
  final rawMax = raw['primaryScanlatorMaxChapter'];
  return MahomiLoadResult(
    source: Source(
      id: sourceRaw['id']?.toString(),
      name: sourceRaw['name']?.toString(),
      baseUrl: sourceRaw['baseUrl']?.toString(),
      lang: sourceRaw['lang']?.toString(),
      itemType: ItemType.manga,
    ),
    chapters: chapters,
    language: raw['language']?.toString() ?? 'en',
    availableLanguages: (raw['availableLanguages'] as List? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false),
    scanlators: (raw['scanlators'] as List? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false),
    matchedId: matchedId,
    matchedTitle: raw['matchedTitle']?.toString(),
    matchedUrl: raw['matchedUrl']?.toString(),
    matchedSlug: raw['matchedSlug']?.toString(),
    usedFallbackProvider: raw['usedFallbackProvider'] == true,
    primaryScanlator: raw['primaryScanlator']?.toString(),
    primaryScanlatorMaxChapter: rawMax is num ? rawMax.toDouble() : null,
    continuationScanlators:
        (raw['continuationScanlators'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
    scanlatorChapterCounts: counts,
    confirmedChapterCount: (raw['confirmedChapterCount'] as num?)?.toInt(),
    sourceChapterCount: (raw['sourceChapterCount'] as num?)?.toInt(),
    chapterCountFromSource: raw['chapterCountFromSource'] == true,
    confirmedByAniList: raw['confirmedByAniList'] == true,
    anilistConfirmedNoCount: raw['anilistConfirmedNoCount'] == true,
  );
}

List<Map<String, dynamic>> encodeMahomiSearchCandidates(
  List<MahomiSearchCandidate> candidates,
) => candidates
    .map(
      (c) => {
        'id': c.id,
        'title': c.title,
        'score': c.score,
        'sourceId': c.sourceId,
        'slug': c.slug,
        'url': c.url,
        'posterUrl': c.posterUrl,
        'year': c.year,
        'latestChapter': c.latestChapter,
      },
    )
    .toList(growable: false);

List<MahomiSearchCandidate>? decodeMahomiSearchCandidates(Object? raw) {
  if (raw is! List) return null;
  final result = <MahomiSearchCandidate>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id']?.toString() ?? '';
    final title = item['title']?.toString() ?? '';
    if (id.isEmpty) continue;
    final scoreRaw = item['score'];
    final latest = item['latestChapter'];
    result.add(
      MahomiSearchCandidate(
        id: id,
        title: title,
        score: scoreRaw is num ? scoreRaw.toInt() : 0,
        sourceId: item['sourceId']?.toString(),
        slug: item['slug']?.toString(),
        url: item['url']?.toString(),
        posterUrl: item['posterUrl']?.toString(),
        year: (item['year'] as num?)?.toInt(),
        latestChapter: latest is num ? latest : null,
      ),
    );
  }
  return result;
}

List<String>? decodeMahomiPageUrls(Object? raw) {
  if (raw is! List) return null;
  final result = raw
      .map((e) => e.toString().trim())
      .where((e) => e.startsWith('https://') || e.startsWith('http://'))
      .toList(growable: false);
  return result.isEmpty ? null : result;
}
