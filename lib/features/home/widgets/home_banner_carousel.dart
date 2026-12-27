import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/mahomi_service.dart';
import '../../../data/services/personalization_service.dart';
import '../../content/content_detail_screen.dart';
import '../../content/stack_category_sheet.dart';
import '../../content/widgets/trailer_banner_player.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/mangrin_glass.dart';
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
    this.personalization,
  });

  final List<MediaItem> items;
  final LibraryRepository library;
  final PersonalizationService? personalization;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: 0.90);
  int _activeIndex = 0;
  final Set<String> _trailerPlayingIds = {};
  final Set<String> _recordedImpressionIds = {};

  PersonalizationService get _personalization =>
      widget.personalization ?? PersonalizationService.shared;

  void _recordActiveImpressionIfNeeded(int activeIdx) {
    final repoCount = _activeRepoBanners().length;
    final mediaIdx = activeIdx - repoCount;
    if (mediaIdx < 0 || mediaIdx >= widget.items.length) return;
    final item = widget.items[mediaIdx];
    if (!_recordedImpressionIds.add(item.id)) return;
    final prefs = MangrinShellScope.maybeOf(context)?.prefs;
    unawaited(
      _personalization.recordCarouselImpression(
        item,
        enabled: prefs?.personalizationEnabled ?? true,
        incognito: prefs?.incognitoMode ?? false,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final total = _activeRepoBanners().length + widget.items.length;
      if (total > 0) {
        _recordActiveImpressionIfNeeded(_activeIndex.clamp(0, total - 1));
      }
    });
  }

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
    if (!identical(oldWidget.items, widget.items) && total > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final currentTotal = _activeRepoBanners().length + widget.items.length;
        if (currentTotal > 0) {
          _recordActiveImpressionIfNeeded(
            _activeIndex.clamp(0, currentTotal - 1),
          );
        }
      });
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
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(28),
          blurSigma: 16,
          tintColor: colors.background,
          tintOpacity: 0.84,
          glossIntensity: 1.0,
          rimWidth: 1.05,
          padding: const EdgeInsets.all(22),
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
    );
  }

  void _showTasteFeedbackSheet(MediaItem item) {
    final colors = MangrinColors.of(context);
    final prefs = MangrinShellScope.maybeOf(context)?.prefs;
    final enabled = prefs?.personalizationEnabled ?? true;
    final incognito = prefs?.incognitoMode ?? false;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(28),
          blurSigma: 16,
          tintColor: colors.background,
          tintOpacity: 0.86,
          glossIntensity: 1.0,
          rimWidth: 1.05,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(
                  Icons.thumb_up_rounded,
                  color: colors.secondaryInk,
                ),
                title: const Text('More like this'),
                onTap: () async {
                  Navigator.of(sheetCtx).pop();
                  await _personalization.boostItem(
                    item,
                    enabled: enabled,
                    incognito: incognito,
                  );
                  if (!mounted) return;
                  showMangrinSnackBar(
                    context,
                    'Showing more titles like ${item.title}',
                  );
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: Icon(
                  Icons.visibility_off_rounded,
                  color: colors.primaryInk,
                ),
                title: const Text('Not interested'),
                onTap: () async {
                  Navigator.of(sheetCtx).pop();
                  await _personalization.dismissItem(
                    item,
                    enabled: enabled,
                    incognito: incognito,
                  );
                  if (!mounted) return;
                  showMangrinSnackBar(
                    context,
                    'Hidden from your recommendations',
                  );
                },
              ),
            ],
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
      final page = _controller.page;
      if (page != null && page.isFinite) {
        return (page - index).clamp(-1.0, 1.0);
      }
      return (activeIdx.toDouble() - index).clamp(-1.0, 1.0);
    }
    if (index == activeIdx) return 0.0;
    return index > activeIdx ? -1.0 : 1.0;
  }

  Widget _applyCarouselTransform({
    required double delta,
    required Widget child,
  }) {
    final safeDelta = delta.isFinite ? delta.clamp(0.0, 1.0) : 0.0;
    final resting = safeDelta < 0.002;
    // Keep Transform and Opacity always in the tree so crossing the resting
    // threshold never unmounts card state (MangrinPressScale, InkWell, or
    // TrailerBannerOverlay/AndroidView) mid-gesture. Opacity 1.0 takes
    // Flutter's fast path with no saveLayer.
    return Transform.scale(
      scale: resting ? 1.0 : 1.0 - (safeDelta * 0.048),
      child: Opacity(
        opacity: resting ? 1.0 : (1.0 - (safeDelta * 0.16)).clamp(0.0, 1.0),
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
                onPageChanged: (i) {
                  setState(() => _activeIndex = i);
                  _recordActiveImpressionIfNeeded(i);
                },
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
                                const Positioned.fill(
                                  child: MangrinGlossOverlay(
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(28)),
                                    intensity: 0.55,
                                  ),
                                ),
                                const Positioned.fill(
                                  child: MangrinGlassRim(
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(28)),
                                    strokeWidth: 1.15,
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
                                    // Foreground ink ripple + long-press taste feedback
                                    Positioned.fill(
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                          onLongPress: () =>
                                              _showTasteFeedbackSheet(item),
                                          onTap: () {
                                            unawaited(
                                              _personalization.recordCarouselTap(
                                                item,
                                                enabled:
                                                    prefs?.personalizationEnabled ??
                                                        true,
                                                incognito:
                                                    prefs?.incognitoMode ??
                                                        false,
                                              ),
                                            );
                                            ContentDetailScreen.open(
                                              context,
                                              media: item,
                                              library: widget.library,
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    // Scroll-reactive specular sheen (fades to 0 while trailer plays)
                                    Positioned.fill(
                                      child: AnimatedBuilder(
                                        animation: _controller,
                                        builder: (context, _) {
                                          final signed = _signedDeltaFor(
                                            index,
                                            activeIdx,
                                          );
                                          return MangrinGlossSheen(
                                            progress: signed,
                                            opacity: trailerPlaying ? 0.0 : 0.9,
                                          );
                                        },
                                      ),
                                    ),
                                    const Positioned.fill(
                                      child: MangrinGlassRim(
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(28),
                                        ),
                                        strokeWidth: 1.15,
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
                                return MangrinGlassSurface(
                                  borderRadius: BorderRadius.circular(999),
                                  blurSigma: 10,
                                  tintColor: colors.background,
                                  tintOpacity: 0.72,
                                  glossIntensity: 1.1,
                                  rimWidth: 1.0,
                                  shadows: [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.22),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                  child: Material(
                                    type: MaterialType.transparency,
                                    shape: const CircleBorder(),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.24),
          width: 0.8,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
