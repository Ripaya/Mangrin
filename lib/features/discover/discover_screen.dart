import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/media_format.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../shared/widgets/editorial_widgets.dart';
import '../shared/widgets/manual_add_sheet.dart';

/// Discover & search screen powered by MetadataRepository (AniList GraphQL).
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    required this.metadata,
    required this.library,
  });

  final MetadataRepository metadata;
  final LibraryRepository library;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  MediaFormat? _selectedFormat;
  List<MediaItem> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadItems({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await widget.metadata.search(
        _searchController.text,
        formatFilter: _selectedFormat,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _items = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _loadItems);
  }

  Future<void> _quickTrack(MediaItem item, ReadingStatus status) async {
    await widget.library.trackMedia(item, status: status);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added "${item.title}" to ${status.label}'),
      ),
    );
  }

  void _showMediaPreview(MediaItem item) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CoverThumbnail(
                    title: item.title,
                    imageUrl: item.coverUrl,
                    width: 74,
                    height: 108,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            FormatBadge(format: item.format),
                            const SizedBox(width: 6),
                            Text(
                              item.publishingStatus.label,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.title,
                          style: const TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                        if (item.subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.subtitle!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          [
                            if (item.totalChapters != null)
                              '${item.totalChapters} chapters',
                            if (item.averageScore != null)
                              '★ ${item.averageScore!.toStringAsFixed(1)}',
                          ].join('  •  '),
                          style: TextStyle(
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (item.genres.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: item.genres
                      .take(6)
                      .map(
                        (g) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            g,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (item.synopsis != null && item.synopsis!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  item.synopsis!,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: scheme.onSurface,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        _quickTrack(item, ReadingStatus.reading);
                      },
                      child: const Text('Start Reading'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        _quickTrack(item, ReadingStatus.planToRead);
                      },
                      child: const Text('Plan to Read'),
                    ),
                  ),
                ],
              ),
              if (item.siteUrl != null) ...[
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: () => launchUrl(
                      Uri.parse(item.siteUrl!),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('Open on AniList ↗'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Discover'),
            const SizedBox(width: 8),
            Text(
              'via ${widget.metadata.activeSourceLabel}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () =>
                ManualAddSheet.show(context, library: widget.library),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Comic'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              onSubmitted: (_) => _loadItems(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search manga, manhwa, webtoons...',
                prefixIcon: const Icon(Icons.search, size: 19),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _loadItems();
                        },
                        icon: const Icon(Icons.close, size: 18),
                      )
                    : null,
              ),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                FilterPill(
                  label: 'All Trending',
                  selected: _selectedFormat == null,
                  onTap: () {
                    setState(() => _selectedFormat = null);
                    _loadItems();
                  },
                ),
                const SizedBox(width: 8),
                for (final format in [
                  MediaFormat.manga,
                  MediaFormat.manhwa,
                  MediaFormat.webtoon,
                  MediaFormat.novel,
                ]) ...[
                  FilterPill(
                    label: format.label,
                    selected: _selectedFormat == format,
                    onTap: () {
                      setState(() {
                        _selectedFormat =
                            _selectedFormat == format ? null : format;
                      });
                      _loadItems();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.library,
              builder: (context, _) {
                if (_loading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (_error != null) {
                  return EmptyStateView(
                    icon: Icons.cloud_off_outlined,
                    title: 'Could not reach AniList',
                    message: _error!,
                    primaryAction: FilledButton(
                      onPressed: () => _loadItems(forceRefresh: true),
                      child: const Text('Retry'),
                    ),
                    secondaryAction: OutlinedButton(
                      onPressed: () =>
                          ManualAddSheet.show(context, library: widget.library),
                      child: const Text('Add Manually'),
                    ),
                  );
                }
                if (_items.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.search_off,
                    title: 'No results found',
                    message:
                        'Try a broader title or add a Western Comic / Indie Webtoon manually.',
                    primaryAction: OutlinedButton(
                      onPressed: () =>
                          ManualAddSheet.show(context, library: widget.library),
                      child: const Text('Add Custom Title'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => _loadItems(forceRefresh: true),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final tracked = widget.library.entryFor(item.id);

                      return Card(
                        child: InkWell(
                          onTap: () => _showMediaPreview(item),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                CoverThumbnail(
                                  title: item.title,
                                  imageUrl: item.coverUrl,
                                  width: 54,
                                  height: 78,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          FormatBadge(format: item.format),
                                          const SizedBox(width: 6),
                                          Text(
                                            item.publishingStatus.label,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                          if (item.averageScore != null) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              '★ ${item.averageScore!.toStringAsFixed(1)}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          height: 1.25,
                                        ),
                                      ),
                                      if (item.genres.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          item.genres.take(3).join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                if (tracked != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: scheme.tertiary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: scheme.tertiary
                                            .withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Text(
                                      tracked.status.shortLabel,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.tertiary,
                                      ),
                                    ),
                                  )
                                else
                                  OutlinedButton(
                                    onPressed: () =>
                                        _quickTrack(item, ReadingStatus.reading),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 8),
                                      minimumSize: const Size(0, 36),
                                    ),
                                    child: const Text('+ Track'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
