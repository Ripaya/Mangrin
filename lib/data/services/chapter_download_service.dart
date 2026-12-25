import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/source_models.dart';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/native_platform_service.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/network_error_utils.dart';
import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'mahomi_service.dart';

enum DownloadTaskStatus { queued, downloading, paused, completed, failed }

class ChapterDownloadTask {
  ChapterDownloadTask({
    required this.mediaId,
    required this.mediaTitle,
    required this.episode,
    required this.key,
    required this.saveAsCbz,
    this.status = DownloadTaskStatus.queued,
    this.downloadedPages = 0,
    this.totalPages = 0,
    this.error,
  });

  final String mediaId;
  final String mediaTitle;
  final DEpisode episode;
  final String key;
  final bool saveAsCbz;
  DownloadTaskStatus status;
  int downloadedPages;
  int totalPages;
  String? error;

  double get progress =>
      totalPages <= 0 ? 0.0 : (downloadedPages / totalPages).clamp(0.0, 1.0);
}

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
  final Set<String> _cancelledKeys = {};
  StreamSubscription<String>? _actionSub;
  LibraryRepository? _lastLibrary;
  AppPreferencesRepository? _lastPrefs;
  Future<List<PageUrl>> Function(DEpisode)? _lastPageLoader;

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
                pageLoader: _lastPageLoader,
              );
            }
          } else if (action == 'cancel') {
            cancelAll();
          }
        });
  }

  void cancelAll() {
    _paused = false;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading ||
          t.status == DownloadTaskStatus.paused) {
        _cancelledKeys.add(_taskId(t.mediaId, t.key));
      }
    }
    _queue.removeWhere(
      (t) =>
          t.status == DownloadTaskStatus.queued ||
          t.status == DownloadTaskStatus.downloading ||
          t.status == DownloadTaskStatus.paused,
    );
    unawaited(NativePlatformService.instance.cancelDownloadNotification());
    notifyListeners();
  }

  /// Cancels any active/queued downloads for [mediaId] and deletes all
  /// downloaded files stored on disk for that title.
  Future<void> deleteDownloadsForMedia(String mediaId) async {
    var removedAny = false;
    for (final t in _queue) {
      if (t.mediaId == mediaId) {
        _cancelledKeys.add(_taskId(t.mediaId, t.key));
        removedAny = true;
      }
    }
    _queue.removeWhere((t) => t.mediaId == mediaId);
    if (removedAny) {
      _syncDownloadNotification();
      notifyListeners();
    }
    try {
      final dir = await _mediaDir(mediaId);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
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
  int get activeCount => _queue
      .where(
        (t) =>
            t.status == DownloadTaskStatus.queued ||
            t.status == DownloadTaskStatus.downloading,
      )
      .length;

  ChapterDownloadTask? taskFor(String mediaId, String key) {
    for (final t in _queue) {
      if (t.mediaId == mediaId && t.key == key) return t;
    }
    return null;
  }

  String _taskId(String mediaId, String key) => '$mediaId\u0000$key';

  String _safeSlug(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'^\.+'), '');
    final base = (cleaned.isEmpty || cleaned == '.' || cleaned == '..')
        ? 'media'
        : cleaned;
    if (base.length <= 64) return base;
    return '${base.substring(0, 47)}_${_chapterHash(raw)}';
  }

  String _chapterHash(String key) {
    final bytes = utf8.encode(key);
    var h1 = 0x811c9dc5;
    var h2 = 0x050c5d1f;
    for (final unit in bytes) {
      h1 ^= unit;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 ^= (unit + 31) & 0xFF;
      h2 = (h2 * 0x27d4eb2d) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<Directory> _downloadsRoot() async {
    if (_rootOverride != null) {
      if (!await _rootOverride.exists()) {
        await _rootOverride.create(recursive: true);
      }
      return _rootOverride;
    }
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _mediaDir(String mediaId) async {
    final root = await _downloadsRoot();
    final dir = Directory('${root.path}/${_safeSlug(mediaId)}');
    return dir;
  }

  Future<File> _cbzFileFor(String mediaId, String key) async {
    final dir = await _mediaDir(mediaId);
    return File('${dir.path}/${_chapterHash(key)}.cbz');
  }

  Future<Directory> _folderFor(String mediaId, String key) async {
    final dir = await _mediaDir(mediaId);
    return Directory('${dir.path}/${_chapterHash(key)}');
  }

  Future<File> _indexFileFor(String mediaId) async {
    final dir = await _mediaDir(mediaId);
    return File('${dir.path}/index.json');
  }

  Future<Map<String, Map<String, dynamic>>> _readIndex(String mediaId) async {
    try {
      final file = await _indexFileFor(mediaId);
      if (!await file.exists()) return {};
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return {};
      final out = <String, Map<String, dynamic>>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          out[entry.key.toString()] = Map<String, dynamic>.from(
            entry.value as Map,
          );
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeIndex(
    String mediaId,
    Map<String, Map<String, dynamic>> index,
  ) async {
    try {
      final dir = await _mediaDir(mediaId);
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = await _indexFileFor(mediaId);
      final tmp = File('${file.path}.part');
      await tmp.writeAsString(jsonEncode(index), flush: true);
      await tmp.rename(file.path);
    } catch (_) {}
  }

  Future<void> _recordIndexEntry({
    required String mediaId,
    required String key,
    required DEpisode episode,
    String? mediaTitle,
    required bool saveAsCbz,
  }) async {
    final index = await _readIndex(mediaId);
    final canonical = canonicalChapterNumberKey(episode, title: mediaTitle);
    index[key] = {
      'key': key,
      'canonicalKey': ?canonical,
      'episodeNumber': episode.episodeNumber,
      'name': ?episode.name,
      'url': ?episode.url,
      'scanlator': ?episode.scanlator,
      'dateUpload': ?episode.dateUpload,
      'saveAsCbz': saveAsCbz,
      'downloadedAt': DateTime.now().toIso8601String(),
    };
    await _writeIndex(mediaId, index);
  }

  Future<bool> _hasExactFileOnDisk(String mediaId, String key) async {
    final cbz = await _cbzFileFor(mediaId, key);
    if (await cbz.exists() && await cbz.length() > 32) return true;
    final folder = await _folderFor(mediaId, key);
    if (await folder.exists()) {
      final meta = File('${folder.path}/meta.json');
      if (!await meta.exists()) return false;
      final files = await folder.list().toList();
      if (files.any((e) => e is File && _isImageFile(e.path))) {
        return true;
      }
    }
    return false;
  }

  /// Resolves an on-disk download key matching [key] directly, or falling back
  /// to a verified entry with the same [canonicalKey] (`ch:<num>`) saved from
  /// a different source.
  Future<String?> resolveExistingDownloadKey(
    String mediaId,
    String key, {
    String? canonicalKey,
  }) async {
    if (await _hasExactFileOnDisk(mediaId, key)) return key;
    if (canonicalKey == null || canonicalKey.isEmpty) return null;
    final index = await _readIndex(mediaId);
    for (final item in index.values) {
      if (item['canonicalKey'] == canonicalKey) {
        final storedKey = item['key']?.toString();
        if (storedKey != null &&
            storedKey.isNotEmpty &&
            await _hasExactFileOnDisk(mediaId, storedKey)) {
          return storedKey;
        }
      }
    }
    return null;
  }

  /// Returns `true` if a real completed `.cbz` or verified page folder exists
  /// on disk for [key] or its [canonicalKey] fallback.
  Future<bool> isChapterDownloadedOnDisk(
    String mediaId,
    String key, {
    String? canonicalKey,
  }) async {
    final resolved = await resolveExistingDownloadKey(
      mediaId,
      key,
      canonicalKey: canonicalKey,
    );
    return resolved != null;
  }

  /// Lists all verified downloaded chapters stored on disk for [mediaId],
  /// sorted in canonical ascending order so they can be browsed and read 100%
  /// offline with no network or source binding.
  Future<List<DEpisode>> listDownloadedEpisodes(
    String mediaId, {
    String? title,
  }) async {
    final index = await _readIndex(mediaId);
    if (index.isEmpty) return const [];
    final episodes = <DEpisode>[];
    for (final item in index.values) {
      final storedKey = item['key']?.toString();
      if (storedKey == null || storedKey.isEmpty) continue;
      if (!await _hasExactFileOnDisk(mediaId, storedKey)) continue;
      episodes.add(
        DEpisode(
          url: item['url']?.toString() ?? storedKey,
          name: item['name']?.toString() ??
              'Chapter ${item['episodeNumber'] ?? ''}'.trim(),
          episodeNumber: item['episodeNumber']?.toString() ?? '',
          scanlator: item['scanlator']?.toString(),
          dateUpload: item['dateUpload']?.toString(),
        ),
      );
    }
    return sortChaptersAscending(episodes, title: title);
  }

  /// Removes stale keys from `entry.downloadedChapterKeys` that have no actual
  /// downloaded files on disk (preserving canonical `ch:<num>` aliases that
  /// match a verified file in `index.json`), and cleans up any orphaned `.part`
  /// temporary files left behind by a crash.
  Future<void> reconcileEntryDownloads(
    TrackedEntry entry,
    LibraryRepository library,
  ) async {
    try {
      final dir = await _mediaDir(entry.id);
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity.path.endsWith('.part')) {
            try {
              await entity.delete(recursive: true);
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    final index = await _readIndex(entry.id);
    final validCanonical = <String>{};
    var indexChanged = false;
    for (final mapKey in [...index.keys]) {
      final item = index[mapKey]!;
      final storedKey = item['key']?.toString() ?? mapKey;
      if (await _hasExactFileOnDisk(entry.id, storedKey)) {
        final ck = item['canonicalKey']?.toString();
        if (ck != null && ck.isNotEmpty) validCanonical.add(ck);
      } else {
        index.remove(mapKey);
        indexChanged = true;
      }
    }
    if (indexChanged) {
      await _writeIndex(entry.id, index);
    }

    if (entry.downloadedChapterKeys.isEmpty) return;
    final verified = <String>{};
    for (final key in entry.downloadedChapterKeys) {
      if (key.startsWith('ch:') && validCanonical.contains(key)) {
        verified.add(key);
      } else if (await _hasExactFileOnDisk(entry.id, key)) {
        verified.add(key);
      }
    }
    if (verified.length != entry.downloadedChapterKeys.length) {
      final latest = library.stateFor(entry.id);
      if (latest != null) {
        await library.upsertControlState(
          latest.copyWith(downloadedChapterKeys: verified),
        );
      }
    }
  }

  /// Loads offline page bytes from `.cbz` or image folder for [key] (or a
  /// matching [canonicalKey] from another source), or `null` if absent.
  Future<List<Uint8List>?> loadLocalChapterPages(
    String mediaId,
    String key, {
    String? canonicalKey,
  }) async {
    final resolvedKey = await resolveExistingDownloadKey(
      mediaId,
      key,
      canonicalKey: canonicalKey,
    );
    if (resolvedKey == null) return null;
    final cbz = await _cbzFileFor(mediaId, resolvedKey);
    if (await cbz.exists() && await cbz.length() > 32) {
      try {
        final raw = await cbz.readAsBytes();
        final decodedPages = raw.length > 262144
            ? await Isolate.run(() => _decodeCbzPages(raw))
            : _decodeCbzPages(raw);
        if (decodedPages != null && decodedPages.isNotEmpty) {
          return decodedPages;
        }
      } catch (_) {}
    }

    final folder = await _folderFor(mediaId, resolvedKey);
    if (await folder.exists()) {
      final files =
          (await folder.list().toList())
              .whereType<File>()
              .where((f) => _isImageFile(f.path))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      if (files.isNotEmpty) {
        final out = <Uint8List>[];
        for (final file in files) {
          out.add(await file.readAsBytes());
        }
        return out;
      }
    }
    return null;
  }

  static List<int> _encodeCbz(List<({String name, Uint8List bytes})> entries) {
    final archive = Archive();
    for (final entry in entries) {
      archive.addFile(ArchiveFile(entry.name, entry.bytes.length, entry.bytes));
    }
    return ZipEncoder().encode(archive);
  }

  static List<Uint8List>? _decodeCbzPages(Uint8List raw) {
    final archive = ZipDecoder().decodeBytes(raw);
    final imageFiles = archive.files.where((f) {
      if (!f.isFile) return false;
      final lower = f.name.toLowerCase();
      return lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp') ||
          lower.endsWith('.gif') ||
          lower.endsWith('.avif');
    }).toList()..sort((a, b) => a.name.compareTo(b.name));
    if (imageFiles.isEmpty) return null;
    return imageFiles
        .map((f) => Uint8List.fromList(f.content as List<int>))
        .toList(growable: false);
  }

  bool _isImageFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.avif');
  }

  Future<void> enqueueChapter({
    required TrackedEntry entry,
    required DEpisode episode,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    final key = chapterKey(episode);
    final canonical = canonicalChapterNumberKey(episode, title: entry.media.title);
    final existingKey = await resolveExistingDownloadKey(
      entry.id,
      key,
      canonicalKey: canonical,
    );
    if (existingKey != null) {
      final latest = library.stateFor(entry.id) ?? entry;
      final nextKeys = {
        ...latest.downloadedChapterKeys,
        existingKey,
        ?canonical,
      };
      if (nextKeys.length != latest.downloadedChapterKeys.length) {
        await library.upsertControlState(
          latest.copyWith(downloadedChapterKeys: nextKeys),
        );
      }
      return;
    }
    final existing = taskFor(entry.id, key);
    if (existing != null &&
        (existing.status == DownloadTaskStatus.queued ||
            existing.status == DownloadTaskStatus.downloading ||
            (_paused && existing.status == DownloadTaskStatus.paused))) {
      return;
    }
    _queue.removeWhere((t) => t.mediaId == entry.id && t.key == key);
    _queue.add(
      ChapterDownloadTask(
        mediaId: entry.id,
        mediaTitle: entry.media.title,
        episode: episode,
        key: key,
        saveAsCbz: prefs?.saveAsCbz ?? true,
        status: _paused ? DownloadTaskStatus.paused : DownloadTaskStatus.queued,
      ),
    );
    notifyListeners();
    if (!_paused) {
      unawaited(
        _processQueue(library: library, prefs: prefs, pageLoader: pageLoader),
      );
    }
  }

  Future<void> enqueueMultiple({
    required TrackedEntry entry,
    required List<DEpisode> episodes,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    for (final ep in episodes) {
      await enqueueChapter(
        entry: entry,
        episode: ep,
        library: library,
        prefs: prefs,
        pageLoader: pageLoader,
      );
    }
  }

  void pauseAll() {
    _paused = true;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.queued) {
        t.status = DownloadTaskStatus.paused;
      }
    }
    _syncDownloadNotification();
    notifyListeners();
  }

  void resumeAll({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) {
    _paused = false;
    for (final t in _queue) {
      if (t.status == DownloadTaskStatus.paused ||
          t.status == DownloadTaskStatus.failed) {
        t.status = DownloadTaskStatus.queued;
        t.error = null;
      }
    }
    _syncDownloadNotification();
    notifyListeners();
    if (_processing) {
      _restartRequested = true;
      return;
    }
    unawaited(
      _processQueue(library: library, prefs: prefs, pageLoader: pageLoader),
    );
  }

  void cancelTask(String mediaId, String key) {
    _cancelledKeys.add(_taskId(mediaId, key));
    _queue.removeWhere((t) => t.mediaId == mediaId && t.key == key);
    _syncDownloadNotification();
    notifyListeners();
  }

  void clearCompleted() {
    _queue.removeWhere((t) => t.status == DownloadTaskStatus.completed);
    notifyListeners();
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
    notifyListeners();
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

    final sorted = [...orderedChapters]
      ..sort((a, b) {
        final na = parseEpisodeNumber(a) ?? double.infinity;
        final nb = parseEpisodeNumber(b) ?? double.infinity;
        return na.compareTo(nb);
      });
    final idx = sorted.indexWhere((c) => chapterKey(c) == readKey);
    if (idx < 0) return;

    final targets = <String>[];
    if (mode == AutoDeleteReadMode.onRead) {
      targets.add(readKey);
    } else {
      final offset = mode == AutoDeleteReadMode.afterTwo ? 2 : 5;
      for (var i = 0; i <= idx - offset; i++) {
        targets.add(chapterKey(sorted[i]));
      }
    }

    for (final k in targets) {
      if (!entry.downloadedChapterKeys.contains(k)) continue;
      if (prefs.autoDeleteProtectBookmarked &&
          entry.bookmarkedChapterKeys.contains(k)) {
        continue;
      }
      await deleteDownloadedChapter(mediaId: mediaId, key: k, library: library);
    }
  }

  Future<void> _processQueue({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    _lastLibrary = library;
    _lastPrefs = prefs;
    _lastPageLoader = pageLoader;
    _ensureNotificationListener();
    if (_processing || _paused) return;
    _processing = true;
    var completedInBatch = 0;
    try {
      while (!_paused) {
        final nextIdx = _queue.indexWhere(
          (t) => t.status == DownloadTaskStatus.queued,
        );
        if (nextIdx < 0) break;

        if (prefs?.downloadWifiOnly == true) {
          final wifi = await NativePlatformService.instance.isWifiConnected();
          if (!wifi) {
            _queue[nextIdx].status = DownloadTaskStatus.paused;
            _queue[nextIdx].error = 'Waiting for Wi-Fi';
            _syncDownloadNotification(current: _queue[nextIdx]);
            notifyListeners();
            break;
          }
        }

        final task = _queue[nextIdx];
        final tid = _taskId(task.mediaId, task.key);
        _cancelledKeys.remove(tid);
        task.status = DownloadTaskStatus.downloading;
        task.error = null;
        _syncDownloadNotification(current: task);
        notifyListeners();

        File? tmpCbz;
        Directory? tmpFolder;
        try {
          final pages = pageLoader != null
              ? await pageLoader(task.episode)
              : await MahomiService.shared.getChapterPages(
                  task.episode,
                  prefs: _lastPrefs,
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
          notifyListeners();

          final dir = await _mediaDir(task.mediaId);
          if (!await dir.exists()) await dir.create(recursive: true);

          if (task.saveAsCbz) {
            final entries = <({String name, Uint8List bytes})>[];
            var totalBytes = 0;
            for (var i = 0; i < pages.length; i++) {
              if (_paused ||
                  _cancelledKeys.contains(tid) ||
                  !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final p = pages[i];
              final bytes = await _fetchPageBytes(p);
              if (_paused ||
                  _cancelledKeys.contains(tid) ||
                  !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final ext = _extFromUrl(p.url);
              final name = '${(i + 1).toString().padLeft(4, '0')}.$ext';
              entries.add((name: name, bytes: bytes));
              totalBytes += bytes.length;
              task.downloadedPages = i + 1;
              _syncDownloadNotification(current: task);
              notifyListeners();
            }
            final encoded = totalBytes > 512 * 1024
                ? await Isolate.run(() => _encodeCbz(entries))
                : _encodeCbz(entries);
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
              if (_paused ||
                  _cancelledKeys.contains(tid) ||
                  !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final p = pages[i];
              final bytes = await _fetchPageBytes(p);
              if (_paused ||
                  _cancelledKeys.contains(tid) ||
                  !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final ext = _extFromUrl(p.url);
              final file = File(
                '${tmpFolder.path}/${(i + 1).toString().padLeft(4, '0')}.$ext',
              );
              await file.writeAsBytes(bytes, flush: true);
              task.downloadedPages = i + 1;
              _syncDownloadNotification(current: task);
              notifyListeners();
            }
            await File('${tmpFolder.path}/meta.json').writeAsString(
              jsonEncode({
                'key': task.key,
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

          await _recordIndexEntry(
            mediaId: task.mediaId,
            key: task.key,
            episode: task.episode,
            mediaTitle: task.mediaTitle,
            saveAsCbz: task.saveAsCbz,
          );
          task.status = DownloadTaskStatus.completed;
          completedInBatch++;
          final currentEntry = library.stateFor(task.mediaId);
          if (currentEntry != null) {
            final canonical = canonicalChapterNumberKey(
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
          _syncDownloadNotification();
          notifyListeners();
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
            task.error = null;
          } else {
            task.status = DownloadTaskStatus.failed;
            task.error = friendlyErrorMessage(
              e,
              fallback: 'Download failed. Check your connection and retry.',
            );
          }
          _syncDownloadNotification();
          notifyListeners();
        }
      }
      if (!_paused && completedInBatch > 0 && activeCount == 0) {
        unawaited(NativePlatformService.instance.cancelDownloadNotification());
        unawaited(
          NativePlatformService.instance.showNotification(
            channelId: 'mangrin_updates',
            id: 41002,
            title: 'Downloads complete',
            body: completedInBatch == 1
                ? '1 chapter saved offline'
                : '$completedInBatch chapters saved offline',
          ),
        );
      }
    } finally {
      _processing = false;
      if (_restartRequested && !_paused) {
        _restartRequested = false;
        final lib = _lastLibrary;
        if (lib != null) {
          unawaited(
            _processQueue(
              library: lib,
              prefs: _lastPrefs,
              pageLoader: _lastPageLoader,
            ),
          );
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
