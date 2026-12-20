import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/services/mihon_extension_service.dart';
import 'reader_controller.dart';

/// Full-screen manga/manhwa/webtoon reader view supporting vertical webtoon
/// scroll, LTR/RTL paged modes, zoom, and chapter navigation.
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

class _ReaderScreenState extends State<ReaderScreen> {
  final PageController _pageController = PageController();
  final ScrollController _verticalController = ScrollController();
  final TransformationController _transformController =
      TransformationController();

  late int _lastChapterIndex;
  late ReaderMode _lastMode;

  @override
  void initState() {
    super.initState();
    final ctrl = widget.controller;
    _lastChapterIndex = ctrl.currentChapterIndex;
    _lastMode = ctrl.readerMode;
    ctrl.addListener(_handleControllerChanged);
    _verticalController.addListener(_handleVerticalScroll);
    unawaited(ctrl.loadCurrentChapter());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _verticalController.removeListener(_handleVerticalScroll);
    _pageController.dispose();
    _verticalController.dispose();
    _transformController.dispose();
    if (widget.ownsController) {
      widget.controller.dispose();
    }
    super.dispose();
  }

  void _handleControllerChanged() {
    final ctrl = widget.controller;
    if (ctrl.readerMode != _lastMode) {
      _lastMode = ctrl.readerMode;
      _scheduleViewSync();
      return;
    }
    if (ctrl.currentChapterIndex != _lastChapterIndex) {
      _lastChapterIndex = ctrl.currentChapterIndex;
      _scheduleViewSync();
    }
  }

  void _scheduleViewSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncViewToState());
  }

  void _syncViewToState() {
    if (!mounted) return;
    final ctrl = widget.controller;
    _transformController.value = Matrix4.identity();
    if (ctrl.readerMode == ReaderMode.webtoonVertical) {
      if (!_verticalController.hasClients) return;
      if (ctrl.pages.length <= 1) {
        _verticalController.jumpTo(0);
        return;
      }
      final maxExtent = _verticalController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final page = ctrl.currentPageIndex.clamp(0, ctrl.pages.length - 1);
      _verticalController.jumpTo(
        maxExtent * page / (ctrl.pages.length - 1),
      );
    } else if (_pageController.hasClients) {
      _pageController.jumpToPage(ctrl.currentPageIndex);
    }
  }

  void _handleVerticalScroll() {
    final ctrl = widget.controller;
    if (ctrl.readerMode != ReaderMode.webtoonVertical ||
        ctrl.pages.length <= 1 ||
        !_verticalController.hasClients) {
      return;
    }
    final maxExtent = _verticalController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final fraction =
        (_verticalController.offset / maxExtent).clamp(0.0, 1.0);
    final page = (fraction * (ctrl.pages.length - 1)).round();
    ctrl.setPage(page);
  }

  void _jumpToPage(int target) {
    final ctrl = widget.controller;
    if (target < 0 || target >= ctrl.pages.length) return;
    _transformController.value = Matrix4.identity();
    if (ctrl.readerMode == ReaderMode.webtoonVertical) {
      if (_verticalController.hasClients && ctrl.pages.length > 1) {
        final maxExtent = _verticalController.position.maxScrollExtent;
        _verticalController.jumpTo(
          maxExtent * target / (ctrl.pages.length - 1),
        );
      }
    } else if (_pageController.hasClients) {
      _pageController.jumpToPage(target);
    }
    ctrl.setPage(target);
  }

  void _handleCanvasTapUp(TapUpDetails details, ReaderController ctrl) {
    final width = MediaQuery.sizeOf(context).width;
    final x = details.globalPosition.dx;
    if (ctrl.readerMode != ReaderMode.webtoonVertical && ctrl.pages.isNotEmpty) {
      final isRtl = ctrl.readerMode == ReaderMode.pagedRightToLeft;
      if (x < width * 0.28) {
        final target =
            isRtl ? ctrl.currentPageIndex + 1 : ctrl.currentPageIndex - 1;
        if (target >= 0 && target < ctrl.pages.length) {
          _jumpToPage(target);
          return;
        }
      } else if (x > width * 0.72) {
        final target =
            isRtl ? ctrl.currentPageIndex - 1 : ctrl.currentPageIndex + 1;
        if (target >= 0 && target < ctrl.pages.length) {
          _jumpToPage(target);
          return;
        }
      }
    }
    ctrl.toggleOverlay();
  }

  void _handleDoubleTap() {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _transformController.value = Matrix4.identity();
    } else {
      _transformController.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0);
    }
  }

  BoxFit _boxFitFor(ReaderFitMode mode) {
    return switch (mode) {
      ReaderFitMode.fitWidth => BoxFit.fitWidth,
      ReaderFitMode.fitHeight => BoxFit.fitHeight,
      ReaderFitMode.fitContain => BoxFit.contain,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final ctrl = widget.controller;
          final chapter = ctrl.currentChapter;

          return Stack(
            children: [
              // Reading Canvas (supports edge tap zones & double-tap zoom)
              Positioned.fill(
                child: GestureDetector(
                  onTapUp: (details) => _handleCanvasTapUp(details, ctrl),
                  onDoubleTap: _handleDoubleTap,
                  child: ctrl.loading
                      ? Center(
                          child: CircularProgressIndicator(
                            color: colors.primary,
                          ),
                        )
                      : ctrl.error != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      color: colors.primary,
                                      size: 32,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      ctrl.error!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    FilledButton(
                                      onPressed: ctrl.loadCurrentChapter,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: colors.primary,
                                      ),
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ctrl.pages.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No pages available',
                                    style: TextStyle(color: Colors.white70),
                                  ),
                                )
                              : ctrl.readerMode == ReaderMode.webtoonVertical
                                  ? ListView.builder(
                                      controller: _verticalController,
                                      physics: const BouncingScrollPhysics(),
                                      itemCount: ctrl.pages.length,
                                      itemBuilder: (_, i) => _ReaderPageView(
                                        key: ValueKey(
                                          '${ctrl.currentChapterIndex}-'
                                          '${ctrl.pages[i].url}-$i',
                                        ),
                                        page: ctrl.pages[i],
                                        fit: _boxFitFor(ctrl.fitMode),
                                      ),
                                    )
                                  : PageView.builder(
                                      controller: _pageController,
                                      reverse: ctrl.readerMode ==
                                          ReaderMode.pagedRightToLeft,
                                      itemCount: ctrl.pages.length,
                                      onPageChanged: (page) {
                                        _transformController.value =
                                            Matrix4.identity();
                                        ctrl.setPage(page);
                                      },
                                      itemBuilder: (_, i) => InteractiveViewer(
                                        transformationController:
                                            _transformController,
                                        minScale: 1.0,
                                        maxScale: 3.2,
                                        child: Center(
                                          child: _ReaderPageView(
                                            key: ValueKey(
                                              '${ctrl.currentChapterIndex}-'
                                              '${ctrl.pages[i].url}-$i',
                                            ),
                                            page: ctrl.pages[i],
                                            fit: _boxFitFor(ctrl.fitMode),
                                          ),
                                        ),
                                      ),
                                    ),
                ),
              ),

              // Top Overlay Bar
              // Top Overlay Bar (frosted curved editorial header)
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
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: Container(
                            padding:
                                EdgeInsets.fromLTRB(16, topPad + 10, 14, 14),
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
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (chapter != null)
                                        Text(
                                          chapter.name ??
                                              'Chapter ${chapter.episodeNumber}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.secondary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Container(
                                  margin: const EdgeInsets.only(left: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      PopupMenuButton<ReaderFitMode>(
                                        tooltip: 'Page fit',
                                        icon: const Icon(
                                          Icons.fit_screen_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        initialValue: ctrl.fitMode,
                                        onSelected: ctrl.setFitMode,
                                        itemBuilder: (_) => ReaderFitMode.values
                                            .map(
                                              (m) => PopupMenuItem(
                                                value: m,
                                                child: Text(m.label),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                      PopupMenuButton<ReaderMode>(
                                        tooltip: 'Reading mode',
                                        icon: const Icon(
                                          Icons.auto_stories_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        initialValue: ctrl.readerMode,
                                        onSelected: ctrl.setReaderMode,
                                        itemBuilder: (_) => ReaderMode.values
                                            .map(
                                              (m) => PopupMenuItem(
                                                value: m,
                                                child: Text(m.label),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ],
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

              // Subtle reading progress bar along bottom edge when overlay is hidden
              if (!ctrl.overlayVisible && ctrl.pages.isNotEmpty)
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

              // Bottom Floating Capsule Bar (matches Mangrin nav bar vibe)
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
                          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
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
                                  onPressed: ctrl.hasPreviousChapter
                                      ? ctrl.previousChapter
                                      : null,
                                  icon: Icon(
                                    Icons.skip_previous_rounded,
                                    color: ctrl.hasPreviousChapter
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
                                          child: Slider(
                                            value: ctrl.currentPageIndex
                                                .clamp(0, ctrl.pages.length - 1)
                                                .toDouble(),
                                            min: 0,
                                            max: (ctrl.pages.length - 1)
                                                .toDouble(),
                                            onChanged: (v) =>
                                                _jumpToPage(v.round()),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    ctrl.pages.isEmpty
                                        ? '0/0'
                                        : '${ctrl.currentPageIndex + 1}/${ctrl.pages.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: ctrl.hasNextChapter
                                      ? ctrl.nextChapter
                                      : null,
                                  icon: Icon(
                                    Icons.skip_next_rounded,
                                    color: ctrl.hasNextChapter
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
          );
        },
      ),
    );
  }
}

class _ReaderPageView extends StatefulWidget {
  const _ReaderPageView({
    super.key,
    required this.page,
    required this.fit,
  });

  final PageUrl page;
  final BoxFit fit;

  @override
  State<_ReaderPageView> createState() => _ReaderPageViewState();
}

class _ReaderPageViewState extends State<_ReaderPageView> {
  Future<Uint8List>? _imageFuture;

  @override
  void initState() {
    super.initState();
    _resetFuture();
  }

  @override
  void didUpdateWidget(covariant _ReaderPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.url != widget.page.url ||
        oldWidget.page.process != widget.page.process ||
        oldWidget.page.headers != widget.page.headers) {
      _resetFuture();
    }
  }

  void _resetFuture() {
    _imageFuture = _downloadAndProcess();
  }

  Future<Uint8List> _downloadAndProcess() async {
    final rawUrl = widget.page.url.trim();
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) {
      throw Exception('Invalid page URL');
    }
    final isLocalProxy = uri.host == '127.0.0.1' || uri.host == 'localhost';
    final headers = <String, String>{
      if (!isLocalProxy && widget.page.headers != null) ...widget.page.headers!,
    };
    final client = isLocalProxy
        ? http.Client()
        : MihonExtensionService.shared.network.httpClient;
    try {
      final response = await client
          .get(uri, headers: headers.isEmpty ? null : headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw Exception('Empty image response');
      }
      final processor = widget.page.process;
      if (processor != null) {
        return await processor(bytes);
      }
      return bytes;
    } finally {
      if (isLocalProxy) client.close();
    }
  }

  void _retry() {
    setState(_resetFuture);
  }

  Widget _errorView(Object? error) {
    final msg = error == null
        ? 'Failed to load page'
        : error.toString().replaceFirst('Exception: ', '');
    return SizedBox(
      height: 220,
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
              TextButton(
                onPressed: _retry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _imageFuture,
      builder: (context, snap) {
        if (snap.hasError) return _errorView(snap.error);
        if (snap.hasData) {
          return Image.memory(
            snap.data!,
            fit: widget.fit,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _errorView('Corrupt image data'),
          );
        }
        return const SizedBox(
          height: 260,
          child: Center(child: CircularProgressIndicator()),
        );
      },
    );
  }
}
