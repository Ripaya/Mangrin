import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/native_platform_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/source_models.dart';
import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'download_models.dart';
import 'mahomi_service.dart';
import 'source_router.dart';

export 'download_models.dart' show ChapterDownloadTask, DownloadTaskStatus;

part 'downloads/chapter_download_storage.dart';
part 'downloads/chapter_download_worker.dart';


/// Real on-disk chapter downloader storing either `.cbz` archives or image
/// folders under the app's documents directory, keeping
/// `TrackedEntry.downloadedChapterKeys` strictly verified against disk state.
class ChapterDownloadService extends ChangeNotifier {
  ChapterDownloadService({
    http.Client? httpClient,
    Directory? rootDirectoryOverride,
  }) : _httpClient = httpClient ?? http.Client(),
       _rootOverride = rootDirectoryOverride;

  static final ChapterDownloadService shared = ChapterDownloadService();

  final http.Client _httpClient;
  final Directory? _rootOverride;

  final List<ChapterDownloadTask> _queue = [];
  bool _processing = false;
  bool _restartRequested = false;
  bool _paused = false;
  bool _queueRestored = false;
  Future<void>? _queuePersistInFlight;
  bool _queuePersistDirty = false;
  final Set<String> _cancelledKeys = {};
  StreamSubscription<String>? _actionSub;
  LibraryRepository? _lastLibrary;
  AppPreferencesRepository? _lastPrefs;
  static const int _maxConcurrentPages = 3;

  void _ensureNotificationListener() {
    if (_actionSub != null) return;
    _actionSub = NativePlatformService.instance.downloadNotificationActions
        .listen((action) {
          if (action == 'pause') {
            pauseAll();
          } else if (action == 'resume') {
            final lib = _lastLibrary;
            if (lib != null) {
              resumeAll(
                library: lib,
                prefs: _lastPrefs,
              );
            }
          } else if (action == 'cancel') {
            cancelAll();
          }
        });
  }

  Future<File> _queueFile() async {
    final root = await _downloadsRoot();
    return File('${root.path}/queue.json');
  }

  /// Serializes writes to `queue.json` so rapid pause/cancel/retry calls
  /// cannot race on the temporary `.part` file or resurrect a cleared queue.
  Future<void> _persistQueue() async {
    if (_queuePersistInFlight != null) {
      _queuePersistDirty = true;
      await _queuePersistInFlight;
      return;
    }
    Future<void> drain() async {
      do {
        _queuePersistDirty = false;
        try {
          final pending = _queue
              .where((t) => t.status != DownloadTaskStatus.completed)
              .map((t) => t.toJson())
              .toList(growable: false);
          final file = await _queueFile();
          if (pending.isEmpty) {
            if (await file.exists()) await file.delete();
            continue;
          }
          final tmp = File('${file.path}.part');
          await tmp.writeAsString(jsonEncode(pending), flush: true);
          await tmp.rename(file.path);
        } catch (_) {}
      } while (_queuePersistDirty);
    }

    final future = drain();
    _queuePersistInFlight = future;
    try {
      await future;
    } finally {
      _queuePersistInFlight = null;
    }
  }

  /// Restores any pending, paused, or failed tasks saved before an app restart.
  /// Restored tasks start paused so startup never triggers unexpected network
  /// usage.
  Future<void> restoreQueue() async {
    if (_queueRestored) return;
    _queueRestored = true;
    try {
      final file = await _queueFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;
      var added = 0;
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final task = ChapterDownloadTask.fromJson(
          Map<String, dynamic>.from(raw),
        );
        if (task == null) continue;
        if (taskFor(task.mediaId, task.key) != null) continue;
        _queue.add(task);
        added++;
      }
      if (added > 0) {
        _paused = _queue.any((t) => t.status == DownloadTaskStatus.paused);
        notifyListeners();
      }
    } catch (_) {}
  }

  void cancelAll() {
    _paused = false;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading ||
          t.status == DownloadTaskStatus.paused ||
          t.status == DownloadTaskStatus.failed) {
        _cancelledKeys.add(_taskId(t.mediaId, t.key));
      }
    }
    _queue.removeWhere(
      (t) =>
          t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading ||
          t.status == DownloadTaskStatus.paused ||
          t.status == DownloadTaskStatus.failed,
    );
    unawaited(_persistQueue());
    unawaited(NativePlatformService.instance.cancelDownloadNotification());
    notifyListeners();
  }

  /// Cancels any active/queued downloads for [mediaId] and deletes all
  /// downloaded files stored on disk for that title (and clears
  /// `downloadedChapterKeys` when [library] is provided).
  Future<void> deleteDownloadsForMedia(
    String mediaId, {
    LibraryRepository? library,
  }) async {
    var removedAny = false;
    for (final t in _queue) {
      if (t.mediaId == mediaId) {
        _cancelledKeys.add(_taskId(t.mediaId, t.key));
        removedAny = true;
      }
    }
    _queue.removeWhere((t) => t.mediaId == mediaId);
    if (removedAny) {
      unawaited(_persistQueue());
      _syncDownloadNotification();
      notifyListeners();
    }
    try {
      final dir = await _mediaDir(mediaId);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
    if (library != null) {
      final latest = library.stateFor(mediaId);
      if (latest != null && latest.downloadedChapterKeys.isNotEmpty) {
        await library.upsertControlState(
          latest.copyWith(downloadedChapterKeys: const {}),
        );
      }
    }
  }

  void _syncDownloadNotification({ChapterDownloadTask? current}) {
    final active = _queue.where(
      (t) =>
          t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading ||
          t.status == DownloadTaskStatus.paused,
    );
    if (active.isEmpty) {
      unawaited(NativePlatformService.instance.cancelDownloadNotification());
      return;
    }
    final task = current ?? active.first;
    final chapterLabel =
        task.episode.name ?? 'Chapter ${task.episode.episodeNumber}';
    final queuedLeft = active.length;
    final title = _paused
        ? 'Downloads paused'
        : '${task.mediaTitle} • $chapterLabel';
    final body = _paused
        ? '$queuedLeft chapter(s) paused'
        : (task.totalPages > 0
              ? '${task.downloadedPages}/${task.totalPages} pages'
                    '${queuedLeft > 1 ? ' • ${queuedLeft - 1} queued' : ''}'
              : 'Preparing download...');
    unawaited(
      NativePlatformService.instance.updateDownloadNotification(
        title: title,
        body: body,
        progress: task.downloadedPages,
        max: task.totalPages,
        indeterminate: !_paused && task.totalPages <= 0,
        paused: _paused,
      ),
    );
  }

  List<ChapterDownloadTask> get queue => List.unmodifiable(_queue);
  bool get isPaused => _paused;
  bool get hasFailed =>
      _queue.any((t) => t.status == DownloadTaskStatus.failed);
  int get failedCount =>
      _queue.where((t) => t.status == DownloadTaskStatus.failed).length;
  int get pausedCount =>
      _queue.where((t) => t.status == DownloadTaskStatus.paused).length;
  bool get hasActionableTasks => _queue.any(
        (t) =>
            t.status == DownloadTaskStatus.queued ||
            t.status == DownloadTaskStatus.downloading ||
            t.status == DownloadTaskStatus.paused,
      );
  int get activeCount => _queue
      .where(
        (t) =>
            t.status == DownloadTaskStatus.queued ||
            t.status == DownloadTaskStatus.downloading,
      )
      .length;

  /// Looks up a task by exact [key], falling back to [canonicalKey] so status
  /// indicators stay visible even after switching sources.
  ChapterDownloadTask? taskFor(
    String mediaId,
    String key, {
    String? canonicalKey,
  }) {
    for (final t in _queue) {
      if (t.mediaId == mediaId && t.key == key) return t;
    }
    if (canonicalKey != null && canonicalKey.isNotEmpty) {
      for (final t in _queue) {
        if (t.mediaId == mediaId && t.canonicalKey == canonicalKey) return t;
      }
    }
    return null;
  }


  void _notify() => notifyListeners();
}
