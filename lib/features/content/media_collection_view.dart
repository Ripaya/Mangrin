import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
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
  });

  final List<MediaItem> items;
  final ContentViewLayout layout;
  final ValueChanged<MediaItem> onTapItem;
  final List<int>? ranks;
  final bool shrinkWrap;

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
        return GridView.builder(
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.68,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            final rank = ranks != null && i < ranks!.length ? ranks![i] : null;
            return _MediaGridTile(
              item: item,
              rank: rank,
              onTap: () => onTapItem(item),
            );
          },
        );
    }
  }
}

/// Same `List` / `Cards` / `Grid` renderer for tracked `Stack` entries.
class TrackedCollectionView extends StatelessWidget {
  const TrackedCollectionView({
    super.key,
    required this.entries,
    required this.layout,
    required this.onTapEntry,
    required this.onIncrement,
  });

  final List<TrackedEntry> entries;
  final ContentViewLayout layout;
  final ValueChanged<TrackedEntry> onTapEntry;
  final ValueChanged<TrackedEntry> onIncrement;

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
            onTap: () => onTapEntry(entries[i]),
            onIncrement: () => onIncrement(entries[i]),
          ),
        );

      case ContentViewLayout.cards:
        return SliverList.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (context, i) => _TrackedEditorialCard(
            entry: entries[i],
            onTap: () => onTapEntry(entries[i]),
            onIncrement: () => onIncrement(entries[i]),
          ),
        );

      case ContentViewLayout.grid:
        return SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.68,
          ),
          itemCount: entries.length,
          itemBuilder: (context, i) => _TrackedGridTile(
            entry: entries[i],
            onTap: () => onTapEntry(entries[i]),
            onIncrement: () => onIncrement(entries[i]),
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
    return Material(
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
                  Image.network(
                    bg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
  });

  final MediaItem item;
  final VoidCallback onTap;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Material(
        color: colors.surfaceElevated,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.coverUrl != null && item.coverUrl!.isNotEmpty)
                Image.network(
                  item.coverUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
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
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '#$rank',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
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
                      item.format.label,
                      style: TextStyle(
                        color: colors.secondary,
                        fontSize: 11,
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
    );
  }
}

class _TrackedRowCard extends StatelessWidget {
  const _TrackedRowCard({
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
              _CoverBox(url: media.coverUrl, width: 56, height: 80, radius: 16),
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
              _PlusOnePill(enabled: canIncrement, onTap: onIncrement),
            ],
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
    required this.onIncrement,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final media = entry.media;
    final total = media.totalChapters;
    final canIncrement = total == null || entry.chaptersRead < total;
    final bg = (media.bannerUrl != null && media.bannerUrl!.isNotEmpty)
        ? media.bannerUrl
        : media.coverUrl;
    final colors = MangrinColors.of(context);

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
                  Image.network(
                    bg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
                  right: 12,
                  top: 12,
                  child: _PlusOnePill(enabled: canIncrement, onTap: onIncrement),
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
                        '${entry.status.label}  •  Ch. ${entry.chaptersRead}${total != null ? ' / $total' : ''}',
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
    );
  }
}

class _TrackedGridTile extends StatelessWidget {
  const _TrackedGridTile({
    required this.entry,
    required this.onTap,
    required this.onIncrement,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final media = entry.media;
    final total = media.totalChapters;
    final canIncrement = total == null || entry.chaptersRead < total;
    final colors = MangrinColors.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Material(
        color: colors.surfaceElevated,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (media.coverUrl != null && media.coverUrl!.isNotEmpty)
                Image.network(
                  media.coverUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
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
              Positioned(
                top: 8,
                right: 8,
                child: _PlusOnePill(enabled: canIncrement, onTap: onIncrement),
              ),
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
                          ? 'Ch. ${entry.chaptersRead} / $total'
                          : 'Ch. ${entry.chaptersRead}',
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
    );
  }
}

class _PlusOnePill extends StatelessWidget {
  const _PlusOnePill({required this.enabled, required this.onTap});
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: enabled ? colors.primary : colors.tertiary.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Text(
            '+1',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: enabled ? Colors.white : colors.tertiary,
            ),
          ),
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
  });

  final String? url;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        color: colors.background,
        child: url != null && url!.isNotEmpty
            ? Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
