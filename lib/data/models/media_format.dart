/// Sequential art format supported by Mangrin.
enum MediaFormat {
  manga('Manga', 'MANGA'),
  manhwa('Manhwa', 'MANHWA'),
  webtoon('Webtoon', 'WEBTOON'),
  comic('Comic', 'COMIC'),
  novel('Novel', 'NOVEL');

  const MediaFormat(this.label, this.shortTag);

  final String label;
  final String shortTag;

  static MediaFormat fromKey(String? key) {
    return MediaFormat.values.firstWhere(
      (value) => value.name == key || value.shortTag == key?.toUpperCase(),
      orElse: () => MediaFormat.manga,
    );
  }

  /// Classifies AniList manga records accurately using countryOfOrigin & tags.
  static MediaFormat fromAniList({
    required String? format,
    required String? countryOfOrigin,
    List<String> tags = const [],
  }) {
    if (format == 'NOVEL') return MediaFormat.novel;
    final lowerTags = tags.map((t) => t.toLowerCase()).toSet();
    if (countryOfOrigin == 'KR') return MediaFormat.manhwa;
    if (countryOfOrigin == 'CN' || countryOfOrigin == 'TW') {
      return MediaFormat.webtoon;
    }
    if (lowerTags.contains('webtoon')) return MediaFormat.webtoon;
    return MediaFormat.manga;
  }
}
