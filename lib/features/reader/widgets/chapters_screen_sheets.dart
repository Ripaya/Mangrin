part of '../chapters_screen.dart';

/// Manage/filter/sort modal sheets and reader launch wiring for
/// [_ChaptersScreenState].
extension _ChaptersScreenSheetsX on _ChaptersScreenState {
  void _openManageSheet(
    TrackedEntry? tracked,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
  ) {
    ContentMenuLauncher.showMenu(
      context,
      menu: ContentMenuContext(
        media: tracked?.media ?? widget.media,
        library: widget.library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        chapters: _chapters,
        activeLanguage: _activeLanguage,
        availableLanguages: _availableLanguages,
        scanlators: _scanlators,
        scanlatorChapterCounts: _scanlatorChapterCounts,
        primaryScanlator: _primaryScanlator,
        activeScanlator: _selectedScanlator ?? tracked?.preferredScanlator,
        matchedSourceId: _matchedId,
        matchedTitle: _matchedTitle,
        confirmedChapterCount: _confirmedChapterCount,
        chapterCountFromSource: _chapterCountFromSource,
        onSourceChanged: ({
          String? sourceId,
          bool clearSource = false,
          String? language,
          bool clearLanguage = false,
          String? scanlator,
          bool clearScanlator = false,
          bool? stickToScanlator,
          MahomiSearchCandidate? manualMatch,
          bool clearManualMatch = false,
        }) async {
          if (mounted) {
            _rebuild(
              () => _selectedScanlator = clearScanlator ? null : scanlator,
            );
          }
          await _refreshChapters(
            overrideSourceId: clearSource ? null : sourceId,
            clearSource: clearSource,
            overrideLanguage: clearLanguage ? null : language,
            clearLanguage: clearLanguage,
            overrideScanlator: clearScanlator ? null : scanlator,
            clearScanlator: clearScanlator,
            overrideStickToScanlator: stickToScanlator,
            forcedMatchedId: manualMatch?.id,
            forcedMatchedUrl: manualMatch?.url,
            forcedMatchedSlug: manualMatch?.slug,
            forcedMatchedTitle: manualMatch?.title,
            clearManualMatch: clearManualMatch,
            forceRefresh: true,
            rethrowOnError: true,
          );
        },
        ensureChaptersLoaded: () async => _chapters,
      ),
    );
  }

  Future<void> _openFilterSheet(
    AppPreferencesRepository? prefs,
    ChapterDisplayMode displayMode,
  ) async {
    final colors = MangrinColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.tertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Filter',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in const [
                      'All',
                      'Unread',
                      'Read',
                      'Bookmarked',
                      'Downloaded',
                    ])
                      ChoiceChip(
                        label: Text(f),
                        selected: _filter == f,
                        selectedColor: colors.primary.withValues(alpha: 0.18),
                        onSelected: (_) {
                          _rebuild(() => _filter = f);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                if (prefs != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Display Mode',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.tertiary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: ChapterDisplayMode.values.map((m) {
                      final active = prefs.chapterDisplayMode == m;
                      return ChoiceChip(
                        label: Text(m.label),
                        selected: active,
                        selectedColor: colors.secondary.withValues(alpha: 0.35),
                        onSelected: (_) {
                          prefs.setChapterDisplayMode(m);
                          setModalState(() {});
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSortSheet() async {
    final colors = MangrinColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.tertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Sort',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 10),
                for (final option in const ['Number', 'Source'])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'By $option',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    leading: Icon(
                      _sortBy == option
                          ? (_newestFirst
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded)
                          : Icons.sort_rounded,
                      color: _sortBy == option
                          ? colors.primary
                          : colors.tertiary,
                    ),
                    trailing: _sortBy == option
                        ? Text(
                            _newestFirst ? 'Newest' : 'Oldest',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: colors.primary,
                            ),
                          )
                        : null,
                    onTap: () {
                      _rebuild(() {
                        if (_sortBy == option) {
                          _newestFirst = !_newestFirst;
                        } else {
                          _sortBy = option;
                        }
                      });
                      setModalState(() {});
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<List<PageUrl>> Function(DEpisode) _mahomiPageLoader(
    String? sourceExtensionId,
    AppPreferencesRepository? prefs,
  ) {
    final sourceId = MahomiService.sourceIdFromExtension(sourceExtensionId);
    return (episode) => MahomiService.shared.getChapterPages(
          episode,
          prefs: prefs,
          sourceId: sourceId,
        );
  }

  Future<List<PageUrl>> Function(DEpisode) _downloadPageLoader(
    AppPreferencesRepository? prefs,
  ) {
    final activeSource = _activeSource ?? widget.source;
    return _mahomiPageLoader(activeSource?.id, prefs);
  }

  void _openReader(DEpisode episode) {
    final activeSource = _activeSource ?? widget.source;
    if (activeSource == null || _chapters.isEmpty) {
      _showMessage('No active source selected');
      return;
    }
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    // Canonical ascending order guarantees Prev = earlier, Next = later.
    final ordered = _canonicalAscendingChapters();
    final targetKey = chapterKey(episode);
    final initialIdx = ordered.indexWhere((e) => chapterKey(e) == targetKey);
    final ctrl = ReadingSessionLauncher.buildController(
      media: widget.media,
      source: activeSource,
      orderedChapters: ordered,
      initialChapterIndex: initialIdx >= 0 ? initialIdx : 0,
      library: widget.library,
      prefs: prefs,
      anilistAuth: auth,
      downloads: _downloads,
      pageLoader: activeSource.id == 'offline'
          ? (_) async => const []
          : ((activeSource.id?.startsWith('mahomi') ?? false)
                ? _mahomiPageLoader(activeSource.id, prefs)
                : null),
      downloadPageLoader: activeSource.id == 'offline'
          ? null
          : _downloadPageLoader(prefs),
      primaryScanlator: _primaryScanlator,
      primaryScanlatorMaxChapter: _primaryScanlatorMaxChapter,
      continuationScanlators: _continuationScanlators,
      onScanlatorLimitReached: ({
        required String currentScanlator,
        required String nextScanlator,
        required double limitChapter,
      }) =>
          showScanlatorLimitDialog(
        context,
        currentScanlator: currentScanlator,
        nextScanlator: nextScanlator,
        limitChapter: limitChapter,
      ),
      onContinueWithScanlator: (nextScanlator) async {
        final st = widget.library.stateFor(widget.media.id);
        final prevLimit = _primaryScanlatorMaxChapter;
        if (st != null) {
          await widget.library.upsertControlState(
            st.copyWith(stickToScanlator: false),
          );
        }
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        await _refreshChapters(
          overrideStickToScanlator: false,
          clearScanlator: true,
          forceRefresh: true,
        );
        if (mounted && _chapters.isNotEmpty) {
          final asc = _canonicalAscendingChapters();
          var nextIdx = asc.indexWhere((c) {
            final scanMatch = (c.scanlator ?? '').trim().toLowerCase() ==
                nextScanlator.trim().toLowerCase();
            final numVal = parseEpisodeNumber(c, title: widget.media.title);
            if (prevLimit != null && numVal != null) {
              return scanMatch && numVal > prevLimit + 1e-6;
            }
            return scanMatch;
          });
          if (nextIdx < 0 && prevLimit != null) {
            nextIdx = asc.indexWhere((c) {
              final numVal = parseEpisodeNumber(c, title: widget.media.title);
              return numVal != null && numVal > prevLimit + 1e-6;
            });
          }
          _openReader(asc[nextIdx >= 0 ? nextIdx : asc.length - 1]);
        }
      },
    );
    ReaderScreen.open(
      context,
      title: widget.media.title,
      controller: ctrl,
    );
  }

  /// Inserts missing-chapter gap notices between consecutive chapter rows.
  List<({DEpisode? episode, int? missingCount})> _buildRowsWithGaps(
    List<DEpisode> visible, {
    required bool hideGaps,
  }) {
    final rows = <({DEpisode? episode, int? missingCount})>[];
    for (var i = 0; i < visible.length; i++) {
      final ep = visible[i];
      rows.add((episode: ep, missingCount: null));
      if (hideGaps || _sortBy != 'Number' || i + 1 >= visible.length) continue;
      final a = parseEpisodeNumber(ep, title: widget.media.title);
      final b = parseEpisodeNumber(visible[i + 1], title: widget.media.title);
      if (a == null || b == null) continue;
      final gap = (a - b).abs().floor() - 1;
      if (gap >= 1 && (a - a.truncate()).abs() < 1e-6 && (b - b.truncate()).abs() < 1e-6) {
        rows.add((episode: null, missingCount: gap));
      }
    }
    return rows;
  }

}
