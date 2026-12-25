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
    if (ctrl.currentChapterIndex != _lastChapterIndex) {
      _scrollPageDebounce?.cancel();
      _lastChapterIndex = ctrl.currentChapterIndex;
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

  void _handleContinuousScroll() {
    final ctrl = widget.controller;
    if (!ctrl.readerMode.isContinuous ||
        ctrl.loading ||
        _switchingByOverscroll ||
        ctrl.pages.length <= 1 ||
        !_scrollController.hasClients ||
        DateTime.now().isBefore(_chapterSwitchCooldownUntil)) {
      return;
    }
    _scrollPageDebounce?.cancel();
    _scrollPageDebounce = Timer(const Duration(milliseconds: 90), () {
      if (!mounted ||
          ctrl.loading ||
          _switchingByOverscroll ||
          !_scrollController.hasClients ||
          DateTime.now().isBefore(_chapterSwitchCooldownUntil)) {
        return;
      }
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final fraction = (_scrollController.offset / maxExtent).clamp(0.0, 1.0);
      final page = (fraction * (ctrl.pages.length - 1)).round();
      ctrl.setPage(page);
    });
  }

  void _jumpToPage(int target, {bool animate = false}) {
    final ctrl = widget.controller;
    if (target < 0 || target >= ctrl.pages.length) return;
    _zoomAnimController.stop();
    _resetAllPageTransforms();
    if (ctrl.readerMode.isContinuous) {
      if (_scrollController.hasClients && ctrl.pages.length > 1) {
        final maxExtent = _scrollController.position.maxScrollExtent;
        final dest = maxExtent * target / (ctrl.pages.length - 1);
        if (animate && ctrl.settings.pageTransitions) {
          _scrollController.animateTo(
            dest,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        } else {
          _scrollController.jumpTo(dest);
        }
      }
    } else if (_pageController.hasClients) {
      if (animate && ctrl.settings.pageTransitions) {
        _pageController.animateToPage(
          target,
          duration: const Duration(milliseconds: 210),
          curve: Curves.easeOutCubic,
        );
      } else {
        _pageController.jumpToPage(target);
      }
    }
    ctrl.setPage(target);
  }

  void _stepForward() {
    final ctrl = widget.controller;
    if (ctrl.currentPageIndex + 1 < ctrl.pages.length) {
      _jumpToPage(ctrl.currentPageIndex + 1, animate: true);
    } else if (ctrl.hasNextChapter) {
      unawaited(ctrl.nextChapter());
    }
  }

  void _stepBackward() {
    final ctrl = widget.controller;
    if (ctrl.currentPageIndex > 0) {
      _jumpToPage(ctrl.currentPageIndex - 1, animate: true);
    } else if (ctrl.hasPreviousChapter) {
      unawaited(ctrl.previousChapter());
    }
  }

  void _handleCanvasTapUp(TapUpDetails details, ReaderController ctrl) {
    final s = ctrl.settings;
    if (_isZoomed.value || s.tapZonePreset == ReaderTapZonePreset.off || ctrl.pages.isEmpty) {
      ctrl.toggleOverlay();
      return;
    }

    final size = MediaQuery.sizeOf(context);
    var nx = (details.globalPosition.dx / size.width).clamp(0.0, 1.0);
    var ny = (details.globalPosition.dy / size.height).clamp(0.0, 1.0);

    if (s.tapZoneInvert == ReaderTapZoneInvert.horizontal ||
        s.tapZoneInvert == ReaderTapZoneInvert.both) {
      nx = 1.0 - nx;
    }
    if (s.tapZoneInvert == ReaderTapZoneInvert.vertical ||
        s.tapZoneInvert == ReaderTapZoneInvert.both) {
      ny = 1.0 - ny;
    }

    final isRtl = ctrl.readerMode.isRtl;
    int action = 0; // -1 prev, 0 menu, +1 next

    switch (s.tapZonePreset) {
      case ReaderTapZonePreset.edge:
        if (nx < 0.22) {
          action = isRtl ? 1 : -1;
        } else if (nx > 0.78) {
          action = isRtl ? -1 : 1;
        }
      case ReaderTapZonePreset.rightAndLeft:
        if (nx < 0.35) {
          action = isRtl ? 1 : -1;
        } else if (nx > 0.65) {
          action = isRtl ? -1 : 1;
        }
      case ReaderTapZonePreset.kindle:
        if (nx < 0.25 && ny > 0.25) {
          action = isRtl ? 1 : -1;
        } else if (nx > 0.35 && ny > 0.25) {
          action = isRtl ? -1 : 1;
        }
      case ReaderTapZonePreset.lShaped:
        if (ny < 0.28 || (nx < 0.32 && ny < 0.72)) {
          action = isRtl ? 1 : -1;
        } else if (ny > 0.72 || nx > 0.68) {
          action = isRtl ? -1 : 1;
        }
      case ReaderTapZonePreset.defaultZone:
        if (nx < 0.30) {
          action = isRtl ? 1 : -1;
        } else if (nx > 0.70) {
          action = isRtl ? -1 : 1;
        }
      case ReaderTapZonePreset.off:
        action = 0;
    }

    if (action == 0) {
      ctrl.toggleOverlay();
    } else if (action > 0) {
      _stepForward();
    } else {
      _stepBackward();
    }
  }

  void _handleDoubleTap(ReaderController ctrl) {
    final tx = _activeTransformController(ctrl);
    final currentScale = tx.value.getMaxScaleOnAxis();
    final Matrix4 target;
    if (currentScale > 1.2) {
      target = Matrix4.identity();
    } else {
      const zoomScale = 2.2;
      final size = MediaQuery.sizeOf(context);
      final focal = _doubleTapPosition ??
          Offset(size.width / 2, size.height / 2);
      final dx = (-focal.dx * (zoomScale - 1))
          .clamp(-size.width * (zoomScale - 1), 0.0);
      final dy = (-focal.dy * (zoomScale - 1))
          .clamp(-size.height * (zoomScale - 1), 0.0);
      target = Matrix4.diagonal3Values(zoomScale, zoomScale, 1.0)
        ..setTranslationRaw(dx, dy, 0.0);
    }
    _zoomTargetController = tx;
    final duration = ctrl.settings.doubleTapZoomSpeed.duration;
    if (duration == Duration.zero) {
      tx.value = target;
      _isZoomed.value = target.getMaxScaleOnAxis() > 1.03;
      return;
    }
    _zoomAnimController.duration = duration;
    _zoomAnimation =
        Matrix4Tween(begin: tx.value, end: target).animate(
          CurvedAnimation(
            parent: _zoomAnimController,
            curve: Curves.easeOutCubic,
          ),
        );
    _zoomAnimController.forward(from: 0);
  }

  String _stableCoverFileName(String mediaId) {
    var hash = 0x811c9dc5;
    for (final unit in mediaId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'cover_${hash.toRadixString(16).padLeft(8, '0')}.jpg';
  }

  Future<void> _showPageLongPressMenu(
    int pageIndex,
    ReaderController ctrl,
  ) async {
    if (!ctrl.settings.longPressPageMenu) return;
    final colors = MangrinColors.of(context);
    await HapticFeedback.selectionClick();
    if (!mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.save_alt_rounded, color: colors.primary),
              title: const Text('Save page to gallery'),
              onTap: () => Navigator.of(ctx).pop('save'),
            ),
            ListTile(
              leading: Icon(Icons.share_rounded, color: colors.primary),
              title: const Text('Share page'),
              onTap: () => Navigator.of(ctx).pop('share'),
            ),
            if (ctrl.mediaId != null && ctrl.library != null)
              ListTile(
                leading: Icon(Icons.image_rounded, color: colors.primary),
                title: const Text('Set as custom cover'),
                onTap: () => Navigator.of(ctx).pop('cover'),
              ),
          ],
        ),
      ),
    );
    if (action == null) return;
    try {
      final bytes = await ctrl.loadPageBytes(pageIndex);
      final name =
          'mangrin_${DateTime.now().millisecondsSinceEpoch}_p${pageIndex + 1}.jpg';
      if (action == 'save') {
        final ok = await NativePlatformService.instance.saveImageToGallery(
          bytes: bytes,
          fileName: name,
        );
        if (mounted) {
          showMangrinSnackBar(
            context,
            ok ? 'Saved to gallery' : 'Save failed',
            isError: !ok,
          );
        }
      } else if (action == 'share') {
        await NativePlatformService.instance.shareImageBytes(
          bytes: bytes,
          fileName: name,
        );
      } else if (action == 'cover' &&
          ctrl.mediaId != null &&
          ctrl.library != null) {
        final dir = await getApplicationDocumentsDirectory();
        final coverFile = File(
          '${dir.path}/${_stableCoverFileName(ctrl.mediaId!)}',
        );
        await coverFile.writeAsBytes(bytes, flush: true);
        final state = ctrl.library!.stateFor(ctrl.mediaId!);
        if (state != null) {
          await ctrl.library!.upsertControlState(
            state.copyWith(customCoverPath: coverFile.path),
          );
          if (mounted) {
            showMangrinSnackBar(context, 'Custom cover updated');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        final actionLabel = switch (action) {
          'save' => 'Could not save page',
          'share' => 'Could not share page',
          'cover' => 'Could not update cover',
          _ => 'Action failed',
        };
        showMangrinSnackBar(
          context,
          '$actionLabel: ${friendlyErrorMessage(e)}',
          isError: true,
        );
      }
    }
  }

  /// Intentional pull-and-release overscroll chapter switcher.
  ///
  /// Only reacts to active user drags (`dragDetails != null`), ignores zoomed
  /// panning, ignores ballistic momentum/flings, and enforces a short cooldown
  /// after every chapter change so the reader never jumps unexpectedly.
  bool _onOverscrollNotification(
    ScrollNotification notification,
    ReaderController ctrl,
  ) {
    if (notification.depth != 0 ||
        ctrl.loading ||
        _switchingByOverscroll ||
        _isZoomed.value ||
        ctrl.pages.isEmpty ||
        DateTime.now().isBefore(_chapterSwitchCooldownUntil)) {
      return false;
    }
    final metrics = notification.metrics;
    final expectedAxis =
        ctrl.readerMode.isHorizontal ||
            ctrl.readerMode == ReaderMode.continuousHorizontal
        ? Axis.horizontal
        : Axis.vertical;
    if (metrics.axis != expectedAxis) return false;

    final threshold = ctrl.settings.overscrollThreshold.clamp(60.0, 320.0);
    final isTop = metrics.pixels < metrics.minScrollExtent;
    final isBottom = metrics.pixels > metrics.maxScrollExtent;

    Future<void> triggerOverscroll(Future<void> Function() action) async {
      _scrollPageDebounce?.cancel();
      _switchingByOverscroll = true;
      _armedOverscroll = 0;
      HapticFeedback.mediumImpact();
      try {
        await action();
      } finally {
        _chapterSwitchCooldownUntil =
            DateTime.now().add(const Duration(milliseconds: 550));
        if (mounted) {
          setState(() {
            _pullTopProgress = 0.0;
            _pullBottomProgress = 0.0;
            _switchingByOverscroll = false;
          });
        } else {
          _switchingByOverscroll = false;
        }
      }
    }

    if (notification is ScrollEndNotification) {
      final armed = _armedOverscroll;
      final hadProgress = _pullTopProgress > 0 || _pullBottomProgress > 0;
      _armedOverscroll = 0;
      if (armed == -1 && ctrl.hasPreviousChapter) {
        unawaited(triggerOverscroll(ctrl.previousChapter));
      } else if (armed == 1 && ctrl.hasNextChapter) {
        unawaited(triggerOverscroll(ctrl.nextChapter));
      } else if (hadProgress) {
        setState(() {
          _pullTopProgress = 0.0;
          _pullBottomProgress = 0.0;
        });
      }
      return false;
    }

    final isActiveUserDrag =
        (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) ||
        (notification is OverscrollNotification &&
            notification.dragDetails != null);
    if (!isActiveUserDrag) {
      return false;
    }

    if (isTop && ctrl.hasPreviousChapter) {
      final over = metrics.minScrollExtent - metrics.pixels;
      final prog = (over / threshold).clamp(0.0, 1.0);
      if (prog >= 1.0 && _armedOverscroll != -1) {
        _armedOverscroll = -1;
        HapticFeedback.selectionClick();
      } else if (prog < 0.85 && _armedOverscroll == -1) {
        _armedOverscroll = 0;
      }
      if ((prog - _pullTopProgress).abs() > 0.04 ||
          _pullBottomProgress > 0) {
        setState(() {
          _pullTopProgress = prog;
          _pullBottomProgress = 0.0;
        });
      }
    } else if (isBottom && ctrl.hasNextChapter) {
      final over = metrics.pixels - metrics.maxScrollExtent;
      final prog = (over / threshold).clamp(0.0, 1.0);
      if (prog >= 1.0 && _armedOverscroll != 1) {
        _armedOverscroll = 1;
        HapticFeedback.selectionClick();
      } else if (prog < 0.85 && _armedOverscroll == 1) {
        _armedOverscroll = 0;
      }
      if ((prog - _pullBottomProgress).abs() > 0.04 || _pullTopProgress > 0) {
        setState(() {
          _pullBottomProgress = prog;
          _pullTopProgress = 0.0;
        });
      }
    } else if (_pullTopProgress > 0 ||
        _pullBottomProgress > 0 ||
        _armedOverscroll != 0) {
      _armedOverscroll = 0;
      setState(() {
        _pullTopProgress = 0.0;
        _pullBottomProgress = 0.0;
      });
    }
    return false;
  }

  ColorFilter? _buildColorFilter(ReaderSettings s) {
    return switch (s.colorFilterPreset) {
      ReaderColorFilterPreset.none => null,
      ReaderColorFilterPreset.grayscale => const ColorFilter.matrix([
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0.2126,
        0.7152,
        0.0722,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      ReaderColorFilterPreset.inverted => const ColorFilter.matrix([
        -1,
        0,
        0,
        0,
        255,
        0,
        -1,
        0,
        0,
        255,
        0,
        0,
        -1,
        0,
        255,
        0,
        0,
        0,
        1,
        0,
      ]),
      ReaderColorFilterPreset.sepia => const ColorFilter.matrix([
        0.393,
        0.769,
        0.189,
        0,
        0,
        0.349,
        0.686,
        0.168,
        0,
        0,
        0.272,
        0.534,
        0.131,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      ReaderColorFilterPreset.warm => const ColorFilter.matrix([
        1.0,
        0,
        0,
        0,
        12,
        0,
        0.94,
        0,
        0,
        2,
        0,
        0,
        0.80,
        0,
        -10,
        0,
        0,
        0,
        1,
        0,
      ]),
      ReaderColorFilterPreset.custom => ColorFilter.mode(
        Color(s.customTintArgb),
        BlendMode.srcATop,
      ),
    };
  }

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
        final chapter = ctrl.currentChapter;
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

              // Minimal Top Bar: [Back] [Chapter Jump Dropdown ▾] [Vertical ⋮]
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !ctrl.overlayVisible,
                  child: AnimatedSlide(
                    offset: ctrl.overlayVisible
                        ? Offset.zero
                        : const Offset(0, -1.2),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: ctrl.overlayVisible ? 1.0 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(26),
                        ),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                          child: Container(
                            padding: EdgeInsets.fromLTRB(
                              14,
                              topPad + 10,
                              10,
                              14,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(26),
                              ),
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Material(
                                  color: colors.background,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    onTap: () => Navigator.of(context).pop(),
                                    customBorder: const CircleBorder(),
                                    child: SizedBox(
                                      width: 40,
                                      height: 40,
                                      child: Icon(
                                        Icons.arrow_back_rounded,
                                        color: colors.onBackground,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                // Outside Chapter Jump Dropdown button
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () => ReaderChapterJumpSheet.show(
                                      context,
                                      chapters: ctrl.chapters,
                                      currentIndex: ctrl.currentChapterIndex,
                                      chaptersRead: tracked?.chaptersRead ?? 0,
                                      chapterReadWatermark:
                                          tracked?.chapterReadWatermark,
                                      readKeys:
                                          tracked?.readChapterKeys ?? const {},
                                      unreadKeys:
                                          tracked?.unreadChapterKeys ??
                                          const {},
                                      bookmarkedKeys:
                                          tracked?.bookmarkedChapterKeys ??
                                          const {},
                                      downloadedKeys:
                                          tracked?.downloadedChapterKeys ??
                                          const {},
                                      mediaTitle: widget.title,
                                      onSelectIndex: ctrl.loadChapter,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  widget.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                if (chapter != null)
                                                  Text(
                                                    chapter.name ??
                                                        'Chapter ${chapter.episodeNumber}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: colors.secondary,
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                            Icons.arrow_drop_down_rounded,
                                            color: Colors.white,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                // Single Vertical 3-Dots Settings Button
                                IconButton(
                                  tooltip: 'Reader settings',
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => ReaderSettingsSheet.show(
                                    context,
                                    controller: ctrl,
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

              // Bottom Floating Capsule with correctly-oriented Prev / Next arrows
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPad + 16,
                child: IgnorePointer(
                  ignoring: !ctrl.overlayVisible,
                  child: AnimatedSlide(
                    offset: ctrl.overlayVisible
                        ? Offset.zero
                        : const Offset(0, 1.4),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: ctrl.overlayVisible ? 1.0 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(32),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(32),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: isRtl
                                      ? 'Next chapter'
                                      : 'Previous chapter',
                                  onPressed: leftEnabled ? leftAction : null,
                                  icon: Icon(
                                    Icons.chevron_left_rounded,
                                    size: 28,
                                    color: leftEnabled
                                        ? Colors.white
                                        : Colors.white30,
                                  ),
                                ),
                                Expanded(
                                  child: ctrl.pages.length > 1
                                      ? SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            trackHeight: 4,
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                                  enabledThumbRadius: 7,
                                                ),
                                            overlayShape:
                                                const RoundSliderOverlayShape(
                                                  overlayRadius: 14,
                                                ),
                                            activeTrackColor: colors.primary,
                                            inactiveTrackColor: Colors.white
                                                .withValues(alpha: 0.2),
                                            thumbColor: colors.secondary,
                                          ),
                                          child: Directionality(
                                            textDirection: s.mode.isRtl
                                                ? TextDirection.rtl
                                                : TextDirection.ltr,
                                            child: Slider(
                                              value: ctrl.currentPageIndex
                                                  .clamp(
                                                    0,
                                                    ctrl.pages.length - 1,
                                                  )
                                                  .toDouble(),
                                              min: 0,
                                              max: (ctrl.pages.length - 1)
                                                  .toDouble(),
                                              onChanged: (v) =>
                                                  _jumpToPage(v.round()),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                if (s.showPageNumber)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 140),
                                      transitionBuilder: (child, anim) =>
                                          FadeTransition(
                                        opacity: anim,
                                        child: ScaleTransition(
                                          scale: Tween<double>(
                                            begin: 0.85,
                                            end: 1.0,
                                          ).animate(anim),
                                          child: child,
                                        ),
                                      ),
                                      child: Text(
                                        ctrl.pages.isEmpty
                                            ? '0/0'
                                            : '${ctrl.currentPageIndex + 1}/${ctrl.pages.length}',
                                        key: ValueKey(
                                          '${ctrl.currentChapterIndex}:${ctrl.currentPageIndex}/${ctrl.pages.length}',
                                        ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  tooltip: isRtl
                                      ? 'Previous chapter'
                                      : 'Next chapter',
                                  onPressed: rightEnabled ? rightAction : null,
                                  icon: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 28,
                                    color: rightEnabled
                                        ? Colors.white
                                        : Colors.white30,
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
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OverscrollPill extends StatelessWidget {
  const _OverscrollPill({
    required this.label,
    required this.progress,
    required this.colors,
  });

  final String label;
  final double progress;
  final MangrinColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.secondary.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2.4,
              color: colors.secondary,
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _CachedReaderPageView extends StatefulWidget {
  const _CachedReaderPageView({
    super.key,
    required this.controller,
    required this.pageIndex,
    required this.fit,
    this.estimatedWidth,
    this.isHorizontal = false,
  });

  final ReaderController controller;
  final int pageIndex;
  final BoxFit fit;
  final double? estimatedWidth;
  final bool isHorizontal;

  @override
  State<_CachedReaderPageView> createState() => _CachedReaderPageViewState();
}

class _CachedReaderPageViewState extends State<_CachedReaderPageView>
    with AutomaticKeepAliveClientMixin {
  Uint8List? _syncBytes;
  Future<Uint8List>? _future;
  double? _aspectRatio;
  String? _pageUrl;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _initBytes();
  }

  @override
  void didUpdateWidget(covariant _CachedReaderPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex ||
        oldWidget.controller != widget.controller) {
      _initBytes();
    }
  }

  void _resolveAspectRatio(Uint8List bytes, String url) {
    final cached = widget.controller.cache.aspectRatioFor(url);
    if (cached != null) {
      _aspectRatio = cached;
      return;
    }
    final provider = MemoryImage(bytes);
    final stream = provider.resolve(const ImageConfiguration());
    late ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      final w = info.image.width.toDouble();
      final h = info.image.height.toDouble();
      if (w > 0 && h > 0) {
        final ratio = w / h;
        widget.controller.cache.putAspectRatio(url, ratio);
        if (mounted && _pageUrl == url && _aspectRatio == null) {
          setState(() => _aspectRatio = ratio);
        }
      }
      stream.removeListener(listener);
    }, onError: (_, _) => stream.removeListener(listener));
    stream.addListener(listener);
  }

  void _initBytes() {
    final ctrl = widget.controller;
    _aspectRatio = null;
    _pageUrl = widget.pageIndex < ctrl.pages.length
        ? ctrl.pages[widget.pageIndex].url.trim()
        : null;
    if (_pageUrl != null) {
      _aspectRatio = ctrl.cache.aspectRatioFor(_pageUrl!);
    }
    final local = ctrl.localBytesAt(widget.pageIndex);
    if (local != null) {
      _syncBytes = local;
      _future = null;
      if (_pageUrl != null && _aspectRatio == null) {
        _resolveAspectRatio(local, _pageUrl!);
      }
      return;
    }
    if (_pageUrl != null) {
      final cached = ctrl.cache.peek(_pageUrl!);
      if (cached != null) {
        _syncBytes = cached;
        _future = null;
        if (_aspectRatio == null) {
          _resolveAspectRatio(cached, _pageUrl!);
        }
        return;
      }
      _syncBytes = null;
      _future = ctrl.loadPageBytes(widget.pageIndex).then((bytes) {
        if (_pageUrl != null) {
          _resolveAspectRatio(bytes, _pageUrl!);
        }
        return bytes;
      });
    }
  }

  void _retry() => setState(_initBytes);

  Widget _placeholder() {
    if (widget.isHorizontal) {
      return const SizedBox(
        width: 280,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
      );
    }
    final w = widget.estimatedWidth;
    final ratio = _aspectRatio;
    if (w != null && w > 0) {
      final h = ratio != null ? (w / ratio) : (w * 1.42);
      return SizedBox(
        width: w,
        height: h.clamp(220.0, 2600.0),
        child: ColoredBox(
          color: Colors.white.withValues(alpha: 0.03),
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    return const SizedBox(
      height: 460,
      child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
    );
  }

  Widget _errorView(Object? error) {
    final msg = error == null
        ? 'Failed to load page'
        : friendlyErrorMessage(error, fallback: 'Failed to load page');
    return SizedBox(
      height: 260,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.broken_image_rounded,
                color: Colors.white54,
                size: 32,
              ),
              const SizedBox(height: 8),
              Text(
                msg,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
              TextButton(onPressed: _retry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage(Uint8List bytes) {
    final img = Image.memory(
      bytes,
      fit: widget.fit,
      width: widget.isHorizontal ? null : widget.estimatedWidth,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: child,
        );
      },
      errorBuilder: (_, _, _) => _errorView('Corrupt image data'),
    );
    final ratio = _aspectRatio;
    final wrapped = (!widget.isHorizontal && ratio != null)
        ? AspectRatio(aspectRatio: ratio, child: img)
        : img;
    return RepaintBoundary(child: wrapped);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_syncBytes != null) {
      return _buildImage(_syncBytes!);
    }
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) return _errorView(snap.error);
        if (snap.hasData) return _buildImage(snap.data!);
        return _placeholder();
      },
    );
  }
}
