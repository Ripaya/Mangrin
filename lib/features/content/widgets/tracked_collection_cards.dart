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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MangrinPressScale(
      pressedScale: 0.975,
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(24),
        blurSigma: 0,
        tintColor: selected
            ? colors.primary.withValues(alpha: 0.16)
            : colors.surfaceElevated,
        tintOpacity: selected ? 0.92 : (isDark ? 0.90 : 0.92),
        rimWidth: selected ? 2.0 : 0.0,
        rimAccent: selected ? colors.primary : null,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
        child: Material(
          type: MaterialType.transparency,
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
                            color: colors.secondaryTint,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            media.format.shortTag,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: colors.secondaryInk,
                            ),
                          ),
                        ),
                        Text(
                          entry.status.label,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.mutedInk,
                          ),
                        ),
                        if (showUnreadBadges && unread > 0)
                          _MiniBadge(
                            label: '$unread',
                            bg: colors.primary,
                            fg: colors.onPrimary,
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
                      const SizedBox(height: 5),
                      MangrinSquiggleProgressBar(
                        value: progress,
                        height: 10,
                        strokeWidth: 2.3,
                        amplitude: 1.5,
                        showHeadDot: false,
                        activeColor: colors.primary,
                        trackColor: colors.surfaceControl,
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

    return MangrinPressScale(
      pressedScale: 0.975,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: selected
              ? Border.all(color: colors.primary, width: 2.5)
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(selected ? 21.5 : 24),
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
                    errorBuilder: (_, _, _) => MangrinNetworkImage(
                      url: bg,
                      fit: BoxFit.cover,
                      cacheWidth: 720,
                      fallbackColor: colors.surfaceElevated,
                    ),
                  )
                else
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap, onLongPress: onLongPress),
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
    this.onLongPress,
    this.selected = false,
    this.compact = false,
    this.coverOnly = false,
    this.showUnreadBadges = false,
    this.showDownloadedBadges = false,
    this.showLanguageBadges = false,
  });

  final TrackedEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool compact;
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
    final outerRadius = compact ? 14.0 : 22.0;
    final innerRadius = selected ? outerRadius - 2.5 : outerRadius;

    return MangrinPressScale(
      pressedScale: selected ? 0.94 : 0.96,
      child: AnimatedScale(
        scale: selected ? 0.96 : 1.0,
        duration: MangrinSpecs.fastAnim,
        curve: Curves.easeOutCubic,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(outerRadius),
            border: selected
                ? Border.all(color: colors.primary, width: 2.5)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(innerRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (entry.customCoverPath != null &&
                    entry.customCoverPath!.trim().isNotEmpty)
                  Image.file(
                    File(entry.customCoverPath!),
                    fit: BoxFit.cover,
                    cacheWidth: compact ? 320 : 480,
                    errorBuilder: (_, _, _) => MangrinNetworkImage(
                      url: media.coverUrl,
                      fit: BoxFit.cover,
                      cacheWidth: compact ? 320 : 480,
                      fallbackColor: colors.surfaceElevated,
                    ),
                  )
                else
                  MangrinNetworkImage(
                    url: media.coverUrl,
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
                    top: compact ? 5 : 7,
                    left: compact ? 5 : 7,
                    right: selected ? (compact ? 26 : 34) : (compact ? 5 : 7),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (showUnreadBadges && unread > 0)
                          _MiniBadge(
                            label: '$unread',
                            bg: colors.primary,
                            fg: colors.onPrimary,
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
                    top: compact ? 5 : 7,
                    right: compact ? 5 : 7,
                    child: Container(
                      width: compact ? 20 : 24,
                      height: compact ? 20 : 24,
                      decoration: BoxDecoration(
                        color: colors.background,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_circle_rounded,
                        color: colors.primary,
                        size: compact ? 18 : 22,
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
                          media.title,
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 11.2 : 13.5,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(height: 3),
                          Text(
                            total != null
                                ? 'Ch. ${formatChapterNumber(entry.chaptersRead)} / $total'
                                : 'Ch. ${formatChapterNumber(entry.chaptersRead)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.secondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap, onLongPress: onLongPress),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

