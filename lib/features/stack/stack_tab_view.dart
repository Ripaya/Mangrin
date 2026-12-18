import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/library_repository.dart';
import '../shell/widgets/mangrin_header.dart';
import 'widgets/stack_entry_sheet.dart';
import 'widgets/stack_manual_add_sheet.dart';

/// Sleek curved Stack tab for managing all tracked Manga, Manhwa, Webtoons,
/// and Comics across reading statuses and custom categories.
class StackTabView extends StatefulWidget {
  const StackTabView({
    super.key,
    required this.library,
    required this.onSearchTap,
  });

  final LibraryRepository library;
  final VoidCallback onSearchTap;

  @override
  State<StackTabView> createState() => _StackTabViewState();
}

class _StackTabViewState extends State<StackTabView> {
  ReadingStatus? _selectedStatus;
  String? _selectedCategory;
  MediaFormat? _selectedFormat;

  List<TrackedEntry> _filtered(List<TrackedEntry> all) {
    return all.where((e) {
      if (_selectedStatus != null && e.status != _selectedStatus) return false;
      if (_selectedCategory != null &&
          !e.customTags.contains(_selectedCategory)) {
        return false;
      }
      if (_selectedFormat != null && e.media.format != _selectedFormat) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _promptNewCategory() async {
    final controller = TextEditingController();
    final colors = MangrinColors.of(context);
    final created = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.28),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'New Category',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    onSubmitted: (v) => Navigator.of(context).pop(v),
                    decoration: const InputDecoration(hintText: 'Category name'),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          'Cancel',
                          style: TextStyle(color: colors.tertiary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(context).pop(controller.text),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Create'),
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
    controller.dispose();
    if (created != null && created.trim().isNotEmpty) {
      await widget.library.addCustomCategory(created);
      setState(() {
        _selectedCategory = created.trim();
        _selectedStatus = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final entries = widget.library.entries;
        final filtered = _filtered(entries);
        final categories = widget.library.allCustomTags;

        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            MangrinSliverHeader(onSearchTap: widget.onSearchTap),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Reading statuses + custom categories strip
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        children: [
                          _StackPill(
                            label: 'All',
                            count: entries.length,
                            selected: _selectedStatus == null &&
                                _selectedCategory == null,
                            onTap: () => setState(() {
                              _selectedStatus = null;
                              _selectedCategory = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          for (final status in ReadingStatus.values) ...[
                            _StackPill(
                              label: status.shortLabel,
                              count: widget.library.countForStatus(status),
                              selected: _selectedStatus == status,
                              onTap: () => setState(() {
                                _selectedCategory = null;
                                _selectedStatus =
                                    _selectedStatus == status ? null : status;
                              }),
                            ),
                            const SizedBox(width: 8),
                          ],
                          for (final cat in categories) ...[
                            _StackPill(
                              label: '#$cat',
                              count: widget.library.countForCustomTag(cat),
                              selected: _selectedCategory == cat,
                              accentSecondary: true,
                              onTap: () => setState(() {
                                _selectedStatus = null;
                                _selectedCategory =
                                    _selectedCategory == cat ? null : cat;
                              }),
                            ),
                            const SizedBox(width: 8),
                          ],
                          _StackPill(
                            label: '+ Category',
                            selected: false,
                            onTap: _promptNewCategory,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Format filter + manual add row
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        children: [
                          _StackPill(
                            label: '+ Add',
                            selected: false,
                            onTap: () => StackManualAddSheet.show(
                              context,
                              library: widget.library,
                            ),
                          ),
                          const SizedBox(width: 8),
                          for (final format in MediaFormat.values) ...[
                            _StackPill(
                              label: format.label,
                              selected: _selectedFormat == format,
                              onTap: () => setState(() {
                                _selectedFormat =
                                    _selectedFormat == format ? null : format;
                              }),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.layers_outlined,
                          size: 40,
                          color: colors.tertiary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          entries.isEmpty
                              ? 'Your Stack is empty'
                              : 'Nothing in this filter',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => StackManualAddSheet.show(
                            context,
                            library: widget.library,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 112),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    return _StackCard(
                      entry: entry,
                      onTap: () => StackEntrySheet.show(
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
    );
  }
}

class _StackPill extends StatelessWidget {
  const _StackPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.accentSecondary = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final bool accentSecondary;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bg = selected
        ? (accentSecondary ? colors.secondary : colors.primary)
        : colors.surfaceElevated;
    final fg = selected
        ? (accentSecondary ? colors.onBackground : Colors.white)
        : colors.onBackground;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? bg : colors.tertiary.withValues(alpha: 0.22),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? fg.withValues(alpha: 0.85) : colors.tertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StackCard extends StatelessWidget {
  const _StackCard({
    required this.entry,
    required this.onTap,
    required this.onIncrement,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = entry.media;
    final total = media.totalChapters;
    final progress = entry.progressFraction;
    final canIncrement = total == null || entry.chaptersRead < total;

    return Material(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 56,
                  height: 80,
                  color: colors.background,
                  child: media.coverUrl != null && media.coverUrl!.isNotEmpty
                      ? Image.network(
                          media.coverUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Center(
                            child: Text(
                              media.title.isNotEmpty
                                  ? media.title.characters.first.toUpperCase()
                                  : 'M',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: colors.tertiary,
                              ),
                            ),
                          ),
                        )
                      : Center(
                          child: Text(
                            media.title.isNotEmpty
                                ? media.title.characters.first.toUpperCase()
                                : 'M',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: colors.tertiary,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondary.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            media.format.shortTag,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        Text(
                          entry.status.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.tertiary,
                          ),
                        ),
                        ...entry.customTags.take(2).map(
                              (t) => Text(
                                '#$t',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      total != null
                          ? 'Ch. ${entry.chaptersRead} / $total'
                          : 'Ch. ${entry.chaptersRead}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onBackground,
                      ),
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3.5,
                          backgroundColor:
                              colors.tertiary.withValues(alpha: 0.22),
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: canIncrement
                    ? colors.primary
                    : colors.tertiary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  onTap: canIncrement ? onIncrement : null,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Text(
                      '+1',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: canIncrement ? Colors.white : colors.tertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
