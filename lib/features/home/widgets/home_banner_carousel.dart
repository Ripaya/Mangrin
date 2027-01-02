import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/navigation/mangrin_page_route.dart';
import '../../../core/personalization/on_device_personalization_engine.dart';
import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/publishing_status.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/history_service.dart';
import '../../../data/services/mahomi_service.dart';
import '../../../data/services/personalization_service.dart';
import '../../../data/services/tracking_sync_service.dart';
import '../../content/content_detail_screen.dart';
import '../../content/stack_category_sheet.dart';
import '../../content/widgets/trailer_banner_player.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/mangrin_controls.dart';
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
    this.seasonalIds = const {},
    this.seasonLabel,
  });

  final List<MediaItem> items;
  final LibraryRepository library;
  final PersonalizationService? personalization;
  final Set<String> seasonalIds;
  final String? seasonLabel;

  @override
  State<HomeBannerCarousel> createState() => _HomeBannerCarouselState();
}

class _HomeBannerCarouselState extends State<HomeBannerCarousel> {
  final _controller = PageController(viewportFraction: 0.90);
  final Map<String, GlobalKey> _cardKeys = {};
  int _activeIndex = 0;
  String? _activeKey;
  final Set<String> _trailerPlayingIds = {};
  final Set<String> _recordedImpressionIds = {};

  PersonalizationService get _personalization =>
      widget.personalization ?? PersonalizationService.shared;

  GlobalKey _keyForSlot(String slotKey) =>
      _cardKeys.putIfAbsent(slotKey, GlobalKey.new);

  String _repoBannerKey(Map<String, dynamic> banner, int fallbackIndex) {
    final id = banner['id']?.toString().trim() ?? '';
    final url = banner['image_url']?.toString().trim() ?? '';
    if (id.isNotEmpty) return 'repo:$id';
    if (url.isNotEmpty) return 'repo:$url';
    return 'repo:$fallbackIndex';
  }

  List<String> _slotKeys(List<Map<String, dynamic>> repoBanners) => [
    for (var i = 0; i < repoBanners.length; i++)
      _repoBannerKey(repoBanners[i], i),
    for (final item in widget.items) 'media:${item.id}',
  ];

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
    unawaited(
      OnDevicePersonalizationEngine.shared.recordImpression(
        item,
        enabled: prefs?.personalizationEnabled ?? true,
        incognito: prefs?.incognitoMode ?? false,
        library: widget.library,
      ),
    );
  }

  void _syncActiveToCurrentItems({bool scheduleJump = false}) {
    final repoBanners = _activeRepoBanners();
    final keys = _slotKeys(repoBanners);
    _cardKeys.removeWhere((k, _) => !keys.contains(k));
    if (keys.isEmpty) {
      _activeIndex = 0;
      _activeKey = null;
      return;
    }

    int target = _activeIndex;
    if (_activeKey != null) {
      final found = keys.indexOf(_activeKey!);
      target = found >= 0 ? found : target.clamp(0, keys.length - 1);
    } else {
      target = target.clamp(0, keys.length - 1);
    }

    final changed = target != _activeIndex;
    _activeIndex = target;
    _activeKey = keys[target];

    if (scheduleJump &&
        (changed ||
            (_controller.hasClients &&
                _controller.position.haveDimensions &&
                _controller.page?.round() != target))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.hasClients) return;
        if (!_controller.position.haveDimensions) return;
        final currentCount = _activeRepoBanners().length + widget.items.length;
        if (currentCount <= 0) return;
        final clamped = _activeIndex.clamp(0, currentCount - 1);
        if (_controller.page?.round() != clamped) {
          _controller.jumpToPage(clamped);
        }
      });
    }
  }

  void _onMahomiChanged() {
    if (!mounted) return;
    setState(() {
      _syncActiveToCurrentItems(scheduleJump: true);
    });
  }

  @override
  void initState() {
    super.initState();
    MahomiService.shared.addListener(_onMahomiChanged);
    _syncActiveToCurrentItems();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final total = _activeRepoBanners().length + widget.items.length;
      if (total > 0) {
        _recordActiveImpressionIfNeeded(_activeIndex.clamp(0, total - 1));
      }
    });
  }

  @override
  void didUpdateWidget(covariant HomeBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActiveToCurrentItems(scheduleJump: true);
    final total = _activeRepoBanners().length + widget.items.length;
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
    MahomiService.shared.removeListener(_onMahomiChanged);
    _controller.dispose();
    super.dispose();
  }

  void _openMediaDetail(MediaItem item, {bool openChaptersOnStart = false}) {
    final prefs = MangrinShellScope.maybeOf(context)?.prefs;
    unawaited(
      _personalization.recordCarouselTap(
        item,
        enabled: prefs?.personalizationEnabled ?? true,
        incognito: prefs?.incognitoMode ?? false,
      ),
    );
    ContentDetailScreen.open(
      context,
      media: item,
      library: widget.library,
      openChaptersOnStart: openChaptersOnStart,
    );
  }

  Future<void> _saveToStack(MediaItem item) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final anilistAuth = scope?.anilistAuth;
    final entry = await widget.library.trackMedia(item);
    unawaited(
      HistoryService.shared.recordTracked(
        item,
        statusLabel: entry.status.label,
        incognito: prefs?.incognitoMode ?? false,
      ),
    );
    if (entry.anilistTrackingEnabled && anilistAuth?.isLoggedIn == true) {
      unawaited(
        TrackingSyncService.saveAndSyncEntry(
          entry: entry,
          library: widget.library,
          prefs: prefs,
          anilistAuth: anilistAuth,
        ),
      );
    }
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      'Saved · ${entry.status.label}',
      actionLabel: 'Edit',
      onAction: () {
        if (!mounted) return;
        unawaited(
          StackCategorySheet.show(
            context,
            media: item,
            library: widget.library,
            prefs: prefs,
            anilistAuth: anilistAuth,
          ),
        );
      },
    );
  }

  void _expandBannerDescription(MediaItem item, String slotKey) {
    final scope = MangrinShellScope.maybeOf(context);
    final cardContext = _cardKeys[slotKey]?.currentContext;
    Rect? originRect;
    if (cardContext != null) {
      final box = cardContext.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        originRect = box.localToGlobal(Offset.zero) & box.size;
      }
    }
    final size = MediaQuery.sizeOf(context);
    originRect ??= Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.36),
      width: size.width * 0.88,
      height: (size.width * 0.70).clamp(280.0, 340.0),
    );

    final bgImage =
        (item.bannerUrl != null && item.bannerUrl!.isNotEmpty)
            ? item.bannerUrl!
            : item.coverUrl;

    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (routeContext, animation, secondaryAnimation) {
          return _ExpandedBannerDescriptionOverlay(
            item: item,
            imageUrl: bgImage,
            originRect: originRect!,
            animation: animation,
            library: widget.library,
            onOpenDetail: () {
              final prefs = MangrinShellScope.maybeOf(context)?.prefs;
              unawaited(
                _personalization.recordCarouselTap(
                  item,
                  enabled: prefs?.personalizationEnabled ?? true,
                  incognito: prefs?.incognitoMode ?? false,
                ),
              );
              Navigator.of(routeContext).pushReplacement<void, void>(
                MangrinPageRoute<void>(
                  builder: (_) => ContentDetailScreen(
                    media: item,
                    library: widget.library,
                  ),
                ),
              );
            },
            onRead: () {
              final prefs = MangrinShellScope.maybeOf(context)?.prefs;
              unawaited(
                _personalization.recordCarouselTap(
                  item,
                  enabled: prefs?.personalizationEnabled ?? true,
                  incognito: prefs?.incognitoMode ?? false,
                ),
              );
              Navigator.of(routeContext).pushReplacement<void, void>(
                MangrinPageRoute<void>(
                  builder: (_) => ContentDetailScreen(
                    media: item,
                    library: widget.library,
                    openChaptersOnStart: true,
                  ),
                ),
              );
            },
            onSaveOrEditStack: () {
              if (widget.library.isTracked(item.id)) {
                unawaited(
                  StackCategorySheet.show(
                    routeContext,
                    media: item,
                    library: widget.library,
                    prefs: scope?.prefs,
                    anilistAuth: scope?.anilistAuth,
                  ),
                );
              } else {
                unawaited(_saveToStack(item));
              }
            },
          );
        },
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
          blurSigma: 12,
          tintColor: colors.background,
          tintOpacity: 0.88,
          rimWidth: 0.0,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 10),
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
                  await OnDevicePersonalizationEngine.shared.recordNotInterested(
                    item,
                    enabled: enabled,
                    incognito: incognito,
                    library: widget.library,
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
    return Transform.scale(
      scale: resting ? 1.0 : 1.0 - (safeDelta * 0.045),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scope = MangrinShellScope.maybeOf(context);
    final mq = MediaQuery.of(context);
    final bannerCacheWidth =
        (mq.size.width * mq.devicePixelRatio.clamp(1.0, 3.0))
            .round()
            .clamp(640, 1200);
    final baseHeight = (mq.size.width * 0.72).clamp(288.0, 344.0);
    final textExtra =
        ((mq.textScaler.scale(1.0) - 1.0).clamp(0.0, 0.8)) * 160.0;
    final carouselHeight = baseHeight + textExtra;
    final cardShadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ];

    final repoBanners = _activeRepoBanners();
    final keys = _slotKeys(repoBanners);
    final totalCount = keys.length;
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
            padEnds: true,
            itemCount: totalCount,
            onPageChanged: (i) {
              if (i != _activeIndex ||
                  (i >= 0 && i < keys.length && _activeKey != keys[i])) {
                setState(() {
                  _activeIndex = i;
                  if (i >= 0 && i < keys.length) {
                    _activeKey = keys[i];
                  }
                });
              }
              _recordActiveImpressionIfNeeded(i);
            },
            itemBuilder: (context, index) {
              final slotKey = keys[index];
              if (index < repoBanners.length) {
                final banner = repoBanners[index];
                final title = banner['title']?.toString().trim() ?? '';
                final subtitle = banner['subtitle']?.toString().trim() ?? '';
                final imageUrl = banner['image_url']?.toString().trim() ?? '';
                return KeyedSubtree(
                  key: ValueKey(slotKey),
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      final delta = _signedDeltaFor(index, activeIdx).abs();
                      return _applyCarouselTransform(
                        delta: delta,
                        child: child!,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: cardShadow,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: Material(
                            color: colors.surfaceElevated,
                            child: InkWell(
                              onTap: () => _handleRepoBannerTap(banner),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  RepaintBoundary(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        MangrinNetworkImage(
                                          url: imageUrl,
                                          fit: BoxFit.cover,
                                          cacheWidth: bannerCacheWidth,
                                          fallbackColor: colors.surfaceElevated,
                                        ),
                                        DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.black.withValues(
                                                  alpha: 0.08,
                                                ),
                                                Colors.black.withValues(
                                                  alpha: 0.82,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Positioned(
                                    left: 18,
                                    right: 18,
                                    bottom: 18,
                                    child: IgnorePointer(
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
                                                color: Colors.white.withValues(
                                                  alpha: 0.86,
                                                ),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ],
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
              final trailerPlaying =
                  index == activeIdx && _trailerPlayingIds.contains(item.id);

              return KeyedSubtree(
                key: ValueKey(slotKey),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final delta = _signedDeltaFor(index, activeIdx).abs();
                    return _applyCarouselTransform(
                      delta: delta,
                      child: child!,
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MangrinPressScale(
                          pressedScale: 0.975,
                          child: Container(
                            key: _keyForSlot(slotKey),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: cardShadow,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: Material(
                                color: colors.surfaceElevated,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    // Background banner art with subtle parallax
                                    RepaintBoundary(
                                      child: AnimatedBuilder(
                                        animation: _controller,
                                        builder: (context, imageChild) {
                                          final signedDelta = _signedDeltaFor(
                                            index,
                                            activeIdx,
                                          );
                                          return Transform.translate(
                                            offset: Offset(
                                              -signedDelta * 14,
                                              0,
                                            ),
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
                                    ),
                                    // Optional Beta trailer overlay (default OFF)
                                    ListenableBuilder(
                                      listenable: prefs == null
                                          ? widget.library
                                          : Listenable.merge(
                                              [widget.library, prefs],
                                            ),
                                      builder: (context, _) {
                                        final canPlay =
                                            index == activeIdx &&
                                            !widget.library.isTracked(
                                              item.id,
                                            ) &&
                                            (prefs?.showTrailers ?? false);
                                        return TrailerBannerOverlay(
                                          media: item,
                                          enabled: canPlay,
                                          onPlayingChanged: (playing) {
                                            WidgetsBinding.instance
                                                .addPostFrameCallback((_) {
                                              if (!mounted) return;
                                              final changed = playing
                                                  ? _trailerPlayingIds.add(
                                                      item.id,
                                                    )
                                                  : _trailerPlayingIds.remove(
                                                      item.id,
                                                    );
                                              if (changed) setState(() {});
                                            });
                                          },
                                        );
                                      },
                                    ),
                                    // Bottom gradient scrim
                                    IgnorePointer(
                                      child: AnimatedOpacity(
                                        opacity: trailerPlaying ? 0.15 : 1.0,
                                        duration: const Duration(
                                          milliseconds: 350,
                                        ),
                                        child: const DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Color(0x1F000000),
                                                Color(0x73000000),
                                                Color(0xE0000000),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Full-card tap & long-press hitbox cleanly
                                    // unobstructed by non-interactive text!
                                    Positioned.fill(
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: InkWell(
                                          key: ValueKey(
                                            'banner_tap_${item.id}',
                                          ),
                                          onLongPress: () =>
                                              _showTasteFeedbackSheet(item),
                                          onTap: () => _openMediaDetail(item),
                                        ),
                                      ),
                                    ),
                                    // Bottom metadata overlay: non-interactive
                                    // text uses IgnorePointer so tapping title,
                                    // pills, or synopsis opens Content View;
                                    // only "Show more" intercepts its own tap.
                                    Positioned(
                                      left: 18,
                                      right: 18,
                                      bottom: 16,
                                      child: AnimatedOpacity(
                                        opacity: trailerPlaying ? 0.0 : 1.0,
                                        duration: const Duration(
                                          milliseconds: 320,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IgnorePointer(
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
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      height: 1.15,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 5,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [
                                                      if (widget.seasonLabel !=
                                                              null &&
                                                          widget.seasonalIds
                                                              .contains(
                                                                item.id,
                                                              ))
                                                        _MetaPill(
                                                          text: widget
                                                              .seasonLabel!,
                                                          color:
                                                              colors.secondary,
                                                        ),
                                                      if (item.averageScore !=
                                                          null)
                                                        _MetaPill(
                                                          text:
                                                              '★ ${item.averageScore!.toStringAsFixed(1)}',
                                                          color:
                                                              colors.secondary,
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
                                                            : (item.publishingStatus ==
                                                                    PublishingStatus
                                                                        .releasing
                                                                ? 'Ongoing'
                                                                : item.format
                                                                    .label),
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
                                                              alpha: 0.86,
                                                            ),
                                                        fontSize: 12.5,
                                                        height: 1.35,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            if (desc.isNotEmpty &&
                                                isLongDesc &&
                                                !trailerPlaying) ...[
                                              const SizedBox(height: 4),
                                              GestureDetector(
                                                key: ValueKey(
                                                  'banner_show_more_${item.id}',
                                                ),
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTap: () =>
                                                    _expandBannerDescription(
                                                      item,
                                                      slotKey,
                                                    ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 4,
                                                        horizontal: 2,
                                                      ),
                                                  child: Text(
                                                    'Show more',
                                                    style: TextStyle(
                                                      color: colors.secondary,
                                                      fontSize: 12.2,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Top-right circle `+` button
                        Positioned(
                          top: 14,
                          right: 14,
                          child: ListenableBuilder(
                            listenable: widget.library,
                            builder: (context, _) {
                              final tracked =
                                  widget.library.isTracked(item.id);
                              return Semantics(
                                button: true,
                                label: tracked
                                    ? 'Edit ${item.title} in Stack'
                                    : 'Add ${item.title} to Stack',
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.24,
                                        ),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Material(
                                    color: colors.background.withValues(
                                      alpha: 0.92,
                                    ),
                                    shape: const CircleBorder(),
                                    clipBehavior: Clip.antiAlias,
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
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                );
              },
            ),
        ),
        if (totalCount > 1) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              totalCount.clamp(0, 12),
              (index) {
                final dotCount = totalCount.clamp(1, 12);
                final mappedActive = totalCount > dotCount
                    ? (activeIdx * (dotCount - 1) / (totalCount - 1))
                        .round()
                        .clamp(0, dotCount - 1)
                    : activeIdx.clamp(0, dotCount - 1);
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
  }
}

/// Smoothly enlarges the tapped carousel banner over a blurred background and
/// comfortably expands the full description in place (no separate popup dialog).
class _ExpandedBannerDescriptionOverlay extends StatelessWidget {
  const _ExpandedBannerDescriptionOverlay({
    required this.item,
    required this.imageUrl,
    required this.originRect,
    required this.animation,
    required this.library,
    required this.onOpenDetail,
    required this.onRead,
    required this.onSaveOrEditStack,
  });

  final MediaItem item;
  final String? imageUrl;
  final Rect originRect;
  final Animation<double> animation;
  final LibraryRepository library;
  final VoidCallback onOpenDetail;
  final VoidCallback onRead;
  final VoidCallback onSaveOrEditStack;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final mq = MediaQuery.of(context);
    final screenW = mq.size.width;
    final screenH = mq.size.height;
    final safeTop = mq.padding.top + 20;
    final safeBottom = mq.padding.bottom + 20;
    final maxTargetH = math.max(
      originRect.height + 120,
      screenH - safeTop - safeBottom,
    );
    final targetW = (screenW - 24).clamp(260.0, 560.0);
    final targetH = (screenH * 0.72).clamp(
      originRect.height,
      maxTargetH,
    );
    final targetRect = Rect.fromCenter(
      center: Offset(screenW / 2, safeTop + (screenH - safeTop - safeBottom) / 2),
      width: targetW,
      height: targetH,
    );

    final sizeCurve = CurvedAnimation(
      parent: animation,
      curve: MangrinCurves.expressive,
      reverseCurve: MangrinCurves.exit,
    );
    final backdropCurve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeIn,
    );
    final contentCurve = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.20, 1.0, curve: MangrinCurves.expressive),
      reverseCurve: const Interval(0.0, 0.50, curve: Curves.easeIn),
    );
    final desc = (item.synopsis ?? '').trim();

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Single GPU-cached full-screen blur fading in smoothly behind the banner
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('expanded_banner_scrim'),
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: FadeTransition(
                opacity: backdropCurve,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.48),
                  ),
                ),
              ),
            ),
          ),

          // Enlarging banner card morphing from its exact carousel slot
          AnimatedBuilder(
            animation: sizeCurve,
            builder: (context, child) {
              final rect = Rect.lerp(originRect, targetRect, sizeCurve.value)!;
              final radius = lerpDouble(28.0, 32.0, sizeCurve.value)!;
              return Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: 0.25 + (0.28 * sizeCurve.value),
                        ),
                        blurRadius: 18 + (22 * sizeCurve.value),
                        offset: Offset(0, 6 + (10 * sizeCurve.value)),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: child,
                  ),
                ),
              );
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: sizeCurve,
                    builder: (context, imageChild) => Transform.scale(
                      scale: lerpDouble(1.06, 1.0, sizeCurve.value)!,
                      child: imageChild,
                    ),
                    child: MangrinNetworkImage(
                      url: imageUrl,
                      fit: BoxFit.cover,
                      fallbackColor: colors.surfaceElevated,
                    ),
                  ),
                ),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.30, 0.62, 1.0],
                        colors: [
                          Color(0x45000000),
                          Color(0x88000000),
                          Color(0xDC000000),
                          Color(0xF5000000),
                        ],
                      ),
                    ),
                  ),
                ),
                // Tapping anywhere on the expanded banner body (image, title,
                // pills, or synopsis) opens Content View while still allowing
                // vertical scrolling of long synopses.
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('expanded_banner_body_tap'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onOpenDetail,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 62, 20, 84),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Spacer(flex: 1),
                          Text(
                            item.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              height: 1.16,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (item.averageScore != null)
                                _MetaPill(
                                  text: '★ ${item.averageScore!.toStringAsFixed(1)}',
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
                              for (final g in item.genres.take(2))
                                _MetaPill(text: g, color: Colors.white70),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Expanded(
                            flex: 5,
                            child: FadeTransition(
                              opacity: contentCurve,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.08),
                                  end: Offset.zero,
                                ).animate(contentCurve),
                                child: SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  child: Text(
                                    desc,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.90),
                                      fontSize: 14.5,
                                      height: 1.56,
                                      fontWeight: FontWeight.w500,
                                    ),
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
                // Top-right close button (intercepts its own tap above body)
                Positioned(
                  top: 14,
                  right: 14,
                  child: FadeTransition(
                    opacity: contentCurve,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('expanded_banner_close'),
                        onTap: () => Navigator.of(context).pop(),
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Bottom actions: Read + Save in Stack (above body tap area)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 20,
                  child: FadeTransition(
                    opacity: contentCurve,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.16),
                        end: Offset.zero,
                      ).animate(contentCurve),
                      child: Row(
                        children: [
                          Expanded(
                            child: MangrinPressScale(
                              pressedScale: 0.96,
                              child: FilledButton.icon(
                                key: const ValueKey('expanded_banner_read'),
                                onPressed: onRead,
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.primary,
                                  foregroundColor: colors.onPrimary,
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 13,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.menu_book_rounded,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Read',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ListenableBuilder(
                              listenable: library,
                              builder: (context, _) {
                                final tracked = library.isTracked(item.id);
                                return MangrinPressScale(
                                  pressedScale: 0.96,
                                  child: AnimatedContainer(
                                    duration: MangrinSpecs.fastAnim,
                                    curve: MangrinCurves.expressive,
                                    decoration: BoxDecoration(
                                      color: tracked
                                          ? colors.secondary
                                          : Colors.white.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      borderRadius: BorderRadius.circular(999),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        key: const ValueKey(
                                          'expanded_banner_save_stack',
                                        ),
                                        onTap: onSaveOrEditStack,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 13,
                                          ),
                                          child: AnimatedSwitcher(
                                            duration: MangrinSpecs.fastAnim,
                                            switchInCurve: MangrinCurves.spring,
                                            switchOutCurve: Curves.easeIn,
                                            transitionBuilder: (child, anim) =>
                                                ScaleTransition(
                                                  scale: Tween<double>(
                                                    begin: 0.88,
                                                    end: 1.0,
                                                  ).animate(anim),
                                                  child: FadeTransition(
                                                    opacity: anim,
                                                    child: child,
                                                  ),
                                                ),
                                            child: Row(
                                              key: ValueKey(tracked),
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  tracked
                                                      ? Icons.check_rounded
                                                      : Icons.add_rounded,
                                                  size: 18,
                                                  color: tracked
                                                      ? colors.onSecondary
                                                      : Colors.white,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    tracked
                                                        ? 'In Stack'
                                                        : 'Save in Stack',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.8,
                                                      color: tracked
                                                          ? colors.onSecondary
                                                          : Colors.white,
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
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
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
