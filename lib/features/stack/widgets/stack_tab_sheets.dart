part of '../stack_tab_view.dart';

/// Filter/sort sheet and bulk action sheets for [_StackTabViewState].
extension _StackTabSheetsX on _StackTabViewState {
  void _openHalfPillDropdown() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => ListenableBuilder(
          listenable: widget.prefs,
          builder: (context, _) {
            final currentSort = _effectiveSort();
            final currentAsc = _effectiveAscending();
            final currentLayout = _effectiveLayout();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Material(
                    color: colors.background.withValues(alpha: 0.94),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                      side: BorderSide(
                        color: colors.tertiary.withValues(alpha: 0.28),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                        child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Filter & Sort',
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
                              FilterChip(
                                label: const Text('Downloaded Only'),
                                selected: widget.prefs.downloadedOnlyMode,
                                selectedColor:
                                    colors.secondary.withValues(alpha: 0.4),
                                onSelected: (v) =>
                                    widget.prefs.setDownloadedOnlyMode(v),
                              ),
                              FilterChip(
                                label: const Text('Incognito'),
                                selected: widget.prefs.incognitoMode,
                                selectedColor:
                                    colors.primary.withValues(alpha: 0.22),
                                onSelected: (v) =>
                                    widget.prefs.setIncognitoMode(v),
                              ),
                              ActionChip(
                                avatar: const Icon(Icons.download_rounded,
                                    size: 16),
                                label: Text(
                                  ChapterDownloadService.shared.activeCount > 0
                                      ? 'Queue (${ChapterDownloadService.shared.activeCount})'
                                      : 'Downloads',
                                ),
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  DownloadsQueueSheet.show(
                                    context,
                                    library: widget.library,
                                    prefs: widget.prefs,
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Status Filters (tap: Include / Exclude / Off)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.tertiary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _triFilters.entries.map((entry) {
                              final state = entry.value;
                              final bg = switch (state) {
                                TriFilterState.include => colors.secondary,
                                TriFilterState.exclude =>
                                  colors.primary.withValues(alpha: 0.2),
                                TriFilterState.off => colors.surfaceElevated,
                              };
                              final prefix = switch (state) {
                                TriFilterState.include => '+ ',
                                TriFilterState.exclude => '− ',
                                TriFilterState.off => '',
                              };
                              return InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  _rebuild(
                                    () => _triFilters[entry.key] = state.next,
                                  );
                                  setModalState(() {});
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$prefix${entry.key}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: state == TriFilterState.exclude
                                          ? colors.primary
                                          : (state == TriFilterState.include
                                              ? colors.onSecondary
                                              : colors.onBackground),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Format',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: colors.tertiary,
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
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Text(
                                'Sort',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: colors.tertiary,
                                ),
                              ),
                              const Spacer(),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () async {
                                  await _toggleAscending();
                                  setModalState(() {});
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        currentAsc
                                            ? Icons.arrow_upward_rounded
                                            : Icons.arrow_downward_rounded,
                                        size: 14,
                                        color: colors.primary,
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
                            ],
                          ),
                          const SizedBox(height: 8),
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
                              color: colors.tertiary,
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
                            activeThumbColor: colors.primary,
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
                            children: [
                              FilterChip(
                                label: const Text('Unread badge'),
                                selected: widget.prefs.showUnreadBadges,
                                onSelected: widget.prefs.setShowUnreadBadges,
                              ),
                              FilterChip(
                                label: const Text('Downloaded badge'),
                                selected: widget.prefs.showDownloadedBadges,
                                onSelected:
                                    widget.prefs.setShowDownloadedBadges,
                              ),
                              FilterChip(
                                label: const Text('Lang badge'),
                                selected: widget.prefs.showLanguageBadges,
                                onSelected: widget.prefs.setShowLanguageBadges,
                              ),
                            ],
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
          },
        ),
      ),
    );
  }

  Future<void> _bulkMoveCategory() async {
    final cats = widget.library.allCustomTags;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final c in cats)
              ListTile(
                title: Text('#$c'),
                onTap: () => Navigator.of(ctx).pop(c),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await widget.library.bulkChangeCategory(Set.from(_selectedIds), picked);
    if (mounted) _rebuild(() => _selectedIds.clear());
  }

  Future<void> _bulkSetStatus() async {
    final picked = await showModalBottomSheet<ReadingStatus>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in ReadingStatus.values)
              ListTile(
                title: Text(s.label),
                onTap: () => Navigator.of(ctx).pop(s),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await widget.library.bulkChangeStatus(Set.from(_selectedIds), picked);
    if (mounted) _rebuild(() => _selectedIds.clear());
  }

  Future<void> _bulkRemove() async {
    await widget.library.bulkRemove(Set.from(_selectedIds));
    if (mounted) _rebuild(() => _selectedIds.clear());
  }

}
