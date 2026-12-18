import 'dart:typed_data';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import 'reader_controller.dart';

/// Full-screen manga/manhwa/webtoon reader view supporting vertical webtoon
/// scroll, LTR/RTL paged modes, zoom, and chapter navigation.
/// Ready to be connected to the app UI when requested.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.title,
    required this.controller,
  });

  final String title;
  final ReaderController controller;

  static Future<void> open(
    BuildContext context, {
    required String title,
    required ReaderController controller,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ReaderScreen(title: title, controller: controller),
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

  @override
  void initState() {
    super.initState();
    widget.controller.loadCurrentChapter();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _verticalController.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _handleCanvasTapUp(TapUpDetails details, ReaderController ctrl) {
    final width = MediaQuery.sizeOf(context).width;
    final x = details.globalPosition.dx;
    if (ctrl.readerMode != ReaderMode.webtoonVertical && ctrl.pages.isNotEmpty) {
      final isRtl = ctrl.readerMode == ReaderMode.pagedRightToLeft;
      if (x < width * 0.28) {
        final target = isRtl ? ctrl.currentPageIndex + 1 : ctrl.currentPageIndex - 1;
        if (target >= 0 && target < ctrl.pages.length && _pageController.hasClients) {
          _pageController.animateToPage(
            target,
            duration: MangrinSpecs.fastAnim,
            curve: Curves.easeOutCubic,
          );
          return;
        }
      } else if (x > width * 0.72) {
        final target = isRtl ? ctrl.currentPageIndex - 1 : ctrl.currentPageIndex + 1;
        if (target >= 0 && target < ctrl.pages.length && _pageController.hasClients) {
          _pageController.animateToPage(
            target,
            duration: MangrinSpecs.fastAnim,
            curve: Curves.easeOutCubic,
          );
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
                                        page: ctrl.pages[i],
                                        fit: _boxFitFor(ctrl.fitMode),
                                      ),
                                    )
                                  : PageView.builder(
                                      controller: _pageController,
                                      reverse: ctrl.readerMode ==
                                          ReaderMode.pagedRightToLeft,
                                      itemCount: ctrl.pages.length,
                                      onPageChanged: ctrl.setPage,
                                      itemBuilder: (_, i) => InteractiveViewer(
                                        transformationController:
                                            _transformController,
                                        minScale: 1.0,
                                        maxScale: 3.2,
                                        child: Center(
                                          child: _ReaderPageView(
                                            page: ctrl.pages[i],
                                            fit: _boxFitFor(ctrl.fitMode),
                                          ),
                                        ),
                                      ),
                                    ),
                ),
              ),

              // Top Overlay Bar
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
                      child: Container(
                        padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 12),
                        color: Colors.black.withValues(alpha: 0.78),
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (chapter != null)
                                    Text(
                                      chapter.name ??
                                          'Chapter ${chapter.episodeNumber}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            PopupMenuButton<ReaderMode>(
                              icon: const Icon(
                                Icons.auto_stories_rounded,
                                color: Colors.white,
                              ),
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
                    ),
                  ),
                ),
              ),

              // Bottom Overlay Bar
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPad + 14,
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
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.84),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: ctrl.hasPreviousChapter
                                  ? ctrl.previousChapter
                                  : null,
                              icon: const Icon(
                                Icons.skip_previous_rounded,
                                color: Colors.white,
                              ),
                            ),
                            Expanded(
                              child: ctrl.pages.length > 1
                                  ? Slider(
                                      value: ctrl.currentPageIndex
                                          .clamp(0, ctrl.pages.length - 1)
                                          .toDouble(),
                                      min: 0,
                                      max: (ctrl.pages.length - 1).toDouble(),
                                      activeColor: colors.primary,
                                      onChanged: (v) {
                                        final target = v.round();
                                        ctrl.setPage(target);
                                        if (_pageController.hasClients) {
                                          _pageController.jumpToPage(target);
                                        }
                                      },
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            Text(
                              ctrl.pages.isEmpty
                                  ? '0/0'
                                  : '${ctrl.currentPageIndex + 1}/${ctrl.pages.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            IconButton(
                              onPressed:
                                  ctrl.hasNextChapter ? ctrl.nextChapter : null,
                              icon: const Icon(
                                Icons.skip_next_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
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
    required this.page,
    required this.fit,
  });

  final PageUrl page;
  final BoxFit fit;

  @override
  State<_ReaderPageView> createState() => _ReaderPageViewState();
}

class _ReaderPageViewState extends State<_ReaderPageView> {
  Future<Uint8List>? _processedFuture;

  @override
  void initState() {
    super.initState();
    if (widget.page.process != null) {
      _processedFuture = _downloadAndProcess();
    }
  }

  Future<Uint8List> _downloadAndProcess() async {
    final resp = await http.get(
      Uri.parse(widget.page.url),
      headers: widget.page.headers,
    );
    return widget.page.process!(resp.bodyBytes);
  }

  @override
  Widget build(BuildContext context) {
    if (_processedFuture != null) {
      return FutureBuilder<Uint8List>(
        future: _processedFuture,
        builder: (context, snap) {
          if (snap.hasData) {
            return Image.memory(
              snap.data!,
              fit: widget.fit,
              gaplessPlayback: true,
            );
          }
          return const SizedBox(
            height: 260,
            child: Center(child: CircularProgressIndicator()),
          );
        },
      );
    }

    return Image.network(
      widget.page.url,
      headers: widget.page.headers,
      fit: widget.fit,
      gaplessPlayback: true,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          height: 260,
          child: Center(child: CircularProgressIndicator()),
        );
      },
      errorBuilder: (_, _, _) => const SizedBox(
        height: 200,
        child: Center(
          child: Icon(Icons.broken_image_rounded, color: Colors.white54),
        ),
      ),
    );
  }
}
