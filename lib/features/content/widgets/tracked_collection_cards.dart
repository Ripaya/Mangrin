part of '../media_collection_view.dart';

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

