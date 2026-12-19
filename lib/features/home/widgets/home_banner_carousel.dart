import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/stack_category_sheet.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/mangrin_image.dart';

/// Large sliding banner carousel of recommendations with opaque `+` Stack button,
/// rating/status/chapters row, and "Show more" description popup.
class HomeBannerCarousel extends StatefulWidget {
  const HomeBannerCarousel({
    super.key,
    required this.items,
    required this.library,
  });

  final List<MediaItem> items;
  final LibraryRepository library;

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

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final scope = MangrinShellScope.maybeOf(context);
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 292,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.items.length,
            onPageChanged: (i) => setState(() => _activeIndex = i),
            itemBuilder: (context, index) {
              final item = widget.items[index];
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
                                      extensions: scope?.extensions,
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
        if (widget.items.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              widget.items.length.clamp(0, 8),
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
