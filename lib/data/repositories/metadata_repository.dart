import '../models/media_format.dart';
import '../models/media_item.dart';
import '../sources/anilist_source.dart';
import '../sources/mangrin_custom_source.dart';
import '../sources/metadata_source.dart';

/// Unified metadata repository abstracting AniList and future Mangrin service.
class MetadataRepository {
  MetadataRepository({
    MetadataSource? primarySource,
    MangrinCustomSource? customSource,
  })  : _anilist = primarySource ?? AniListSource(),
        _customSource = customSource ?? const MangrinCustomSource();

  final MetadataSource _anilist;
  final MangrinCustomSource _customSource;

  final Map<String, List<MediaItem>> _cache = {};

  MetadataSource get _activeSource =>
      _customSource.isConfigured ? _customSource : _anilist;

  String get activeSourceLabel =>
      _customSource.isConfigured ? 'Mangrin Service' : 'AniList';

  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    final key = 'trending:${formatFilter?.name ?? 'all'}';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    final items = await _activeSource.fetchTrending(formatFilter: formatFilter);
    _cache[key] = items;
    return items;
  }

  Future<List<MediaItem>> fetchSorted({
    required List<String> sort,
    int perPage = 24,
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    final key = 'sorted:${sort.join(',')}:${formatFilter?.name ?? 'all'}:$perPage';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    final items = await _activeSource.fetchSorted(
      sort: sort,
      formatFilter: formatFilter,
      perPage: perPage,
    );
    _cache[key] = items;
    return items;
  }

  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    bool forceRefresh = false,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return fetchTrending(
        formatFilter: formatFilter,
        forceRefresh: forceRefresh,
      );
    }

    final key = 'search:${formatFilter?.name ?? 'all'}:$normalized';
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    final items = await _activeSource.search(
      query,
      formatFilter: formatFilter,
    );
    _cache[key] = items;
    return items;
  }
}
