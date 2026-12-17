import 'package:material_ui/material_ui.dart';

import '../../../data/models/media_format.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/publishing_status.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/repositories/library_repository.dart';
import 'editorial_widgets.dart';

/// Sheet for adding custom Manga, Manhwa, Webtoons, or Western Comics manually.
class ManualAddSheet extends StatefulWidget {
  const ManualAddSheet({super.key, required this.library});

  final LibraryRepository library;

  static Future<void> show(
    BuildContext context, {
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
      builder: (_) => ManualAddSheet(library: library),
    );
  }

  @override
  State<ManualAddSheet> createState() => _ManualAddSheetState();
}

class _ManualAddSheetState extends State<ManualAddSheet> {
  final _titleController = TextEditingController();
  final _creatorController = TextEditingController();
  final _totalChaptersController = TextEditingController();
  final _chaptersReadController = TextEditingController(text: '0');

  MediaFormat _format = MediaFormat.comic;
  PublishingStatus _publishingStatus = PublishingStatus.releasing;
  ReadingStatus _readingStatus = ReadingStatus.reading;

  @override
  void dispose() {
    _titleController.dispose();
    _creatorController.dispose();
    _totalChaptersController.dispose();
    _chaptersReadController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a title.')),
      );
      return;
    }

    final total = int.tryParse(_totalChaptersController.text.trim());
    final read = int.tryParse(_chaptersReadController.text.trim()) ?? 0;
    final creator = _creatorController.text.trim();

    final item = MediaItem(
      id: 'manual:${DateTime.now().microsecondsSinceEpoch}',
      source: 'manual',
      title: title,
      subtitle: creator.isEmpty ? null : creator,
      format: _format,
      publishingStatus: _publishingStatus,
      totalChapters: (total != null && total > 0) ? total : null,
    );

    await widget.library.trackMedia(
      item,
      status: _readingStatus,
      chaptersRead: read.clamp(0, 99999),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
            const Text(
              'Add Custom Title',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Great for Comics, Indie Webtoons, or titles not indexed on AniList.',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Title *',
                hintText: 'e.g. Saga, Chainsaw Man, Tower of God',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _creatorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Author / Publisher (optional)',
                hintText: 'e.g. Image Comics, SIU',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Format',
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
              children: MediaFormat.values.map((format) {
                return FilterPill(
                  label: format.label,
                  selected: _format == format,
                  onTap: () => setState(() => _format = format),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              'Your Reading Status',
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
                  selected: _readingStatus == status,
                  onTap: () => setState(() => _readingStatus = status),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              'Publication Status',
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
              children: [
                PublishingStatus.releasing,
                PublishingStatus.finished,
                PublishingStatus.hiatus,
              ].map((pub) {
                return FilterPill(
                  label: pub.label,
                  selected: _publishingStatus == pub,
                  onTap: () => setState(() => _publishingStatus = pub),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _chaptersReadController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Chapters Read',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _totalChaptersController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Total (optional)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _submit,
                child: const Text('Add to Library'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
