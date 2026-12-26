import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/source_models.dart';

enum DownloadTaskStatus { queued, downloading, paused, completed, failed }

/// Serialized download queue item supporting persistence across restarts and
/// per-task source/loader isolation across concurrent titles.
class ChapterDownloadTask {
  ChapterDownloadTask({
    required this.mediaId,
    required this.mediaTitle,
    required this.episode,
    required this.key,
    required this.saveAsCbz,
    this.canonicalKey,
    this.sourceId,
    this.pageLoader,
    this.status = DownloadTaskStatus.queued,
    this.downloadedPages = 0,
    this.totalPages = 0,
    this.error,
  });

  final String mediaId;
  final String mediaTitle;
  final DEpisode episode;
  final String key;
  final String? canonicalKey;
  final String? sourceId;
  final bool saveAsCbz;
  final Future<List<PageUrl>> Function(DEpisode)? pageLoader;
  DownloadTaskStatus status;
  int downloadedPages;
  int totalPages;
  String? error;

  double get progress =>
      totalPages <= 0 ? 0.0 : (downloadedPages / totalPages).clamp(0.0, 1.0);

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'mediaTitle': mediaTitle,
        'key': key,
        if (canonicalKey != null) 'canonicalKey': canonicalKey,
        if (sourceId != null) 'sourceId': sourceId,
        'saveAsCbz': saveAsCbz,
        'status': status.name,
        'downloadedPages': downloadedPages,
        'totalPages': totalPages,
        if (error != null) 'error': error,
        'episode': {
          'episodeNumber': episode.episodeNumber,
          'name': episode.name,
          'url': episode.url,
          'scanlator': episode.scanlator,
          'language': episode.language,
          'dateUpload': episode.dateUpload,
          'altScanlators': episode.altScanlators,
        },
      };

  static ChapterDownloadTask? fromJson(Map<String, dynamic> json) {
    final mediaId = json['mediaId']?.toString() ?? '';
    final key = json['key']?.toString() ?? '';
    final epRaw = json['episode'];
    if (mediaId.isEmpty || key.isEmpty || epRaw is! Map) return null;
    final ep = Map<String, dynamic>.from(epRaw);
    final rawStatus = json['status']?.toString() ?? '';
    var status = DownloadTaskStatus.values.firstWhere(
      (s) => s.name == rawStatus,
      orElse: () => DownloadTaskStatus.paused,
    );
    var error = json['error']?.toString();
    if (status == DownloadTaskStatus.downloading ||
        status == DownloadTaskStatus.queued) {
      status = DownloadTaskStatus.paused;
      error ??= 'Interrupted — tap Resume';
    }
    return ChapterDownloadTask(
      mediaId: mediaId,
      mediaTitle: json['mediaTitle']?.toString() ?? mediaId,
      episode: DEpisode(
        episodeNumber: ep['episodeNumber']?.toString() ?? '',
        name: ep['name']?.toString(),
        url: ep['url']?.toString(),
        scanlator: ep['scanlator']?.toString(),
        language: ep['language']?.toString(),
        dateUpload: ep['dateUpload']?.toString(),
        altScanlators: (ep['altScanlators'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
      ),
      key: key,
      canonicalKey: json['canonicalKey']?.toString(),
      sourceId: json['sourceId']?.toString(),
      saveAsCbz: json['saveAsCbz'] as bool? ?? true,
      status: status,
      downloadedPages: 0,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 0,
      error: error,
    );
  }
}

/// Encodes ordered image entries into a CBZ (ZIP) archive.
List<int> encodeCbzArchive(List<({String name, Uint8List bytes})> entries) {
  final archive = Archive();
  for (final entry in entries) {
    archive.addFile(ArchiveFile(entry.name, entry.bytes.length, entry.bytes));
  }
  return ZipEncoder().encode(archive);
}

/// Decodes sorted image pages from raw CBZ archive bytes, or `null` if empty.
List<Uint8List>? decodeCbzPages(Uint8List raw) {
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
