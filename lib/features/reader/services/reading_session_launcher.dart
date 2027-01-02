import 'dart:async';

import '../../../core/personalization/on_device_personalization_engine.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/source_models.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/history_service.dart';
import '../../../data/services/source_router.dart';
import '../../../data/services/personalization_service.dart';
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

    final sourceId = SourceRouter.rawSourceIdFromExtension(source.id) ?? source.id;
    final safeIdx = initialChapterIndex.clamp(
      0,
      orderedChapters.isEmpty ? 0 : orderedChapters.length - 1,
    );
    final initialEp = orderedChapters.isEmpty ? null : orderedChapters[safeIdx];
    final initialEpNum = initialEp != null
        ? parseEpisodeNumber(initialEp, title: media.title)
        : null;
    final effectiveLang = tracked?.preferredLanguage ?? source.lang;
    final effectiveScanlator = tracked?.preferredScanlator ?? initialEp?.scanlator;
    final resumePage = (initialEp != null && tracked != null)
        ? (tracked.savedPageForChapter(
            chapterKey: chapterKey(initialEp),
            chapterNumber: initialEpNum,
            sourceId: sourceId,
            language: effectiveLang,
            scanlator: effectiveScanlator,
          ) ?? 0)
        : 0;

    final sessionId = '${media.id}_${DateTime.now().millisecondsSinceEpoch}';
    final ctrl = ReaderController(
      source: source,
      chapters: orderedChapters,
      initialChapterIndex: safeIdx,
      initialPageIndex: resumePage,
      initialSettings: effectiveSettings,
      hasSeriesOverride: tracked?.perSeriesReaderSettings != null,
      mediaId: media.id,
      mediaTitle: media.title,
      activeLanguage: effectiveLang,
      activeScanlator: effectiveScanlator,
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
        sourceId: SourceRouter.rawSourceIdFromExtension(source.id),
        sessionId: sessionId,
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
    if (openedEp != null) {
      unawaited(
        TrackingSyncService.markReadingStarted(
          mediaId: media.id,
          library: library,
          prefs: prefs,
          anilistAuth: anilistAuth,
        ),
      );
    }
    unawaited(
      PersonalizationService.shared.recordRead(
        media,
        enabled: prefs?.personalizationEnabled ?? true,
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
    String sessionId = 'default',
  }) {
    final epKey = chapterKey(episode);
    unawaited(
      OnDevicePersonalizationEngine.shared.recordChapterRead(
        media,
        chapterKey: epKey,
        sessionId: sessionId,
        enabled: prefs?.personalizationEnabled ?? true,
        incognito: prefs?.incognitoMode ?? false,
        library: library,
      ),
    );
    final chapterNumber = parseEpisodeNumber(episode, title: media.title);
    if (chapterNumber != null) {
      unawaited(
        TrackingSyncService.syncReadingProgress(
          mediaId: media.id,
          chaptersRead: chapterNumber,
          chapterKey: epKey,
          syncDuplicateNumbers: prefs?.autoMarkDuplicateChapters ?? true,
          library: library,
          prefs: prefs,
          anilistAuth: anilistAuth,
        ),
      );
    }
    if (prefs == null) return;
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
