import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/mahomi_service.dart';
import '../../content/content_detail_screen.dart';
import '../../content/stack_category_sheet.dart';
import '../../content/widgets/trailer_banner_player.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/mangrin_motion.dart';
import '../../you/mahomi_screen.dart';
import '../../you/settings_screen.dart';

/// Large sliding banner carousel of content recommendations.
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
  final Set<String> _trailerPlayingIds = {};

  void _syncActiveIndex(int totalCount) {
    if (totalCount <= 0) {
      _activeIndex = 0;
    } else if (_activeIndex >= totalCount) {
      _activeIndex = totalCount - 1;
    }
  }

  @override
  void didUpdateWidget(covariant HomeBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final total = _activeRepoBanners().length + widget.items.length;
    if (_activeIndex >= total) {
      _syncActiveIndex(total);
    }
  }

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
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: colors.borderSubtle),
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
                            color: colors.primaryInk,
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

  List<Map<String, dynamic>> _activeRepoBanners() {
    final bundle = MahomiService.shared.activeBundle;
    if (bundle == null || !bundle.killSwitches.bannersEnabled) return const [];
    final disabled = bundle.killSwitches.disabledBanners.toSet();
    return bundle.banners.where((raw) {
      final id = raw['id']?.toString().trim() ?? '';
      final image = raw['image_url']?.toString().trim() ?? '';
      if (id.isNotEmpty && disabled.contains(id)) return false;
      return image.startsWith('https://');
    }).toList(growable: false);
  }

  Future<void> _handleRepoBannerTap(Map<String, dynamic> banner) async {
    final action = banner['action'] is Map
        ? Map<String, dynamic>.from(banner['action'] as Map)
        : const <String, dynamic>{};
    final kind = (action['type'] ?? banner['action_type'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final target = (action['target'] ?? action['url'] ?? banner['url'] ?? '')
        .toString()
        .trim();
    final scope = MangrinShellScope.maybeOf(context);
    switch (kind) {
      case 'open_screen':
      case 'open_tool':
        final prefs = scope?.prefs;
        if (prefs == null) break;
        if (target == 'mahomi') {
          await MahomiScreen.open(context, prefs: prefs);
        } else if (target == 'settings') {
          await SettingsScreen.open(context, prefs: prefs);
        }
        break;
      case 'open_url':
        final uri = Uri.tryParse(target);
        if (uri != null && uri.scheme == 'https') {
          try {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (_) {}
        }
        break;
      default:
        break;
    }
  }

  double _signedDeltaFor(int index, int activeIdx) {
    if (_controller.hasClients && _controller.position.haveDimensions) {
      final page = _controller.page ?? activeIdx.toDouble();
      return (page - index).clamp(-1.0, 1.0);
    }
    if (index == activeIdx) return 0.0;
    return index > activeIdx ? -1.0 : 1.0;
  }

  Widget _applyCarouselTransform({
    required double delta,
    required Widget child,
  }) {
    // Skip Opacity saveLayer on the resting active card so AndroidView
    // trailer surfaces never flicker or smear rounded corners.
    if (delta < 0.002) return child;
    return Transform.scale(
      scale: 1.0 - (delta * 0.048),
      child: Opacity(
        opacity: (1.0 - (delta * 0.16)).clamp(0.0, 1.0),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final scope = MangrinShellScope.maybeOf(context);
    final mq = MediaQuery.of(context);
    final bannerCacheWidth = (mq.size.width * mq.devicePixelRatio.clamp(1.0, 3.0))
        .round()
        .clamp(640, 1200);
    final textExtra =
        ((mq.textScaler.scale(1.0) - 1.0).clamp(0.0, 0.6)) * 100.0;
    final carouselHeight = 292.0 + textExtra;

    return ListenableBuilder(
      listenable: MahomiService.shared,
      builder: (context, _) {
        final repoBanners = _activeRepoBanners();
        final totalCount = repoBanners.length + widget.items.length;
        if (totalCount == 0) {
          return const SizedBox.shrink();
        }
        final activeIdx = _activeIndex.clamp(0, totalCount - 1);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: carouselHeight,
              child: PageView.builder(
                controller: _controller,
                itemCount: totalCount,
                onPageChanged: (i) => setState(() => _activeIndex = i),
                itemBuilder: (context, index) {
                  if (index < repoBanners.length) {
                    final banner = repoBanners[index];
                    final title = banner['title']?.toString().trim() ?? '';
                    final subtitle = banner['subtitle']?.toString().trim() ?? '';
                    final imageUrl = banner['image_url']?.toString().trim() ?? '';
                    return AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final delta = _signedDeltaFor(index, activeIdx).abs();
                        return _applyCarouselTransform(
                          delta: delta,
                          child: child!,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: Material(
                            color: colors.surfaceElevated,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                MangrinNetworkImage(
                                  url: imageUrl,
                                  fit: BoxFit.cover,
                                  cacheWidth: bannerCacheWidth,
                                  fallbackColor: colors.surfaceElevated,
                                ),
                                Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(alpha: 0.08),
                                        Colors.black.withValues(alpha: 0.82),
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 18,
                                  right: 18,
                                  bottom: 18,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (title.isNotEmpty)
                                        Text(
                                          title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                            height: 1.15,
                                          ),
                                        ),
                                      if (subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.86),
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Positioned.fill(
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      onTap: () =>
                                          _handleRepoBannerTap(banner),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                  final item = widget.items[index - repoBanners.length];
                  final prefs = scope?.prefs;
                  final bgImage =
                      (item.bannerUrl != null && item.bannerUrl!.isNotEmpty)
                          ? item.bannerUrl!
                          : item.coverUrl;
                  final desc = (item.synopsis ?? '').trim();
                  final isLongDesc = desc.length > 96;
                  final trailerPlaying = _trailerPlayingIds.contains(item.id);

                  return AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      final delta = _signedDeltaFor(index, activeIdx).abs();
                      return _applyCarouselTransform(
                        delta: delta,
                        child: child!,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MangrinPressScale(
                            pressedScale: 0.975,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: Material(
                                color: colors.surfaceElevated,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    AnimatedBuilder(
                                      animation: _controller,
                                      builder: (context, imageChild) {
                                        final signedDelta = _signedDeltaFor(
                                          index,
                                          activeIdx,
                                        );
                                        return Transform.translate(
                                          offset: Offset(-signedDelta * 14, 0),
                                          child: Transform.scale(
                                            scale: 1.13,
                                            child: imageChild,
                                          ),
                                        );
                                      },
                                      child: MangrinNetworkImage(
                                        url: bgImage,
                                        fit: BoxFit.cover,
                                        cacheWidth: bannerCacheWidth,
                                        fallbackColor: colors.surfaceElevated,
                                      ),
                                    ),
                                    ListenableBuilder(
                                      listenable: prefs == null
                                          ? widget.library
                                          : Listenable.merge(
                                              [widget.library, prefs],
                                            ),
                                      builder: (context, _) {
                                        final canPlay = index == activeIdx &&
                                            !widget.library.isTracked(item.id) &&
                                            (prefs?.showTrailers ?? true);
                                        return TrailerBannerOverlay(
                                          media: item,
                                          enabled: canPlay,
                                          onPlayingChanged: (playing) {
                                            WidgetsBinding.instance
                                                .addPostFrameCallback((_) {
                                              if (!mounted) return;
                                              final changed = playing
                                                  ? _trailerPlayingIds
                                                      .add(item.id)
                                                  : _trailerPlayingIds
                                                      .remove(item.id);
                                              if (changed) setState(() {});
                                            });
                                          },
                                        );
                                      },
                                    ),
                                    AnimatedOpacity(
                                      opacity: trailerPlaying ? 0.15 : 1.0,
                                      duration:
                                          const Duration(milliseconds: 350),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.black
                                                  .withValues(alpha: 0.12),
                                              Colors.black
                                                  .withValues(alpha: 0.45),
                                              Colors.black
                                                  .withValues(alpha: 0.88),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Foreground ink ripple for card taps
                                    Positioned.fill(
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                          onTap: () => ContentDetailScreen.open(
                                            context,
                                            media: item,
                                            library: widget.library,
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Bottom-left metadata stack (fades swiftly when trailer plays)
                                    Positioned(
                                      left: 18,
                                      right: 18,
                                      top: 66,
                                      bottom: 16,
                                      child: IgnorePointer(
                                        ignoring: trailerPlaying,
                                        child: AnimatedOpacity(
                                          opacity: trailerPlaying ? 0.0 : 1.0,
                                          duration:
                                              const Duration(milliseconds: 320),
                                          child: Align(
                                            alignment: Alignment.bottomLeft,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.title,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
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
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    if (item.averageScore !=
                                                        null)
                                                      _MetaPill(
                                                        text:
                                                            '★ ${item.averageScore!.toStringAsFixed(1)}',
                                                        color: colors.secondary,
                                                      ),
                                                    _MetaPill(
                                                      text: item
                                                          .publishingStatus
                                                          .label,
                                                      color: Colors.white,
                                                    ),
                                                    _MetaPill(
                                                      text:
                                                          item.totalChapters !=
                                                                  null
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
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: Colors.white
                                                          .withValues(
                                                            alpha: 0.85,
                                                          ),
                                                      fontSize: 12.5,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                  if (isLongDesc) ...[
                                                    const SizedBox(height: 4),
                                                    GestureDetector(
                                                      behavior: HitTestBehavior
                                                          .opaque,
                                                      onTap: () =>
                                                          _showFullDescription(
                                                        item,
                                                      ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          vertical: 4,
                                                        ),
                                                        child: Text(
                                                          'Show more',
                                                          style: TextStyle(
                                                            color: colors
                                                                .secondary,
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Top-right opaque circle `+` button kept steady outside press-scale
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
                                      width: MangrinSpecs.circleButtonSize,
                                      height: MangrinSpecs.circleButtonSize,
                                      child: AnimatedSwitcher(
                                        duration: MangrinSpecs.fastAnim,
                                        transitionBuilder: (child, anim) =>
                                            ScaleTransition(
                                          scale: CurvedAnimation(
                                            parent: anim,
                                            curve: Curves.easeOutBack,
                                          ),
                                          child: FadeTransition(
                                            opacity: anim,
                                            child: child,
                                          ),
                                        ),
                                        child: Icon(
                                          tracked
                                              ? Icons.check_rounded
                                              : Icons.add_rounded,
                                          key: ValueKey(tracked),
                                          size: 22,
                                          color: tracked
                                              ? colors.primary
                                              : colors.onBackground,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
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
                  totalCount.clamp(0, 12),
                  (index) {
                    final dotCount = totalCount.clamp(1, 12);
                    final mappedActive = activeIdx.clamp(0, dotCount - 1);
                    final selected = index == mappedActive;
                    return AnimatedContainer(
                      duration: MangrinSpecs.fastAnim,
                      curve: MangrinCurves.spring,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: selected ? 20 : 6,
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
      },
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
