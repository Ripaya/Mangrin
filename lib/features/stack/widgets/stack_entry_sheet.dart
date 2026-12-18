import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';

/// Frosted curved bottom sheet to manage a tracked Stack entry's status,
/// chapters, rating, custom categories, and notes.
class StackEntrySheet extends StatefulWidget {
  const StackEntrySheet({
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
      backgroundColor: Colors.transparent,
      builder: (_) => StackEntrySheet(entry: entry, library: library),
    );
  }

  @override
  State<StackEntrySheet> createState() => _StackEntrySheetState();
}

class _StackEntrySheetState extends State<StackEntrySheet> {
  late ReadingStatus _status;
  late int _chaptersRead;
  late double? _rating;
  late List<String> _tags;
  late final TextEditingController _chapterController;
  late final TextEditingController _notesController;
  final _newCatController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _status = widget.entry.status;
    _chaptersRead = widget.entry.chaptersRead;
    _rating = widget.entry.rating;
    _tags = [...widget.entry.customTags];
    _chapterController = TextEditingController(text: '$_chaptersRead');
    _notesController = TextEditingController(text: widget.entry.notes);
  }

  @override
  void dispose() {
    _chapterController.dispose();
    _notesController.dispose();
    _newCatController.dispose();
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

  Future<void> _addCustomCategory(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return;
    await widget.library.addCustomCategory(name);
    if (!_tags.contains(name)) {
      setState(() => _tags.add(name));
    }
    _newCatController.clear();
  }

  Future<void> _save() async {
    final parsed =
        int.tryParse(_chapterController.text.trim()) ?? _chaptersRead;
    final updated = widget.entry.copyWith(
      status: _status,
      chaptersRead: parsed.clamp(0, 99999),
      rating: _rating,
      clearRating: _rating == null,
      notes: _notesController.text.trim(),
      customTags: _tags,
    );
    await widget.library.upsertEntry(updated);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    await widget.library.removeEntry(widget.entry.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = widget.entry.media;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final allCategories = {
      ...widget.library.allCustomTags,
      ..._tags,
    }.toList()
      ..sort();

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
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
                        color: colors.tertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          ContentDetailScreen.open(
                            context,
                            media: media,
                            library: widget.library,
                          );
                        },
                        icon: Icon(
                          Icons.open_in_new_rounded,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ReadingStatus.values.map((s) {
                      final selected = _status == s;
                      return InkWell(
                        onTap: () => setState(() => _status = s),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.primary
                                : colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            s.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color:
                                  selected ? Colors.white : colors.onBackground,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        media.totalChapters != null
                            ? 'Chapters (${media.totalChapters})'
                            : 'Chapters',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.tertiary,
                        ),
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        onPressed: () => _setChapters(_chaptersRead - 1),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 76,
                        child: TextField(
                          controller: _chapterController,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          onChanged: (v) {
                            final p = int.tryParse(v);
                            if (p != null) _chaptersRead = p;
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => _setChapters(_chaptersRead + 1),
                        icon: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Rating',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.tertiary,
                        ),
                      ),
                      Text(
                        _rating != null
                            ? '★ ${_rating!.toStringAsFixed(1)}'
                            : 'Unrated',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _rating ?? 0,
                    min: 0,
                    max: 10,
                    divisions: 20,
                    activeColor: colors.primary,
                    onChanged: (v) =>
                        setState(() => _rating = v == 0 ? null : v),
                  ),
                  const SizedBox(height: 8),
                  if (allCategories.isNotEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: allCategories.map((cat) {
                        final active = _tags.contains(cat);
                        return InkWell(
                          onTap: () => setState(() {
                            if (active) {
                              _tags.remove(cat);
                            } else {
                              _tags.add(cat);
                            }
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? colors.secondary
                                  : colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '#$cat',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newCatController,
                          onSubmitted: _addCustomCategory,
                          decoration: const InputDecoration(
                            hintText: 'New category',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () =>
                            _addCustomCategory(_newCatController.text),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesController,
                    maxLines: 2,
                    decoration: const InputDecoration(hintText: 'Notes'),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _remove,
                        child: Text(
                          'Remove',
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
