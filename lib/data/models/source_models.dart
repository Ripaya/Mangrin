import 'dart:typed_data';

enum ItemType { manga, anime, novel }

/// Lightweight native source descriptor replacing `dartotsu_extension_bridge`.
class Source {
  const Source({
    this.id,
    this.name,
    this.baseUrl,
    this.lang,
    this.itemType = ItemType.manga,
  });

  final String? id;
  final String? name;
  final String? baseUrl;
  final String? lang;
  final ItemType itemType;
}

/// Lightweight search result item for matching Mahomi candidates.
class DMedia {
  const DMedia({
    this.title,
    this.url,
  });

  final String? title;
  final String? url;
}

/// Lightweight chapter model with explicit `scanlator` and `language` splits.
class DEpisode {
  DEpisode({
    this.episodeNumber = '',
    this.name,
    this.url,
    this.scanlator,
    this.language,
    this.dateUpload,
    this.altScanlators = const [],
  });

  final String episodeNumber;
  final String? name;
  final String? url;
  final String? scanlator;
  final String? language;
  final String? dateUpload;
  final List<String> altScanlators;
}

/// Lightweight page image descriptor.
class PageUrl {
  const PageUrl(
    this.url, {
    this.headers,
    this.process,
  });

  final String url;
  final Map<String, String>? headers;
  final Future<Uint8List> Function(Uint8List bytes)? process;
}
