part of '../chapter_download_service.dart';

/// On-disk CBZ/folder storage, canonical index management, legacy backfill,
/// and offline episode resolution for [ChapterDownloadService].
extension ChapterDownloadStorageX on ChapterDownloadService {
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
    String? sourceId,
    required bool saveAsCbz,
  }) async {
    final index = await _readIndex(mediaId);
    final canonical = canonicalChapterNumberKey(episode, title: mediaTitle);
    // Never replace an already-verified download for the same canonical chapter
    // number from another source — the user must delete it first to swap.
    if (canonical != null && canonical.isNotEmpty) {
      for (final existing in index.values) {
        if (existing['key'] == key) continue;
        if (existing['canonicalKey'] == canonical) {
          final existingKey = existing['key']?.toString();
          if (existingKey != null &&
              existingKey.isNotEmpty &&
              await _hasExactFileOnDisk(mediaId, existingKey)) {
            return;
          }
        }
      }
    }
    index[key] = {
      'key': key,
      'canonicalKey': ?canonical,
      'sourceId': ?sourceId,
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

  /// Scans unindexed folder downloads on disk (e.g. from older app versions)
  /// and backfills `index.json` with their canonical chapter keys so source
  /// switches always detect and preserve them.
  Future<Map<String, Map<String, dynamic>>> _backfillLegacyIndex(
    String mediaId,
    Map<String, Map<String, dynamic>> index, {
    String? mediaTitle,
  }) async {
    var changed = false;
    try {
      final dir = await _mediaDir(mediaId);
      if (!await dir.exists()) return index;
      final knownHashes = <String>{
        for (final k in index.keys) _chapterHash(k),
      };
      await for (final entity in dir.list()) {
        if (entity is! Directory) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name.endsWith('.part') || knownHashes.contains(name)) continue;
        final metaFile = File('${entity.path}/meta.json');
        if (!await metaFile.exists()) continue;
        final files = await entity.list().toList();
        if (!files.any((f) => f is File && _isImageFile(f.path))) continue;
        final decoded = jsonDecode(await metaFile.readAsString());
        if (decoded is! Map) continue;
        final key = decoded['key']?.toString() ?? '';
        if (key.isEmpty || index.containsKey(key)) continue;
        final expectedHash = _chapterHash(key);
        if (name != expectedHash) {
          final canonicalDir = Directory('${dir.path}/$expectedHash');
          if (!await canonicalDir.exists()) {
            try {
              await entity.rename(canonicalDir.path);
            } catch (_) {
              continue;
            }
          } else {
            continue;
          }
        }
        final epNum = decoded['number']?.toString() ?? '';
        final epName = decoded['name']?.toString();
        final ep = DEpisode(
          episodeNumber: epNum,
          name: epName,
          url: key,
        );
        final canonical =
            decoded['canonicalKey']?.toString() ??
            canonicalChapterNumberKey(ep, title: mediaTitle);
        index[key] = {
          'key': key,
          'canonicalKey': ?canonical,
          'episodeNumber': epNum,
          'name': ?epName,
          'url': key,
          'saveAsCbz': false,
          'downloadedAt': DateTime.now().toIso8601String(),
        };
        knownHashes.add(expectedHash);
        changed = true;
      }
      if (changed) {
        await _writeIndex(mediaId, index);
      }
    } catch (_) {}
    return index;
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

    Future<String?> findByCanonical(
      Map<String, Map<String, dynamic>> index,
    ) async {
      for (final item in index.values) {
        if (item['canonicalKey'] != canonicalKey) continue;
        final storedKey = item['key']?.toString();
        if (storedKey != null &&
            storedKey.isNotEmpty &&
            await _hasExactFileOnDisk(mediaId, storedKey)) {
          return storedKey;
        }
      }
      return null;
    }

    var index = await _readIndex(mediaId);
    final match = await findByCanonical(index);
    if (match != null) return match;
    index = await _backfillLegacyIndex(mediaId, index);
    return findByCanonical(index);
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

  /// Returns the exact count of verified downloaded chapters on disk for
  /// [mediaId], avoiding double-counting when both exact and canonical keys
  /// exist in `TrackedEntry.downloadedChapterKeys`.
  Future<int> countDownloadedChapters(String mediaId) async {
    final index = await _readIndex(mediaId);
    if (index.isEmpty) return 0;
    var count = 0;
    for (final item in index.values) {
      final storedKey = item['key']?.toString();
      if (storedKey == null || storedKey.isEmpty) continue;
      if (await _hasExactFileOnDisk(mediaId, storedKey)) count++;
    }
    return count;
  }

  /// Lists all verified downloaded chapters stored on disk for [mediaId],
  /// sorted in canonical ascending order so they can be browsed and read 100%
  /// offline with no network or source binding.
  Future<List<DEpisode>> listDownloadedEpisodes(
    String mediaId, {
    String? title,
  }) async {
    var index = await _readIndex(mediaId);
    index = await _backfillLegacyIndex(mediaId, index, mediaTitle: title);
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
    var index = await _readIndex(entry.id);
    index = await _backfillLegacyIndex(
      entry.id,
      index,
      mediaTitle: entry.media.title,
    );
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
            ? await Isolate.run(() => decodeCbzPages(raw))
            : decodeCbzPages(raw);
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

  bool _isImageFile(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.avif');
  }

}
