import '../models/media_format.dart';
import '../models/media_item.dart';

/// Contract for any metadata provider (AniList today, Mangrin service tomorrow).
abstract interface class MetadataSource {
  String get sourceId;
  bool get isConfigured;

  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  });

  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  });

  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  });
}
