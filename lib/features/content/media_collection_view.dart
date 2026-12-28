import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../shell/widgets/brand_primitives.dart';
import '../shell/widgets/mangrin_glass.dart';
import '../shell/widgets/mangrin_image.dart';
import '../shell/widgets/mangrin_motion.dart';
import '../../data/models/media_item.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';

part 'widgets/media_collection_cards.dart';
part 'widgets/tracked_collection_cards.dart';


/// Reusable collection renderer adapting between `List`, `Cards`, and `Grid`
/// based on the user's `Preferred format` setting.
class MediaCollectionView extends StatelessWidget {
  const MediaCollectionView({
    super.key,
    required this.items,
    required this.layout,
    required this.onTapItem,
    this.ranks,
    this.shrinkWrap = true,
    this.gridColumns = 3,
  });

  final List<MediaItem> items;
  final ContentViewLayout layout;
  final ValueChanged<MediaItem> onTapItem;
  final List<int>? ranks;
  final bool shrinkWrap;
  final int gridColumns;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    switch (layout) {
      case ContentViewLayout.list:
        return Column(
          children: List.generate(items.length, (i) {
            final item = items[i];
            final rank = ranks != null && i < ranks!.length ? ranks![i] : null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _MediaListRow(
                item: item,
                rank: rank,
                onTap: () => onTapItem(item),
              ),
            );
          }),
        );

      case ContentViewLayout.cards:
        return Column(
          children: List.generate(items.length, (i) {
            final item = items[i];
            final rank = ranks != null && i < ranks!.length ? ranks![i] : null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _MediaEditorialCard(
                item: item,
                rank: rank,
                onTap: () => onTapItem(item),
              ),
            );
          }),
        );

      case ContentViewLayout.grid:
      case ContentViewLayout.compactGrid:
      case ContentViewLayout.coverOnlyGrid:
        return GridView.builder(
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: layout == ContentViewLayout.compactGrid
                ? (gridColumns + 1).clamp(3, 5)
                : gridColumns.clamp(2, 4),
            mainAxisSpacing: layout == ContentViewLayout.compactGrid ? 8 : 12,
            crossAxisSpacing: layout == ContentViewLayout.compactGrid ? 8 : 12,
            childAspectRatio: 0.68,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            final rank = ranks != null && i < ranks!.length ? ranks![i] : null;
            return _MediaGridTile(
              item: item,
              rank: rank,
              compact: layout == ContentViewLayout.compactGrid,
              coverOnly: layout == ContentViewLayout.coverOnlyGrid,
              onTap: () => onTapItem(item),
            );
          },
        );
    }
  }
}

/// Renders a single [MediaItem] inside a horizontal carousel/strip using the
/// exact card geometry and visual style matching [layout] from Settings.
class HorizontalMediaCard extends StatelessWidget {
  const HorizontalMediaCard({
    super.key,
    required this.item,
    required this.layout,
    required this.onTap,
  });

  final MediaItem item;
  final ContentViewLayout layout;
  final VoidCallback onTap;

  static double widthFor(ContentViewLayout layout) => switch (layout) {
        ContentViewLayout.list => 282.0,
        ContentViewLayout.cards => 296.0,
        ContentViewLayout.grid => 132.0,
        ContentViewLayout.compactGrid => 104.0,
        ContentViewLayout.coverOnlyGrid => 122.0,
      };

  static double heightFor(ContentViewLayout layout) => switch (layout) {
        ContentViewLayout.list => 88.0,
        ContentViewLayout.cards => 164.0,
        ContentViewLayout.grid => 194.0,
        ContentViewLayout.compactGrid => 152.0,
        ContentViewLayout.coverOnlyGrid => 180.0,
      };

  @override
  Widget build(BuildContext context) {
    final width = widthFor(layout);
    final height = heightFor(layout);
    return SizedBox(
      width: width,
      height: height,
      child: switch (layout) {
        ContentViewLayout.list => _MediaListRow(item: item, onTap: onTap),
        ContentViewLayout.cards => _MediaEditorialCard(item: item, onTap: onTap),
        ContentViewLayout.grid => _MediaGridTile(item: item, onTap: onTap),
        ContentViewLayout.compactGrid => _MediaGridTile(
            item: item,
            compact: true,
            onTap: onTap,
          ),
        ContentViewLayout.coverOnlyGrid => _MediaGridTile(
            item: item,
            coverOnly: true,
            onTap: onTap,
          ),
      },
    );
  }
}

/// Same `List` / `Cards` / `Grid` / `Compact Grid` / `Cover Grid` renderer
/// for tracked `Stack` entries, supporting multi-select and cover badges.
class TrackedCollectionView extends StatelessWidget {
  const TrackedCollectionView({
    super.key,
    required this.entries,
    required this.layout,
    required this.onTapEntry,
    this.onLongPressEntry,
    this.selectedIds = const {},
    this.gridColumns = 3,
    this.showUnreadBadges = false,
    this.showDownloadedBadges = false,
    this.showLanguageBadges = false,
  });

  final List<TrackedEntry> entries;
  final ContentViewLayout layout;
  final ValueChanged<TrackedEntry> onTapEntry;
  final ValueChanged<TrackedEntry>? onLongPressEntry;
  final Set<String> selectedIds;
  final int gridColumns;
  final bool showUnreadBadges;
  final bool showDownloadedBadges;
  final bool showLanguageBadges;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();

    switch (layout) {
      case ContentViewLayout.list:
        return SliverList.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, i) => _TrackedRowCard(
            entry: entries[i],
            selected: selectedIds.contains(entries[i].id),
            onTap: () => onTapEntry(entries[i]),
            onLongPress: onLongPressEntry == null
                ? null
                : () => onLongPressEntry!(entries[i]),
            showUnreadBadges: showUnreadBadges,
            showDownloadedBadges: showDownloadedBadges,
          ),
        );

      case ContentViewLayout.cards:
        return SliverList.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (context, i) => _TrackedEditorialCard(
            entry: entries[i],
            selected: selectedIds.contains(entries[i].id),
            onTap: () => onTapEntry(entries[i]),
            onLongPress: onLongPressEntry == null
                ? null
                : () => onLongPressEntry!(entries[i]),
          ),
        );

      case ContentViewLayout.grid:
      case ContentViewLayout.compactGrid:
      case ContentViewLayout.coverOnlyGrid:
        final isCompact = layout == ContentViewLayout.compactGrid;
        final isCoverOnly = layout == ContentViewLayout.coverOnlyGrid;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: isCompact
                ? (gridColumns + 1).clamp(3, 5)
                : gridColumns.clamp(2, 4),
            mainAxisSpacing: isCompact ? 8 : 12,
            crossAxisSpacing: isCompact ? 8 : 12,
            childAspectRatio: 0.68,
          ),
          itemCount: entries.length,
          itemBuilder: (context, i) => _TrackedGridTile(
            entry: entries[i],
            selected: selectedIds.contains(entries[i].id),
            compact: isCompact,
            coverOnly: isCoverOnly,
            showUnreadBadges: showUnreadBadges,
            showDownloadedBadges: showDownloadedBadges,
            showLanguageBadges: showLanguageBadges,
            onTap: () => onTapEntry(entries[i]),
            onLongPress: onLongPressEntry == null
                ? null
                : () => onLongPressEntry!(entries[i]),
          ),
        );
    }
  }
}

