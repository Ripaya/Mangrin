import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/models/reading_status.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/library_repository.dart';
import 'editorial_widgets.dart';

/// Bottom sheet to edit reading status, chapters, rating, personal tags, and notes.
class EntryDetailSheet extends StatefulWidget {
  const EntryDetailSheet({
    super.key,
    required this.entry,
    required this.library,
  });

  final TrackedEntry entry;
  final LibraryRepository library;

  static Future<void> show(
    BuildContext context, {
    required TrackedEntry entry,
    required LibraryRepository library,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => EntryDetailSheet(entry: entry, library: library),
    );
  }

  @override
  State<EntryDetailSheet> createState() => _EntryDetailSheetState();
}

class _EntryDetailSheetState extends State<EntryDetailSheet> {
  late ReadingStatus _status;
  late int _chaptersRead;
  late double? _rating;
  late List<String> _tags;
  late final TextEditingController _chapterController;
  late final TextEditingController _notesController;
  late final TextEditingController _tagController;

  @override
  void initState() {
    super.initState();
    _status = widget.entry.status;
    _chaptersRead = widget.entry.chaptersRead;
    _rating = widget.entry.rating;
    _tags = [...widget.entry.customTags];
    _chapterController = TextEditingController(text: '$_chaptersRead');
    _notesController = TextEditingController(text: widget.entry.notes);
    _tagController = TextEditingController();
  }

  @override
  void dispose() {
    _chapterController.dispose();
    _notesController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  void _setChapters(int next) {
    final total = widget.entry.media.totalChapters;
    var clamped = next.clamp(0, 99999);
    if (total != null && total > 0 && clamped > total) {
      clamped = total;
    }
    setState(() {
      _chaptersRead = clamped;
      _chapterController.text = '$clamped';
    });
  }

  void _addTag(String raw) {
    final tag = raw.trim();
    if (tag.isEmpty || _tags.contains(tag)) return;
    setState(() {
      _tags.add(tag);
      _tagController.clear();
    });
  }

  Future<void> _save() async {
    final parsedChapter =
        int.tryParse(_chapterController.text.trim()) ?? _chaptersRead;
    final updated = widget.entry.copyWith(
      status: _status,
      chaptersRead: parsedChapter.clamp(0, 99999),
      rating: _rating,
      clearRating: _rating == null,
      notes: _notesController.text.trim(),
      customTags: _tags,
    );
    await widget.library.upsertEntry(updated);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    await widget.library.removeEntry(widget.entry.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = widget.entry.media;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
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
                  title: media.title,
                  imageUrl: media.coverUrl,
                  width: 64,
                  height: 92,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          FormatBadge(format: media.format),
                          const SizedBox(width: 6),
                          Text(
                            media.publishingStatus.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        media.title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (media.subtitle != null &&
                          media.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          media.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (media.siteUrl != null) ...[
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: () => launchUrl(
                            Uri.parse(media.siteUrl!),
                            mode: LaunchMode.externalApplication,
                          ),
                          child: Text(
                            'Open on AniList ↗',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              'Reading Status',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ReadingStatus.values.map((status) {
                return FilterPill(
                  label: status.label,
                  selected: _status == status,
                  onTap: () => setState(() => _status = status),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Text(
              media.totalChapters != null
                  ? 'Chapters Read (of ${media.totalChapters})'
                  : 'Chapters Read',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.outlined(
                  onPressed: () => _setChapters(_chaptersRead - 1),
                  icon: const Icon(Icons.remove, size: 18),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _chapterController,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    onChanged: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null) _chaptersRead = parsed;
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  onPressed: () => _setChapters(_chaptersRead + 1),
                  icon: const Icon(Icons.add, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Personal Rating',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  _rating != null ? '${_rating!.toStringAsFixed(1)} / 10' : 'Unrated',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            Slider(
              value: _rating ?? 0,
              min: 0,
              max: 10,
              divisions: 20,
              onChanged: (val) {
                setState(() {
                  _rating = val == 0 ? null : val;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Personal Lists / Tags',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            if (_tags.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _tags
                    .map(
                      (tag) => InputChip(
                        label: Text(tag, style: const TextStyle(fontSize: 12)),
                        onDeleted: () => setState(() => _tags.remove(tag)),
                        visualDensity: VisualDensity.compact,
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tagController,
                    decoration: const InputDecoration(
                      hintText: 'Add tag (e.g. Favorites, Weekly)',
                    ),
                    onSubmitted: _addTag,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _addTag(_tagController.text),
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Notes',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Bookmarks, arc thoughts, translation notes...',
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _delete,
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: scheme.error),
                  label: Text('Remove', style: TextStyle(color: scheme.error)),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save Changes'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
