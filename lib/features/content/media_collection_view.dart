import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../shell/widgets/mangrin_image.dart';
import '../shell/widgets/mangrin_motion.dart';
import '../../data/models/media_item.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';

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
            crossAxisCount:
                isCompact ? (gridColumns + 1).clamp(3, 6) : gridColumns.clamp(2, 6),
            mainAxisSpacing: isCompact ? 8 : 12,
            crossAxisSpacing: isCompact ? 8 : 12,
            childAspectRatio: 0.68,
          ),
          itemCount: entries.length,
          itemBuilder: (context, i) => _TrackedGridTile(
            entry: entries[i],
            selected: selectedIds.contains(entries[i].id),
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

class _MediaListRow extends StatelessWidget {
  const _MediaListRow({
    required this.item,
    required this.onTap,
    this.rank,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return MangrinPressScale(
      pressedScale: 0.975,
      child: Material(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                if (rank != null) ...[
                  SizedBox(
                    width: 34,
                    child: Text(
                      '$rank',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                _CoverBox(url: item.coverUrl, width: 48, height: 68, radius: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _metaLine(item),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.tertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.tertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaEditorialCard extends StatelessWidget {
  const _MediaEditorialCard({
    required this.item,
    required this.onTap,
    this.rank,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bg = (item.bannerUrl != null && item.bannerUrl!.isNotEmpty)
        ? item.bannerUrl
        : item.coverUrl;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Material(
        color: colors.surfaceElevated,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 164,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (bg != null && bg.isNotEmpty)
                  MangrinNetworkImage(
                    url: bg,
                    fit: BoxFit.cover,
                    cacheWidth: 720,
                    fallbackColor: colors.surfaceElevated,
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.12),
                        Colors.black.withValues(alpha: 0.85),
                      ],
                    ),
                  ),
                ),
                if (rank != null)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '#$rank',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _metaLine(item),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaGridTile extends StatelessWidget {
  const _MediaGridTile({
    required this.item,
    required this.onTap,
    this.rank,
    this.compact = false,
    this.coverOnly = false,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final int? rank;
  final bool compact;
  final bool coverOnly;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return MangrinPressScale(
      pressedScale: 0.96,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 14 : 20),
        child: Material(
          color: colors.surfaceElevated,
          child: InkWell(
            onTap: onTap,
            child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.coverUrl != null && item.coverUrl!.isNotEmpty)
                MangrinNetworkImage(
                  url: item.coverUrl!,
                  fit: BoxFit.cover,
                  cacheWidth: compact ? 320 : 480,
                  fallbackColor: colors.surfaceElevated,
                ),
              if (!coverOnly)
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.center,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.88),
                      ],
                    ),
                  ),
                ),
              if (rank != null)
                Positioned(
                  top: compact ? 6 : 8,
                  left: compact ? 6 : 8,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 6 : 8,
                      vertical: compact ? 2 : 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '#$rank',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 10 : 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              if (!coverOnly)
                Positioned(
                  left: compact ? 7 : 10,
                  right: compact ? 7 : 10,
                  bottom: compact ? 7 : 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 11.5 : 13,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.format.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackedRowCard extends StatelessWidget {
  const _TrackedRowCard({
    required this.entry,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.showUnreadBadges = false,
    this.showDownloadedBadges = false,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool showUnreadBadges;
  final bool showDownloadedBadges;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = entry.media;
    final total = media.totalChapters;
    final progress = entry.progressFraction;
    final dlCount = countOfflineChapters(entry.downloadedChapterKeys);
    final unread = computeUnreadCount(
      totalChapters: total,
      chaptersRead: entry.chaptersRead,
      chapterReadWatermark: entry.chapterReadWatermark,
      explicitUnreadCount: entry.unreadCount,
    );

    return MangrinPressScale(
      pressedScale: 0.975,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.16)
            : colors.surfaceElevated,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              _CoverBox(
                url: media.coverUrl,
                localPath: entry.customCoverPath,
                width: 56,
                height: 80,
                radius: 16,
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
                              horizontal: 7, vertical: 2),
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
                        if (showUnreadBadges && unread > 0)
                          _MiniBadge(
                            label: '$unread',
                            bg: colors.primary,
                            fg: Colors.white,
                          ),
                        if (showDownloadedBadges && dlCount > 0)
                          _MiniBadge(
                            label: '↓$dlCount',
                            bg: colors.secondary,
                            fg: colors.onSecondary,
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
                          ? 'Ch. ${formatChapterNumber(entry.chaptersRead)} / $total'
                          : 'Ch. ${formatChapterNumber(entry.chaptersRead)}',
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
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _TrackedEditorialCard extends StatelessWidget {
  const _TrackedEditorialCard({
    required this.entry,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final media = entry.media;
    final total = media.totalChapters;
    final bg = (media.bannerUrl != null && media.bannerUrl!.isNotEmpty)
        ? media.bannerUrl
        : media.coverUrl;
    final colors = MangrinColors.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: selected
              ? Border.all(color: colors.primary, width: 2.5)
              : null,
        ),
        child: Material(
          color: colors.surfaceElevated,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
          child: SizedBox(
            height: 164,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (entry.customCoverPath != null &&
                    entry.customCoverPath!.trim().isNotEmpty)
                  Image.file(
                    File(entry.customCoverPath!),
                    fit: BoxFit.cover,
                    cacheWidth: 720,
                    errorBuilder: (_, _, _) =>
                        (bg != null && bg.isNotEmpty)
                            ? MangrinNetworkImage(
                                url: bg,
                                fit: BoxFit.cover,
                                cacheWidth: 720,
                                fallbackColor: colors.surfaceElevated,
                              )
                            : const SizedBox.shrink(),
                  )
                else if (bg != null && bg.isNotEmpty)
                  MangrinNetworkImage(
                    url: bg,
                    fit: BoxFit.cover,
                    cacheWidth: 720,
                    fallbackColor: colors.surfaceElevated,
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.15),
                        Colors.black.withValues(alpha: 0.88),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        media.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${entry.status.label}  •  Ch. ${formatChapterNumber(entry.chaptersRead)}${total != null ? ' / $total' : ''}',
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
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

class _TrackedGridTile extends StatelessWidget {
  const _TrackedGridTile({
    required this.entry,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.coverOnly = false,
    this.showUnreadBadges = false,
    this.showDownloadedBadges = false,
    this.showLanguageBadges = false,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool coverOnly;
  final bool showUnreadBadges;
  final bool showDownloadedBadges;
  final bool showLanguageBadges;

  @override
  Widget build(BuildContext context) {
    final media = entry.media;
    final total = media.totalChapters;
    final colors = MangrinColors.of(context);
    final dlCount = countOfflineChapters(entry.downloadedChapterKeys);
    final unread = computeUnreadCount(
      totalChapters: total,
      chaptersRead: entry.chaptersRead,
      chapterReadWatermark: entry.chapterReadWatermark,
      explicitUnreadCount: entry.unreadCount,
    );

    return MangrinPressScale(
      pressedScale: selected ? 0.94 : 0.96,
      child: AnimatedScale(
        scale: selected ? 0.96 : 1.0,
        duration: MangrinSpecs.fastAnim,
        curve: Curves.easeOutCubic,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: selected
                ? Border.all(color: colors.primary, width: 2.5)
                : null,
          ),
          child: Material(
            color: colors.surfaceElevated,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (entry.customCoverPath != null &&
                      entry.customCoverPath!.trim().isNotEmpty)
                    Image.file(
                      File(entry.customCoverPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 480,
                      errorBuilder: (_, _, _) =>
                          (media.coverUrl != null && media.coverUrl!.isNotEmpty)
                              ? MangrinNetworkImage(
                                  url: media.coverUrl!,
                                  fit: BoxFit.cover,
                                  cacheWidth: 480,
                                  fallbackColor: colors.surfaceElevated,
                                )
                              : const SizedBox.shrink(),
                    )
                  else if (media.coverUrl != null && media.coverUrl!.isNotEmpty)
                    MangrinNetworkImage(
                      url: media.coverUrl!,
                      fit: BoxFit.cover,
                      cacheWidth: 480,
                      fallbackColor: colors.surfaceElevated,
                    ),
                if (!coverOnly)
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.center,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.90),
                        ],
                      ),
                    ),
                  ),
                if (showUnreadBadges && unread > 0 ||
                    showDownloadedBadges && dlCount > 0 ||
                    showLanguageBadges &&
                        entry.preferredLanguage != null &&
                        entry.preferredLanguage!.isNotEmpty)
                  Positioned(
                    top: 7,
                    left: 7,
                    right: 7,
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (showUnreadBadges && unread > 0)
                          _MiniBadge(
                            label: '$unread',
                            bg: colors.primary,
                            fg: Colors.white,
                          ),
                        if (showDownloadedBadges && dlCount > 0)
                          _MiniBadge(
                            label: '↓$dlCount',
                            bg: colors.secondary,
                            fg: colors.onSecondary,
                          ),
                        if (showLanguageBadges &&
                            entry.preferredLanguage != null &&
                            entry.preferredLanguage!.isNotEmpty)
                          _MiniBadge(
                            label: entry.preferredLanguage!.toUpperCase(),
                            bg: Colors.black.withValues(alpha: 0.72),
                            fg: Colors.white,
                          ),
                      ],
                    ),
                  ),
                if (selected)
                  Positioned(
                    top: 7,
                    right: 7,
                    child: Icon(
                      Icons.check_circle_rounded,
                      color: colors.primary,
                      size: 22,
                    ),
                  ),
                if (!coverOnly)
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          total != null
                              ? 'Ch. ${formatChapterNumber(entry.chaptersRead)} / $total'
                              : 'Ch. ${formatChapterNumber(entry.chaptersRead)}',
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}

class _CoverBox extends StatelessWidget {
  const _CoverBox({
    required this.url,
    required this.width,
    required this.height,
    required this.radius,
    this.localPath,
  });

  final String? url;
  final String? localPath;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final hasUrl = url != null && url!.isNotEmpty;
    final hasLocal = localPath != null && localPath!.trim().isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        color: colors.background,
        child: hasLocal
            ? Image.file(
                File(localPath!),
                fit: BoxFit.cover,
                cacheWidth: (width * 3).round(),
                errorBuilder: (_, _, _) => hasUrl
                    ? MangrinNetworkImage(
                        url: url!,
                        fit: BoxFit.cover,
                        cacheWidth: (width * 3).round(),
                        fallbackColor: colors.background,
                      )
                    : const SizedBox.shrink(),
              )
            : hasUrl
                ? MangrinNetworkImage(
                    url: url!,
                    fit: BoxFit.cover,
                    cacheWidth: (width * 3).round(),
                    fallbackColor: colors.background,
                  )
                : null,
      ),
    );
  }
}

String _metaLine(MediaItem item) {
  return [
    item.format.label,
    if (item.averageScore != null) '★ ${item.averageScore!.toStringAsFixed(1)}',
    item.publishingStatus.label,
  ].join('  •  ');
}
