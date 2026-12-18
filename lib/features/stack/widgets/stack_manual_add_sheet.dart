import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_format.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/publishing_status.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/repositories/library_repository.dart';

/// Curved modal sheet to add custom Comics, Indie Webtoons, or Manga manually to Stack.
class StackManualAddSheet extends StatefulWidget {
  const StackManualAddSheet({super.key, required this.library});

  final LibraryRepository library;

  static Future<void> show(
    BuildContext context, {
    required LibraryRepository library,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StackManualAddSheet(library: library),
    );
  }

  @override
  State<StackManualAddSheet> createState() => _StackManualAddSheetState();
}

class _StackManualAddSheetState extends State<StackManualAddSheet> {
  final _titleController = TextEditingController();
  final _chaptersController = TextEditingController(text: '0');
  final _totalController = TextEditingController();

  MediaFormat _format = MediaFormat.comic;
  ReadingStatus _status = ReadingStatus.reading;

  @override
  void dispose() {
    _titleController.dispose();
    _chaptersController.dispose();
    _totalController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;

    final read = int.tryParse(_chaptersController.text.trim()) ?? 0;
    final total = int.tryParse(_totalController.text.trim());

    final item = MediaItem(
      id: 'manual:${DateTime.now().microsecondsSinceEpoch}',
      source: 'manual',
      title: title,
      format: _format,
      publishingStatus: PublishingStatus.releasing,
      totalChapters: (total != null && total > 0) ? total : null,
    );

    await widget.library.trackMedia(
      item,
      status: _status,
      chaptersRead: read.clamp(0, 99999),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                  Text(
                    'Add to Stack',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _titleController,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: 'Title'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: MediaFormat.values.map((f) {
                      final selected = _format == f;
                      return InkWell(
                        onTap: () => setState(() => _format = f),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.secondary
                                : colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            f.label,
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
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color:
                                  selected ? Colors.white : colors.onBackground,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _chaptersController,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(hintText: 'Chapters Read'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _totalController,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(hintText: 'Total Chapters'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text(
                        'Add',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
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
