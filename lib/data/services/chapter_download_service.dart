import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import '../models/source_models.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/native_platform_service.dart';
import '../../core/utils/chapter_utils.dart';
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
  })  : _httpClient = httpClient ?? http.Client(),
        _rootOverride = rootDirectoryOverride;

  static final ChapterDownloadService shared = ChapterDownloadService();

  final http.Client _httpClient;
  final Directory? _rootOverride;

  final List<ChapterDownloadTask> _queue = [];
  bool _processing = false;
  bool _paused = false;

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

  String _safeSlug(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
  }

  String _chapterHash(String key) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(key)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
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

  /// Returns `true` if a real non-empty `.cbz` or page folder exists on disk.
  Future<bool> isChapterDownloadedOnDisk(String mediaId, String key) async {
    final cbz = await _cbzFileFor(mediaId, key);
    if (await cbz.exists() && await cbz.length() > 32) return true;
    final folder = await _folderFor(mediaId, key);
    if (await folder.exists()) {
      final files = await folder.list().toList();
      if (files.any((e) => e is File && !e.path.endsWith('.json'))) {
        return true;
      }
    }
    return false;
  }

  /// Removes stale keys from `entry.downloadedChapterKeys` that have no actual
  /// downloaded files on disk (fixes fake "Downloaded" badges from `0.1.3`).
  Future<void> reconcileEntryDownloads(
    TrackedEntry entry,
    LibraryRepository library,
  ) async {
    if (entry.downloadedChapterKeys.isEmpty) return;
    final verified = <String>{};
    for (final key in entry.downloadedChapterKeys) {
      if (await isChapterDownloadedOnDisk(entry.id, key)) {
        verified.add(key);
      }
    }
    if (verified.length != entry.downloadedChapterKeys.length) {
      await library.upsertEntry(entry.copyWith(downloadedChapterKeys: verified));
    }
  }

  /// Loads offline page bytes from `.cbz` or image folder, or `null` if absent.
  Future<List<Uint8List>?> loadLocalChapterPages(
    String mediaId,
    String key,
  ) async {
    final cbz = await _cbzFileFor(mediaId, key);
    if (await cbz.exists() && await cbz.length() > 32) {
      try {
        final raw = await cbz.readAsBytes();
        final archive = ZipDecoder().decodeBytes(raw);
        final imageFiles = archive.files
            .where((f) => f.isFile && _isImageFile(f.name))
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
        if (imageFiles.isNotEmpty) {
          return imageFiles
              .map((f) => Uint8List.fromList(f.content as List<int>))
              .toList(growable: false);
        }
      } catch (_) {}
    }

    final folder = await _folderFor(mediaId, key);
    if (await folder.exists()) {
      final files = (await folder.list().toList())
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
    if (await isChapterDownloadedOnDisk(entry.id, key)) {
      if (!entry.downloadedChapterKeys.contains(key)) {
        await library.upsertEntry(
          entry.copyWith(
            downloadedChapterKeys: {...entry.downloadedChapterKeys, key},
          ),
        );
      }
      return;
    }
    final existing = taskFor(entry.id, key);
    if (existing != null &&
        (existing.status == DownloadTaskStatus.queued ||
            existing.status == DownloadTaskStatus.downloading)) {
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
      ),
    );
    notifyListeners();
    unawaited(
      _processQueue(
        library: library,
        prefs: prefs,
        pageLoader: pageLoader,
      ),
    );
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
    notifyListeners();
    unawaited(
      _processQueue(
        library: library,
        prefs: prefs,
        pageLoader: pageLoader,
      ),
    );
  }

  void cancelTask(String mediaId, String key) {
    _queue.removeWhere((t) => t.mediaId == mediaId && t.key == key);
    notifyListeners();
  }

  void clearCompleted() {
    _queue.removeWhere((t) => t.status == DownloadTaskStatus.completed);
    notifyListeners();
  }

  Future<void> deleteDownloadedChapter({
    required String mediaId,
    required String key,
    required LibraryRepository library,
  }) async {
    cancelTask(mediaId, key);
    final cbz = await _cbzFileFor(mediaId, key);
    if (await cbz.exists()) await cbz.delete();
    final folder = await _folderFor(mediaId, key);
    if (await folder.exists()) await folder.delete(recursive: true);
    final entry = library.entryFor(mediaId);
    if (entry != null && entry.downloadedChapterKeys.contains(key)) {
      await library.upsertEntry(
        entry.copyWith(
          downloadedChapterKeys: {...entry.downloadedChapterKeys}..remove(key),
        ),
      );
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
    final entry = library.entryFor(mediaId);
    if (entry == null || entry.downloadedChapterKeys.isEmpty) return;

    final idx = orderedChapters.indexWhere((c) => chapterKey(c) == readKey);
    if (idx < 0) return;

    final targets = <String>[];
    if (mode == AutoDeleteReadMode.onRead) {
      targets.add(readKey);
    } else {
      final offset = mode == AutoDeleteReadMode.afterTwo ? 2 : 5;
      for (var i = 0; i <= idx - offset; i++) {
        targets.add(chapterKey(orderedChapters[i]));
      }
    }

    for (final k in targets) {
      if (!entry.downloadedChapterKeys.contains(k)) continue;
      if (prefs.autoDeleteProtectBookmarked &&
          entry.bookmarkedChapterKeys.contains(k)) {
        continue;
      }
      await deleteDownloadedChapter(
        mediaId: mediaId,
        key: k,
        library: library,
      );
    }
  }

  Future<void> _processQueue({
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    Future<List<PageUrl>> Function(DEpisode)? pageLoader,
  }) async {
    if (_processing || _paused) return;
    _processing = true;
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
            notifyListeners();
            break;
          }
        }

        final task = _queue[nextIdx];
        task.status = DownloadTaskStatus.downloading;
        task.error = null;
        notifyListeners();

        try {
          final pages = pageLoader != null
              ? await pageLoader(task.episode)
              : await MahomiService.shared.getChapterPages(task.episode);
          if (pages.isEmpty) {
            throw StateError('No pages found');
          }
          task.totalPages = pages.length;
          task.downloadedPages = 0;
          notifyListeners();

          final dir = await _mediaDir(task.mediaId);
          if (!await dir.exists()) await dir.create(recursive: true);

          if (task.saveAsCbz) {
            final archive = Archive();
            for (var i = 0; i < pages.length; i++) {
              if (_paused || !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final p = pages[i];
              final bytes = await _fetchPageBytes(p);
              final ext = _extFromUrl(p.url);
              final name = '${(i + 1).toString().padLeft(4, '0')}.$ext';
              archive.addFile(ArchiveFile(name, bytes.length, bytes));
              task.downloadedPages = i + 1;
              notifyListeners();
            }
            final encoded = ZipEncoder().encode(archive);
            final outFile = await _cbzFileFor(task.mediaId, task.key);
            final tmpFile = File('${outFile.path}.part');
            await tmpFile.writeAsBytes(encoded, flush: true);
            await tmpFile.rename(outFile.path);
          } else {
            final folder = await _folderFor(task.mediaId, task.key);
            if (!await folder.exists()) await folder.create(recursive: true);
            for (var i = 0; i < pages.length; i++) {
              if (_paused || !_queue.contains(task)) {
                throw StateError('Download paused');
              }
              final p = pages[i];
              final bytes = await _fetchPageBytes(p);
              final ext = _extFromUrl(p.url);
              final file = File(
                '${folder.path}/${(i + 1).toString().padLeft(4, '0')}.$ext',
              );
              await file.writeAsBytes(bytes, flush: true);
              task.downloadedPages = i + 1;
              notifyListeners();
            }
            await File('${folder.path}/meta.json').writeAsString(
              jsonEncode({
                'key': task.key,
                'name': task.episode.name,
                'number': task.episode.episodeNumber,
              }),
            );
          }

          task.status = DownloadTaskStatus.completed;
          final currentEntry = library.entryFor(task.mediaId);
          if (currentEntry != null) {
            await library.upsertEntry(
              currentEntry.copyWith(
                downloadedChapterKeys: {
                  ...currentEntry.downloadedChapterKeys,
                  task.key,
                },
              ),
            );
          }
          notifyListeners();
        } catch (e) {
          if (_paused && task.status != DownloadTaskStatus.completed) {
            task.status = DownloadTaskStatus.paused;
          } else if (_queue.contains(task)) {
            task.status = DownloadTaskStatus.failed;
            task.error = e.toString().replaceFirst('Exception: ', '');
          }
          notifyListeners();
        }
      }
    } finally {
      _processing = false;
    }
  }

  Future<Uint8List> _fetchPageBytes(PageUrl page) async {
    final uri = Uri.parse(page.url.trim());
    final resp = await _httpClient
        .get(uri, headers: page.headers)
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode}');
    }
    if (resp.bodyBytes.isEmpty) {
      throw Exception('Empty image response');
    }
    final processor = page.process;
    if (processor != null) {
      return processor(resp.bodyBytes);
    }
    return resp.bodyBytes;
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
