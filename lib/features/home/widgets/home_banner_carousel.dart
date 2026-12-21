import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/promo_banner.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/stack_category_sheet.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../stack/widgets/downloads_queue_sheet.dart';
import '../../you/about_screen.dart';
import '../../you/mahomi_screen.dart';
import '../../you/settings_screen.dart';

/// Large sliding banner carousel of recommendations plus optional custom repo
/// banners with declarative, allowlisted tap actions.
class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({
    super.key,
    required this.items,
    required this.library,
    this.promoBanners = const [],
  });

  final List<MediaItem> items;
  final LibraryRepository library;
  final List<PromoBanner> promoBanners;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: 0.90);
  int _activeIndex = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _showFullDescription(MediaItem item) {
    final colors = MangrinColors.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.3),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      item.synopsis ?? '',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.55,
                        color: colors.onBackground.withValues(alpha: 0.88),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          'Close',
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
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

  Future<void> _executeBannerAction(BannerAction? action) async {
    if (action == null || !action.isAllowed || !mounted) return;
    final scope = MangrinShellScope.maybeOf(context);
    switch (action.type) {
      case BannerActionType.openScreen:
        switch (action.target?.toLowerCase()) {
          case 'mahomi':
            if (scope?.prefs != null) {
              await MahomiScreen.open(context, prefs: scope!.prefs!);
            }
          case 'settings':
            if (scope?.prefs != null) {
              await SettingsScreen.open(context, prefs: scope!.prefs!);
            }
          case 'about':
            await AboutScreen.open(context);
          default:
            break;
        }
      case BannerActionType.openTool:
        switch (action.target?.toLowerCase()) {
          case 'downloads':
            await DownloadsQueueSheet.show(
              context,
              library: widget.library,
              prefs: scope?.prefs,
            );
          case 'incognito_toggle':
            if (scope?.prefs != null) {
              await scope!.prefs!
                  .setIncognitoMode(!scope.prefs!.incognitoMode);
            }
          case 'downloaded_only_toggle':
            if (scope?.prefs != null) {
              await scope!.prefs!
                  .setDownloadedOnlyMode(!scope.prefs!.downloadedOnlyMode);
            }
        }
      case BannerActionType.openContent:
        final id = action.target;
        if (id == null) return;
        final found = widget.library.entryFor(id)?.media ??
            widget.items.where((m) => m.id == id).firstOrNull;
        if (found != null) {
          await ContentDetailScreen.open(
            context,
            media: found,
            library: widget.library,
          );
        }
      case BannerActionType.openSearch:
        final g = action.params['genre']?.toString();
        final t = action.params['tag']?.toString();
        scope?.onOpenHomeFilter(genre: g, tag: t);
      case BannerActionType.openUrl:
        final uri = Uri.tryParse(action.target ?? '');
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      case BannerActionType.chain:
        for (final step in action.steps) {
          await _executeBannerAction(step);
        }
      case BannerActionType.unknown:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final scope = MangrinShellScope.maybeOf(context);
    final promos = widget.promoBanners.where((b) => b.isValid).toList();
    final totalCount = promos.length + widget.items.length;
    if (totalCount == 0) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 292,
          child: PageView.builder(
            controller: _controller,
            itemCount: totalCount,
            onPageChanged: (i) => setState(() => _activeIndex = i),
            itemBuilder: (context, index) {
              if (index < promos.length) {
                final promo = promos[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Material(
                      color: colors.surfaceElevated,
                      child: InkWell(
                        onTap: () => _executeBannerAction(promo.action),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MangrinNetworkImage(
                              url: promo.imageUrl,
                              fit: BoxFit.cover,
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
                            if (promo.badge != null && promo.badge!.isNotEmpty)
                              Positioned(
                                top: 14,
                                left: 14,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.secondary,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    promo.badge!,
                                    style: const TextStyle(
                                      color: Colors.black,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 18,
                              right: 18,
                              bottom: 18,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    promo.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  if (promo.subtitle != null &&
                                      promo.subtitle!.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      promo.subtitle!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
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
              final item = widget.items[index - promos.length];
              final bgImage =
                  (item.bannerUrl != null && item.bannerUrl!.isNotEmpty)
                      ? item.bannerUrl!
                      : item.coverUrl;
              final desc = (item.synopsis ?? '').trim();
              final isLongDesc = desc.length > 96;

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Material(
                    color: colors.surfaceElevated,
                    child: InkWell(
                      onTap: () => ContentDetailScreen.open(
                        context,
                        media: item,
                        library: widget.library,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MangrinNetworkImage(
                            url: bgImage,
                            fit: BoxFit.cover,
                            fallbackColor: colors.surfaceElevated,
                          ),
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.12),
                                  Colors.black.withValues(alpha: 0.45),
                                  Colors.black.withValues(alpha: 0.88),
                                ],
                              ),
                            ),
                          ),
                          // Top-right opaque circle `+` button
                          Positioned(
                            top: 14,
                            right: 14,
                            child: ListenableBuilder(
                              listenable: widget.library,
                              builder: (context, _) {
                                final tracked =
                                    widget.library.isTracked(item.id);
                                return Material(
                                  color: colors.background,
                                  shape: const CircleBorder(),
                                  elevation: 2,
                                  child: InkWell(
                                    onTap: () => StackCategorySheet.show(
                                      context,
                                      media: item,
                                      library: widget.library,
                                      prefs: scope?.prefs,
                                      anilistAuth: scope?.anilistAuth,
                                    ),
                                    customBorder: const CircleBorder(),
                                    child: SizedBox(
                                      width: 42,
                                      height: 42,
                                      child: Icon(
                                        tracked
                                            ? Icons.check_rounded
                                            : Icons.add_rounded,
                                        size: 22,
                                        color: tracked
                                            ? colors.primary
                                            : colors.onBackground,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          // Bottom-left metadata stack
                          Positioned(
                            left: 18,
                            right: 18,
                            bottom: 16,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (item.averageScore != null)
                                      _MetaPill(
                                        text:
                                            '★ ${item.averageScore!.toStringAsFixed(1)}',
                                        color: colors.secondary,
                                      ),
                                    _MetaPill(
                                      text: item.publishingStatus.label,
                                      color: Colors.white,
                                    ),
                                    _MetaPill(
                                      text: item.totalChapters != null
                                          ? '${item.totalChapters} ch'
                                          : 'Ongoing',
                                      color: Colors.white70,
                                    ),
                                  ],
                                ),
                                if (desc.isNotEmpty) ...[
                                  const SizedBox(height: 7),
                                  Text(
                                    desc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.85),
                                      fontSize: 12.5,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (isLongDesc) ...[
                                    const SizedBox(height: 4),
                                    GestureDetector(
                                      onTap: () => _showFullDescription(item),
                                      child: Text(
                                        'Show more',
                                        style: TextStyle(
                                          color: colors.secondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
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
            },
          ),
        ),
        if (totalCount > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              totalCount.clamp(0, 10),
              (index) {
                final selected = index == _activeIndex;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: selected ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.primary
                        : colors.tertiary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
