import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/chapter_download_service.dart';

/// Compact frosted bottom sheet showing the live chapter download queue
/// without adding another top-level tab.
class DownloadsQueueSheet extends StatelessWidget {
  const DownloadsQueueSheet({
    super.key,
    required this.downloads,
    required this.library,
    this.prefs,
  });

  final ChapterDownloadService downloads;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;

  static Future<void> show(
    BuildContext context, {
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    ChapterDownloadService? downloads,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => DownloadsQueueSheet(
        downloads: downloads ?? ChapterDownloadService.shared,
        library: library,
        prefs: prefs,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
            child: ListenableBuilder(
              listenable: downloads,
              builder: (context, _) {
                final items = downloads.queue;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.tertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text(
                          'Downloads',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        const Spacer(),
                        if (items.any((t) =>
                            t.status == DownloadTaskStatus.completed))
                          TextButton(
                            onPressed: downloads.clearCompleted,
                            child: const Text('Clear done'),
                          ),
                        IconButton(
                          tooltip: downloads.isPaused ? 'Resume' : 'Pause',
                          icon: Icon(
                            downloads.isPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            color: items.any((t) =>
                                    t.status == DownloadTaskStatus.queued ||
                                    t.status == DownloadTaskStatus.downloading ||
                                    t.status == DownloadTaskStatus.paused)
                                ? colors.primary
                                : colors.tertiary.withValues(alpha: 0.4),
                          ),
                          onPressed: items.any((t) =>
                                  t.status == DownloadTaskStatus.queued ||
                                  t.status == DownloadTaskStatus.downloading ||
                                  t.status == DownloadTaskStatus.paused)
                              ? () {
                                  if (downloads.isPaused) {
                                    downloads.resumeAll(
                                      library: library,
                                      prefs: prefs,
                                    );
                                  } else {
                                    downloads.pauseAll();
                                  }
                                }
                              : null,
                        ),
                      ],
                    ),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No chapters in queue',
                          style: TextStyle(
                            color: colors.tertiary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final task = items[i];
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${task.mediaTitle} • ${task.episode.name ?? 'Ch. ${task.episode.episodeNumber}'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          task.status ==
                                                  DownloadTaskStatus.completed
                                              ? Icons.check_circle_rounded
                                              : Icons.close_rounded,
                                          size: 18,
                                          color: task.status ==
                                                  DownloadTaskStatus.completed
                                              ? colors.secondary
                                              : colors.tertiary,
                                        ),
                                        onPressed: () => downloads.cancelTask(
                                          task.mediaId,
                                          task.key,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      minHeight: 4,
                                      value: task.status ==
                                              DownloadTaskStatus.completed
                                          ? 1.0
                                          : (task.totalPages > 0
                                              ? task.progress
                                              : null),
                                      color: task.status ==
                                              DownloadTaskStatus.failed
                                          ? colors.primary
                                          : colors.secondary,
                                      backgroundColor: colors.tertiary
                                          .withValues(alpha: 0.2),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    task.error ??
                                        switch (task.status) {
                                          DownloadTaskStatus.queued => 'Queued',
                                          DownloadTaskStatus.paused => 'Paused',
                                          DownloadTaskStatus.completed =>
                                            'Saved (${task.saveAsCbz ? 'CBZ' : 'Folder'})',
                                          DownloadTaskStatus.failed => 'Failed',
                                          DownloadTaskStatus.downloading =>
                                            '${task.downloadedPages}/${task.totalPages} pages',
                                        },
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.tertiary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
