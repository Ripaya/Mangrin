import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../models/source_models.dart';

/// Cached chapter listing and language/scanlator metadata for a Stack entry.
class CachedStackChapters {
  const CachedStackChapters({
    required this.chapters,
    required this.language,
    required this.availableLanguages,
    required this.scanlators,
    required this.cachedAt,
    this.matchedId,
    this.matchedTitle,
    this.matchedUrl,
    this.matchedSlug,
    this.sourceId,
    this.sourceName,
    this.sourceBaseUrl,
    this.primaryScanlator,
    this.primaryScanlatorMaxChapter,
    this.continuationScanlators = const [],
    this.scanlatorChapterCounts = const {},
    this.confirmedChapterCount,
    this.chapterCountFromSource = false,
  });

  final List<DEpisode> chapters;
  final String language;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final DateTime cachedAt;
  final String? matchedId;
  final String? matchedTitle;
  final String? matchedUrl;
  final String? matchedSlug;
  final String? sourceId;
  final String? sourceName;
  final String? sourceBaseUrl;
  final String? primaryScanlator;
  final double? primaryScanlatorMaxChapter;
  final List<String> continuationScanlators;
  final Map<String, int> scanlatorChapterCounts;
  final int? confirmedChapterCount;
  final bool chapterCountFromSource;

  bool isOlderThan(Duration maxAge, {DateTime? now}) =>
      (now ?? DateTime.now()).difference(cachedAt) > maxAge;

  Map<String, dynamic> toJson() => {
        'language': language,
        'availableLanguages': availableLanguages,
        'scanlators': scanlators,
        'cachedAt': cachedAt.toIso8601String(),
        if (matchedId != null) 'matchedId': matchedId,
        if (matchedTitle != null) 'matchedTitle': matchedTitle,
        if (matchedUrl != null) 'matchedUrl': matchedUrl,
        if (matchedSlug != null) 'matchedSlug': matchedSlug,
        if (sourceId != null) 'sourceId': sourceId,
        if (sourceName != null) 'sourceName': sourceName,
        if (sourceBaseUrl != null) 'sourceBaseUrl': sourceBaseUrl,
        if (primaryScanlator != null) 'primaryScanlator': primaryScanlator,
        if (primaryScanlatorMaxChapter != null)
          'primaryScanlatorMaxChapter': primaryScanlatorMaxChapter,
        if (continuationScanlators.isNotEmpty)
          'continuationScanlators': continuationScanlators,
        if (scanlatorChapterCounts.isNotEmpty)
          'scanlatorChapterCounts': scanlatorChapterCounts,
        if (confirmedChapterCount != null)
          'confirmedChapterCount': confirmedChapterCount,
        if (chapterCountFromSource) 'chapterCountFromSource': true,
        'chapters': chapters
            .map(
              (c) => {
                'episodeNumber': c.episodeNumber,
                'name': c.name,
                'url': c.url,
                'scanlator': c.scanlator,
                'language': c.language,
                'dateUpload': c.dateUpload,
                'altScanlators': c.altScanlators,
              },
            )
            .toList(),
      };

  static CachedStackChapters? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final rawChapters = json['chapters'];
    if (rawChapters is! List) return null;
    final chapters = <DEpisode>[];
    for (final raw in rawChapters) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      chapters.add(
        DEpisode(
          episodeNumber: map['episodeNumber']?.toString() ?? '',
          name: map['name']?.toString(),
          url: map['url']?.toString(),
          scanlator: map['scanlator']?.toString(),
          language: map['language']?.toString(),
          dateUpload: map['dateUpload']?.toString(),
          altScanlators: (map['altScanlators'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(growable: false),
        ),
      );
    }
    final rawCounts = json['scanlatorChapterCounts'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        if (v is num) counts[k.toString()] = v.toInt();
      });
    }
    return CachedStackChapters(
      chapters: chapters,
      language: json['language']?.toString() ?? 'en',
      availableLanguages:
          (json['availableLanguages'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      scanlators: (json['scanlators'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      cachedAt:
          DateTime.tryParse(json['cachedAt']?.toString() ?? '') ?? DateTime.now(),
      matchedId: json['matchedId']?.toString(),
      matchedTitle: json['matchedTitle']?.toString(),
      matchedUrl: json['matchedUrl']?.toString(),
      matchedSlug: json['matchedSlug']?.toString(),
      sourceId: json['sourceId']?.toString(),
      sourceName: json['sourceName']?.toString(),
      sourceBaseUrl: json['sourceBaseUrl']?.toString(),
      primaryScanlator: json['primaryScanlator']?.toString(),
      primaryScanlatorMaxChapter:
          (json['primaryScanlatorMaxChapter'] as num?)?.toDouble(),
      continuationScanlators:
          (json['continuationScanlators'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      scanlatorChapterCounts: counts,
      confirmedChapterCount: (json['confirmedChapterCount'] as num?)?.toInt(),
      chapterCountFromSource: json['chapterCountFromSource'] == true,
    );
  }
}

/// Disk-backed cache storing chapter lists, available languages, and scanlators
/// for titles saved in the user's Stack so Stack content stays accessible offline
/// and opens instantaneously.
class StackContentCache extends ChangeNotifier {
  StackContentCache({Directory? rootDirectoryOverride})
      : _rootOverride = rootDirectoryOverride;

  static final StackContentCache shared = StackContentCache();

  final Directory? _rootOverride;
  final Map<String, CachedStackChapters> _memory = {};
  final Map<String, Future<CachedStackChapters?>> _inFlight = {};
  final Map<String, int> _keyGeneration = {};
  int _clearGeneration = 0;

  String _fileKey(String mediaId) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(mediaId)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  Future<Directory> _cacheDir() async {
    if (_rootOverride != null) return _rootOverride;
    final base = await getApplicationDocumentsDirectory();
    return Directory('${base.path}/stack_cache');
  }

  Future<Directory> _dir() async {
    final dir = await _cacheDir();
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory?> _existingDir() async {
    try {
      final dir = await _cacheDir();
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  Future<File> _fileFor(String mediaId) async {
    final dir = await _dir();
    return File('${dir.path}/${_fileKey(mediaId)}.json');
  }

  Future<File?> _existingFileFor(String mediaId) async {
    final dir = await _existingDir();
    if (dir == null) return null;
    return File('${dir.path}/${_fileKey(mediaId)}.json');
  }

  CachedStackChapters? peek(String mediaId) => _memory[mediaId];

  Future<CachedStackChapters?> get(String mediaId) async {
    final mem = _memory[mediaId];
    if (mem != null) return mem;
    final pending = _inFlight[mediaId];
    if (pending != null) return pending;
    final future = _loadFromDisk(mediaId);
    _inFlight[mediaId] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[mediaId], future)) {
        _inFlight.remove(mediaId);
      }
    }
  }

  Future<CachedStackChapters?> _loadFromDisk(String mediaId) async {
    final startClearGen = _clearGeneration;
    final startKeyGen = _keyGeneration[mediaId] ?? 0;
    try {
      final file = await _existingFileFor(mediaId);
      if (file == null || !await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.isEmpty) return null;
      final parsed = CachedStackChapters.fromJson(
        jsonDecode(raw) as Map<String, dynamic>?,
      );
      if (parsed != null &&
          startClearGen == _clearGeneration &&
          startKeyGen == (_keyGeneration[mediaId] ?? 0)) {
        _memory[mediaId] = parsed;
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> put(String mediaId, CachedStackChapters entry) async {
    _keyGeneration[mediaId] = (_keyGeneration[mediaId] ?? 0) + 1;
    _memory[mediaId] = entry;
    File? tmp;
    try {
      final file = await _fileFor(mediaId);
      tmp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await tmp.writeAsString(jsonEncode(entry.toJson()), flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      if (tmp != null) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  Future<void> remove(String mediaId) async {
    _keyGeneration[mediaId] = (_keyGeneration[mediaId] ?? 0) + 1;
    _memory.remove(mediaId);
    _inFlight.remove(mediaId);
    try {
      final file = await _existingFileFor(mediaId);
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> clearAll() async {
    _clearGeneration++;
    _keyGeneration.clear();
    _memory.clear();
    _inFlight.clear();
    try {
      final dir = await _existingDir();
      if (dir != null) await dir.delete(recursive: true);
    } catch (_) {}
    notifyListeners();
  }
}
