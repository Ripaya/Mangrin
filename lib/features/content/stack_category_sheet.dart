import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/library_repository.dart';

/// Curved modal sheet asking which Stack category a title belongs to.
class StackCategorySheet extends StatelessWidget {
  const StackCategorySheet({
    super.key,
    required this.media,
    required this.library,
  });

  final MediaItem media;
  final LibraryRepository library;

  static Future<ReadingStatus?> show(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
  }) {
    return showModalBottomSheet<ReadingStatus>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => StackCategorySheet(media: media, library: library),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final existing = library.entryFor(media.id);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
                width: 1,
              ),
            ),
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
                  media.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  existing != null ? 'Move in Stack' : 'Add to Stack',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.tertiary,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ReadingStatus.values.map((status) {
                    final selected = existing?.status == status;
                    return InkWell(
                      onTap: () async {
                        if (existing != null) {
                          await library.upsertEntry(
                            existing.copyWith(status: status),
                          );
                        } else {
                          await library.trackMedia(media, status: status);
                        }
                        if (context.mounted) {
                          Navigator.of(context).pop(status);
                        }
                      },
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? colors.primary
                              : colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: selected
                                ? colors.primary
                                : colors.tertiary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          status.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color:
                                selected ? Colors.white : colors.onBackground,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
