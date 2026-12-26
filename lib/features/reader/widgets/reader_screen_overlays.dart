part of '../reader_screen.dart';

/// Floating top bar and bottom navigation capsule overlays for
/// [_ReaderScreenState].
extension _ReaderScreenOverlaysX on _ReaderScreenState {
  Widget _buildTopOverlay({
    required BuildContext context,
    required ReaderController ctrl,
    required MangrinColors colors,
    required double topPad,
    required TrackedEntry? tracked,
  }) {
    final chapter = ctrl.currentChapter;
    return Positioned(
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
              );
  }

  Widget _buildBottomOverlay({
    required BuildContext context,
    required ReaderController ctrl,
    required ReaderSettings s,
    required MangrinColors colors,
    required double bottomPad,
    required bool isRtl,
    required Future<void> Function() leftAction,
    required bool leftEnabled,
    required Future<void> Function() rightAction,
    required bool rightEnabled,
  }) {
    return Positioned(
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
                                              value: (_scrubPageValue ??
                                                      ctrl.currentPageIndex
                                                          .toDouble())
                                                  .clamp(
                                                    0.0,
                                                    (ctrl.pages.length - 1)
                                                        .toDouble(),
                                                  ),
                                              min: 0,
                                              max: (ctrl.pages.length - 1)
                                                  .toDouble(),
                                              onChanged: (v) => _rebuild(
                                                () => _scrubPageValue = v,
                                              ),
                                              onChangeEnd: (v) {
                                                final target = v.round();
                                                _rebuild(
                                                  () => _scrubPageValue = null,
                                                );
                                                _jumpToPage(target);
                                              },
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
                                            : '${((_scrubPageValue?.round() ?? ctrl.currentPageIndex).clamp(0, ctrl.pages.length - 1)) + 1}/${ctrl.pages.length}',
                                        key: ValueKey(
                                          '${ctrl.currentChapterIndex}:${_scrubPageValue?.round() ?? ctrl.currentPageIndex}/${ctrl.pages.length}',
                                        ),
                                        style: TextStyle(
                                          color: colors.onPrimary,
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
              );
  }
}
