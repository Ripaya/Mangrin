part of '../media_collection_view.dart';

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MangrinPressScale(
      pressedScale: 0.975,
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(20),
        blurSigma: 0,
        tintColor: colors.surfaceElevated,
        tintOpacity: isDark ? 0.80 : 0.90,
        glossIntensity: isDark ? 0.65 : 0.85,
        rimWidth: 0.85,
        child: Material(
          type: MaterialType.transparency,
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: colors.mutedInk),
                ],
              ),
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

    return MangrinPressScale(
      pressedScale: 0.975,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 164,
          child: Stack(
            fit: StackFit.expand,
            children: [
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
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '#$rank',
                      style: TextStyle(
                        color: colors.onPrimary,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
              const MangrinGlossOverlay(
                borderRadius: BorderRadius.all(Radius.circular(24)),
                intensity: 0.55,
              ),
              const MangrinGlassRim(
                borderRadius: BorderRadius.all(Radius.circular(24)),
                strokeWidth: 1.0,
              ),
            ],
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            MangrinNetworkImage(
              url: item.coverUrl,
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
            MangrinGlossOverlay(
              borderRadius: BorderRadius.circular(compact ? 14 : 20),
              intensity: 0.45,
            ),
            MangrinGlassRim(
              borderRadius: BorderRadius.circular(compact ? 14 : 20),
              strokeWidth: 0.9,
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
                      color: colors.onPrimary,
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
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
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
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
    final hasLocal = localPath != null && localPath!.trim().isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        color: colors.surfaceControl,
        child: hasLocal
            ? Image.file(
                File(localPath!),
                fit: BoxFit.cover,
                cacheWidth: (width * 3).round(),
                errorBuilder: (_, _, _) => MangrinNetworkImage(
                  url: url,
                  fit: BoxFit.cover,
                  cacheWidth: (width * 3).round(),
                  fallbackColor: colors.surfaceControl,
                ),
              )
            : MangrinNetworkImage(
                url: url,
                fit: BoxFit.cover,
                cacheWidth: (width * 3).round(),
                fallbackColor: colors.surfaceControl,
              ),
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
