import '../../features/home/widgets/story_viewer_screen.dart';
import '../models/media_item.dart';
import '../models/news_item.dart';
import '../models/publishing_status.dart';
import '../repositories/library_repository.dart';

/// Curates the Home banner carousel so it ONLY features titles that are:
/// 1. Currently **ongoing** (`PublishingStatus.releasing`), OR
/// 2. **Finished recently** (within ~18 months, or part of the active seasonal
///    window) AND have a **good reputation** (`averageScore >= 7.2`) AND
///    **strong popularity**, OR
/// 3. **Recently announced something big** (matched by a recent major news
///    item in [newsFeed], or an upcoming high-buzz title).
class BannerCurator {
  const BannerCurator._();

  static const double minOngoingScore = 6.5;
  static const double minFinishedScore = 7.2;
  static const int minFinishedPopularity = 15000;
  static const int minUpcomingPopularity = 10000;
  static const Duration bigNewsMaxAge = Duration(days: 14);
  static const int recentlyFinishedMonths = 18;

  static final RegExp _bigAnnouncementPattern = RegExp(
    r'\b(anime|adaptation|movie|film|season|sequel|live[- ]action|announc\w*|'
    r'new series|spin[- ]?off|spinoff|return\w*|resume\w*|hiatus ends|'
    r'final arc|final chapter|award\w*|winner|million copies|collab\w*|'
    r'release date|premiere\w*|special)\b',
    caseSensitive: false,
  );

  static bool isBigAnnouncementNews(NewsItem item, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final pub = item.publishedAt;
    if (pub != null) {
      final age = ref.difference(pub);
      if (age > bigNewsMaxAge || age < -const Duration(hours: 24)) {
        return false;
      }
    }
    final text = '${item.title} ${item.summary}';
    return _bigAnnouncementPattern.hasMatch(text);
  }

  static bool hasRecentBigAnnouncement(
    MediaItem item,
    List<NewsItem> newsFeed, {
    DateTime? now,
  }) {
    if (newsFeed.isEmpty) return false;
    for (final news in newsFeed) {
      if (!isBigAnnouncementNews(news, now: now)) continue;
      if (StoryBundle.matchesNewsItem(item, news)) return true;
    }
    return false;
  }

  static bool isFinishedRecently(
    MediaItem item, {
    DateTime? now,
    Set<String> seasonalIds = const {},
  }) {
    if (item.publishingStatus != PublishingStatus.finished) return false;
    final ref = now ?? DateTime.now();
    final endYear = item.endYear;
    if (endYear != null && endYear > 0) {
      final endMonth = (item.endMonth ?? 6).clamp(1, 12);
      final endDate = DateTime(endYear, endMonth, 1);
      final cutoff = DateTime(
        ref.year,
        ref.month - recentlyFinishedMonths,
        1,
      );
      return !endDate.isBefore(cutoff);
    }
    // Without an explicit end date, trust the current seasonal discovery pool.
    return seasonalIds.contains(item.id);
  }

  static bool hasGoodReputationAndPopularity(MediaItem item) {
    final score = item.averageScore;
    if (score == null || score < minFinishedScore) return false;
    final pop = item.popularity;
    if (pop != null) {
      return pop >= minFinishedPopularity;
    }
    // When legacy cached payloads lack `popularity`, require an even higher
    // reputation score.
    return score >= 8.0;
  }

  static bool qualifies(
    MediaItem item, {
    List<NewsItem> newsFeed = const [],
    Set<String> seasonalIds = const {},
    DateTime? now,
  }) {
    final hasArtwork = (item.bannerUrl != null && item.bannerUrl!.isNotEmpty) ||
        (item.coverUrl != null && item.coverUrl!.isNotEmpty);
    if (!hasArtwork) return false;

    // 3. Big recent announcement (or high-buzz upcoming release).
    if (hasRecentBigAnnouncement(item, newsFeed, now: now)) return true;
    if (item.publishingStatus == PublishingStatus.upcoming) {
      final pop = item.popularity ?? 0;
      return pop >= minUpcomingPopularity || seasonalIds.contains(item.id);
    }

    // 1. Ongoing series (with solid quality bar when score is known).
    if (item.publishingStatus == PublishingStatus.releasing) {
      final score = item.averageScore;
      if (score == null) return true;
      return score >= minOngoingScore ||
          (item.popularity ?? 0) >= minFinishedPopularity ||
          seasonalIds.contains(item.id);
    }

    // 2. Finished recently AND good reputation & popularity.
    if (item.publishingStatus == PublishingStatus.finished) {
      return isFinishedRecently(item, now: now, seasonalIds: seasonalIds) &&
          hasGoodReputationAndPopularity(item);
    }

    return false;
  }

  static List<MediaItem> selectBannerItems({
    required List<MediaItem> candidates,
    LibraryRepository? library,
    List<NewsItem> newsFeed = const [],
    Set<String> seasonalIds = const {},
    int limit = 8,
    int rotationSeed = 0,
    DateTime? now,
  }) {
    if (candidates.isEmpty || limit <= 0) return const [];
    final ref = now ?? DateTime.now();

    final seenIds = <String>{};
    final seenTitles = <String>{};
    final qualified = <({MediaItem item, double rank, bool hasNews})>[];

    for (final item in candidates) {
      if (item.id.isEmpty || !seenIds.add(item.id)) continue;
      final titleKey = item.title.trim().toLowerCase();
      if (titleKey.isEmpty || !seenTitles.add(titleKey)) continue;

      if (library != null) {
        final tracked = library.entryFor(item.id);
        if (tracked != null &&
            (tracked.status.name == 'completed' ||
                tracked.status.name == 'dropped')) {
          continue;
        }
      }

      final hasNews = hasRecentBigAnnouncement(item, newsFeed, now: ref);
      if (!hasNews &&
          !qualifies(
            item,
            newsFeed: newsFeed,
            seasonalIds: seasonalIds,
            now: ref,
          )) {
        continue;
      }

      var rank = 0.0;
      if (hasNews) rank += 30.0;
      if (seasonalIds.contains(item.id)) rank += 14.0;
      if (item.publishingStatus == PublishingStatus.releasing) rank += 10.0;
      if (item.bannerUrl != null && item.bannerUrl!.isNotEmpty) rank += 8.0;
      rank += ((item.averageScore ?? 7.0) - 6.0) * 6.0;
      if (item.popularity != null && item.popularity! > 0) {
        final popBonus = (item.popularity! / 10000.0).clamp(0.0, 12.0);
        rank += popBonus;
      }

      // Deterministic gentle daily/refresh jitter so repeated opens stay fresh.
      final daySeed = ref.year * 372 + ref.month * 31 + ref.day;
      final hash = Object.hash(item.id, daySeed, rotationSeed) & 0xFFFF;
      rank += (hash / 65535.0) * 6.0;

      qualified.add((item: item, rank: rank, hasNews: hasNews));
    }

    qualified.sort((a, b) => b.rank.compareTo(a.rank));
    return qualified.take(limit).map((e) => e.item).toList(growable: false);
  }
}
