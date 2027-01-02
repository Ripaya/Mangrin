import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../data/services/mahomi_service.dart';
import '../../../../data/services/source_router.dart';
import '../../../../data/services/stack_content_cache.dart';
import 'content_sheet_shell.dart';
import 'content_source_dialogs.dart';

/// Focused popup sheet for selecting source provider (strictly honored!),
/// language, scanlator group, stick-to-scanlator, and manual source search.
class ContentSourceSheet extends StatefulWidget {
  const ContentSourceSheet({super.key, required this.menu});

  final ContentMenuContext menu;

  static Future<void> show(BuildContext context, ContentMenuContext menu) {
    return showContentFrostedSheet<void>(
      context,
      (_) => ContentSourceSheet(menu: menu),
    );
  }

  @override
  State<ContentSourceSheet> createState() => _ContentSourceSheetState();
}

class _ContentSourceSheetState extends State<ContentSourceSheet> {
  String? _selectedSourceId;
  bool _sourcePinned = false;
  String? _selectedLanguage;
  String? _selectedScanlator;
  bool _stickToScanlator = false;
  String? _matchedTitle;
  String? _matchedSourceId;

  final _searchCtrl = TextEditingController();
  bool _searching = false;
  bool _hasSearched = false;
  int _searchRequestId = 0;
  String? _searchError;
  String? _searchChallengeSourceId;
  List<MahomiSearchCandidate> _candidates = const [];
  bool _applying = false;
  String? _notice;
  bool _noticeIsError = false;
  CachedStackChapters? _cached;

  ContentMenuContext get _menu => widget.menu;

  @override
  void initState() {
    super.initState();
    final state = _menu.library.stateFor(_menu.media.id);
    _sourcePinned = state?.sourcePinned ?? false;
    _selectedSourceId = _sourcePinned
        ? SourceRouter.rawSourceIdFromExtension(state?.sourceExtensionId)
        : null;
    _selectedLanguage = state?.preferredLanguage;
    _selectedScanlator = state?.preferredScanlator ?? _menu.activeScanlator;
    _stickToScanlator = state?.stickToScanlator ?? false;
    _matchedSourceId = state?.matchedSourceId ?? _menu.matchedSourceId;
    _matchedTitle = state?.matchedTitle ?? _menu.matchedTitle;
    _searchCtrl.text = _menu.media.title;

    StackContentCache.shared.addListener(_onCacheUpdated);
    unawaited(
      StackContentCache.shared.get(_menu.media.id).then((cached) {
        if (!mounted || cached == null) return;
        setState(() => _cached = cached);
      }),
    );
  }

  void _onCacheUpdated() {
    if (!mounted) return;
    final latest = StackContentCache.shared.peek(_menu.media.id);
    if (latest != null && !identical(latest, _cached)) {
      setState(() => _cached = latest);
    }
  }

  @override
  void dispose() {
    StackContentCache.shared.removeListener(_onCacheUpdated);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _snack(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _notice = message;
      _noticeIsError = isError;
    });
  }

  bool _cacheMatchesSelection(CachedStackChapters? cache) {
    if (cache == null) return false;
    final state = _menu.library.stateFor(_menu.media.id);
    final wantedSource =
        _selectedSourceId ??
        SourceRouter.rawSourceIdFromExtension(state?.sourceExtensionId);
    final cachedSource = SourceRouter.rawSourceIdFromExtension(cache.sourceId);
    if (wantedSource != null && wantedSource != cachedSource) return false;
    final wantedMatch = _matchedSourceId ?? state?.matchedSourceId;
    if (wantedMatch != null &&
        wantedMatch.isNotEmpty &&
        cache.matchedId != wantedMatch) {
      return false;
    }
    return true;
  }

  CachedStackChapters? get _matchingCache =>
      _cacheMatchesSelection(_cached) ? _cached : null;

  List<String> get _langs {
    final matching = _matchingCache;
    return <String>{
      if (matching != null && matching.availableLanguages.isNotEmpty)
        ...matching.availableLanguages
      else if (_menu.availableLanguages.isNotEmpty && _matchingCache == null)
        ..._menu.availableLanguages,
      if (_selectedLanguage != null && _selectedLanguage!.isNotEmpty)
        _selectedLanguage!,
      ...MahomiService.knownLanguages.keys.where((k) => k != 'system'),
    }.toList();
  }

  Map<String, int> get _scanlatorCounts {
    final matching = _matchingCache;
    if (matching != null && matching.scanlatorChapterCounts.isNotEmpty) {
      return matching.scanlatorChapterCounts;
    }
    return _menu.scanlatorChapterCounts;
  }

  List<String> get _scanlators {
    final matching = _matchingCache;
    final counts = _scanlatorCounts;
    return <String>{
      if (matching != null) ...matching.scanlators else ..._menu.scanlators,
      ...counts.keys,
      if (_selectedScanlator != null && _selectedScanlator!.isNotEmpty)
        _selectedScanlator!,
    }.toList()..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
  }

  String? get _primaryScanlator =>
      _matchingCache?.primaryScanlator ?? _menu.primaryScanlator;

  Future<void> _search() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    final reqId = ++_searchRequestId;
    final chosenSource = _selectedSourceId;
    final matching = _matchingCache;
    setState(() {
      _searching = true;
      _hasSearched = true;
      _searchError = null;
      _searchChallengeSourceId = null;
      _candidates = const [];
    });
    try {
      final results = await SourceRouter.searchCandidatesForMedia(
        _menu.media,
        customQuery: q,
        forcedSourceId: chosenSource,
        strictSource: chosenSource != null,
        searchAllSources: chosenSource == null,
        expectedChapterCount: _menu.resolveTotalChapters(matching),
        prefs: _menu.prefs,
      );
      if (!mounted || reqId != _searchRequestId) return;
      setState(() {
        _candidates = results;
        _searching = false;
      });
    } on MahomiChallengeException catch (e) {
      if (!mounted || reqId != _searchRequestId) return;
      setState(() {
        _searchError = e.message;
        _searchChallengeSourceId = e.sourceId;
        _searching = false;
      });
    } catch (e) {
      if (!mounted || reqId != _searchRequestId) return;
      setState(() {
        _searchError = SourceRouter.errorMessage(e);
        _searchChallengeSourceId = null;
        _searching = false;
      });
    }
  }

  Future<void> _apply({
    MahomiSearchCandidate? manualMatch,
    bool clearManualMatch = false,
  }) async {
    if (_applying) return;
    setState(() => _applying = true);
    try {
      final record = await _menu.library.ensureState(_menu.media);
      final prevSourceId = SourceRouter.rawSourceIdFromExtension(
        record.sourceExtensionId,
      );
      final effectiveSourceId = manualMatch?.sourceId ?? _selectedSourceId;
      final effectivePinned = manualMatch != null
          ? (effectiveSourceId != null)
          : (_sourcePinned && effectiveSourceId != null);
      final sourceChanged =
          effectiveSourceId != prevSourceId && manualMatch == null;
      final shouldClearMatch = clearManualMatch || sourceChanged;
      final updated = record.copyWith(
        sourceExtensionId: effectiveSourceId != null
            ? SourceRouter.extensionIdFromSourceId(effectiveSourceId)
            : null,
        clearSourceExtensionId: effectiveSourceId == null,
        sourcePinned: effectivePinned,
        preferredLanguage: _selectedLanguage,
        clearPreferredLanguage: _selectedLanguage == null,
        preferredScanlator: _selectedScanlator,
        clearPreferredScanlator: _selectedScanlator == null,
        stickToScanlator: _stickToScanlator,
        matchedSourceId: shouldClearMatch
            ? null
            : (manualMatch?.id ?? record.matchedSourceId),
        matchedTitle: shouldClearMatch
            ? null
            : (manualMatch?.title ?? record.matchedTitle),
        matchedUrl: shouldClearMatch
            ? null
            : (manualMatch?.url ?? record.matchedUrl),
        matchedSlug: shouldClearMatch
            ? null
            : (manualMatch?.slug ?? record.matchedSlug),
        clearMatchedSource: shouldClearMatch,
      );
      if (_menu.onSourceChanged != null) {
        await _menu.onSourceChanged!(
          sourceId: effectiveSourceId,
          clearSource: effectiveSourceId == null,
          language: _selectedLanguage,
          clearLanguage: _selectedLanguage == null,
          scanlator: _selectedScanlator,
          clearScanlator: _selectedScanlator == null,
          stickToScanlator: _stickToScanlator,
          manualMatch: manualMatch,
          clearManualMatch: shouldClearMatch,
        );
      }
      await _menu.library.upsertControlState(updated);
      if (mounted) {
        setState(() {
          _selectedSourceId = effectiveSourceId;
          _sourcePinned = effectivePinned;
          if (shouldClearMatch) {
            _matchedSourceId = null;
            _matchedTitle = null;
          } else if (manualMatch != null) {
            _matchedSourceId = manualMatch.id;
            _matchedTitle = manualMatch.title;
          }
        });
      }
      final refreshed = await StackContentCache.shared.get(_menu.media.id);
      if (mounted && refreshed != null) {
        setState(() {
          _cached = refreshed;
          _matchedSourceId = refreshed.matchedId ?? _matchedSourceId;
          _matchedTitle = refreshed.matchedTitle ?? _matchedTitle;
        });
      }
      _snack(
        manualMatch != null
            ? 'Matched "${manualMatch.title}"'
            : 'Source settings saved',
      );
    } on MahomiChallengeException catch (e) {
      if (!mounted) return;
      final ok = await showMahomiChallengeDialog(context, e);
      if (ok == null) return;
      if (ok && mounted) {
        setState(() => _applying = false);
        await _apply(
          manualMatch: manualMatch,
          clearManualMatch: clearManualMatch,
        );
        return;
      }
      _snack('Verification was not completed', isError: true);
    } on MahomiLanguageUnavailableException catch (e) {
      if (!mounted || e.availableLanguages.isEmpty) {
        _snack(mahomiErrorMessage(e), isError: true);
        return;
      }
      final picked = await showMahomiLanguagePickerSheet(
        context,
        availableLanguages: e.availableLanguages,
        title:
            'No "${e.requestedLanguage.toUpperCase()}" chapters. Choose language:',
        selectedLanguage: _selectedLanguage,
      );
      if (picked != null && mounted) {
        setState(() {
          _selectedLanguage = picked;
          _applying = false;
        });
        await _apply(
          manualMatch: manualMatch,
          clearManualMatch: clearManualMatch,
        );
        return;
      }
    } catch (e) {
      _snack(mahomiErrorMessage(e), isError: true);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final sources =
        SourceRouter.sourcesSupporting('chapters', prefs: _menu.prefs);
    final langs = _langs;
    final counts = _scanlatorCounts;
    final scanlators = _scanlators;
    final primaryScanlator = _primaryScanlator;
    final state = _menu.library.stateFor(_menu.media.id);
    final autoBoundId = !_sourcePinned
        ? SourceRouter.rawSourceIdFromExtension(state?.sourceExtensionId)
        : null;
    final autoLabel = autoBoundId != null
        ? 'Auto (${SourceRouter.sourceDisplayName(autoBoundId)})'
        : 'Auto (Best available)';

    return ContentSheetShell(
      title: 'Source',
      subtitle: _menu.media.title,
      notice: _notice,
      noticeIsError: _noticeIsError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Source Provider',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: colors.mutedInk,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String?>(
            key: ValueKey('src_$_selectedSourceId'),
            isExpanded: true,
            dropdownColor: Theme.of(context).popupMenuTheme.color,
            initialValue:
                (_selectedSourceId == null ||
                    sources.any((s) => s.id == _selectedSourceId))
                ? _selectedSourceId
                : null,
            decoration: const InputDecoration(isDense: true),
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child: Text(autoLabel, overflow: TextOverflow.ellipsis),
              ),
              for (final s in sources)
                DropdownMenuItem<String?>(
                  value: s.id,
                  child: Text(s.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() {
              if (v != _selectedSourceId) {
                _matchedTitle = null;
                _matchedSourceId = null;
              }
              _searchRequestId++;
              _searching = false;
              _selectedSourceId = v;
              _sourcePinned = v != null;
              _candidates = const [];
              _hasSearched = false;
              _searchError = null;
              _searchChallengeSourceId = null;
            }),
          ),
          const SizedBox(height: 14),
          Text(
            'Language',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: colors.mutedInk,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String?>(
            key: ValueKey('lang_${_selectedLanguage}_${langs.length}'),
            isExpanded: true,
            dropdownColor: Theme.of(context).popupMenuTheme.color,
            initialValue:
                (_selectedLanguage == null || langs.contains(_selectedLanguage))
                ? _selectedLanguage
                : null,
            decoration: const InputDecoration(isDense: true),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('App Default', overflow: TextOverflow.ellipsis),
              ),
              for (final code in langs)
                DropdownMenuItem<String?>(
                  value: code,
                  child: Text(
                    MahomiService.knownLanguages[code] ?? code.toUpperCase(),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _selectedLanguage = v),
          ),
          const SizedBox(height: 14),
          Text(
            'Scanlator Group',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: colors.mutedInk,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String?>(
            key: ValueKey(
              'scan_${_selectedScanlator}_${scanlators.length}_${primaryScanlator ?? ''}',
            ),
            isExpanded: true,
            dropdownColor: Theme.of(context).popupMenuTheme.color,
            initialValue:
                (_selectedScanlator == null ||
                    scanlators.contains(_selectedScanlator))
                ? _selectedScanlator
                : null,
            decoration: const InputDecoration(isDense: true),
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child: Text(
                  primaryScanlator != null
                      ? 'Auto ($primaryScanlator)'
                      : 'Auto (Most chapters)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final s in scanlators)
                DropdownMenuItem<String?>(
                  value: s,
                  child: Text(
                    counts.containsKey(s) ? '$s (${counts[s]} ch)' : s,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _selectedScanlator = v),
          ),
          const SizedBox(height: 4),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Stick to this scanlator',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            value: _stickToScanlator,
            onChanged: (v) => setState(() => _stickToScanlator = v),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _applying ? null : () => _apply(),
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                shape: const StadiumBorder(),
              ),
              icon: _applying
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.mutedInk,
                      ),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: const Text('Apply'),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Manual Search',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              if (_matchedSourceId != null)
                TextButton(
                  onPressed: _applying
                      ? null
                      : () => _apply(clearManualMatch: true),
                  child: const Text('Reset Match'),
                ),
            ],
          ),
          if (_matchedTitle != null && _matchedTitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Matched: $_matchedTitle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: colors.secondaryInk,
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: _selectedSourceId != null
                        ? 'Search ${SourceRouter.sourceDisplayName(_selectedSourceId!)}...'
                        : 'Search all sources...',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  disabledBackgroundColor: colors.surfaceControl,
                  disabledForegroundColor: colors.mutedInk,
                ),
                onPressed: _searching ? null : _search,
                icon: _searching
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.mutedInk,
                        ),
                      )
                    : Icon(Icons.search_rounded, color: colors.onPrimary),
              ),
            ],
          ),
          if (_searchError != null) ...[
            const SizedBox(height: 8),
            Text(
              _searchError!,
              style: TextStyle(fontSize: 12, color: colors.primaryInk),
            ),
            if (_searchChallengeSourceId != null) ...[
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () async {
                  final ok = await MahomiService.shared.solveChallengeForSource(
                    _searchChallengeSourceId!,
                  );
                  if (ok && mounted) await _search();
                },
                icon: const Icon(Icons.verified_user_outlined, size: 16),
                label: const Text('Open WebView & Retry'),
              ),
            ],
          ],
          if (!_searching &&
              _searchError == null &&
              _hasSearched &&
              _candidates.isEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _selectedSourceId != null
                  ? 'No results on ${SourceRouter.sourceDisplayName(_selectedSourceId!)}.'
                  : 'No matching titles found.',
              style: TextStyle(fontSize: 12, color: colors.mutedInk),
            ),
          ],
          if (_candidates.isNotEmpty) ...[
            const SizedBox(height: 10),
            Material(
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < _candidates.length; i++) ...[
                    Builder(
                      builder: (_) {
                        final c = _candidates[i];
                        final isMatched =
                            c.id == _matchedSourceId &&
                            (c.sourceId == null ||
                                _selectedSourceId == null ||
                                c.sourceId == _selectedSourceId);
                        return ListTile(
                          dense: true,
                          title: Text(
                            c.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            [
                              if (c.sourceId != null && c.sourceId!.isNotEmpty)
                                SourceRouter.sourceDisplayName(
                                  c.sourceId!,
                                ),
                              'Match ${c.score}%',
                              if (c.year != null) '${c.year}',
                              if (c.latestChapter != null)
                                'Ch. ${c.latestChapter}',
                            ].join(' • '),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: isMatched
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: colors.secondaryInk,
                                )
                              : const Icon(Icons.chevron_right_rounded),
                          onTap: _applying ? null : () => _apply(manualMatch: c),
                        );
                      },
                    ),
                    if (i < _candidates.length - 1)
                      Divider(
                        height: 1,
                        color: colors.tertiary.withValues(alpha: 0.14),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
