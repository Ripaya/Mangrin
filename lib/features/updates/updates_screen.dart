import 'package:material_ui/material_ui.dart';

import '../../core/utils/text_utils.dart';
import '../../data/models/publishing_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/library_repository.dart';
import '../shared/widgets/editorial_widgets.dart';
import '../shared/widgets/entry_detail_sheet.dart';

/// Quick-check tab for ongoing/releasing titles and recent reading activity.
class UpdatesScreen extends StatelessWidget {
  const UpdatesScreen({
    super.key,
    required this.library,
    required this.onOpenDiscover,
    required this.onOpenNews,
  });

  final LibraryRepository library;
  final VoidCallback onOpenDiscover;
  final VoidCallback onOpenNews;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Updates'),
        actions: [
          TextButton.icon(
            onPressed: onOpenNews,
            icon: const Icon(Icons.newspaper_outlined, size: 18),
            label: const Text('MAL News'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          final releasing = library.releasingEntries;
          final recent = library.entries
              .where((e) => e.media.publishingStatus != PublishingStatus.releasing)
              .take(8)
              .toList();

          if (library.entries.isEmpty) {
            return EmptyStateView(
              icon: Icons.update,
              title: 'No ongoing series yet',
              message:
                  'Track releasing manga, manhwa, webtoons, or comics to log new chapters quickly from here.',
              primaryAction: FilledButton(
                onPressed: onOpenDiscover,
                child: const Text('Browse Releasing Titles'),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _SectionHeader(
                title: 'Ongoing & Releasing',
                count: releasing.length,
              ),
              const SizedBox(height: 8),
              if (releasing.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text(
                    'None of your active library items are marked as Releasing.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ...releasing.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _UpdateRowCard(
                      entry: entry,
                      onTap: () => EntryDetailSheet.show(
                        context,
                        entry: entry,
                        library: library,
                      ),
                      onIncrement: () => library.incrementChapter(entry.id),
                    ),
                  ),
                ),
              if (recent.isNotEmpty) ...[
                const SizedBox(height: 14),
                _SectionHeader(
                  title: 'Recent Activity',
                  count: recent.length,
                ),
                const SizedBox(height: 8),
                ...recent.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _UpdateRowCard(
                      entry: entry,
                      onTap: () => EntryDetailSheet.show(
                        context,
                        entry: entry,
                        library: library,
                      ),
                      onIncrement: () => library.incrementChapter(entry.id),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$count',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _UpdateRowCard extends StatelessWidget {
  const _UpdateRowCard({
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
    final total = entry.media.totalChapters;
    final canIncrement = total == null || entry.chaptersRead < total;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CoverThumbnail(
                title: entry.media.title,
                imageUrl: entry.media.coverUrl,
                width: 44,
                height: 62,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        FormatBadge(format: entry.media.format),
                        const SizedBox(width: 6),
                        Text(
                          entry.media.publishingStatus.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: entry.media.publishingStatus ==
                                    PublishingStatus.releasing
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      entry.media.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Ch. ${entry.chaptersRead}${total != null ? ' / $total' : ''}  •  ${TextUtils.formatRelativeTime(entry.updatedAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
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
