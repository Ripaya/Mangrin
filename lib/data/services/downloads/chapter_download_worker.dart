part of '../chapter_download_service.dart';

/// Queue controls, bounded concurrent page downloads, and auto-delete
/// helpers for [ChapterDownloadService].
extension ChapterDownloadWorkerX on ChapterDownloadService {
  Future<bool> enqueueChapter({
    required TrackedEntry entry,
    required DEpisode episode,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    String? sourceId,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    final added = await enqueueMultiple(
      entry: entry,
      episodes: [episode],
      library: library,
      prefs: prefs,
      sourceId: sourceId,
      pageLoader: pageLoader,
    );
    return added > 0;
  }

  Future<int> enqueueMultiple({
    required TrackedEntry entry,
    required List<DEpisode> episodes,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    String? sourceId,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    if (episodes.isEmpty) return 0;
    final resolvedSourceId =
        sourceId ?? MahomiService.sourceIdFromExtension(entry.sourceExtensionId);
    final saveAsCbz = prefs?.saveAsCbz ?? true;
    final aliasKeys = <String>{};
    var addedCount = 0;

    for (final episode in episodes) {
      final key = chapterKey(episode);
      final canonical = canonicalChapterNumberKey(
        episode,
        title: entry.media.title,
      );
      final existingKey = await resolveExistingDownloadKey(
        entry.id,
        key,
        canonicalKey: canonical,
      );
      if (existingKey != null) {
        aliasKeys.add(existingKey);
        if (canonical != null) aliasKeys.add(canonical);
        continue;
      }
      final existing = taskFor(entry.id, key, canonicalKey: canonical);
      if (existing != null &&
          (existing.status == DownloadTaskStatus.queued ||
              existing.status == DownloadTaskStatus.downloading ||
              (_paused && existing.status == DownloadTaskStatus.paused))) {
        continue;
      }
      _queue.removeWhere(
        (t) =>
            t.mediaId == entry.id &&
            (t.key == key ||
                (canonical != null && t.canonicalKey == canonical)),
      );
      _cancelledKeys.remove(_taskId(entry.id, key));
      _queue.add(
        ChapterDownloadTask(
          mediaId: entry.id,
          mediaTitle: entry.media.title,
          episode: episode,
          key: key,
          canonicalKey: canonical,
          sourceId: resolvedSourceId,
          saveAsCbz: saveAsCbz,
          pageLoader: pageLoader,
          status: _paused ? DownloadTaskStatus.paused : DownloadTaskStatus.queued,
        ),
      );
      addedCount++;
    }

    if (aliasKeys.isNotEmpty) {
      final latest = library.stateFor(entry.id) ?? entry;
      final nextKeys = {...latest.downloadedChapterKeys, ...aliasKeys};
      if (nextKeys.length != latest.downloadedChapterKeys.length) {
        await library.upsertControlState(
          latest.copyWith(downloadedChapterKeys: nextKeys),
        );
      }
    }

    if (addedCount > 0) {
      await _persistQueue();
      _notify();
      if (!_paused) {
        unawaited(_processQueue(library: library, prefs: prefs));
      }
    }
    return addedCount;
  }

  void pauseAll() {
    _paused = true;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading) {
        t.status = DownloadTaskStatus.paused;
      }
    }
    unawaited(_persistQueue());
    _syncDownloadNotification();
    _notify();
  }

  void resumeAll({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
  }) {
    _paused = false;
    var changed = false;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.paused ||
          t.status == DownloadTaskStatus.failed) {
        t.status = DownloadTaskStatus.queued;
        t.downloadedPages = 0;
        t.error = null;
        changed = true;
      }
    }
    if (changed) unawaited(_persistQueue());
    _syncDownloadNotification();
    _notify();
    if (_processing) {
      _restartRequested = true;
      return;
    }
    unawaited(_processQueue(library: library, prefs: prefs));
  }

  /// Retries a single failed or paused chapter download.
  void retryTask(
    String mediaId,
    String key, {
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
  }) {
    final task = taskFor(mediaId, key);
    if (task == null || task.status == DownloadTaskStatus.completed) return;
    _paused = false;
    _cancelledKeys.remove(_taskId(task.mediaId, task.key));
    task.status = DownloadTaskStatus.queued;
    task.downloadedPages = 0;
    task.totalPages = 0;
    task.error = null;
    unawaited(_persistQueue());
    _syncDownloadNotification();
    _notify();
    if (_processing) {
      _restartRequested = true;
      return;
    }
    unawaited(_processQueue(library: library, prefs: prefs));
  }

  /// Retries all failed chapter downloads in the queue.
  void retryFailed({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
  }) {
    var count = 0;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.failed) {
        _cancelledKeys.remove(_taskId(t.mediaId, t.key));
        t.status = DownloadTaskStatus.queued;
        t.downloadedPages = 0;
        t.totalPages = 0;
        t.error = null;
        count++;
      }
    }
    if (count == 0) return;
    _paused = false;
    unawaited(_persistQueue());
    _syncDownloadNotification();
    _notify();
    if (_processing) {
      _restartRequested = true;
      return;
    }
    unawaited(_processQueue(library: library, prefs: prefs));
  }

  void cancelTask(String mediaId, String key) {
    final existing = taskFor(mediaId, key);
    if (existing != null &&
        existing.status != DownloadTaskStatus.completed &&
        existing.status != DownloadTaskStatus.failed) {
      _cancelledKeys.add(_taskId(mediaId, key));
    }
    _queue.removeWhere((t) => t.mediaId == mediaId && t.key == key);
    unawaited(_persistQueue());
    _syncDownloadNotification();
    _notify();
  }

  void clearCompleted() {
    _queue.removeWhere((t) => t.status == DownloadTaskStatus.completed);
    _notify();
  }

  Future<void> deleteDownloadedChapter({
    required String mediaId,
    required String key,
    String? canonicalKey,
    required LibraryRepository library,
  }) async {
    final resolvedKey = await resolveExistingDownloadKey(
          mediaId,
          key,
          canonicalKey: canonicalKey,
        ) ??
        key;
    cancelTask(mediaId, key);
    if (resolvedKey != key) cancelTask(mediaId, resolvedKey);
    final cbz = await _cbzFileFor(mediaId, resolvedKey);
    if (await cbz.exists()) await cbz.delete();
    final folder = await _folderFor(mediaId, resolvedKey);
    if (await folder.exists()) await folder.delete(recursive: true);

    final index = await _readIndex(mediaId);
    index.remove(key);
    index.remove(resolvedKey);
    if (canonicalKey != null && canonicalKey.isNotEmpty) {
      index.removeWhere((_, item) => item['canonicalKey'] == canonicalKey);
    }
    await _writeIndex(mediaId, index);

    final entry = library.stateFor(mediaId);
    if (entry != null) {
      final nextKeys = {...entry.downloadedChapterKeys}
        ..remove(key)
        ..remove(resolvedKey);
      if (canonicalKey != null && canonicalKey.isNotEmpty) {
        nextKeys.remove(canonicalKey);
      }
      if (nextKeys.length != entry.downloadedChapterKeys.length) {
        await library.upsertControlState(
          entry.copyWith(downloadedChapterKeys: nextKeys),
        );
      }
    }
    _notify();
  }

  /// Auto-deletes downloaded chapters according to user preference while
  /// optionally protecting bookmarked chapters.
  Future<void> applyAutoDeleteAfterRead({
    required String mediaId,
    required String readKey,
    required List<DEpisode> orderedChapters,
    required LibraryRepository library,
    required AppPreferencesRepository prefs,
  }) async {
    final mode = prefs.autoDeleteReadMode;
    if (mode == AutoDeleteReadMode.off) return;
    final entry = library.stateFor(mediaId);
    if (entry == null || entry.downloadedChapterKeys.isEmpty) return;

    final sorted = sortChaptersAscending(
      orderedChapters,
      title: entry.media.title,
    );
    final idx = sorted.indexWhere((c) => chapterKey(c) == readKey);
    if (idx < 0) return;

    final targets = <DEpisode>[];
    if (mode == AutoDeleteReadMode.onRead) {
      targets.add(sorted[idx]);
    } else {
      final offset = mode == AutoDeleteReadMode.afterTwo ? 2 : 5;
      for (var i = 0; i <= idx - offset; i++) {
        targets.add(sorted[i]);
      }
    }

    for (final ep in targets) {
      final k = chapterKey(ep);
      final canonical = canonicalChapterNumberKey(ep, title: entry.media.title);
      if (!isChapterDownloaded(
        ep,
        entry.downloadedChapterKeys,
        title: entry.media.title,
      )) {
        continue;
      }
      if (prefs.autoDeleteProtectBookmarked &&
          (entry.bookmarkedChapterKeys.contains(k) ||
              (canonical != null &&
                  entry.bookmarkedChapterKeys.contains(canonical)))) {
        continue;
      }
      await deleteDownloadedChapter(
        mediaId: mediaId,
        key: k,
        canonicalKey: canonical,
        library: library,
      );
    }
  }

  Future<List<Uint8List>> _fetchAllPagesBounded({
    required ChapterDownloadTask task,
    required String tid,
    required List<PageUrl> pages,
  }) async {
    final results = List<Uint8List?>.filled(pages.length, null);
    var nextIndex = 0;
    var completed = 0;
    Object? firstError;

    void ensureActive() {
      if (_paused || _cancelledKeys.contains(tid) || !_queue.contains(task)) {
        throw StateError('Download paused');
      }
    }

    Future<void> worker() async {
      while (firstError == null) {
        ensureActive();
        final i = nextIndex++;
        if (i >= pages.length) return;
        try {
          final bytes = await _fetchPageBytes(pages[i]);
          ensureActive();
          results[i] = bytes;
          completed++;
          task.downloadedPages = completed;
          _syncDownloadNotification(current: task);
          _notify();
        } catch (e) {
          firstError ??= e;
          return;
        }
      }
    }

    final workerCount = pages.length < ChapterDownloadService._maxConcurrentPages
        ? pages.length
        : ChapterDownloadService._maxConcurrentPages;
    await Future.wait([
      for (var w = 0; w < workerCount; w++) worker(),
    ]);
    if (firstError != null) throw firstError!;
    ensureActive();
    return [for (final bytes in results) bytes!];
  }

  Future<void> _processQueue({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
  }) async {
    _lastLibrary = library;
    _lastPrefs = prefs;
    _ensureNotificationListener();
    if (_processing || _paused) return;
    _processing = true;
    var completedInBatch = 0;
    final completedMediaIds = <String>{};
    try {
      while (!_paused) {
        final nextIdx = _queue.indexWhere(
          (t) => t.status == DownloadTaskStatus.queued,
        );
        if (nextIdx < 0) break;

        if (prefs?.downloadWifiOnly == true) {
          final wifi = await NativePlatformService.instance.isWifiConnected();
          if (!wifi) {
            _paused = true;
            for (final t in _queue) {
              if (t.status == DownloadTaskStatus.queued) {
                t.status = DownloadTaskStatus.paused;
                t.error = 'Waiting for Wi-Fi';
              }
            }
            unawaited(_persistQueue());
            _syncDownloadNotification(current: _queue[nextIdx]);
            _notify();
            break;
          }
        }

        final task = _queue[nextIdx];
        final tid = _taskId(task.mediaId, task.key);
        _cancelledKeys.remove(tid);
        task.status = DownloadTaskStatus.downloading;
        task.downloadedPages = 0;
        task.error = null;
        _syncDownloadNotification(current: task);
        _notify();

        File? tmpCbz;
        Directory? tmpFolder;
        try {
          final pages = task.pageLoader != null
              ? await task.pageLoader!(task.episode)
              : await MahomiService.shared.getChapterPages(
                  task.episode,
                  prefs: _lastPrefs,
                  sourceId: task.sourceId,
                );
          if (_paused ||
              _cancelledKeys.contains(tid) ||
              !_queue.contains(task)) {
            throw StateError('Download paused');
          }
          if (pages.isEmpty) {
            throw StateError('No pages found');
          }
          task.totalPages = pages.length;
          task.downloadedPages = 0;
          _syncDownloadNotification(current: task);
          _notify();

          final dir = await _mediaDir(task.mediaId);
          if (!await dir.exists()) await dir.create(recursive: true);

          final downloadedBytes = await _fetchAllPagesBounded(
            task: task,
            tid: tid,
            pages: pages,
          );

          if (task.saveAsCbz) {
            final entries = <({String name, Uint8List bytes})>[];
            var totalBytes = 0;
            for (var i = 0; i < pages.length; i++) {
              final ext = _extFromUrl(pages[i].url);
              final name = '${(i + 1).toString().padLeft(4, '0')}.$ext';
              final bytes = downloadedBytes[i];
              entries.add((name: name, bytes: bytes));
              totalBytes += bytes.length;
            }
            final encoded = totalBytes > 512 * 1024
                ? await Isolate.run(() => encodeCbzArchive(entries))
                : encodeCbzArchive(entries);
            final outFile = await _cbzFileFor(task.mediaId, task.key);
            tmpCbz = File('${outFile.path}.part');
            await tmpCbz.writeAsBytes(encoded, flush: true);
            if (_cancelledKeys.contains(tid) || !_queue.contains(task)) {
              throw StateError('Download cancelled');
            }
            await tmpCbz.rename(outFile.path);
            tmpCbz = null;
          } else {
            final folder = await _folderFor(task.mediaId, task.key);
            tmpFolder = Directory('${folder.path}.part');
            if (await tmpFolder.exists()) {
              await tmpFolder.delete(recursive: true);
            }
            await tmpFolder.create(recursive: true);
            for (var i = 0; i < pages.length; i++) {
              final ext = _extFromUrl(pages[i].url);
              final file = File(
                '${tmpFolder.path}/${(i + 1).toString().padLeft(4, '0')}.$ext',
              );
              await file.writeAsBytes(downloadedBytes[i], flush: true);
            }
            await File('${tmpFolder.path}/meta.json').writeAsString(
              jsonEncode({
                'key': task.key,
                if (task.canonicalKey != null) 'canonicalKey': task.canonicalKey,
                'name': task.episode.name,
                'number': task.episode.episodeNumber,
              }),
              flush: true,
            );
            if (_cancelledKeys.contains(tid) || !_queue.contains(task)) {
              throw StateError('Download cancelled');
            }
            if (await folder.exists()) await folder.delete(recursive: true);
            await tmpFolder.rename(folder.path);
            tmpFolder = null;
          }

          if (_cancelledKeys.contains(tid) || !_queue.contains(task)) {
            final cbz = await _cbzFileFor(task.mediaId, task.key);
            if (await cbz.exists()) await cbz.delete().catchError((_) => cbz);
            final folder = await _folderFor(task.mediaId, task.key);
            if (await folder.exists()) {
              await folder.delete(recursive: true).catchError((_) => folder);
            }
            throw StateError('Download cancelled');
          }

          await _recordIndexEntry(
            mediaId: task.mediaId,
            key: task.key,
            episode: task.episode,
            mediaTitle: task.mediaTitle,
            sourceId: task.sourceId,
            saveAsCbz: task.saveAsCbz,
          );
          task.status = DownloadTaskStatus.completed;
          completedInBatch++;
          completedMediaIds.add(task.mediaId);
          final currentEntry = library.stateFor(task.mediaId);
          if (currentEntry != null) {
            final canonical = task.canonicalKey ??
                canonicalChapterNumberKey(
                  task.episode,
                  title: task.mediaTitle,
                );
            await library.upsertControlState(
              currentEntry.copyWith(
                downloadedChapterKeys: {
                  ...currentEntry.downloadedChapterKeys,
                  task.key,
                  ?canonical,
                },
              ),
            );
          }
          unawaited(_persistQueue());
          _syncDownloadNotification();
          _notify();
        } catch (e) {
          if (tmpCbz != null && await tmpCbz.exists()) {
            await tmpCbz.delete().catchError((_) => tmpCbz!);
          }
          if (tmpFolder != null && await tmpFolder.exists()) {
            await tmpFolder
                .delete(recursive: true)
                .catchError((_) => tmpFolder!);
          }
          if (_cancelledKeys.remove(tid) || !_queue.contains(task)) {
            // Cancelled or removed while in flight — keep clean state.
          } else if (_paused && task.status != DownloadTaskStatus.completed) {
            task.status = DownloadTaskStatus.paused;
          } else if (e.toString().contains('Download paused') && !_paused) {
            // Resumed while exiting previous iteration — requeue cleanly.
            task.status = DownloadTaskStatus.queued;
            task.downloadedPages = 0;
            task.error = null;
          } else {
            task.status = DownloadTaskStatus.failed;
            task.error = friendlyErrorMessage(
              e,
              fallback: 'Download failed. Check your connection and retry.',
            );
          }
          unawaited(_persistQueue());
          _syncDownloadNotification();
          _notify();
        }
      }
      if (!_paused && completedInBatch > 0 && activeCount == 0) {
        unawaited(NativePlatformService.instance.cancelDownloadNotification());
        final payload = completedMediaIds.length == 1
            ? NotificationRoute(
                type: 'downloads',
                mediaId: completedMediaIds.first,
              ).toPayload()
            : const NotificationRoute(type: 'downloads_queue').toPayload();
        unawaited(
          NativePlatformService.instance.showNotification(
            channelId: 'mangrin_updates',
            id: 41002,
            title: 'Downloads complete',
            body: completedInBatch == 1
                ? '1 chapter saved offline'
                : '$completedInBatch chapters saved offline',
            payload: payload,
          ),
        );
      }
    } finally {
      _processing = false;
      if (_restartRequested && !_paused) {
        _restartRequested = false;
        final lib = _lastLibrary;
        if (lib != null) {
          unawaited(_processQueue(library: lib, prefs: _lastPrefs));
        }
      }
    }
  }

  Future<Uint8List> _fetchPageBytes(PageUrl page) async {
    final uri = Uri.tryParse(page.url.trim());
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const NetworkRequestException(
        'This page has an invalid link.',
        kind: NetworkErrorKind.badUrl,
        retryable: false,
      );
    }
    return fetchPageBytesWithRetry(
      client: _httpClient,
      uri: uri,
      headers: page.headers,
      process: page.process,
      timeout: const Duration(seconds: 25),
      maxAttempts: 3,
    );
  }

  String _extFromUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.png')) return 'png';
    if (path.endsWith('.webp')) return 'webp';
    if (path.endsWith('.gif')) return 'gif';
    if (path.endsWith('.avif')) return 'avif';
    return 'jpg';
  }
}
