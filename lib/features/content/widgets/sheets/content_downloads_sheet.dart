import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/chapter_utils.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/services/chapter_download_service.dart';
import '../../../../data/services/source_router.dart';
import '../../../../data/services/stack_content_cache.dart';
import '../../../stack/widgets/downloads_queue_sheet.dart';
import 'content_sheet_shell.dart';

/// Focused popup sheet for managing offline downloads for a single title.
class ContentDownloadsSheet extends StatefulWidget {
  const ContentDownloadsSheet({super.key, required this.menu});

  final ContentMenuContext menu;

  static Future<void> show(BuildContext context, ContentMenuContext menu) {
    return showContentFrostedSheet<void>(
      context,
      (_) => ContentDownloadsSheet(menu: menu),
    );
  }

  @override
  State<ContentDownloadsSheet> createState() => _ContentDownloadsSheetState();
}

class _ContentDownloadsSheetState extends State<ContentDownloadsSheet> {
  final ChapterDownloadService _downloads = ChapterDownloadService.shared;
  CachedStackChapters? _cached;
  int? _diskCount;
  String _lastDlSig = '';
  bool _loadingPreset = false;
  String? _notice;
  bool _noticeIsError = false;

  ContentMenuContext get _menu => widget.menu;

  @override
  void initState() {
    super.initState();
    StackContentCache.shared.addListener(_onCacheUpdated);
    unawaited(_downloads.restoreQueue());
    unawaited(
      StackContentCache.shared.get(_menu.media.id).then((cached) {
        if (!mounted || cached == null) return;
        setState(() => _cached = cached);
      }),
    );
    unawaited(_refreshDiskCount());
  }

  void _onCacheUpdated() {
    if (!mounted) return;
    final latest = StackContentCache.shared.peek(_menu.media.id);
    if (latest != null && !identical(latest, _cached)) {
      setState(() => _cached = latest);
    }
  }

  @override
  void dispose() {
    StackContentCache.shared.removeListener(_onCacheUpdated);
    super.dispose();
  }

  Future<void> _refreshDiskCount() async {
    final count = await _downloads.countDownloadedChapters(_menu.media.id);
    if (mounted && _diskCount != count) {
      setState(() => _diskCount = count);
    }
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _notice = msg;
      _noticeIsError = isError;
    });
  }

  Future<void> _downloadPreset(int? nextCount) async {
    if (_loadingPreset) return;
    setState(() => _loadingPreset = true);
    try {
      final matching = _menu.resolveCache(_cached);
      var list = (matching != null && matching.chapters.isNotEmpty)
          ? matching.chapters
          : _menu.chapters;
      if (list.isEmpty && _menu.ensureChaptersLoaded != null) {
        list = await _menu.ensureChaptersLoaded!();
      }
      if (list.isEmpty) {
        _snack('Load chapters first to download');
        return;
      }

      final ordered = sortChaptersAscending(list, title: _menu.media.title);
      final record = await _menu.library.ensureState(_menu.media);
      final unread = ordered.where((ep) {
        if (isChapterDownloaded(
          ep,
          record.downloadedChapterKeys,
          title: _menu.media.title,
        )) {
          return false;
        }
        return !isChapterMarkedRead(
          ep,
          chaptersRead: record.chaptersRead,
          chapterReadWatermark: record.chapterReadWatermark,
          readKeys: record.readChapterKeys,
          unreadKeys: record.unreadChapterKeys,
          title: _menu.media.title,
        );
      }).toList();

      if (unread.isEmpty) {
        _snack('All unread chapters are already downloaded');
        return;
      }

      final targets = nextCount == null
          ? unread
          : unread.take(nextCount).toList();
      final sourceId = SourceRouter.rawSourceIdFromExtension(
        matching?.sourceId ?? record.sourceExtensionId,
      );
      final queuedCount = await _downloads.enqueueMultiple(
        entry: record,
        episodes: targets,
        library: _menu.library,
        prefs: _menu.prefs,
        sourceId: sourceId,
      );
      if (queuedCount == 0) {
        _snack('Selected chapters are already downloaded or queued');
      } else if (queuedCount < targets.length) {
        _snack(
          'Queued $queuedCount chapter(s) (${targets.length - queuedCount} already saved/queued)',
        );
      } else {
        _snack('Queued $queuedCount chapter(s)');
      }
    } catch (e) {
      _snack(
        friendlyErrorMessage(e, fallback: 'Could not start download.'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _loadingPreset = false);
    }
  }

  Future<void> _deleteAll() async {
    final record = _menu.library.stateFor(_menu.media.id);
    final count =
        _diskCount ?? countOfflineChapters(record?.downloadedChapterKeys ?? {});
    if (count <= 0) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete all downloads?'),
        content: Text(
          'Remove $count downloaded chapter(s) for "${_menu.media.title}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _downloads.deleteDownloadsForMedia(
      _menu.media.id,
      library: _menu.library,
    );
    if (mounted) setState(() => _diskCount = 0);
    _snack('Deleted all downloads');
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_menu.library, _downloads]),
      builder: (context, _) {
        final record = _menu.library.stateFor(_menu.media.id);
        final dlKeys = record?.downloadedChapterKeys ?? const <String>{};
        final sig = (dlKeys.toList()..sort()).join('|');
        if (sig != _lastDlSig) {
          _lastDlSig = sig;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_refreshDiskCount());
          });
        }
        final matching = _menu.resolveCache(_cached);
        final total = (matching != null && matching.chapters.isNotEmpty)
            ? matching.chapters.length
            : _menu.chapters.length;
        final downloadedCount = _diskCount ?? countOfflineChapters(dlKeys);
        final queueForTitle = _downloads.queue
            .where(
              (t) =>
                  t.mediaId == _menu.media.id &&
                  t.status != DownloadTaskStatus.completed,
            )
            .toList();
        final activeForTitle = queueForTitle
            .where(
              (t) =>
                  t.status == DownloadTaskStatus.queued ||
                  t.status == DownloadTaskStatus.downloading,
            )
            .length;
        final pausedForTitle = queueForTitle
            .where((t) => t.status == DownloadTaskStatus.paused)
            .length;
        final failedForTitle = queueForTitle
            .where((t) => t.status == DownloadTaskStatus.failed)
            .toList();
        final showResume =
            _downloads.isPaused ||
            (_downloads.activeCount == 0 && _downloads.pausedCount > 0);
        final hasActionable = _downloads.hasActionableTasks;

        return ContentSheetShell(
          title: 'Downloads',
          subtitle: total > 0
              ? '$downloadedCount / $total offline'
              : '$downloadedCount offline',
          notice: _notice,
          noticeIsError: _noticeIsError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      queueForTitle.isEmpty
                          ? 'Saved on device · used offline first'
                          : [
                              if (activeForTitle > 0) '$activeForTitle active',
                              if (pausedForTitle > 0) '$pausedForTitle paused',
                              if (failedForTitle.isNotEmpty)
                                '${failedForTitle.length} failed',
                            ].join(' • '),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: failedForTitle.isNotEmpty
                            ? colors.primaryInk
                            : colors.mutedInk,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      final hostContext = Navigator.of(context).context;
                      Navigator.of(context).pop();
                      DownloadsQueueSheet.show(
                        hostContext,
                        library: _menu.library,
                        prefs: _menu.prefs,
                      );
                    },
                    icon: const Icon(Icons.queue_rounded, size: 17),
                    label: const Text('Queue'),
                  ),
                ],
              ),
              if (_loadingPreset) ...[
                const SizedBox(height: 6),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _PresetPill(
                      label: 'Next 5',
                      icon: Icons.filter_5_rounded,
                      onTap: _loadingPreset ? null : () => _downloadPreset(5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PresetPill(
                      label: 'Next 15',
                      icon: Icons.download_rounded,
                      onTap: _loadingPreset ? null : () => _downloadPreset(15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _PresetPill(
                      label: 'Next 20',
                      icon: Icons.downloading_rounded,
                      onTap: _loadingPreset ? null : () => _downloadPreset(20),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PresetPill(
                      label: 'All Unread',
                      icon: Icons.library_add_check_rounded,
                      highlight: true,
                      onTap: _loadingPreset ? null : () => _downloadPreset(null),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: !hasActionable
                          ? null
                          : () {
                              if (showResume) {
                                _downloads.resumeAll(
                                  library: _menu.library,
                                  prefs: _menu.prefs,
                                );
                              } else {
                                _downloads.pauseAll();
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      icon: Icon(
                        showResume
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        size: 18,
                      ),
                      label: Text(
                        showResume ? 'Resume' : 'Pause All',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: downloadedCount == 0 && dlKeys.isEmpty
                          ? null
                          : _deleteAll,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.primaryInk,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text(
                        'Delete All',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              if (failedForTitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _downloads.retryFailed(
                      library: _menu.library,
                      prefs: _menu.prefs,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.primaryInk,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      'Retry ${failedForTitle.length} Failed',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              if (queueForTitle.isNotEmpty) ...[
                const SizedBox(height: 14),
                for (final task in queueForTitle.take(6)) ...[
                  Builder(
                    builder: (_) {
                      final progressValue =
                          task.status == DownloadTaskStatus.downloading
                          ? (task.totalPages > 0 ? task.progress : null)
                          : (task.totalPages > 0 ? task.progress : 0.0);
                      final statusLabel =
                          task.error ??
                          switch (task.status) {
                            DownloadTaskStatus.downloading =>
                              task.totalPages > 0
                                  ? '${task.downloadedPages}/${task.totalPages}'
                                  : 'Loading...',
                            DownloadTaskStatus.queued => 'Queued',
                            DownloadTaskStatus.paused => 'Paused',
                            DownloadTaskStatus.failed => 'Failed',
                            DownloadTaskStatus.completed => 'Done',
                          };
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    task.episode.name ??
                                        'Chapter ${task.episode.episodeNumber}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (task.status == DownloadTaskStatus.failed)
                                  IconButton(
                                    tooltip: 'Retry',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    icon: Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                      color: colors.primaryInk,
                                    ),
                                    onPressed: () => _downloads.retryTask(
                                      task.mediaId,
                                      task.key,
                                      library: _menu.library,
                                      prefs: _menu.prefs,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'Cancel',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: colors.mutedInk,
                                  ),
                                  onPressed: () => _downloads.cancelTask(
                                    task.mediaId,
                                    task.key,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: task.status == DownloadTaskStatus.failed
                                    ? colors.primaryInk
                                    : colors.mutedInk,
                              ),
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: progressValue,
                              color: task.status == DownloadTaskStatus.failed
                                  ? colors.primary
                                  : colors.secondaryInk,
                              minHeight: 3,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (queueForTitle.length > 6)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+${queueForTitle.length - 6} more in Queue',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: colors.mutedInk,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PresetPill extends StatelessWidget {
  const _PresetPill({
    required this.label,
    required this.icon,
    this.highlight = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bg = highlight ? colors.secondary : colors.surfaceElevated;
    final fg = highlight ? colors.onSecondary : colors.onBackground;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1.0,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
