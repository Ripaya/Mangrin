part of '../chapters_screen.dart';

/// Floating filter/sort pills and multi-select capsule toolbar for
/// [_ChaptersScreenState].
extension _ChaptersScreenBarsX on _ChaptersScreenState {
  Widget _buildFloatingFilterSortPills({
    required BuildContext context,
    required MangrinColors colors,
    required AppPreferencesRepository? prefs,
    required ChapterDisplayMode displayMode,
    required List<DEpisode> visible,
    double topOffset = 8.0,
  }) {
    return Positioned(
                          top: topOffset,
                          left: 20,
                          right: 20,
                          child: IgnorePointer(
                            ignoring: !_filterSortVisible,
                            child: AnimatedSlide(
                              offset: _filterSortVisible
                                  ? Offset.zero
                                  : const Offset(0, -1.5),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: AnimatedOpacity(
                                opacity: _filterSortVisible ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 180),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Material(
                                        color: _filter != 'All'
                                            ? colors.primary
                                            : colors.surfaceElevated,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        elevation: 4,
                                        shadowColor: Colors.black
                                            .withValues(alpha: 0.22),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: () => _openFilterSheet(
                                            prefs,
                                            displayMode,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  Icons.filter_list_rounded,
                                                  size: 18,
                                                  color: _filter != 'All'
                                                      ? Colors.white
                                                      : colors.onBackground,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    _filter == 'All'
                                                        ? 'Filter'
                                                        : 'Filter · $_filter',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.5,
                                                      color: _filter != 'All'
                                                          ? Colors.white
                                                          : colors.onBackground,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Material(
                                        color: colors.surfaceElevated,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        elevation: 4,
                                        shadowColor: Colors.black
                                            .withValues(alpha: 0.22),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: _openSortSheet,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  _newestFirst
                                                      ? Icons
                                                          .arrow_downward_rounded
                                                      : Icons
                                                          .arrow_upward_rounded,
                                                  size: 18,
                                                  color: colors.onBackground,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    'Sort · $_sortBy',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.5,
                                                      color:
                                                          colors.onBackground,
                                                    ),
                                                  ),
                                                ),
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
                        );
  }

  Widget _buildSelectionToolbar({
    required BuildContext context,
    required MangrinColors colors,
    required double bottomPad,
    required List<DEpisode> visible,
    required double chaptersReadCount,
    required double? chapterWatermark,
    required Set<String> readKeys,
    required Set<String> unreadKeys,
    required Set<String> bookmarkedKeys,
    required Set<String> downloadedKeys,
  }) {
    return Positioned(
                left: 16,
                right: 16,
                bottom: 20 + bottomPad,
                child: IgnorePointer(
                  ignoring: !_selectionMode,
                  child: AnimatedSlide(
                    offset:
                        _selectionMode ? Offset.zero : const Offset(0, 1.5),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _selectionMode ? 1.0 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      child: Builder(
                        builder: (context) {
                        var dlCount = 0;
                        var nonDlCount = 0;
                        var readCount = 0;
                        var unreadCount = 0;
                        var bmCount = 0;
                        var unbmCount = 0;

                        for (final ep in _chapters) {
                          final key = chapterKey(ep);
                          if (!_selectedIds.contains(key)) continue;
                          if (isChapterDownloaded(
                            ep,
                            downloadedKeys,
                            title: widget.media.title,
                          )) {
                            dlCount++;
                          } else {
                            nonDlCount++;
                          }
                          final isRead = isChapterMarkedRead(
                            ep,
                            chaptersRead: chaptersReadCount,
                            chapterReadWatermark: chapterWatermark,
                            readKeys: readKeys,
                            unreadKeys: unreadKeys,
                            title: widget.media.title,
                          );
                          if (isRead) {
                            readCount++;
                          } else {
                            unreadCount++;
                          }
                          if (bookmarkedKeys.contains(key)) {
                            bmCount++;
                          } else {
                            unbmCount++;
                          }
                        }

                        // Majority decides; ties / confusion default to Download,
                        // Mark Read, and Bookmark respectively.
                        final showDelete = dlCount > nonDlCount;
                        final showMarkUnread = readCount > unreadCount;
                        final showRemoveBookmark = bmCount > unbmCount;
                        final allVisibleSelected = visible.isNotEmpty &&
                            visible.every(
                              (e) => _selectedIds.contains(chapterKey(e)),
                            );

                        final barBg = colors.onBackground;
                        final fg = colors.background;

                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: barBg,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.24),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: fg.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${_selectedIds.length}',
                                  style: TextStyle(
                                    color: fg,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: showDelete
                                    ? 'Delete downloads'
                                    : 'Download selected',
                                icon: Icon(
                                  showDelete
                                      ? Icons.delete_outline_rounded
                                      : Icons.download_rounded,
                                  color: showDelete ? colors.primary : fg,
                                ),
                                onPressed: showDelete
                                    ? _deleteSelectedDownloads
                                    : _downloadSelected,
                              ),
                              IconButton(
                                tooltip: showRemoveBookmark
                                    ? 'Remove bookmark'
                                    : 'Bookmark selected',
                                icon: Icon(
                                  showRemoveBookmark
                                      ? Icons.bookmark_remove_rounded
                                      : Icons.bookmark_add_rounded,
                                  color: fg,
                                ),
                                onPressed: () async {
                                  final keys = Set<String>.from(_selectedIds);
                                  final entry = await _ensureEntry();
                                  final nextBm = {
                                    ...entry.bookmarkedChapterKeys,
                                  };
                                  if (showRemoveBookmark) {
                                    nextBm.removeAll(keys);
                                  } else {
                                    nextBm.addAll(keys);
                                  }
                                  await widget.library.upsertControlState(
                                    entry.copyWith(
                                      bookmarkedChapterKeys: nextBm,
                                    ),
                                  );
                                  if (mounted) {
                                    _rebuild(() {
                                      _selectedIds.clear();
                                      _lastSelectedKey = null;
                                    });
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Read till here',
                                icon: Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: fg,
                                ),
                                onPressed: _markReadTillSelection,
                              ),
                              IconButton(
                                tooltip: showMarkUnread
                                    ? 'Mark unread'
                                    : 'Mark read',
                                icon: Icon(
                                  showMarkUnread
                                      ? Icons.remove_done_rounded
                                      : Icons.done_all_rounded,
                                  color: fg,
                                ),
                                onPressed: () async {
                                  final keys = Set<String>.from(_selectedIds);
                                  _rebuild(() {
                                    _selectedIds.clear();
                                    _lastSelectedKey = null;
                                  });
                                  if (showMarkUnread) {
                                    await _markChaptersUnread(keys);
                                  } else {
                                    await _markChaptersRead(keys);
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: allVisibleSelected
                                    ? 'Deselect all'
                                    : 'Select all',
                                icon: Icon(
                                  allVisibleSelected
                                      ? Icons.deselect_rounded
                                      : Icons.select_all_rounded,
                                  color: fg,
                                ),
                                onPressed: () => _rebuild(() {
                                  if (allVisibleSelected) {
                                    _selectedIds.clear();
                                    _lastSelectedKey = null;
                                  } else {
                                    for (final ep in visible) {
                                      _selectedIds.add(chapterKey(ep));
                                    }
                                    if (visible.isNotEmpty) {
                                      _lastSelectedKey =
                                          chapterKey(visible.last);
                                    }
                                  }
                                }),
                              ),
                              IconButton(
                                tooltip: 'Clear selection',
                                icon: Icon(Icons.close_rounded, color: fg),
                                onPressed: () => _rebuild(() {
                                  _selectedIds.clear();
                                  _lastSelectedKey = null;
                                }),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    ),
                  ),
                ),
              );
  }
}
