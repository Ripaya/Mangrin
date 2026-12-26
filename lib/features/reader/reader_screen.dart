import '../../data/models/tracked_entry.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/services/mahomi_service.dart';
import 'models/reader_settings.dart';
import 'reader_controller.dart';
import 'widgets/reader_chapter_jump_sheet.dart';
import 'widgets/reader_settings_sheet.dart';

part 'widgets/reader_screen_gestures.dart';
part 'widgets/reader_page_view.dart';
part 'widgets/reader_screen_overlays.dart';


/// Full-screen reader supporting 6 reading modes, in-memory chapter page
/// caching, offline local pages, overscroll pull-to-switch chapter, RTL/LTR
/// aware arrows, outside chapter jump dropdown, single vertical 3-dots (`⋮`)
/// settings sheet, tap-zone presets, color filters, E-ink flash, auto-scroll,
/// volume keys, keep-screen-on, cutout mode, orientation lock, and long-press
/// page actions.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.title,
    required this.controller,
    this.ownsController = true,
  });

  final String title;
  final ReaderController controller;
  final bool ownsController;

  static Future<void> open(
    BuildContext context, {
    required String title,
    required ReaderController controller,
    bool ownsController = true,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ReaderScreen(
          title: title,
          controller: controller,
          ownsController: ownsController,
        ),
      ),
    );
  }

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with SingleTickerProviderStateMixin {
  final PageController _pageController = PageController();
  final ScrollController _scrollController = ScrollController();
  final TransformationController _transformController =
      TransformationController();
  final Map<int, TransformationController> _pageTransforms = {};
  final ValueNotifier<bool> _isZoomed = ValueNotifier<bool>(false);

  TransformationController _transformForPage(int index) {
    return _pageTransforms.putIfAbsent(index, TransformationController.new);
  }

  void _resetAllPageTransforms() {
    _transformController.value = Matrix4.identity();
    for (final c in _pageTransforms.values) {
      c.value = Matrix4.identity();
    }
    _isZoomed.value = false;
  }

  late final AnimationController _zoomAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _zoomAnimation;
  TransformationController? _zoomTargetController;
  Offset? _doubleTapPosition;

  TransformationController _activeTransformController(ReaderController ctrl) {
    return ctrl.readerMode.isContinuous
        ? _transformController
        : _transformForPage(ctrl.currentPageIndex);
  }

  StreamSubscription<String>? _volumeSub;
  Timer? _autoScrollTimer;
  Timer? _tapGuideTimer;
  Timer? _scrollPageDebounce;
  bool _showTapGuide = false;
  bool _flashing = false;
  bool _userTouching = false;
  int _lastTurnCount = 0;

  double _pullTopProgress = 0.0;
  double _pullBottomProgress = 0.0;
  int _armedOverscroll = 0; // -1 previous, 0 none, +1 next
  bool _switchingByOverscroll = false;
  DateTime _chapterSwitchCooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  late int _lastChapterIndex;
  late ReaderMode _lastMode;
  late ReaderSettings _lastAppliedSettings;

  @override
  void initState() {
    super.initState();
    final ctrl = widget.controller;
    _lastChapterIndex = ctrl.currentChapterIndex;
    _lastMode = ctrl.readerMode;
    _lastAppliedSettings = ctrl.settings;
    _lastTurnCount = ctrl.pageTurnCounter;

    ctrl.addListener(_handleControllerChanged);
    _scrollController.addListener(_handleContinuousScroll);
    _transformController.addListener(_handleTransformChanged);
    _zoomAnimController.addListener(() {
      final anim = _zoomAnimation;
      final target = _zoomTargetController;
      if (anim != null && target != null) {
        target.value = anim.value;
        final zoomed = target.value.getMaxScaleOnAxis() > 1.03;
        if (_isZoomed.value != zoomed) _isZoomed.value = zoomed;
      }
    });

    _applySystemSettings(ctrl.settings);
    _setupVolumeKeys(ctrl.settings.volumeKeysEnabled);
    _setupAutoScroll(ctrl.settings.autoScrollSpeed);
    if (ctrl.settings.showTapZoneOverlay) {
      _showTapGuide = true;
      _tapGuideTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showTapGuide = false);
      });
    }

    unawaited(ctrl.loadCurrentChapter());
  }

  @override
  void dispose() {
    _tapGuideTimer?.cancel();
    _autoScrollTimer?.cancel();
    _scrollPageDebounce?.cancel();
    _volumeSub?.cancel();
    _zoomAnimController.dispose();
    widget.controller.removeListener(_handleControllerChanged);
    _scrollController.removeListener(_handleContinuousScroll);
    _transformController.removeListener(_handleTransformChanged);
    _isZoomed.dispose();
    _pageController.dispose();
    _scrollController.dispose();
    _transformController.dispose();
    for (final c in _pageTransforms.values) {
      c.dispose();
    }
    _pageTransforms.clear();

    // Restore system chrome, orientation, wake-lock & volume keys cleanly.
    unawaited(NativePlatformService.instance.setKeepScreenOn(false));
    unawaited(NativePlatformService.instance.setVolumeKeysEnabled(false));
    unawaited(NativePlatformService.instance.setDisplayCutoutMode('default'));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(SystemChrome.setPreferredOrientations(const []));

    if (widget.ownsController) {
      widget.controller.dispose();
    }
    super.dispose();
  }

  void _applySystemSettings(ReaderSettings s) {
    unawaited(NativePlatformService.instance.setKeepScreenOn(s.keepScreenOn));
    unawaited(
      NativePlatformService.instance.setDisplayCutoutMode(s.cutoutMode),
    );
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        s.fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
    final orientations = switch (s.orientationLock) {
      ReaderOrientationLock.portrait => const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ],
      ReaderOrientationLock.landscape => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
      ReaderOrientationLock.free => const <DeviceOrientation>[],
    };
    unawaited(SystemChrome.setPreferredOrientations(orientations));
  }

  void _setupVolumeKeys(bool enabled) {
    _volumeSub?.cancel();
    _volumeSub = null;
    unawaited(NativePlatformService.instance.setVolumeKeysEnabled(enabled));
    if (!enabled) return;
    _volumeSub = NativePlatformService.instance.volumeKeyEvents.listen((dir) {
      if (!mounted) return;
      final s = widget.controller.settings;
      var forward = dir == 'down';
      if (s.invertVolumeKeys) forward = !forward;
      if (forward) {
        _stepForward();
      } else {
        _stepBackward();
      }
    });
  }

  void _setupAutoScroll(double speedPxPerSec) {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (speedPxPerSec <= 0) return;
    const tick = Duration(milliseconds: 32);
    final step = speedPxPerSec * (tick.inMilliseconds / 1000.0);
    _autoScrollTimer = Timer.periodic(tick, (_) {
      if (!mounted || _userTouching || widget.controller.loading) return;
      if (widget.controller.readerMode.isContinuous &&
          _scrollController.hasClients) {
        final max = _scrollController.position.maxScrollExtent;
        final next = (_scrollController.offset + step).clamp(0.0, max);
        if (next < max) _scrollController.jumpTo(next);
      }
    });
  }

  void _triggerEinkFlash(ReaderSettings s) {
    if (!s.einkFlashEnabled) {
      _lastTurnCount = widget.controller.pageTurnCounter;
      return;
    }
    if (_lastTurnCounterDiff(s.einkFlashInterval)) {
      setState(() => _flashing = true);
      Timer(Duration(milliseconds: s.einkFlashDurationMs), () {
        if (mounted) setState(() => _flashing = false);
      });
    }
  }

  bool _lastTurnCounterDiff(int interval) {
    final turns = widget.controller.pageTurnCounter;
    if (turns == _lastTurnCount) return false;
    _lastTurnCount = turns;
    return interval <= 1 || turns % interval == 0;
  }

  bool _syncedInitialPage = false;

  void _handleControllerChanged() {
    final ctrl = widget.controller;
    final s = ctrl.settings;
    if (s.keepScreenOn != _lastAppliedSettings.keepScreenOn ||
        s.fullscreen != _lastAppliedSettings.fullscreen ||
        s.cutoutMode != _lastAppliedSettings.cutoutMode ||
        s.orientationLock != _lastAppliedSettings.orientationLock) {
      _applySystemSettings(s);
    }
    if (s.volumeKeysEnabled != _lastAppliedSettings.volumeKeysEnabled) {
      _setupVolumeKeys(s.volumeKeysEnabled);
    }
    if (s.autoScrollSpeed != _lastAppliedSettings.autoScrollSpeed) {
      _setupAutoScroll(s.autoScrollSpeed);
    }
    _lastAppliedSettings = s;

    if (ctrl.pageTurnCounter != _lastTurnCount) {
      _triggerEinkFlash(s);
    }

    if (ctrl.readerMode != _lastMode) {
      _scrollPageDebounce?.cancel();
      _lastMode = ctrl.readerMode;
      _pullTopProgress = 0.0;
      _pullBottomProgress = 0.0;
      _armedOverscroll = 0;
      _switchingByOverscroll = false;
      _scheduleViewSync();
      return;
    }
    if (!_syncedInitialPage && !ctrl.loading && ctrl.pages.isNotEmpty) {
      _syncedInitialPage = true;
      if (ctrl.currentPageIndex > 0) {
        _scheduleViewSync();
      }
    }
    if (ctrl.currentChapterIndex != _lastChapterIndex) {
      _scrollPageDebounce?.cancel();
      _lastChapterIndex = ctrl.currentChapterIndex;
      _syncedInitialPage = true;
      _chapterSwitchCooldownUntil =
          DateTime.now().add(const Duration(milliseconds: 550));
      _pullTopProgress = 0.0;
      _pullBottomProgress = 0.0;
      _armedOverscroll = 0;
      _switchingByOverscroll = false;
      _scheduleViewSync();
    }
  }

  void _scheduleViewSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncViewToState());
  }

  void _syncViewToState() {
    if (!mounted) return;
    final ctrl = widget.controller;
    _resetAllPageTransforms();
    if (ctrl.readerMode.isContinuous) {
      if (!_scrollController.hasClients) return;
      if (ctrl.pages.length <= 1) {
        _scrollController.jumpTo(0);
        return;
      }
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final page = ctrl.currentPageIndex.clamp(0, ctrl.pages.length - 1);
      _scrollController.jumpTo(maxExtent * page / (ctrl.pages.length - 1));
    } else if (_pageController.hasClients) {
      _pageController.jumpToPage(ctrl.currentPageIndex);
    }
  }

  void _handleTransformChanged() {
    final zoomed = _transformController.value.getMaxScaleOnAxis() > 1.03;
    if (_isZoomed.value != zoomed) {
      _isZoomed.value = zoomed;
    }
  }


  void _rebuild(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final brightness = Theme.of(context).brightness;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final screenW = MediaQuery.sizeOf(context).width;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final s = ctrl.settings;
        final bg = s.background.resolve(brightness);
        final colorFilter = _buildColorFilter(s);
        final tracked = (ctrl.mediaId != null && ctrl.library != null)
            ? ctrl.library!.stateFor(ctrl.mediaId!)
            : null;
        final isRtl = ctrl.readerMode.isRtl;

        Widget buildCanvas() {
          if (ctrl.loading && ctrl.pages.isEmpty) {
            return Center(
              child: CircularProgressIndicator(color: colors.primary),
            );
          }
          if (ctrl.error != null && ctrl.pages.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ctrl.challengeBlocked
                          ? Icons.shield_outlined
                          : Icons.error_outline_rounded,
                      color: colors.primary,
                      size: 34,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      ctrl.error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      children: [
                        if (ctrl.challengeBlocked &&
                            ctrl.challengeSourceId != null)
                          FilledButton(
                            onPressed: () async {
                              final ok = await MahomiService.shared
                                  .solveChallengeForSource(
                                    ctrl.challengeSourceId!,
                                  );
                              if (ok) await ctrl.loadCurrentChapter();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.secondary,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('Open WebView'),
                          ),
                        FilledButton(
                          onPressed: ctrl.retryLastLoad,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                          ),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }
          if (ctrl.pages.isEmpty) {
            return const Center(
              child: Text(
                'No pages available',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }

          final horizontalPad = s.mode.isContinuous
              ? screenW * s.webtoonSidePadding
              : 0.0;

          Widget content;
          if (s.mode == ReaderMode.webtoonVertical ||
              s.mode == ReaderMode.continuousVerticalGaps) {
            final gap = s.mode == ReaderMode.continuousVerticalGaps
                ? 12.0
                : 0.0;
            content = ValueListenableBuilder<bool>(
              valueListenable: _isZoomed,
              builder: (context, zoomed, child) => InteractiveViewer(
                transformationController: _transformController,
                panEnabled: zoomed,
                scaleEnabled: true,
                minScale: s.disableWebtoonZoomOut ? 1.0 : 0.65,
                maxScale: 3.5,
                child: child!,
              ),
              child: ListView.separated(
                key: ValueKey('webtoon_${ctrl.currentChapterIndex}'),
                controller: _scrollController,
                scrollCacheExtent: const ScrollCacheExtent.pixels(2600.0),
                addAutomaticKeepAlives: true,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                itemCount: ctrl.pages.length,
                separatorBuilder: (_, _) => SizedBox(height: gap),
                itemBuilder: (_, i) => GestureDetector(
                  onLongPress: () => _showPageLongPressMenu(i, ctrl),
                  child: _CachedReaderPageView(
                    key: ValueKey(
                      '${ctrl.currentChapterIndex}-${ctrl.pages[i].url}-$i',
                    ),
                    controller: ctrl,
                    pageIndex: i,
                    fit: s.fitMode.boxFit,
                    estimatedWidth: screenW - (horizontalPad * 2),
                  ),
                ),
              ),
            );
          } else if (s.mode == ReaderMode.continuousHorizontal) {
            content = ValueListenableBuilder<bool>(
              valueListenable: _isZoomed,
              builder: (context, zoomed, child) => InteractiveViewer(
                transformationController: _transformController,
                panEnabled: zoomed,
                scaleEnabled: true,
                minScale: s.disableWebtoonZoomOut ? 1.0 : 0.65,
                maxScale: 3.5,
                child: child!,
              ),
              child: ListView.builder(
                key: ValueKey('ch_${ctrl.currentChapterIndex}'),
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                scrollCacheExtent: const ScrollCacheExtent.pixels(2200.0),
                addAutomaticKeepAlives: true,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                itemCount: ctrl.pages.length,
                itemBuilder: (_, i) => GestureDetector(
                  onLongPress: () => _showPageLongPressMenu(i, ctrl),
                  child: _CachedReaderPageView(
                    key: ValueKey(
                      '${ctrl.currentChapterIndex}-${ctrl.pages[i].url}-$i',
                    ),
                    controller: ctrl,
                    pageIndex: i,
                    fit: s.fitMode.boxFit,
                    isHorizontal: true,
                  ),
                ),
              ),
            );
          } else {
            content = ValueListenableBuilder<bool>(
              valueListenable: _isZoomed,
              builder: (context, zoomed, _) => PageView.builder(
                key: ValueKey('paged_${ctrl.currentChapterIndex}'),
                controller: _pageController,
                allowImplicitScrolling: true,
                scrollDirection: s.mode == ReaderMode.pagedVertical
                    ? Axis.vertical
                    : Axis.horizontal,
                reverse: s.mode.isRtl,
                physics: zoomed
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                itemCount: ctrl.pages.length,
                onPageChanged: (page) {
                  if (ctrl.loading ||
                      DateTime.now().isBefore(_chapterSwitchCooldownUntil)) {
                    return;
                  }
                  _zoomAnimController.stop();
                  _resetAllPageTransforms();
                  ctrl.setPage(page);
                },
                itemBuilder: (_, i) {
                  final pageTx = _transformForPage(i);
                  return InteractiveViewer(
                    transformationController: pageTx,
                    panEnabled: zoomed,
                    scaleEnabled: true,
                    minScale: 1.0,
                    maxScale: 3.5,
                    onInteractionEnd: (_) {
                      final scale = pageTx.value.getMaxScaleOnAxis();
                      _isZoomed.value = scale > 1.03;
                    },
                    child: GestureDetector(
                      onLongPress: () => _showPageLongPressMenu(i, ctrl),
                      child: Center(
                        child: _CachedReaderPageView(
                          key: ValueKey(
                            '${ctrl.currentChapterIndex}-${ctrl.pages[i].url}-$i',
                          ),
                          controller: ctrl,
                          pageIndex: i,
                          fit: s.fitMode.boxFit,
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          }

          if (colorFilter != null) {
            content = ColorFiltered(colorFilter: colorFilter, child: content);
          }
          return NotificationListener<ScrollNotification>(
            onNotification: (n) => _onOverscrollNotification(n, ctrl),
            child: content,
          );
        }

        // In RTL reading mode, Next chapter is on the left & Prev is on the right
        // to match natural right-to-left page-turning muscle memory.
        final leftAction = isRtl ? ctrl.nextChapter : ctrl.previousChapter;
        final leftEnabled = isRtl
            ? ctrl.hasNextChapter
            : ctrl.hasPreviousChapter;
        final rightAction = isRtl ? ctrl.previousChapter : ctrl.nextChapter;
        final rightEnabled = isRtl
            ? ctrl.hasPreviousChapter
            : ctrl.hasNextChapter;

        return Scaffold(
          backgroundColor: bg,
          body: Stack(
            children: [
              Positioned.fill(
                child: Listener(
                  onPointerDown: (_) => _userTouching = true,
                  onPointerUp: (_) => _userTouching = false,
                  onPointerCancel: (_) => _userTouching = false,
                  child: IgnorePointer(
                    ignoring: ctrl.loading,
                    child: GestureDetector(
                      onTapUp: (details) => _handleCanvasTapUp(details, ctrl),
                      onDoubleTapDown: (details) =>
                          _doubleTapPosition = details.localPosition,
                      onDoubleTap: () => _handleDoubleTap(ctrl),
                      child: buildCanvas(),
                    ),
                  ),
                ),
              ),

              // Keep prior chapter visible with a subtle progress overlay while
              // the next chapter resolves.
              if (ctrl.loading && ctrl.pages.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.22),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                ),

              // Non-destructive error banner when switching chapters fails
              // while the current chapter remains open and readable.
              if (ctrl.error != null && ctrl.pages.isNotEmpty && !ctrl.loading)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: bottomPad + (ctrl.overlayVisible ? 128 : 24),
                  child: Material(
                    color: const Color(0xEE181818),
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            ctrl.challengeBlocked
                                ? Icons.shield_outlined
                                : Icons.error_outline_rounded,
                            color: colors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              ctrl.error!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: ctrl.retryLastLoad,
                            child: const Text('Retry'),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                              size: 18,
                            ),
                            onPressed: ctrl.clearError,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Overscroll pull indicators (Previous at top / Next at bottom)
              if (_pullTopProgress > 0.05)
                Positioned(
                  top: topPad + 24,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _OverscrollPill(
                      label: _pullTopProgress >= 0.95
                          ? 'Release for Previous'
                          : 'Pull for Previous',
                      progress: _pullTopProgress,
                      colors: colors,
                    ),
                  ),
                ),
              if (_pullBottomProgress > 0.05)
                Positioned(
                  bottom: bottomPad + 28,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _OverscrollPill(
                      label: _pullBottomProgress >= 0.95
                          ? 'Release for Next'
                          : 'Pull for Next',
                      progress: _pullBottomProgress,
                      colors: colors,
                    ),
                  ),
                ),

              // Custom dimming / brightness overlay
              if (s.customBrightness < 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black.withValues(
                        alpha: (-s.customBrightness).clamp(0.0, 0.8),
                      ),
                    ),
                  ),
                ),

              // E-Ink anti-retention flash overlay
              if (_flashing)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(color: s.einkFlashColor.color),
                  ),
                ),

              // Brief optional Tap-Zone visual guide
              if (_showTapGuide)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            color: colors.primary.withValues(alpha: 0.14),
                            alignment: Alignment.center,
                            child: Text(
                              isRtl ? 'Next' : 'Prev',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            color: colors.secondary.withValues(alpha: 0.12),
                            alignment: Alignment.center,
                            child: const Text(
                              'Menu',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            color: colors.primary.withValues(alpha: 0.14),
                            alignment: Alignment.center,
                            child: Text(
                              isRtl ? 'Prev' : 'Next',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              _buildTopOverlay(
                context: context,
                ctrl: ctrl,
                colors: colors,
                topPad: topPad,
                tracked: tracked,
              ),

              // Subtle edge progress line when HUD is hidden
              if (!ctrl.overlayVisible &&
                  ctrl.pages.isNotEmpty &&
                  s.showPageNumber)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    value: (ctrl.currentPageIndex + 1) / ctrl.pages.length,
                    color: colors.primary,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                  ),
                ),

              _buildBottomOverlay(
                context: context,
                ctrl: ctrl,
                s: s,
                colors: colors,
                bottomPad: bottomPad,
                isRtl: isRtl,
                leftAction: leftAction,
                leftEnabled: leftEnabled,
                rightAction: rightAction,
                rightEnabled: rightEnabled,
              ),
            ],
          ),
        );
      },
    );
  }
}

