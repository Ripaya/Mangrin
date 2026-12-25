import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/models/source_models.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/chapter_download_service.dart';
import '../../data/services/history_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/stack_content_cache.dart';
import '../reader/chapters_screen.dart';
import '../reader/reader_screen.dart';
import '../reader/services/reading_session_launcher.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/brand_primitives.dart';
import '../shell/widgets/mangrin_image.dart';
import 'widgets/content_menu_sheet.dart';
import 'widgets/trailer_banner_player.dart';

/// Redesigned Content View with morphing marquee header, dominant-color
/// fallback poster, mesh-blurred poster-to-cover transition, staff dropdown,
/// and snapped-in-two `[ + | Read ]` floating/inline capsule.
class ContentDetailScreen extends StatefulWidget {
  const ContentDetailScreen({
    super.key,
    required this.media,
    required this.library,
  });

  final MediaItem media;
  final LibraryRepository library;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ContentDetailScreen(media: media, library: library),
      ),
    );
  }

  @override
  State<ContentDetailScreen> createState() => _ContentDetailScreenState();
}

class _ContentDetailScreenState extends State<ContentDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _titleKey = GlobalKey();
  final GlobalKey _inlinePillKey = GlobalKey();

  double _headerProgress = 0.0;
  bool _showFloatingPill = true;
  bool _staffExpanded = false;
  bool _descExpanded = false;

  final ValueNotifier<double> _pullUpProgress = ValueNotifier<double>(0.0);
  bool _fetchingChapters = false;
  bool _navigatingToChapters = false;
  bool _chaptersError = false;
  CachedStackChapters? _cachedChapters;

  bool _cachedMatchesBinding(
    CachedStackChapters cached,
    TrackedEntry? state,
  ) {
    final stateSource = MahomiService.sourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final cachedSource = MahomiService.sourceIdFromExtension(cached.sourceId);
    if (stateSource != null && stateSource != cachedSource) return false;
    final stateMatch = state?.matchedSourceId;
    if (stateMatch != null &&
        stateMatch.isNotEmpty &&
        cached.matchedId != stateMatch) {
      return false;
    }
    return true;
  }

  Future<void> _openCachedChapters(
    CachedStackChapters cached, {
    bool refreshOnOpen = false,
  }) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final media = widget.library.stateFor(widget.media.id)?.media ?? widget.media;
    await ChaptersScreen.open(
      context,
      media: media,
      library: widget.library,
      chapters: cached.chapters,
      source: Source(
        id: cached.sourceId ?? MahomiService.shared.createMahomiSource().id,
        name: cached.sourceName ?? 'Mahomi',
        baseUrl: cached.sourceBaseUrl ?? '',
        lang: cached.language,
        itemType: ItemType.manga,
      ),
      prefs: prefs,
      anilistAuth: scope?.anilistAuth,
      activeLanguage: cached.language,
      availableLanguages: cached.availableLanguages,
      scanlators: cached.scanlators,
      scanlatorChapterCounts: cached.scanlatorChapterCounts,
      primaryScanlator: cached.primaryScanlator,
      primaryScanlatorMaxChapter: cached.primaryScanlatorMaxChapter,
      continuationScanlators: cached.continuationScanlators,
      matchedId: cached.matchedId,
      matchedTitle: cached.matchedTitle,
      confirmedChapterCount: cached.confirmedChapterCount,
      chapterCountFromSource: cached.chapterCountFromSource,
      refreshOnOpen: refreshOnOpen,
    );
  }

  Future<bool> _tryOpenOfflineDownloads({
    required bool openReaderDirectly,
  }) async {
    final offline = await ChapterDownloadService.shared.listDownloadedEpisodes(
      widget.media.id,
      title: widget.media.title,
    );
    if (offline.isEmpty || !mounted) return false;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    const offlineSource = Source(
      id: 'offline',
      name: 'Offline Downloads',
      baseUrl: '',
      itemType: ItemType.manga,
    );
    _pullUpProgress.value = 0.0;
    _navigatingToChapters = true;
    setState(() {
      _fetchingChapters = false;
      _chaptersError = false;
    });
    showMangrinSnackBar(
      context,
      'Opened ${offline.length} downloaded chapter${offline.length == 1 ? '' : 's'} offline',
    );
    try {
      if (openReaderDirectly) {
        final currentState = widget.library.stateFor(widget.media.id);
        final ctrl = ReadingSessionLauncher.buildController(
          media: widget.media,
          source: offlineSource,
          orderedChapters: offline,
          initialChapterIndex: nextUnreadChapterIndex(
            offline,
            currentState?.chaptersRead ?? 0,
            chapterReadWatermark: currentState?.chapterReadWatermark,
            readKeys: currentState?.readChapterKeys ?? const {},
            unreadKeys: currentState?.unreadChapterKeys ?? const {},
            title: widget.media.title,
          ),
          library: widget.library,
          prefs: prefs,
          anilistAuth: scope?.anilistAuth,
          pageLoader: (_) async => const [],
        );
        await ReaderScreen.open(
          context,
          title: widget.media.title,
          controller: ctrl,
        );
      } else {
        await ChaptersScreen.open(
          context,
          media: widget.media,
          library: widget.library,
          chapters: offline,
          source: offlineSource,
          prefs: prefs,
          anilistAuth: scope?.anilistAuth,
          refreshOnOpen: false,
        );
      }
    } finally {
      if (mounted) _navigatingToChapters = false;
    }
    return true;
  }

  Future<void> _triggerLoadChapters({
    bool openReaderDirectly = false,
    String? overrideSourceId,
    String? overrideLanguage,
    String? overrideScanlator,
    bool? overrideStickToScanlator,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    bool clearManualMatch = false,
  }) async {
    if (_fetchingChapters || _navigatingToChapters) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final mahomiEnabled = prefs?.mahomiEnabled ?? true;
    if (!mahomiEnabled) {
      final openedOffline = await _tryOpenOfflineDownloads(
        openReaderDirectly: openReaderDirectly,
      );
      if (!openedOffline && mounted) {
        showMangrinSnackBar(context, 'Mahomi is turned off');
      }
      return;
    }
    final hasExplicitRequest =
        overrideSourceId != null ||
        overrideLanguage != null ||
        overrideScanlator != null ||
        overrideStickToScanlator != null ||
        forcedMatchedId != null ||
        forcedMatchedUrl != null ||
        forcedMatchedSlug != null ||
        forcedMatchedTitle != null ||
        clearManualMatch;
    if (!openReaderDirectly && !hasExplicitRequest) {
      final state = widget.library.stateFor(widget.media.id);
      final cached =
          StackContentCache.shared.peek(widget.media.id) ?? _cachedChapters;
      if (cached != null &&
          cached.chapters.isNotEmpty &&
          _cachedMatchesBinding(cached, state)) {
        _cachedChapters = cached;
        _navigatingToChapters = true;
        try {
          await _openCachedChapters(cached, refreshOnOpen: true);
        } finally {
          if (mounted) _navigatingToChapters = false;
        }
        final updated = StackContentCache.shared.peek(widget.media.id);
        if (updated != null && mounted) {
          setState(() => _cachedChapters = updated);
        }
        return;
      }
    }
    setState(() {
      _fetchingChapters = true;
      _chaptersError = false;
    });
    try {
      final state = widget.library.stateFor(widget.media.id);
      final prevSourceId = MahomiService.sourceIdFromExtension(
        state?.sourceExtensionId,
      );
      final rawSourceId = overrideSourceId ?? prevSourceId;
      final hasForcedMatch =
          forcedMatchedId != null && forcedMatchedId.trim().isNotEmpty;
      final rawSourceChanged =
          overrideSourceId != null && overrideSourceId != prevSourceId;
      final dropMatch =
          clearManualMatch || (rawSourceChanged && !hasForcedMatch);
      final requestPreferenceLanguage =
          overrideLanguage ?? state?.preferredLanguage;
      final requestPreferenceScanlator =
          overrideScanlator ?? state?.preferredScanlator;
      final effectiveStick =
          overrideStickToScanlator ?? state?.stickToScanlator ?? false;
      final effectiveMatchedId = dropMatch
          ? null
          : (forcedMatchedId ?? state?.matchedSourceId);
      final effectiveMatchedUrl =
          dropMatch ? null : (forcedMatchedUrl ?? state?.matchedUrl);
      final effectiveMatchedSlug =
          dropMatch ? null : (forcedMatchedSlug ?? state?.matchedSlug);
      final effectiveMatchedTitle = dropMatch
          ? null
          : (forcedMatchedTitle ?? state?.matchedTitle);

      final result = await MahomiService.shared.loadChaptersForMedia(
        widget.media,
        forcedSourceId: rawSourceId,
        overrideLanguage: requestPreferenceLanguage,
        preferredScanlator: requestPreferenceScanlator,
        stickToScanlator: effectiveStick,
        forcedMatchedId: effectiveMatchedId,
        forcedMatchedUrl: effectiveMatchedUrl,
        forcedMatchedSlug: effectiveMatchedSlug,
        forcedMatchedTitle: effectiveMatchedTitle,
        prefs: prefs,
      );
      final matchedSource = result.source;
      final chapters = result.chapters;
      if (chapters.isEmpty) {
        throw StateError('No chapters returned by Mahomi');
      }

      // Persist confirmed chapter count (from AniList, or from source when
      // AniList had none), source binding, match info, and cached chapters.
      final confirmedMedia = (result.confirmedChapterCount != null &&
              result.confirmedChapterCount! > 0 &&
              result.confirmedChapterCount != widget.media.totalChapters)
          ? widget.media.copyWith(totalChapters: result.confirmedChapterCount)
          : widget.media;

      final cached = CachedStackChapters(
        chapters: chapters,
        language: result.language,
        availableLanguages: result.availableLanguages,
        scanlators: result.scanlators,
        cachedAt: DateTime.now(),
        matchedId: result.matchedId,
        matchedTitle: result.matchedTitle,
        matchedUrl: result.matchedUrl,
        matchedSlug: result.matchedSlug,
        sourceId: matchedSource.id,
        sourceName: matchedSource.name,
        sourceBaseUrl: matchedSource.baseUrl,
        primaryScanlator: result.primaryScanlator,
        primaryScanlatorMaxChapter: result.primaryScanlatorMaxChapter,
        continuationScanlators: result.continuationScanlators,
        scanlatorChapterCounts: result.scanlatorChapterCounts,
        confirmedChapterCount: result.confirmedChapterCount,
        chapterCountFromSource: result.chapterCountFromSource,
      );
      _cachedChapters = cached;
      unawaited(StackContentCache.shared.put(widget.media.id, cached));

      await widget.library.saveChapterBinding(
        media: widget.media,
        sourceExtensionId: matchedSource.id ?? 'mahomi',
        preferredLanguage: requestPreferenceLanguage,
        preferredScanlator: requestPreferenceScanlator,
        stickToScanlator: effectiveStick,
        matchedSourceId: result.matchedId,
        matchedTitle: result.matchedTitle,
        matchedUrl: result.matchedUrl,
        matchedSlug: result.matchedSlug,
        confirmedChapterCount: result.confirmedChapterCount,
        latestChapterNumber: result.sourceChapterCount?.toDouble(),
      );

      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = true;
      setState(() {
        _fetchingChapters = false;
      });
      if (openReaderDirectly) {
        final currentState =
            widget.library.stateFor(widget.media.id) ?? state;
        // Canonical ascending order so Prev/Next arrows always match direction.
        final ordered = sortChaptersAscending(
          chapters,
          title: confirmedMedia.title,
        );
        final ctrl = ReadingSessionLauncher.buildController(
          media: confirmedMedia,
          source: matchedSource,
          orderedChapters: ordered,
          initialChapterIndex: nextUnreadChapterIndex(
            ordered,
            currentState?.chaptersRead ?? 0,
            chapterReadWatermark: currentState?.chapterReadWatermark,
            readKeys: currentState?.readChapterKeys ?? const {},
            unreadKeys: currentState?.unreadChapterKeys ?? const {},
            title: confirmedMedia.title,
          ),
          library: widget.library,
          prefs: prefs,
          anilistAuth: scope?.anilistAuth,
          pageLoader: (episode) => MahomiService.shared.getChapterPages(
            episode,
            prefs: prefs,
            sourceId: MahomiService.sourceIdFromExtension(matchedSource.id),
          ),
          primaryScanlator: result.primaryScanlator,
          primaryScanlatorMaxChapter: result.primaryScanlatorMaxChapter,
          continuationScanlators: result.continuationScanlators,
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
            if (st != null) {
              await widget.library.upsertControlState(
                st.copyWith(stickToScanlator: false),
              );
            }
            if (mounted) {
              _navigatingToChapters = false;
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
              await _triggerLoadChapters(
                openReaderDirectly: true,
                overrideStickToScanlator: false,
              );
            }
          },
        );
        try {
          await ReaderScreen.open(
            context,
            title: confirmedMedia.title,
            controller: ctrl,
          );
        } finally {
          if (mounted) _navigatingToChapters = false;
        }
      } else {
        try {
          await ChaptersScreen.open(
            context,
            media: confirmedMedia,
            library: widget.library,
            chapters: chapters,
            source: matchedSource,
            prefs: prefs,
            anilistAuth: scope?.anilistAuth,
            activeLanguage: result.language,
            availableLanguages: result.availableLanguages,
            scanlators: result.scanlators,
            scanlatorChapterCounts: result.scanlatorChapterCounts,
            primaryScanlator: result.primaryScanlator,
            primaryScanlatorMaxChapter: result.primaryScanlatorMaxChapter,
            continuationScanlators: result.continuationScanlators,
            matchedId: result.matchedId,
            matchedTitle: result.matchedTitle,
            confirmedChapterCount: result.confirmedChapterCount,
            chapterCountFromSource: result.chapterCountFromSource,
          );
        } finally {
          if (mounted) _navigatingToChapters = false;
        }
      }
    } on MahomiChallengeException catch (e) {
      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = false;
      setState(() {
        _fetchingChapters = false;
        _chaptersError = true;
      });
      final openWv = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cloudflare / Bot Check'),
          content: Text(e.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Open WebView'),
            ),
          ],
        ),
      );
      if (openWv == true) {
        final ok = await MahomiService.shared.solveChallengeForSource(e.sourceId);
        if (ok && mounted) {
          await _triggerLoadChapters(
            openReaderDirectly: openReaderDirectly,
            overrideSourceId: overrideSourceId,
            overrideLanguage: overrideLanguage,
            overrideScanlator: overrideScanlator,
            overrideStickToScanlator: overrideStickToScanlator,
            forcedMatchedId: forcedMatchedId,
            forcedMatchedUrl: forcedMatchedUrl,
            forcedMatchedSlug: forcedMatchedSlug,
            forcedMatchedTitle: forcedMatchedTitle,
            clearManualMatch: clearManualMatch,
          );
        } else if (mounted) {
          showMangrinSnackBar(
            context,
            'Verification was not completed',
            isError: true,
          );
        }
      }
    } on MahomiLanguageUnavailableException catch (e) {
      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = false;
      setState(() {
        _fetchingChapters = false;
        _chaptersError = false;
      });
      if (e.availableLanguages.isEmpty) {
        showMangrinSnackBar(context, mahomiErrorMessage(e), isError: true);
        return;
      }
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  'No "${e.requestedLanguage.toUpperCase()}" chapters. Choose language:',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              for (final code in e.availableLanguages)
                ListTile(
                  title: Text(
                    MahomiService.knownLanguages[code] ?? code.toUpperCase(),
                  ),
                  onTap: () => Navigator.of(ctx).pop(code),
                ),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      await _triggerLoadChapters(
        openReaderDirectly: openReaderDirectly,
        overrideSourceId: overrideSourceId,
        overrideLanguage: picked,
        overrideScanlator: overrideScanlator,
        overrideStickToScanlator: overrideStickToScanlator,
        forcedMatchedId: e.matchedId,
        forcedMatchedUrl: e.matchedUrl ?? forcedMatchedUrl,
        forcedMatchedSlug: e.matchedSlug ?? forcedMatchedSlug,
        forcedMatchedTitle: e.matchedTitle ?? forcedMatchedTitle,
        clearManualMatch: clearManualMatch,
      );
    } catch (e) {
      if (!mounted) return;
      final cached = _cachedChapters ??
          await StackContentCache.shared.get(widget.media.id);
      if (!mounted) return;
      if (cached != null && cached.chapters.isNotEmpty && !openReaderDirectly) {
        _cachedChapters = cached;
        _pullUpProgress.value = 0.0;
        _navigatingToChapters = true;
        setState(() {
          _fetchingChapters = false;
          _chaptersError = false;
        });
        try {
          await _openCachedChapters(cached);
        } finally {
          if (mounted) _navigatingToChapters = false;
        }
        return;
      }
      if (await _tryOpenOfflineDownloads(
        openReaderDirectly: openReaderDirectly,
      )) {
        return;
      }
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = false;
      setState(() {
        _fetchingChapters = false;
        _chaptersError = true;
      });
      final msg = mahomiErrorMessage(e);
      if (mounted) {
        showMangrinSnackBar(
          context,
          msg,
          isError: true,
          actionLabel: 'Pick Match',
          onAction: () =>
              _openManualMatchPicker(openReaderDirectly: openReaderDirectly),
        );
      }
    } finally {
      _navigatingToChapters = false;
    }
  }

  Future<void> _openManualMatchPicker({bool openReaderDirectly = false}) async {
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
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: queryCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Search title manually...',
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
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  )
                else if (err != null)
                  Text(err!)
                else if (candidates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No matching titles found.'),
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
      forcedMatchedId: chosen.id,
      forcedMatchedUrl: chosen.url,
      forcedMatchedSlug: chosen.slug,
      forcedMatchedTitle: chosen.title,
    );
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateScrollDerived();
      final incognito =
          MangrinShellScope.maybeOf(context)?.prefs?.incognitoMode ?? false;
      unawaited(
        HistoryService.shared.recordVisited(widget.media, incognito: incognito),
      );
    });
    unawaited(
      StackContentCache.shared.get(widget.media.id).then((cached) {
        if (mounted && cached != null) {
          setState(() => _cachedChapters = cached);
        }
      }),
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _pullUpProgress.dispose();
    super.dispose();
  }

  void _onScroll() => _updateScrollDerived();

  void _updateScrollDerived() {
    if (!mounted) return;
    final topPad = MediaQuery.paddingOf(context).top;
    final headerHeight = topPad + 64;

    // 1. Header appears smoothly as title approaches/passes header bottom.
    double nextHeader = 0.0;
    final titleCtx = _titleKey.currentContext;
    if (titleCtx != null) {
      final box = titleCtx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final topY = box.localToGlobal(Offset.zero).dy;
        final bottomY = topY + box.size.height;
        // Start appearing just before title gets clipped; 1.0 when title is past header.
        final startY = headerHeight + 36;
        final endY = headerHeight - 8;
        if (bottomY <= endY) {
          nextHeader = 1.0;
        } else if (topY < startY) {
          nextHeader = ((startY - topY) / (startY - endY + box.size.height))
              .clamp(0.0, 1.0);
        }
      }
    } else if (_scrollController.hasClients) {
      nextHeader = (_scrollController.offset / 220.0).clamp(0.0, 1.0);
    }

    // 2. Floating pill collapses as soon as inline bottom pill enters viewport.
    bool nextFloating = true;
    final inlineCtx = _inlinePillKey.currentContext;
    if (inlineCtx != null) {
      final box = inlineCtx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final screenH = MediaQuery.sizeOf(context).height;
        final topY = box.localToGlobal(Offset.zero).dy;
        if (topY < screenH - 12) {
          nextFloating = false;
        }
      }
    }

    if ((nextHeader - _headerProgress).abs() > 0.02 ||
        nextFloating != _showFloatingPill) {
      setState(() {
        _headerProgress = nextHeader;
        _showFloatingPill = nextFloating;
      });
    }
  }

  Color _resolveDominantColor(MangrinColors colors) {
    final hex = widget.media.coverColorHex?.replaceAll('#', '').trim();
    if (hex != null && (hex.length == 6 || hex.length == 8)) {
      final parsed = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return Color.lerp(colors.primary, colors.tertiary, 0.55) ?? colors.tertiary;
  }

  Future<void> _launchUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _openContentMenu() {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    ContentMenuSheet.show(
      context,
      media: state?.media ?? widget.media,
      library: widget.library,
      prefs: prefs,
      anilistAuth: scope?.anilistAuth,
      chapters: _cachedChapters?.chapters ?? const [],
      activeLanguage: state?.preferredLanguage ?? _cachedChapters?.language,
      availableLanguages: _cachedChapters?.availableLanguages ?? const [],
      scanlators: _cachedChapters?.scanlators ?? const [],
      scanlatorChapterCounts:
          _cachedChapters?.scanlatorChapterCounts ?? const {},
      primaryScanlator: _cachedChapters?.primaryScanlator,
      activeScanlator: state?.preferredScanlator,
      matchedSourceId: state?.matchedSourceId ?? _cachedChapters?.matchedId,
      matchedTitle: state?.matchedTitle ?? _cachedChapters?.matchedTitle,
      confirmedChapterCount: _cachedChapters?.confirmedChapterCount,
      onSourceChanged: ({
        String? sourceId,
        String? language,
        String? scanlator,
        bool? stickToScanlator,
        MahomiSearchCandidate? manualMatch,
        bool clearManualMatch = false,
      }) async {
        // Reload chapter cache when user changes source/match, then persist the
        // resolved binding so subsequent reads and restarts keep the source.
        final result = await MahomiService.shared.loadChaptersForMedia(
          widget.media,
          forcedSourceId: sourceId,
          overrideLanguage: language,
          preferredScanlator: scanlator,
          stickToScanlator: stickToScanlator ?? false,
          forcedMatchedId: clearManualMatch ? null : manualMatch?.id,
          forcedMatchedUrl: clearManualMatch ? null : manualMatch?.url,
          forcedMatchedSlug: clearManualMatch ? null : manualMatch?.slug,
          forcedMatchedTitle: clearManualMatch ? null : manualMatch?.title,
          prefs: prefs,
          forceRefresh: true,
        );
        final cached = CachedStackChapters(
          chapters: result.chapters,
          language: result.language,
          availableLanguages: result.availableLanguages,
          scanlators: result.scanlators,
          cachedAt: DateTime.now(),
          matchedId: result.matchedId,
          matchedTitle: result.matchedTitle,
          matchedUrl: result.matchedUrl,
          matchedSlug: result.matchedSlug,
          sourceId: result.source.id,
          sourceName: result.source.name,
          sourceBaseUrl: result.source.baseUrl,
          primaryScanlator: result.primaryScanlator,
          primaryScanlatorMaxChapter: result.primaryScanlatorMaxChapter,
          continuationScanlators: result.continuationScanlators,
          scanlatorChapterCounts: result.scanlatorChapterCounts,
          confirmedChapterCount: result.confirmedChapterCount,
          chapterCountFromSource: result.chapterCountFromSource,
        );
        if (mounted) setState(() => _cachedChapters = cached);
        await StackContentCache.shared.put(widget.media.id, cached);
        await widget.library.saveChapterBinding(
          media: widget.media,
          sourceExtensionId: result.source.id ??
              (sourceId == null ? 'mahomi' : 'mahomi:$sourceId'),
          preferredLanguage: language,
          preferredScanlator: scanlator,
          stickToScanlator: stickToScanlator ?? false,
          matchedSourceId: result.matchedId,
          matchedTitle: result.matchedTitle,
          matchedUrl: result.matchedUrl,
          matchedSlug: result.matchedSlug,
          confirmedChapterCount: result.confirmedChapterCount,
          latestChapterNumber: result.sourceChapterCount?.toDouble(),
        );
      },
      ensureChaptersLoaded: () async {
        if (_cachedChapters != null && _cachedChapters!.chapters.isNotEmpty) {
          return _cachedChapters!.chapters;
        }
        final current = widget.library.stateFor(widget.media.id);
        final rawSourceId = MahomiService.sourceIdFromExtension(
          current?.sourceExtensionId,
        );
        final res = await MahomiService.shared.loadChaptersForMedia(
          widget.media,
          forcedSourceId: rawSourceId,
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
        final cached = CachedStackChapters(
          chapters: res.chapters,
          language: res.language,
          availableLanguages: res.availableLanguages,
          scanlators: res.scanlators,
          cachedAt: DateTime.now(),
          matchedId: res.matchedId,
          matchedTitle: res.matchedTitle,
          matchedUrl: res.matchedUrl,
          matchedSlug: res.matchedSlug,
          sourceId: res.source.id,
          sourceName: res.source.name,
          sourceBaseUrl: res.source.baseUrl,
          primaryScanlator: res.primaryScanlator,
          primaryScanlatorMaxChapter: res.primaryScanlatorMaxChapter,
          continuationScanlators: res.continuationScanlators,
          scanlatorChapterCounts: res.scanlatorChapterCounts,
          confirmedChapterCount: res.confirmedChapterCount,
          chapterCountFromSource: res.chapterCountFromSource,
        );
        if (mounted) setState(() => _cachedChapters = cached);
        await StackContentCache.shared.put(widget.media.id, cached);
        await widget.library.saveChapterBinding(
          media: widget.media,
          sourceExtensionId: res.source.id ?? 'mahomi',
          preferredLanguage: current?.preferredLanguage,
          preferredScanlator: current?.preferredScanlator,
          stickToScanlator: current?.stickToScanlator ?? false,
          matchedSourceId: res.matchedId,
          matchedTitle: res.matchedTitle,
          matchedUrl: res.matchedUrl,
          matchedSlug: res.matchedSlug,
          confirmedChapterCount: res.confirmedChapterCount,
          latestChapterNumber: res.sourceChapterCount?.toDouble(),
        );
        return res.chapters;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final dominant = _resolveDominantColor(colors);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final state = widget.library.stateFor(widget.media.id);
          final media = state?.media ?? widget.media;
          final tracked = state?.inStack == true ? state : null;
          final hasBanner = media.bannerUrl != null && media.bannerUrl!.isNotEmpty;
          final synopsisText = TextUtils.cleanHtmlText(media.synopsis ?? '');
          final isLongDesc = synopsisText.length > 170;

          final primaryCredit = _primaryCredit(media);
          final hasExtraStaff = media.staff.length > 1 ||
              (primaryCredit != null && primaryCredit.length > 26);

          final allLinks = <MediaExternalLink>[
            ...media.externalLinks,
            if (media.siteUrl != null &&
                media.siteUrl!.isNotEmpty &&
                !media.externalLinks.any((l) => l.url == media.siteUrl))
              MediaExternalLink(site: 'AniList', url: media.siteUrl!),
          ];

          return Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.vertical &&
                      notification.metrics.maxScrollExtent > 0) {
                    final over = notification.metrics.pixels -
                        notification.metrics.maxScrollExtent;
                    if (over > 0) {
                      final next = (over / 88.0).clamp(0.0, 1.0);
                      if ((next - _pullUpProgress.value).abs() > 0.025) {
                        _pullUpProgress.value = next;
                      }
                      if (next >= 0.96 &&
                          !_fetchingChapters &&
                          !_navigatingToChapters &&
                          !_chaptersError) {
                        _pullUpProgress.value = 0.0;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              !_fetchingChapters &&
                              !_navigatingToChapters &&
                              !_chaptersError) {
                            _triggerLoadChapters();
                          }
                        });
                      }
                    } else if (_pullUpProgress.value > 0) {
                      _pullUpProgress.value = 0.0;
                    }
                  }
                  return false;
                },
                child: CustomScrollView(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: _PosterAndCoverHero(
                      media: media,
                      customCoverPath: state?.customCoverPath,
                      hasBanner: hasBanner,
                      dominantColor: dominant,
                      topPad: topPad,
                      trailerEnabled: !widget.library.isTracked(media.id),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        // Title under cover
                        Center(
                          child: Text(
                            media.title,
                            key: _titleKey,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                              height: 1.18,
                            ),
                          ),
                        ),
                        if (media.subtitle != null &&
                            media.subtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Center(
                            child: Text(
                              media.subtitle!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.tertiary,
                              ),
                            ),
                          ),
                        ],
                        // Author / Staff with optional dropdown
                        if (primaryCredit != null) ...[
                          const SizedBox(height: 10),
                          Center(
                            child: GestureDetector(
                              onTap: hasExtraStaff
                                  ? () => setState(
                                        () => _staffExpanded = !_staffExpanded,
                                      )
                                  : null,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      primaryCredit,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: colors.tertiary,
                                      ),
                                    ),
                                  ),
                                  if (hasExtraStaff) ...[
                                    const SizedBox(width: 4),
                                    AnimatedRotation(
                                      turns: _staffExpanded ? 0.5 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 220),
                                      child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: colors.tertiary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          AnimatedCrossFade(
                            firstChild: const SizedBox.shrink(),
                            secondChild: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: media.staff
                                      .map(
                                        (s) => Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 3,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  s.name,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: colors.onBackground,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                s.role,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.tertiary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                            ),
                            crossFadeState: _staffExpanded
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            duration: const Duration(milliseconds: 240),
                          ),
                        ],
                        const SizedBox(height: 12),
                        // Format (+ side-by-side Stack Category when tracked)
                        Center(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              _BadgeChip(
                                label: media.format.label,
                                bg: colors.surfaceElevated,
                                fg: colors.onBackground,
                              ),
                              if (tracked != null)
                                _BadgeChip(
                                  label: tracked.status.label,
                                  bg: colors.secondary.withValues(alpha: 0.25),
                                  fg: colors.onBackground,
                                  icon: Icons.layers_rounded,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (tracked != null &&
                            tracked.progressFraction != null) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                end: tracked.progressFraction!,
                              ),
                              duration: MangrinSpecs.normalAnim,
                              curve: Curves.easeOutCubic,
                              builder: (_, val, _) => LinearProgressIndicator(
                                value: val,
                                minHeight: 5,
                                backgroundColor:
                                    colors.tertiary.withValues(alpha: 0.18),
                                color: colors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              '${formatChapterNumber(tracked.chaptersRead)} / ${media.totalChapters} read',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.mutedInk,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        // Rating, Status & Chapter Count side by side
                        Row(
                          children: [
                            Expanded(
                              child: _StatBox(
                                label: 'Rating',
                                value: media.averageScore != null
                                    ? '${media.averageScore!.toStringAsFixed(1)}/10'
                                    : 'N/A',
                                accent: colors.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatBox(
                                label: 'Status',
                                value: media.publishingStatus.label,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatBox(
                                label: 'Chapters',
                                value: (_cachedChapters?.confirmedChapterCount ??
                                            media.totalChapters) !=
                                        null
                                    ? '${_cachedChapters?.confirmedChapterCount ?? media.totalChapters}'
                                    : 'Ongoing',
                              ),
                            ),
                          ],
                        ),
                        // Tags & Genres (tapping redirects to Home Search with filter applied)
                        if (media.genres.isNotEmpty ||
                            media.tags.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ...media.genres.map(
                                (g) => _BadgeChip(
                                  label: g,
                                  bg: colors.surfaceElevated,
                                  fg: colors.onBackground,
                                  onTap: () {
                                    final scope =
                                        MangrinShellScope.maybeOf(context);
                                    if (scope != null) {
                                      scope.onOpenHomeFilter(genre: g);
                                      Navigator.of(context)
                                          .popUntil((r) => r.isFirst);
                                    }
                                  },
                                ),
                              ),
                              ...media.tags.take(8).map(
                                    (t) => _BadgeChip(
                                      label: '#$t',
                                      bg: colors.tertiary.withValues(
                                        alpha: 0.14,
                                      ),
                                      fg: colors.tertiary,
                                      onTap: () {
                                        final scope =
                                            MangrinShellScope.maybeOf(context);
                                        if (scope != null) {
                                          scope.onOpenHomeFilter(tag: t);
                                          Navigator.of(context)
                                              .popUntil((r) => r.isFirst);
                                        }
                                      },
                                    ),
                                  ),
                            ],
                          ),
                        ],
                        // Description with Show more
                        if (synopsisText.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: Text(
                              synopsisText,
                              maxLines: _descExpanded ? null : 4,
                              overflow: _descExpanded
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color:
                                    colors.onBackground.withValues(alpha: 0.86),
                              ),
                            ),
                          ),
                          if (isLongDesc)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: () => setState(
                                  () => _descExpanded = !_descExpanded,
                                ),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: colors.primary,
                                ),
                                child: Text(
                                  _descExpanded ? 'Show less' : 'Show more',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                        // Sources & Official Links
                        if (allLinks.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Text(
                            'Sources',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: allLinks
                                .map(
                                  (link) => ActionChip(
                                    avatar: Icon(
                                      Icons.open_in_new_rounded,
                                      size: 15,
                                      color: colors.primary,
                                    ),
                                    label: Text(
                                      link.site,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                    backgroundColor: colors.surfaceElevated,
                                    side: BorderSide.none,
                                    shape: const StadiumBorder(),
                                    onPressed: () => _launchUrl(link.url),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 26),
                        // Inline Snapped-in-Two [ + | Read ] Pill at bottom
                        KeyedSubtree(
                          key: _inlinePillKey,
                          child: _SnappedActionPill(
                            tracked: tracked,
                            loading: _fetchingChapters,
                            onAddTap: _openContentMenu,
                            onReadTap: () =>
                                _triggerLoadChapters(openReaderDirectly: true),
                          ),
                        ),
                        const SizedBox(height: 22),
                        // Pull-up circle-arrow trigger for Chapters View (becomes Retry on error)
                        Center(
                          child: GestureDetector(
                            onTap: _triggerLoadChapters,
                            child: Column(
                              children: [
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      if (_fetchingChapters)
                                        CircularProgressIndicator(
                                          strokeWidth: 2.8,
                                          color: colors.primary,
                                        )
                                      else
                                        ValueListenableBuilder<double>(
                                          valueListenable: _pullUpProgress,
                                          builder: (_, value, _) =>
                                              CircularProgressIndicator(
                                            value: _chaptersError ? 1.0 : value,
                                            strokeWidth: 2.8,
                                            backgroundColor: colors.tertiary
                                                .withValues(alpha: 0.2),
                                            color: _chaptersError
                                                ? colors.primary
                                                : colors.secondary,
                                          ),
                                        ),
                                      Icon(
                                        _chaptersError
                                            ? Icons.refresh_rounded
                                            : Icons.arrow_upward_rounded,
                                        size: 20,
                                        color: _chaptersError
                                            ? colors.primary
                                            : colors.onBackground,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _fetchingChapters
                                      ? 'Loading chapters...'
                                      : _chaptersError
                                          ? 'Retry chapters'
                                          : 'Pull up for chapters',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: _chaptersError
                                        ? colors.primary
                                        : colors.tertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                      ]),
                    ),
                  ),
                ],
              ),
              ),

              // Floating opaque back button when header is hidden
              if (_headerProgress < 0.75)
                Positioned(
                  top: topPad + 12,
                  left: 16,
                  child: AnimatedOpacity(
                    opacity: (1.0 - _headerProgress * 1.4).clamp(0.0, 1.0),
                    duration: const Duration(milliseconds: 120),
                    child: _OpaqueBackButton(
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),

              // Morphing Content View Header (appears when title scrolls out)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: _headerProgress < 0.15,
                  child: Opacity(
                    opacity: _headerProgress,
                    child: Transform.translate(
                      offset: Offset(0, -18 * (1.0 - _headerProgress)),
                      child: _ContentMorphHeader(
                        title: media.title,
                        topPad: topPad,
                        onBack: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
              ),

              // Floating Snapped-in-Two Pill (collapses when inline pill appears)
              Positioned(
                left: 20,
                right: 20,
                bottom: MediaQuery.paddingOf(context).bottom + 16,
                child: IgnorePointer(
                  ignoring: !_showFloatingPill,
                  child: AnimatedSlide(
                    offset:
                        _showFloatingPill ? Offset.zero : const Offset(0, 1.4),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _showFloatingPill ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 220),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: _SnappedActionPill(
                          tracked: tracked,
                          loading: _fetchingChapters,
                          onAddTap: _openContentMenu,
                          onReadTap: () =>
                              _triggerLoadChapters(openReaderDirectly: true),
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

  String? _primaryCredit(MediaItem media) {
    if (media.staff.isEmpty) return null;
    final preferred = media.staff.where(
      (s) =>
          s.role.toLowerCase().contains('story') ||
          s.role.toLowerCase().contains('art') ||
          s.role.toLowerCase().contains('author'),
    );
    final chosen = preferred.isNotEmpty ? preferred.first : media.staff.first;
    return '${chosen.name} (${chosen.role})';
  }
}

class _PosterAndCoverHero extends StatelessWidget {
  const _PosterAndCoverHero({
    required this.media,
    required this.hasBanner,
    required this.dominantColor,
    required this.topPad,
    this.customCoverPath,
    this.trailerEnabled = false,
  });

  final MediaItem media;
  final String? customCoverPath;
  final bool hasBanner;
  final Color dominantColor;
  final double topPad;
  final bool trailerEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bannerHeight = topPad + 245;

    return SizedBox(
      height: bannerHeight + 132,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          // Poster / Banner OR Dominant Color Backdrop with natural feathered dissolve
          ClipRect(
            child: SizedBox(
              height: bannerHeight,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.52, 0.88, 1.0],
                      colors: [
                        Colors.white,
                        Colors.white,
                        Color(0x44FFFFFF),
                        Colors.transparent,
                      ],
                    ).createShader(rect),
                    blendMode: BlendMode.dstIn,
                    child: hasBanner
                        ? MangrinNetworkImage(
                            url: media.bannerUrl,
                            fit: BoxFit.cover,
                            fallbackColor: dominantColor,
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  dominantColor,
                                  Color.lerp(dominantColor, colors.background,
                                          0.45) ??
                                      dominantColor,
                                ],
                              ),
                            ),
                          ),
                  ),
                  // Official YouTube trailer behind cover art when not in Stack (after 5s)
                  Builder(
                    builder: (context) {
                      final prefs = MangrinShellScope.maybeOf(context)?.prefs;
                      if (prefs == null) {
                        return TrailerBannerOverlay(
                          media: media,
                          enabled: trailerEnabled,
                        );
                      }
                      return ListenableBuilder(
                        listenable: prefs,
                        builder: (context, _) => TrailerBannerOverlay(
                          media: media,
                          enabled: trailerEnabled && prefs.showTrailers,
                        ),
                      );
                    },
                  ),
                  // Soft natural radial/vertical ambient glow behind cover (not glassy)
                  Positioned(
                    left: -30,
                    right: -30,
                    bottom: -16,
                    height: 110,
                    child: IgnorePointer(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                dominantColor.withValues(alpha: 0.22),
                                colors.background.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Subtle top scrim for back button readability
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: topPad + 70,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.26),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Larger Centered Cover positioned downward from banner
          Positioned(
            top: bannerHeight - 96,
            child: Container(
              width: 156,
              height: 226,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.24),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(19.5),
                child: (customCoverPath != null &&
                        customCoverPath!.trim().isNotEmpty)
                    ? Image.file(
                        File(customCoverPath!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => MangrinNetworkImage(
                          url: media.coverUrl,
                          fit: BoxFit.cover,
                          fallbackColor: dominantColor.withValues(alpha: 0.35),
                        ),
                      )
                    : MangrinNetworkImage(
                        url: media.coverUrl,
                        fit: BoxFit.cover,
                        fallbackColor: dominantColor.withValues(alpha: 0.35),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OpaqueBackButton extends StatelessWidget {
  const _OpaqueBackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: colors.background,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: colors.onBackground,
          ),
        ),
      ),
    );
  }
}

class _ContentMorphHeader extends StatelessWidget {
  const _ContentMorphHeader({
    required this.title,
    required this.topPad,
    required this.onBack,
  });

  final String title;
  final double topPad;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDefaultTertiary =
        colors.tertiary.toARGB32() == MangrinColors.brandTertiary.toARGB32();
    final headerBg = isDefaultTertiary
        ? (isDark ? const Color(0xFF161614) : const Color(0xFFECEAE4))
        : colors.tertiary;
    final headerFg =
        isDefaultTertiary ? colors.onBackground : colors.onTertiary;
    const curveRadius = 24.0;
    return CustomPaint(
      painter: InvertedCapsulePainter(
        color: headerBg,
        curveRadius: curveRadius,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, topPad + 10, 20, curveRadius + 10),
        child: Row(
          children: [
            _OpaqueBackButton(onTap: onBack),
            const SizedBox(width: 12),
            Expanded(
              child: _SlidingMarqueeTitle(
                title: title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: headerFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Slides long titles across 4 times on initial display, or 3 times on tap,
/// then settles back to normal truncated start view.
class _SlidingMarqueeTitle extends StatefulWidget {
  const _SlidingMarqueeTitle({
    required this.title,
    required this.style,
  });

  final String title;
  final TextStyle style;

  @override
  State<_SlidingMarqueeTitle> createState() => _SlidingMarqueeTitleState();
}

class _SlidingMarqueeTitleState extends State<_SlidingMarqueeTitle> {
  final ScrollController _scrollController = ScrollController();
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _playCycles(4));
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _playCycles(int cycles) async {
    if (_animating || !mounted || !_scrollController.hasClients) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent <= 4) return;

    _animating = true;
    try {
      for (var i = 0; i < cycles; i++) {
        if (!mounted || !_scrollController.hasClients) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!mounted || !_scrollController.hasClients) break;
        await _scrollController.animateTo(
          maxExtent,
          duration: Duration(milliseconds: (maxExtent * 14).round().clamp(900, 3200)),
          curve: Curves.easeInOut,
        );
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!mounted || !_scrollController.hasClients) break;
        await _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _animating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _playCycles(3),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Text(
          widget.title,
          maxLines: 1,
          softWrap: false,
          style: widget.style,
        ),
      ),
    );
  }
}

/// Snapped-in-two capsule button: 1 part `+` (secondary) + 3 parts `Read` (primary).
class _SnappedActionPill extends StatelessWidget {
  const _SnappedActionPill({
    required this.tracked,
    required this.loading,
    required this.onAddTap,
    required this.onReadTap,
  });

  final TrackedEntry? tracked;
  final bool loading;
  final VoidCallback onAddTap;
  final VoidCallback onReadTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final chaptersRead = tracked?.chaptersRead ?? 0;
    final label = loading
        ? 'Loading...'
        : chaptersRead > 0
            ? 'Continue · Ch ${chaptersRead % 1 == 0 ? chaptersRead.toInt() : chaptersRead}'
            : 'Read';
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          // Left 1 part: Menu button in secondary color
          Expanded(
            flex: 1,
            child: Material(
              color: colors.secondary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(27),
                bottomLeft: Radius.circular(27),
                topRight: Radius.circular(9),
                bottomRight: Radius.circular(9),
              ),
              child: InkWell(
                onTap: onAddTap,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(27),
                  bottomLeft: Radius.circular(27),
                  topRight: Radius.circular(9),
                  bottomRight: Radius.circular(9),
                ),
                child: Tooltip(
                  message: 'Menu',
                  child: Center(
                    child: Icon(
                      Icons.menu_rounded,
                      color: colors.onSecondary,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          // Right 3 parts: solid opaque "Read" / "Continue" button in primary color
          Expanded(
            flex: 3,
            child: Material(
              color: colors.primary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(9),
                bottomLeft: Radius.circular(9),
                topRight: Radius.circular(27),
                bottomRight: Radius.circular(27),
              ),
              child: InkWell(
                onTap: loading ? null : onReadTap,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(9),
                  bottomLeft: Radius.circular(9),
                  topRight: Radius.circular(27),
                  bottomRight: Radius.circular(27),
                ),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (loading)
                        const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      else
                        const Icon(
                          Icons.menu_book_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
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
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
    required this.label,
    required this.bg,
    required this.fg,
    this.icon,
    this.onTap,
  });

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: child,
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: colors.tertiary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: accent ?? colors.onBackground,
            ),
          ),
        ],
      ),
    );
  }
}
