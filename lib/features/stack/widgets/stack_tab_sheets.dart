part of '../stack_tab_view.dart';

/// Filter sheet, sort/display sheet, and bulk action sheets for [_StackTabViewState].
extension _StackTabSheetsX on _StackTabViewState {
  void _openFilterSheet() {
    final hostContext = context;
    final colors = MangrinColors.of(hostContext);
    showModalBottomSheet<void>(
      context: hostContext,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setModalState) => ListenableBuilder(
          listenable: Listenable.merge([
            widget.prefs,
            ChapterDownloadService.shared,
          ]),
          builder: (sheetContext, _) {
            final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
              child: MangrinGlassSurface(
                borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
                blurSigma: 12,
                tintColor: isDark ? colors.surfaceElevated : colors.background,
                tintOpacity: isDark ? 0.84 : 0.88,
                rimWidth: 0.0,
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const MangrinSheetHandle(),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Text(
                                'Filter',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () {
                                  _rebuild(() {
                                    _halfPillFormat = null;
                                    _selectedShelf = null;
                                    for (final k in _triFilters.keys) {
                                      _triFilters[k] = TriFilterState.off;
                                    }
                                  });
                                  setModalState(() {});
                                },
                                child: const Text('Reset'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              MangrinSelectChip(
                                label: 'Downloaded Only',
                                icon: Icons.download_done_rounded,
                                selected: widget.prefs.downloadedOnlyMode,
                                tone: MangrinTone.secondary,
                                onTap: () => widget.prefs.setDownloadedOnlyMode(
                                  !widget.prefs.downloadedOnlyMode,
                                ),
                              ),
                              MangrinSelectChip(
                                label: 'Incognito',
                                icon: Icons.visibility_off_rounded,
                                selected: widget.prefs.incognitoMode,
                                onTap: () => widget.prefs.setIncognitoMode(
                                  !widget.prefs.incognitoMode,
                                ),
                              ),
                              MangrinSelectChip(
                                label:
                                    ChapterDownloadService.shared.activeCount > 0
                                        ? 'Queue (${ChapterDownloadService.shared.activeCount})'
                                        : 'Downloads',
                                icon: Icons.download_rounded,
                                selected: false,
                                onTap: () {
                                  Navigator.of(sheetContext).pop();
                                  if (!mounted) return;
                                  DownloadsQueueSheet.show(
                                    hostContext,
                                    library: widget.library,
                                    prefs: widget.prefs,
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Filters (tap: Include / Exclude / Off)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.mutedInk,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _triFilters.entries.map((entry) {
                              final state = entry.value;
                              final (tone, prefix) = switch (state) {
                                TriFilterState.include => (
                                  MangrinTone.secondary,
                                  '+ ',
                                ),
                                TriFilterState.exclude => (
                                  MangrinTone.destructive,
                                  '− ',
                                ),
                                TriFilterState.off => (
                                  MangrinTone.neutral,
                                  '',
                                ),
                              };
                              return MangrinSelectChip(
                                label: '$prefix${entry.key}',
                                selected: state != TriFilterState.off,
                                tone: tone,
                                onTap: () {
                                  _rebuild(
                                    () => _triFilters[entry.key] = state.next,
                                  );
                                  setModalState(() {});
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Format',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.mutedInk,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _OptionChip(
                                label: 'All',
                                selected: _halfPillFormat == null,
                                onTap: () {
                                  _rebuild(() => _halfPillFormat = null);
                                  setModalState(() {});
                                },
                              ),
                              ...MediaFormat.values.map(
                                (f) => _OptionChip(
                                  label: f.label,
                                  selected: _halfPillFormat == f,
                                  onTap: () {
                                    _rebuild(() {
                                      _halfPillFormat =
                                          _halfPillFormat == f ? null : f;
                                    });
                                    setModalState(() {});
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openSortSheet() {
    final hostContext = context;
    final colors = MangrinColors.of(hostContext);
    showModalBottomSheet<void>(
      context: hostContext,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setModalState) => ListenableBuilder(
          listenable: widget.prefs,
          builder: (sheetContext, _) {
            final currentSort = _effectiveSort();
            final currentAsc = _effectiveAscending();
            final currentLayout = _effectiveLayout();
            final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
              child: MangrinGlassSurface(
                borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
                blurSigma: 12,
                tintColor: isDark ? colors.surfaceElevated : colors.background,
                tintOpacity: isDark ? 0.84 : 0.88,
                rimWidth: 0.0,
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const MangrinSheetHandle(),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Text(
                                'Sort & Display',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              const Spacer(),
                              Material(
                                color: colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () async {
                                    await _toggleAscending();
                                    setModalState(() {});
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          currentAsc
                                              ? Icons.arrow_upward_rounded
                                              : Icons.arrow_downward_rounded,
                                          size: 14,
                                          color: colors.primaryInk,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          currentAsc ? 'Asc' : 'Desc',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _StackTabViewState._sortOptions
                                .map(
                                  (s) => _OptionChip(
                                    label: s,
                                    selected: currentSort == s,
                                    onTap: () async {
                                      await _setActiveSort(s);
                                      setModalState(() {});
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Display',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.mutedInk,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: ContentViewLayout.values
                                .map(
                                  (l) => _OptionChip(
                                    label: l.label,
                                    selected: currentLayout == l,
                                    onTap: () async {
                                      await _setActiveLayout(l);
                                      setModalState(() {});
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 10),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                              'Per-category sort & display',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            value: widget.prefs.perCategorySortEnabled,
                            onChanged: (v) async {
                              await widget.prefs.setPerCategorySortEnabled(v);
                              setModalState(() {});
                            },
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              MangrinSelectChip(
                                label: 'Unread badge',
                                dense: true,
                                selected: widget.prefs.showUnreadBadges,
                                onTap: () => widget.prefs.setShowUnreadBadges(
                                  !widget.prefs.showUnreadBadges,
                                ),
                              ),
                              MangrinSelectChip(
                                label: 'Downloaded badge',
                                dense: true,
                                tone: MangrinTone.secondary,
                                selected: widget.prefs.showDownloadedBadges,
                                onTap: () =>
                                    widget.prefs.setShowDownloadedBadges(
                                      !widget.prefs.showDownloadedBadges,
                                    ),
                              ),
                              MangrinSelectChip(
                                label: 'Lang badge',
                                dense: true,
                                tone: MangrinTone.neutral,
                                selected: widget.prefs.showLanguageBadges,
                                onTap: () => widget.prefs.setShowLanguageBadges(
                                  !widget.prefs.showLanguageBadges,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _bulkMoveCategory() async {
    final cats = widget.library.allCustomTags;
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final picked = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
          blurSigma: 12,
          tintColor: isDark ? colors.surfaceElevated : colors.background,
          tintOpacity: isDark ? 0.84 : 0.88,
          rimWidth: 0.0,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 12),
              Text(
                'Add to Shelf',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 8),
              if (cats.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No shelves yet',
                    style: TextStyle(
                      color: colors.mutedInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in cats)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '#$c',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onTap: () => Navigator.of(ctx).pop(c),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    await widget.library.bulkChangeCategory(Set.from(_selectedIds), picked);
    if (mounted) _rebuild(() => _selectedIds.clear());
  }

  Future<void> _bulkSetStatus() async {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final picked = await showModalBottomSheet<ReadingStatus>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
          blurSigma: 12,
          tintColor: isDark ? colors.surfaceElevated : colors.background,
          tintOpacity: isDark ? 0.84 : 0.88,
          rimWidth: 0.0,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 12),
              Text(
                'Set Status',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final s in ReadingStatus.values)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          s.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        onTap: () => Navigator.of(ctx).pop(s),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    await widget.library.bulkChangeStatus(Set.from(_selectedIds), picked);
    if (mounted) _rebuild(() => _selectedIds.clear());
  }

  Future<void> _bulkRemove() async {
    final ids = Set<String>.from(_selectedIds);
    final count = ids.length;
    if (count == 0) return;
    final colors = MangrinColors.of(context);
    final anilistAuth = MangrinShellScope.maybeOf(context)?.anilistAuth;
    final linkedAniListIds = (anilistAuth?.isLoggedIn == true)
        ? ids.where((id) {
            if (TrackingSyncService.parseAniListMediaId(id) == null) {
              return false;
            }
            final entry = widget.library.entryFor(id);
            return entry != null &&
                (entry.anilistTrackingEnabled ||
                    entry.trackerStates.containsKey('AniList'));
          }).toList(growable: false)
        : const <String>[];
    var alsoRemoveAniList = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Remove from Stack?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Remove $count selected ${count == 1 ? 'title' : 'titles'} from your Stack?',
              ),
              if (linkedAniListIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Material(
                  color: colors.surfaceControl,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: CheckboxListTile(
                    key: const ValueKey('bulk_remove_also_anilist_checkbox'),
                    value: alsoRemoveAniList,
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    controlAffinity: ListTileControlAffinity.trailing,
                    secondary: const ServiceBrandIcon(
                      brand: ServiceBrand.anilist,
                      size: 20,
                    ),
                    title: Text(
                      'Also remove ${linkedAniListIds.length} from AniList',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onChanged: (v) =>
                        setDialogState(() => alsoRemoveAniList = v == true),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Cancel', style: TextStyle(color: colors.mutedInk)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    var deletedRemote = 0;
    var failedRemote = 0;
    if (alsoRemoveAniList && linkedAniListIds.isNotEmpty) {
      for (final id in linkedAniListIds) {
        final res = await TrackingSyncService.deleteFromAniList(
          mediaId: id,
          library: widget.library,
          anilistAuth: anilistAuth,
          clearLocalTrackingFlag: true,
        );
        if (res.synced && !res.hasError) {
          deletedRemote++;
        } else {
          failedRemote++;
        }
      }
    }

    await widget.library.bulkRemove(ids);
    if (!mounted) return;
    _rebuild(() => _selectedIds.clear());
    if (failedRemote > 0) {
      showMangrinSnackBar(
        context,
        'Removed $count from Stack · $failedRemote AniList delete${failedRemote == 1 ? '' : 's'} failed',
        isError: true,
      );
    } else if (deletedRemote > 0) {
      showMangrinSnackBar(
        context,
        'Removed $count from Stack · $deletedRemote from AniList',
      );
    }
  }

}
