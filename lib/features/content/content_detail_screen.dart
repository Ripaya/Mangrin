import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_item.dart';
import '../../data/repositories/library_repository.dart';
import 'stack_category_sheet.dart';

/// Sleek curved detail screen for viewing full metadata & adding to Stack.
class ContentDetailScreen extends StatelessWidget {
  const ContentDetailScreen({
    super.key,
    required this.media,
    required this.library,
  });

  final MediaItem media;
  final LibraryRepository library;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ContentDetailScreen(media: media, library: library),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final heroImage = (media.bannerUrl != null && media.bannerUrl!.isNotEmpty)
        ? media.bannerUrl!
        : media.coverUrl;
    final topEdgeHeight = MediaQuery.paddingOf(context).top + 28;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          final tracked = library.entryFor(media.id);

          return Stack(
            children: [
              CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverAppBar(
                expandedHeight: 240,
                pinned: true,
                backgroundColor: colors.tertiary,
                leading: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ClipOval(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: Material(
                        color: colors.background.withValues(alpha: 0.7),
                        child: IconButton(
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: colors.onBackground,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ),
                  ),
                ),
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (heroImage != null && heroImage.isNotEmpty)
                        Image.network(
                          heroImage,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              Container(color: colors.tertiary),
                        )
                      else
                        Container(color: colors.tertiary),
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.15),
                              colors.background,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            width: 96,
                            height: 138,
                            color: colors.surfaceElevated,
                            child: media.coverUrl != null &&
                                    media.coverUrl!.isNotEmpty
                                ? Image.network(
                                    media.coverUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.menu_book_rounded,
                                      color: colors.tertiary,
                                    ),
                                  )
                                : Icon(
                                    Icons.menu_book_rounded,
                                    color: colors.tertiary,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.secondary.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  media.format.shortTag,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                media.title,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  height: 1.18,
                                  color: colors.onBackground,
                                ),
                              ),
                              if (media.subtitle != null &&
                                  media.subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  media.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.tertiary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (media.averageScore != null)
                          _StatChip(
                            icon: Icons.star_rounded,
                            label: media.averageScore!.toStringAsFixed(1),
                            accent: colors.secondary,
                          ),
                        _StatChip(
                          icon: Icons.circle,
                          label: media.publishingStatus.label,
                          accent: colors.primary,
                        ),
                        _StatChip(
                          icon: Icons.layers_outlined,
                          label: media.totalChapters != null
                              ? '${media.totalChapters} ch'
                              : 'Ongoing ch',
                          accent: colors.tertiary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => StackCategorySheet.show(
                              context,
                              media: media,
                              library: library,
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            icon: Icon(
                              tracked != null
                                  ? Icons.check_rounded
                                  : Icons.add_rounded,
                            ),
                            label: Text(
                              tracked != null
                                  ? '${tracked.status.label} • Ch. ${tracked.chaptersRead}'
                                  : 'Add to Stack',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        if (tracked != null) ...[
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () =>
                                library.incrementChapter(tracked.id),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.surfaceElevated,
                              foregroundColor: colors.primary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            child: const Text(
                              '+1',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (media.genres.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: media.genres
                            .map(
                              (g) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  g,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (media.synopsis != null &&
                        media.synopsis!.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        media.synopsis!,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.58,
                          color: colors.onBackground.withValues(alpha: 0.88),
                        ),
                      ),
                    ],
                    if (media.siteUrl != null) ...[
                      const SizedBox(height: 22),
                      Center(
                        child: TextButton.icon(
                          onPressed: () => launchUrl(
                            Uri.parse(media.siteUrl!),
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 17),
                          label: const Text('AniList'),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: topEdgeHeight,
                child: IgnorePointer(
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              colors.background.withValues(alpha: 0.48),
                              colors.background.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.onBackground,
            ),
          ),
        ],
      ),
    );
  }
}
