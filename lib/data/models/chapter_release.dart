/// Detected new chapter release(s) for one tracked title.
class ChapterReleaseAlert {
  const ChapterReleaseAlert({
    required this.entryId,
    required this.title,
    required this.newChapterCount,
    this.latestChapterNumber,
    this.totalChapterCount,
    this.sourceName,
    this.language,
  });

  final String entryId;
  final String title;

  /// Number of newly detected chapters since the previous baseline.
  final int newChapterCount;

  /// Highest newly detected chapter number, when the source exposes numeric
  /// chapter labels.
  final double? latestChapterNumber;

  /// Total chapter entries exposed by the source after the release. Used to
  /// deduplicate alerts for titles with non-numeric chapter labels.
  final int? totalChapterCount;

  final String? sourceName;
  final String? language;
}
