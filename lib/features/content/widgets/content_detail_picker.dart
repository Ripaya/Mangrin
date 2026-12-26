part of '../content_detail_screen.dart';

/// Manual match search picker and menu context wiring for
/// [_ContentDetailScreenState].
extension _ContentDetailPickerX on _ContentDetailScreenState {
  Future<void> _openManualMatchPicker({bool openReaderDirectly = false}) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    String? pickerSourceId = state?.sourcePinned == true
        ? MahomiService.sourceIdFromExtension(state?.sourceExtensionId)
        : null;
    final sources = MahomiService.shared.sourcesSupporting('search');
    final queryCtrl = TextEditingController(text: widget.media.title);
    var loading = true;
    var started = false;
    var sheetOpen = true;
    var candidates = <MahomiSearchCandidate>[];
    String? err;

    Future<void> search(StateSetter setModalState) async {
      if (!sheetOpen) return;
      setModalState(() {
        loading = true;
        err = null;
      });
      try {
        final list = await MahomiService.shared.searchCandidatesForMedia(
          widget.media,
          customQuery: queryCtrl.text.trim(),
          forcedSourceId: pickerSourceId,
          strictSource: pickerSourceId != null,
          searchAllSources: pickerSourceId == null,
          prefs: prefs,
        );
        if (!sheetOpen) return;
        setModalState(() {
          candidates = list;
          loading = false;
        });
      } catch (e) {
        if (!sheetOpen) return;
        setModalState(() {
          err = mahomiErrorMessage(e);
          loading = false;
        });
      }
    }

    final chosen = await showModalBottomSheet<MahomiSearchCandidate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!started) {
            started = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetOpen) search(setModalState);
            });
          }
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sources.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: MangrinSelectChip(
                            label: 'All',
                            dense: true,
                            selected: pickerSourceId == null,
                            onTap: () {
                              setModalState(() => pickerSourceId = null);
                              search(setModalState);
                            },
                          ),
                        ),
                        for (final s in sources)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: MangrinSelectChip(
                              label: s.name,
                              dense: true,
                              selected: pickerSourceId == s.id,
                              onTap: () {
                                setModalState(() => pickerSourceId = s.id);
                                search(setModalState);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: queryCtrl,
                        decoration: InputDecoration(
                          hintText: pickerSourceId != null
                              ? 'Search ${MahomiService.shared.sourceDisplayName(pickerSourceId!)}...'
                              : 'Search title manually...',
                        ),
                        onSubmitted: (_) => search(setModalState),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => search(setModalState),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (err != null)
                  Text(err!)
                else if (candidates.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      pickerSourceId != null
                          ? 'No matching titles on ${MahomiService.shared.sourceDisplayName(pickerSourceId!)}.'
                          : 'No matching titles found.',
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (_, i) {
                        final c = candidates[i];
                        return ListTile(
                          title: Text(
                            c.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              if (c.sourceId != null && c.sourceId!.isNotEmpty)
                                MahomiService.shared.sourceDisplayName(
                                  c.sourceId!,
                                ),
                              'Match ${c.score}%',
                              if (c.year != null) '${c.year}',
                              if (c.latestChapter != null)
                                'Ch. ${c.latestChapter}',
                            ].join(' • '),
                          ),
                          onTap: () => Navigator.of(ctx).pop(c),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    sheetOpen = false;
    queryCtrl.dispose();
    if (chosen == null || !mounted) return;
    await _triggerLoadChapters(
      openReaderDirectly: openReaderDirectly,
      overrideSourceId: chosen.sourceId,
      forcedMatchedId: chosen.id,
      forcedMatchedUrl: chosen.url,
      forcedMatchedSlug: chosen.slug,
      forcedMatchedTitle: chosen.title,
    );
  }

  ContentMenuContext _buildMenuContext() {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    final matching = _matchingCached(state);
    return ContentMenuContext(
      media: state?.media ?? widget.media,
      library: widget.library,
      prefs: prefs,
      anilistAuth: scope?.anilistAuth,
      chapters: matching?.chapters ?? const [],
      activeLanguage: state?.preferredLanguage ?? matching?.language,
      availableLanguages: matching?.availableLanguages ?? const [],
      scanlators: matching?.scanlators ?? const [],
      scanlatorChapterCounts: matching?.scanlatorChapterCounts ?? const {},
      primaryScanlator: matching?.primaryScanlator,
      activeScanlator: state?.preferredScanlator,
      matchedSourceId: state?.matchedSourceId ?? matching?.matchedId,
      matchedTitle: state?.matchedTitle ?? matching?.matchedTitle,
      confirmedChapterCount: matching?.confirmedChapterCount,
      chapterCountFromSource: matching?.chapterCountFromSource ?? false,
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
        final current = widget.library.stateFor(widget.media.id);
        final effSourceId = clearSource ? null : sourceId;
        final effLanguage = clearLanguage ? null : language;
        final effScanlator = clearScanlator ? null : scanlator;
        final effStick = stickToScanlator ?? false;
        final keepExistingMatch =
            !clearManualMatch && manualMatch == null && !clearSource;
        final forcedMatchedId = clearManualMatch
            ? null
            : (manualMatch?.id ??
                  (keepExistingMatch ? current?.matchedSourceId : null));
        final forcedMatchedUrl = clearManualMatch
            ? null
            : (manualMatch?.url ??
                  (keepExistingMatch ? current?.matchedUrl : null));
        final forcedMatchedSlug = clearManualMatch
            ? null
            : (manualMatch?.slug ??
                  (keepExistingMatch ? current?.matchedSlug : null));
        final forcedMatchedTitle = clearManualMatch
            ? null
            : (manualMatch?.title ??
                  (keepExistingMatch ? current?.matchedTitle : null));
        final baseMedia = current?.media ?? widget.media;
        final result = await MahomiService.shared.loadChaptersForMedia(
          baseMedia,
          forcedSourceId: effSourceId,
          strictSource: effSourceId != null,
          overrideLanguage: effLanguage,
          preferredScanlator: effScanlator,
          stickToScanlator: effStick,
          forcedMatchedId: forcedMatchedId,
          forcedMatchedUrl: forcedMatchedUrl,
          forcedMatchedSlug: forcedMatchedSlug,
          forcedMatchedTitle: forcedMatchedTitle,
          prefs: prefs,
          forceRefresh: true,
        );
        final cached = await persistMahomiLoadResult(
          media: baseMedia,
          result: result,
          library: widget.library,
          sourcePinned:
              !clearSource && (effSourceId != null || manualMatch != null),
          fallbackSourceId: effSourceId,
          preferredLanguage: effLanguage,
          preferredScanlator: effScanlator,
          stickToScanlator: effStick,
        );
        if (mounted) _rebuild(() => _cachedChapters = cached);
      },
      ensureChaptersLoaded: () async {
        final current = widget.library.stateFor(widget.media.id);
        final matchingNow = _matchingCached(current);
        if (matchingNow != null && matchingNow.chapters.isNotEmpty) {
          return matchingNow.chapters;
        }
        final rawSourceId = MahomiService.sourceIdFromExtension(
          current?.sourceExtensionId,
        );
        final baseMedia = current?.media ?? widget.media;
        final res = await MahomiService.shared.loadChaptersForMedia(
          baseMedia,
          forcedSourceId: rawSourceId,
          strictSource: current?.sourcePinned == true && rawSourceId != null,
          overrideLanguage: current?.preferredLanguage,
          preferredScanlator: current?.preferredScanlator,
          stickToScanlator: current?.stickToScanlator ?? false,
          forcedMatchedId: current?.matchedSourceId,
          forcedMatchedUrl: current?.matchedUrl,
          forcedMatchedSlug: current?.matchedSlug,
          forcedMatchedTitle: current?.matchedTitle,
          prefs: prefs,
          forceRefresh: true,
        );
        final cached = await persistMahomiLoadResult(
          media: baseMedia,
          result: res,
          library: widget.library,
          sourcePinned: current?.sourcePinned,
          preferredLanguage: current?.preferredLanguage,
          preferredScanlator: current?.preferredScanlator,
          stickToScanlator: current?.stickToScanlator ?? false,
        );
        if (mounted) _rebuild(() => _cachedChapters = cached);
        return res.chapters;
      },
    );
  }

}
