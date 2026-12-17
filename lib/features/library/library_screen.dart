import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../../data/models/media_format.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/library_repository.dart';
import '../shared/widgets/editorial_widgets.dart';
import '../shared/widgets/entry_detail_sheet.dart';
import '../shared/widgets/manual_add_sheet.dart';

/// Main personal library screen with status/format/tag filters and +1 tracking.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.library,
    required this.onOpenDiscover,
  });

  final LibraryRepository library;
  final VoidCallback onOpenDiscover;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  ReadingStatus? _selectedStatus;
  MediaFormat? _selectedFormat;
  String? _selectedTag;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<TrackedEntry> _filteredEntries(List<TrackedEntry> all) {
    final q = _searchQuery.trim().toLowerCase();
    return all.where((entry) {
      if (_selectedStatus != null && entry.status != _selectedStatus) {
        return false;
      }
      if (_selectedFormat != null && entry.media.format != _selectedFormat) {
        return false;
      }
      if (_selectedTag != null && !entry.customTags.contains(_selectedTag)) {
        return false;
      }
      if (q.isNotEmpty) {
        final inTitle = entry.media.title.toLowerCase().contains(q);
        final inSub =
            (entry.media.subtitle ?? '').toLowerCase().contains(q);
        final inTags =
            entry.customTags.any((t) => t.toLowerCase().contains(q));
        if (!inTitle && !inSub && !inTags) return false;
      }
      return true;
    }).toList();
  }

  void _showAboutDialog(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mangrin ${AppConstants.appVersion}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Minimal reading tracker for Manga, Manhwa, Webtoons, and Comics.',
              style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            const Text(
              'Active Data Sources (Alpha):',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '• Local Storage (On-device, no account needed)\n'
              '• AniList GraphQL (Discovery & Metadata)\n'
              '• MyAnimeList RSS (News & Updates)\n'
              '• Mangrin Custom Service (Planned next)',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = MediaQuery.platformBrightnessOf(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Mangrin'),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                AppConstants.appVersion,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Toggle Light/Dark theme',
            onPressed: () => widget.library.cycleThemeMode(brightness),
            icon: Icon(
              Theme.of(context).brightness == Brightness.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 21,
            ),
          ),
          IconButton(
            tooltip: 'Add custom comic or webtoon',
            onPressed: () =>
                ManualAddSheet.show(context, library: widget.library),
            icon: const Icon(Icons.add_circle_outline, size: 22),
          ),
          IconButton(
            tooltip: 'About Mangrin',
            onPressed: () => _showAboutDialog(context),
            icon: const Icon(Icons.info_outline, size: 21),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          if (!widget.library.isLoaded) {
            return const Center(child: CircularProgressIndicator());
          }

          final allEntries = widget.library.entries;
          final filtered = _filteredEntries(allEntries);
          final tags = widget.library.allCustomTags;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search your library...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.close, size: 18),
                          )
                        : null,
                  ),
                ),
              ),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    FilterPill(
                      label: 'All',
                      count: widget.library.countForStatus(null),
                      selected: _selectedStatus == null,
                      onTap: () => setState(() => _selectedStatus = null),
                    ),
                    const SizedBox(width: 8),
                    for (final status in ReadingStatus.values) ...[
                      FilterPill(
                        label: status.shortLabel,
                        count: widget.library.countForStatus(status),
                        selected: _selectedStatus == status,
                        onTap: () => setState(() {
                          _selectedStatus =
                              _selectedStatus == status ? null : status;
                        }),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final format in [
                      MediaFormat.manga,
                      MediaFormat.manhwa,
                      MediaFormat.webtoon,
                      MediaFormat.comic,
                    ]) ...[
                      FilterPill(
                        label: format.label,
                        selected: _selectedFormat == format,
                        onTap: () => setState(() {
                          _selectedFormat =
                              _selectedFormat == format ? null : format;
                        }),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (tags.isNotEmpty) ...[
                      VerticalDivider(
                        width: 14,
                        indent: 6,
                        endIndent: 6,
                        color: scheme.outlineVariant,
                      ),
                      for (final tag in tags) ...[
                        FilterPill(
                          label: '#$tag',
                          selected: _selectedTag == tag,
                          onTap: () => setState(() {
                            _selectedTag = _selectedTag == tag ? null : tag;
                          }),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1),
              Expanded(
                child: allEntries.isEmpty
                    ? EmptyStateView(
                        icon: Icons.menu_book_outlined,
                        title: 'Your reading index is empty',
                        message:
                            'Discover manga & manhwa from AniList, add comics manually, or load a starter list.',
                        primaryAction: FilledButton(
                          onPressed: widget.onOpenDiscover,
                          child: const Text('Discover Titles'),
                        ),
                        secondaryAction: OutlinedButton(
                          onPressed: () => widget.library.seedStarterSamples(),
                          child: const Text('Load Starter List'),
                        ),
                      )
                    : filtered.isEmpty
                        ? EmptyStateView(
                            icon: Icons.filter_list_off,
                            title: 'No matching entries',
                            message:
                                'Try clearing your search or switching status/format filters.',
                            primaryAction: OutlinedButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedStatus = null;
                                  _selectedFormat = null;
                                  _selectedTag = null;
                                });
                              },
                              child: const Text('Reset Filters'),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final entry = filtered[index];
                              return _LibraryEntryCard(
                                entry: entry,
                                onTap: () => EntryDetailSheet.show(
                                  context,
                                  entry: entry,
                                  library: widget.library,
                                ),
                                onIncrement: () =>
                                    widget.library.incrementChapter(entry.id),
                              );
                            },
                          ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LibraryEntryCard extends StatelessWidget {
  const _LibraryEntryCard({
    required this.entry,
    required this.onTap,
    required this.onIncrement,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = entry.media;
    final total = media.totalChapters;
    final progress = entry.progressFraction;
    final canIncrement = total == null || entry.chaptersRead < total;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CoverThumbnail(
                title: media.title,
                imageUrl: media.coverUrl,
                width: 54,
                height: 78,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        FormatBadge(format: media.format),
                        const SizedBox(width: 6),
                        Text(
                          entry.status.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: entry.status == ReadingStatus.completed
                                ? scheme.tertiary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        if (entry.rating != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            '★ ${entry.rating!.toStringAsFixed(1)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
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
                      media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          total != null
                              ? 'Ch. ${entry.chaptersRead} / $total'
                              : 'Ch. ${entry.chaptersRead}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            TextUtils.formatRelativeTime(entry.updatedAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor: scheme.surfaceContainerHighest,
                          color: entry.status == ReadingStatus.completed
                              ? scheme.tertiary
                              : scheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              PlusOneButton(
                onPressed: onIncrement,
                enabled: canIncrement,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
