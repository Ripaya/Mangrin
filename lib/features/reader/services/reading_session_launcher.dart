import 'dart:async';

import '../../../core/utils/chapter_utils.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/source_models.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/history_service.dart';
import '../../../data/services/mahomi_service.dart';
import '../../../data/services/tracking_sync_service.dart';
import '../models/reader_settings.dart';
import '../reader_controller.dart';

/// Builds a [ReaderController] with consistent progress sync, auto-delete,
/// download-ahead, and read-history recording across both
/// `ContentDetailScreen` and `ChaptersScreen`.
class ReadingSessionLauncher {
  const ReadingSessionLauncher._();

  static ReaderController buildController({
    required MediaItem media,
    required Source source,
    required List<DEpisode> orderedChapters,
    required int initialChapterIndex,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    ChapterDownloadService? downloads,
    Future<List<PageUrl>> Function(DEpisode chapter)? pageLoader,
    Future<List<PageUrl>> Function(DEpisode chapter)? downloadPageLoader,
    String? primaryScanlator,
    double? primaryScanlatorMaxChapter,
    List<String> continuationScanlators = const [],
    Future<bool> Function({
      required String currentScanlator,
      required String nextScanlator,
      required double limitChapter,
    })? onScanlatorLimitReached,
    Future<void> Function(String nextScanlator)? onContinueWithScanlator,
  }) {
    final downloadService = downloads ?? ChapterDownloadService.shared;
    final tracked = library.stateFor(media.id);
    final baseSettings = prefs?.readerSettings ?? const ReaderSettings();
    final effectiveSettings = tracked?.perSeriesReaderSettings != null
        ? ReaderSettings.fromJson(
            tracked!.perSeriesReaderSettings,
            fallback: baseSettings,
          )
        : baseSettings;

    final ctrl = ReaderController(
      source: source,
      chapters: orderedChapters,
      initialChapterIndex: initialChapterIndex,
      initialSettings: effectiveSettings,
      hasSeriesOverride: tracked?.perSeriesReaderSettings != null,
      mediaId: media.id,
      mediaTitle: media.title,
      library: library,
      prefs: prefs,
      pageLoader: pageLoader,
      downloads: downloadService,
      primaryScanlator: primaryScanlator,
      primaryScanlatorMaxChapter: primaryScanlatorMaxChapter,
      continuationScanlators: continuationScanlators,
      onScanlatorLimitReached: onScanlatorLimitReached,
      onContinueWithScanlator: onContinueWithScanlator,
      onChapterChanged: (ep) => _handleChapterChanged(
        media: media,
        episode: ep,
        orderedChapters: orderedChapters,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        downloads: downloadService,
        downloadPageLoader: downloadPageLoader ?? pageLoader,
        sourceId: MahomiService.sourceIdFromExtension(source.id),
      ),
    );

    final openedEp = ctrl.currentChapter;
    final openedNum = openedEp != null
        ? parseEpisodeNumber(openedEp, title: media.title)
        : null;
    unawaited(
      HistoryService.shared.recordRead(
        media,
        chapterLabel: openedEp?.name,
        chapterNumber: openedNum,
        incognito: prefs?.incognitoMode ?? false,
      ),
    );

    return ctrl;
  }

  static void _handleChapterChanged({
    required MediaItem media,
    required DEpisode episode,
    required List<DEpisode> orderedChapters,
    required LibraryRepository library,
    required AppPreferencesRepository? prefs,
    required AniListAuthService? anilistAuth,
    required ChapterDownloadService downloads,
    required Future<List<PageUrl>> Function(DEpisode chapter)? downloadPageLoader,
    String? sourceId,
  }) {
    final chapterNumber = parseEpisodeNumber(episode, title: media.title);
    if (chapterNumber != null) {
      unawaited(
        TrackingSyncService.syncReadingProgress(
          mediaId: media.id,
          chaptersRead: chapterNumber,
          chapterKey: chapterKey(episode),
          syncDuplicateNumbers: prefs?.autoMarkDuplicateChapters ?? true,
          library: library,
          prefs: prefs,
          anilistAuth: anilistAuth,
        ),
      );
    }
    if (prefs == null) return;
    final epKey = chapterKey(episode);
    unawaited(
      downloads.applyAutoDeleteAfterRead(
        mediaId: media.id,
        readKey: epKey,
        orderedChapters: orderedChapters,
        library: library,
        prefs: prefs,
      ),
    );
    if (prefs.downloadAheadCount > 0) {
      final idx = orderedChapters.indexWhere((c) => chapterKey(c) == epKey);
      final current = library.stateFor(media.id);
      if (idx >= 0 && current != null) {
        final ahead = orderedChapters
            .skip(idx + 1)
            .take(prefs.downloadAheadCount)
            .toList();
        unawaited(
          downloads.enqueueMultiple(
            entry: current,
            episodes: ahead,
            library: library,
            prefs: prefs,
            sourceId: sourceId,
            pageLoader: downloadPageLoader,
          ),
        );
      }
    }
  }
}
