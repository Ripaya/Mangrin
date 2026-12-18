import '../models/media_format.dart';
import '../models/media_item.dart';
import 'metadata_source.dart';

/// Placeholder adapter for the upcoming custom Mangrin personalization service.
///
/// Once the Mangrin backend is deployed, this source will provide unified
/// metadata across Manga, Manhwa, Webtoons, and Western/Indie Comics, plus
/// personalized discovery feeds—without requiring UI changes.
class MangrinCustomSource implements MetadataSource {
  const MangrinCustomSource({this.baseUrl});

  final String? baseUrl;

  @override
  String get sourceId => 'mangrin_service';

  @override
  bool get isConfigured => baseUrl != null && baseUrl!.isNotEmpty;

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    throw UnimplementedError(
      'Mangrin custom service is scheduled for a post-alpha release.',
    );
  }

  @override
  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    throw UnimplementedError(
      'Mangrin custom service is scheduled for a post-alpha release.',
    );
  }

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async {
    throw UnimplementedError(
      'Mangrin custom service is scheduled for a post-alpha release.',
    );
  }
}
