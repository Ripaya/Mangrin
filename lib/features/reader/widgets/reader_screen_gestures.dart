part of '../reader_screen.dart';

/// Scroll tracking, page stepping, tap zones, double-tap zoom,
/// long-press menu, and overscroll chapter switching for [_ReaderScreenState].
extension _ReaderScreenGesturesX on _ReaderScreenState {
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
      final offset = _scrollController.offset;
      final fraction = (offset / maxExtent).clamp(0.0, 1.0);
      final page = (fraction * (ctrl.pages.length - 1)).round();
      final atEnd = offset >= maxExtent - 32 || fraction >= 0.985;
      ctrl.setPage(page, allowComplete: atEnd);
    });
  }

  void _jumpToPage(int target, {bool animate = false, bool allowComplete = true}) {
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
    ctrl.setPage(target, allowComplete: allowComplete);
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
        } else if (nx >= 0.25 && ny > 0.25) {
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
          blurSigma: 12,
          tintColor: isDark ? colors.surfaceElevated : colors.background,
          tintOpacity: isDark ? 0.88 : 0.92,
          rimWidth: 0.0,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                leading: Icon(Icons.save_alt_rounded, color: colors.primary),
                title: const Text(
                  'Save page to gallery',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => Navigator.of(ctx).pop('save'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                leading: Icon(Icons.share_rounded, color: colors.primary),
                title: const Text(
                  'Share page',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => Navigator.of(ctx).pop('share'),
              ),
              if (ctrl.mediaId != null && ctrl.library != null)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  leading: Icon(Icons.image_rounded, color: colors.primary),
                  title: const Text(
                    'Set as custom cover',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () => Navigator.of(ctx).pop('cover'),
                ),
            ],
          ),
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
          _rebuild(() {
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
        _rebuild(() {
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
        _rebuild(() {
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
        _rebuild(() {
          _pullBottomProgress = prog;
          _pullTopProgress = 0.0;
        });
      }
    } else if (_pullTopProgress > 0 ||
        _pullBottomProgress > 0 ||
        _armedOverscroll != 0) {
      _armedOverscroll = 0;
      _rebuild(() {
        _pullTopProgress = 0.0;
        _pullBottomProgress = 0.0;
      });
    }
    return false;
  }

  Widget _buildTapZoneGuide(
    ReaderSettings s,
    MangrinColors colors,
    bool isRtl,
    bool isLightBg,
  ) {
    final preset = s.tapZonePreset;
    if (preset == ReaderTapZonePreset.off) return const SizedBox.shrink();
    final invertH =
        s.tapZoneInvert == ReaderTapZoneInvert.horizontal ||
        s.tapZoneInvert == ReaderTapZoneInvert.both;
    final invertV =
        s.tapZoneInvert == ReaderTapZoneInvert.vertical ||
        s.tapZoneInvert == ReaderTapZoneInvert.both;
    final fg = isLightBg ? Colors.black87 : Colors.white;
    final nextColor = colors.primary.withValues(alpha: 0.16);
    final prevColor = colors.primary.withValues(alpha: 0.10);
    final menuColor = colors.secondary.withValues(alpha: 0.16);

    Widget zone(String label, Color color) => Container(
          decoration: BoxDecoration(
            color: color,
            border: Border.all(
              color: fg.withValues(alpha: 0.14),
              width: 0.5,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(color: fg, fontWeight: FontWeight.w800),
          ),
        );

    Widget raw;
    switch (preset) {
      case ReaderTapZonePreset.kindle:
        raw = Column(
          children: [
            Expanded(flex: 25, child: zone('Menu', menuColor)),
            Expanded(
              flex: 75,
              child: Row(
                children: [
                  Expanded(
                    flex: 25,
                    child: zone(isRtl ? 'Next' : 'Prev', prevColor),
                  ),
                  Expanded(
                    flex: 75,
                    child: zone(isRtl ? 'Prev' : 'Next', nextColor),
                  ),
                ],
              ),
            ),
          ],
        );
      case ReaderTapZonePreset.lShaped:
        raw = Column(
          children: [
            Expanded(
              flex: 28,
              child: zone(isRtl ? 'Next' : 'Prev', prevColor),
            ),
            Expanded(
              flex: 44,
              child: Row(
                children: [
                  Expanded(
                    flex: 32,
                    child: zone(isRtl ? 'Next' : 'Prev', prevColor),
                  ),
                  Expanded(flex: 36, child: zone('Menu', menuColor)),
                  Expanded(
                    flex: 32,
                    child: zone(isRtl ? 'Prev' : 'Next', nextColor),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 28,
              child: zone(isRtl ? 'Prev' : 'Next', nextColor),
            ),
          ],
        );
      case ReaderTapZonePreset.edge:
      case ReaderTapZonePreset.rightAndLeft:
      case ReaderTapZonePreset.defaultZone:
        final side = switch (preset) {
          ReaderTapZonePreset.edge => 22,
          ReaderTapZonePreset.rightAndLeft => 35,
          _ => 30,
        };
        final mid = 100 - side * 2;
        raw = Row(
          children: [
            Expanded(
              flex: side,
              child: zone(isRtl ? 'Next' : 'Prev', prevColor),
            ),
            Expanded(flex: mid, child: zone('Menu', menuColor)),
            Expanded(
              flex: side,
              child: zone(isRtl ? 'Prev' : 'Next', nextColor),
            ),
          ],
        );
      case ReaderTapZonePreset.off:
        return const SizedBox.shrink();
    }

    if (invertH || invertV) {
      raw = LayoutBuilder(
        builder: (context, constraints) {
          final cells = <Widget>[];
          void addCell(
            double x0,
            double y0,
            double x1,
            double y1,
            String label,
            Color color,
          ) {
            final fx0 = invertH ? 1.0 - x1 : x0;
            final fx1 = invertH ? 1.0 - x0 : x1;
            final fy0 = invertV ? 1.0 - y1 : y0;
            final fy1 = invertV ? 1.0 - y0 : y1;
            cells.add(
              Positioned(
                left: fx0 * constraints.maxWidth,
                top: fy0 * constraints.maxHeight,
                width: (fx1 - fx0) * constraints.maxWidth,
                height: (fy1 - fy0) * constraints.maxHeight,
                child: zone(label, color),
              ),
            );
          }

          final prevLabel = isRtl ? 'Next' : 'Prev';
          final nextLabel = isRtl ? 'Prev' : 'Next';
          switch (preset) {
            case ReaderTapZonePreset.kindle:
              addCell(0, 0, 1, 0.25, 'Menu', menuColor);
              addCell(0, 0.25, 0.25, 1, prevLabel, prevColor);
              addCell(0.25, 0.25, 1, 1, nextLabel, nextColor);
            case ReaderTapZonePreset.lShaped:
              addCell(0, 0, 1, 0.28, prevLabel, prevColor);
              addCell(0, 0.28, 0.32, 0.72, prevLabel, prevColor);
              addCell(0.32, 0.28, 0.68, 0.72, 'Menu', menuColor);
              addCell(0.68, 0.28, 1, 0.72, nextLabel, nextColor);
              addCell(0, 0.72, 1, 1, nextLabel, nextColor);
            case ReaderTapZonePreset.edge:
            case ReaderTapZonePreset.rightAndLeft:
            case ReaderTapZonePreset.defaultZone:
              final sideFrac = switch (preset) {
                ReaderTapZonePreset.edge => 0.22,
                ReaderTapZonePreset.rightAndLeft => 0.35,
                _ => 0.30,
              };
              addCell(0, 0, sideFrac, 1, prevLabel, prevColor);
              addCell(sideFrac, 0, 1 - sideFrac, 1, 'Menu', menuColor);
              addCell(1 - sideFrac, 0, 1, 1, nextLabel, nextColor);
            case ReaderTapZonePreset.off:
              break;
          }
          return Stack(children: cells);
        },
      );
    }
    return raw;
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

}
