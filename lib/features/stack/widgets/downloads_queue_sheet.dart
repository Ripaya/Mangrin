import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../shell/widgets/mangrin_controls.dart';
import '../../shell/widgets/mangrin_glass.dart';

/// Compact frosted bottom sheet showing the live chapter download queue
/// without adding another top-level tab.
class DownloadsQueueSheet extends StatefulWidget {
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
  State<DownloadsQueueSheet> createState() => _DownloadsQueueSheetState();
}

class _DownloadsQueueSheetState extends State<DownloadsQueueSheet> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.downloads.restoreQueue());
  }

  String _chapterLabel(ChapterDownloadTask task) {
    final name = task.episode.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    final numStr = task.episode.episodeNumber.trim();
    return numStr.isNotEmpty ? 'Ch. $numStr' : 'Chapter';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final downloads = widget.downloads;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 14),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.84 : 0.88,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.16),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: ListenableBuilder(
              listenable: downloads,
              builder: (context, _) {
                final items = downloads.queue;
                final hasActionable = downloads.hasActionableTasks;
                final hasFailed = downloads.hasFailed;
                final hasCompleted = items.any(
                  (t) => t.status == DownloadTaskStatus.completed,
                );
                final showResume =
                    downloads.isPaused ||
                    (!items.any(
                          (t) =>
                              t.status == DownloadTaskStatus.queued ||
                              t.status == DownloadTaskStatus.downloading,
                        ) &&
                        downloads.pausedCount > 0);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MangrinSheetHandle(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Downloads',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: showResume ? 'Resume' : 'Pause',
                          icon: Icon(
                            showResume
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                            color: hasActionable
                                ? colors.primary
                                : colors.tertiary.withValues(alpha: 0.4),
                          ),
                          onPressed: hasActionable
                              ? () {
                                  if (showResume) {
                                    downloads.resumeAll(
                                      library: widget.library,
                                      prefs: widget.prefs,
                                    );
                                  } else {
                                    downloads.pauseAll();
                                  }
                                }
                              : null,
                        ),
                        if (hasActionable || hasFailed)
                          IconButton(
                            tooltip: 'Cancel all',
                            icon: Icon(
                              Icons.delete_sweep_rounded,
                              color: colors.mutedInk,
                            ),
                            onPressed: downloads.cancelAll,
                          ),
                      ],
                    ),
                    if (hasFailed || hasCompleted)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              if (hasFailed)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                  ),
                                  onPressed: () => downloads.retryFailed(
                                    library: widget.library,
                                    prefs: widget.prefs,
                                  ),
                                  child: const Text('Retry failed'),
                                ),
                              if (hasCompleted)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                  ),
                                  onPressed: downloads.clearCompleted,
                                  child: const Text('Clear done'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No chapters in queue',
                          style: TextStyle(
                            color: colors.mutedInk,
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
                            final progressValue =
                                task.status == DownloadTaskStatus.completed
                                    ? 1.0
                                    : task.status ==
                                              DownloadTaskStatus.downloading
                                          ? (task.totalPages > 0
                                                ? task.progress
                                                : null)
                                          : (task.totalPages > 0
                                                ? task.progress
                                                : 0.0);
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
                                          '${task.mediaTitle} • ${_chapterLabel(task)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                      ),
                                      if (task.status ==
                                          DownloadTaskStatus.failed)
                                        IconButton(
                                          tooltip: 'Retry',
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            Icons.refresh_rounded,
                                            size: 18,
                                            color: colors.primaryInk,
                                          ),
                                          onPressed: () => downloads.retryTask(
                                            task.mediaId,
                                            task.key,
                                            library: widget.library,
                                            prefs: widget.prefs,
                                          ),
                                        ),
                                      IconButton(
                                        tooltip: task.status ==
                                                DownloadTaskStatus.completed
                                            ? 'Dismiss'
                                            : 'Cancel',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          task.status ==
                                                  DownloadTaskStatus.completed
                                              ? Icons.check_circle_rounded
                                              : Icons.close_rounded,
                                          size: 18,
                                          color: task.status ==
                                                  DownloadTaskStatus.completed
                                              ? colors.secondaryInk
                                              : colors.mutedInk,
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
                                      value: progressValue,
                                      color: task.status ==
                                              DownloadTaskStatus.failed
                                          ? colors.primary
                                          : colors.secondaryInk,
                                      backgroundColor: colors.surfaceControl,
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
                                            task.totalPages > 0
                                                ? '${task.downloadedPages}/${task.totalPages} pages'
                                                : 'Loading pages...',
                                        },
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: task.status ==
                                              DownloadTaskStatus.failed
                                          ? colors.primaryInk
                                          : colors.mutedInk,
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
    );
  }
}
