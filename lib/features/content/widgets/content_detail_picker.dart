part of '../content_detail_screen.dart';

/// Manual match search picker and menu context wiring for
/// [_ContentDetailScreenState].
extension _ContentDetailPickerX on _ContentDetailScreenState {
  Future<void> _openManualMatchPicker({bool openReaderDirectly = false}) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    final initialSourceId = state?.sourcePinned == true
        ? MahomiService.sourceIdFromExtension(state?.sourceExtensionId)
        : null;

    final chosen = await showModalBottomSheet<MahomiSearchCandidate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ManualMatchPickerSheet(
        media: widget.media,
        prefs: prefs,
        initialSourceId: initialSourceId,
      ),
    );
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

class _ManualMatchPickerSheet extends StatefulWidget {
  const _ManualMatchPickerSheet({
    required this.media,
    required this.prefs,
    required this.initialSourceId,
  });

  final MediaItem media;
  final AppPreferencesRepository? prefs;
  final String? initialSourceId;

  @override
  State<_ManualMatchPickerSheet> createState() =>
      _ManualMatchPickerSheetState();
}

class _ManualMatchPickerSheetState extends State<_ManualMatchPickerSheet> {
  late final TextEditingController _queryCtrl =
      TextEditingController(text: widget.media.title);
  late String? _pickerSourceId = widget.initialSourceId;
  bool _loading = true;
  int _requestToken = 0;
  List<MahomiSearchCandidate> _candidates = const [];
  String? _err;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_search());
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final token = ++_requestToken;
    final srcId = _pickerSourceId;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final list = await MahomiService.shared.searchCandidatesForMedia(
        widget.media,
        customQuery: _queryCtrl.text.trim(),
        forcedSourceId: srcId,
        strictSource: srcId != null,
        searchAllSources: srcId == null,
        prefs: widget.prefs,
      );
      if (!mounted || token != _requestToken) return;
      setState(() {
        _candidates = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _err = mahomiErrorMessage(e);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final sources = MahomiService.shared.sourcesSupporting('search');
    final mq = MediaQuery.of(context);
    final maxH = (mq.size.height - mq.padding.top - mq.viewInsets.bottom - 32)
        .clamp(220.0, mq.size.height * 0.8);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + mq.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MangrinSheetHandle(),
              const SizedBox(height: 12),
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
                          selected: _pickerSourceId == null,
                          onTap: () {
                            setState(() => _pickerSourceId = null);
                            unawaited(_search());
                          },
                        ),
                      ),
                      for (final s in sources)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: MangrinSelectChip(
                            label: s.name,
                            dense: true,
                            selected: _pickerSourceId == s.id,
                            onTap: () {
                              setState(() => _pickerSourceId = s.id);
                              unawaited(_search());
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryCtrl,
                      decoration: InputDecoration(
                        hintText: _pickerSourceId != null
                            ? 'Search ${MahomiService.shared.sourceDisplayName(_pickerSourceId!)}...'
                            : 'Search title manually...',
                      ),
                      onSubmitted: (_) => _loading ? null : _search(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.search_rounded),
                    onPressed: _loading ? null : _search,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_err != null)
                Text(
                  _err!,
                  style: TextStyle(color: colors.primaryInk),
                )
              else if (_candidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    _pickerSourceId != null
                        ? 'No matching titles on ${MahomiService.shared.sourceDisplayName(_pickerSourceId!)}.'
                        : 'No matching titles found.',
                    style: TextStyle(color: colors.mutedInk),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _candidates.length,
                    itemBuilder: (_, i) {
                      final c = _candidates[i];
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
                        onTap: () => Navigator.of(context).pop(c),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
