part of '../content_detail_screen.dart';

/// Offline-first loading, AniList date hydration, manual match picking,
/// and shared menu context construction for [_ContentDetailScreenState].
extension _ContentDetailActionsX on _ContentDetailScreenState {
  Future<void> _hydrateReadingDatesFromAniList() async {
    if (!mounted) return;
    final scope = MangrinShellScope.maybeOf(context);
    final auth = scope?.anilistAuth;
    final prefs = scope?.prefs;
    if (auth == null || !auth.isLoggedIn) return;
    if (prefs?.trackingMode == TrackingMode.specific) return;
    final current = widget.library.stateFor(widget.media.id);
    if (current == null || !current.inStack) return;
    if (current.startDate != null && current.endDate != null) return;
    if (TrackingSyncService.isInDefaultUntrackedCategory(current, prefs)) {
      return;
    }
    final mediaId = TrackingSyncService.parseAniListMediaId(widget.media.id);
    if (mediaId == null) return;
    try {
      final remote = await auth.fetchMediaListEntry(mediaId);
      if (remote == null || !mounted) return;
      final latest = widget.library.stateFor(widget.media.id);
      if (latest == null || !latest.inStack) return;
      final nextStart = latest.startDate ?? remote.startDate;
      final nextEnd = latest.endDate ?? remote.endDate;
      if (nextStart != latest.startDate || nextEnd != latest.endDate) {
        await widget.library.upsertControlState(
          latest.copyWith(startDate: nextStart, endDate: nextEnd),
        );
      }
    } catch (_) {
      // Best-effort silent hydration; offline reads remain unaffected.
    }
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
    final currentMedia =
        widget.library.stateFor(widget.media.id)?.media ?? widget.media;
    final offline = await ChapterDownloadService.shared.listDownloadedEpisodes(
      currentMedia.id,
      title: currentMedia.title,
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
    _rebuild(() {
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
      if (openReaderDirectly && !hasExplicitRequest) {
        final state = widget.library.stateFor(widget.media.id);
        final cached =
            StackContentCache.shared.peek(widget.media.id) ?? _cachedChapters;
        final cachedMatching =
            cached != null &&
                cached.chapters.isNotEmpty &&
                _cachedMatchesBinding(cached, state)
            ? cached
            : null;
        if (cachedMatching != null) {
          final ordered = sortChaptersAscending(
            cachedMatching.chapters,
            title: widget.media.title,
          );
          final nextIdx = nextUnreadChapterIndex(
            ordered,
            state?.chaptersRead ?? 0,
            chapterReadWatermark: state?.chapterReadWatermark,
            readKeys: state?.readChapterKeys ?? const {},
            unreadKeys: state?.unreadChapterKeys ?? const {},
            title: widget.media.title,
          );
          final targetEp = ordered[nextIdx];
          final targetCanonical = canonicalChapterNumberKey(
            targetEp,
            title: widget.media.title,
          );
          final downloaded = await ChapterDownloadService.shared
              .isChapterDownloadedOnDisk(
                widget.media.id,
                chapterKey(targetEp),
                canonicalKey: targetCanonical,
              );
          if (downloaded && mounted) {
            final source = Source(
              id:
                  cachedMatching.sourceId ??
                  MahomiService.shared.createMahomiSource().id,
              name: cachedMatching.sourceName ?? 'Offline Downloads',
              baseUrl: cachedMatching.sourceBaseUrl ?? '',
              lang: cachedMatching.language,
              itemType: ItemType.manga,
            );
            _navigatingToChapters = true;
            var continueWithNextScanlator = false;
            final ctrl = ReadingSessionLauncher.buildController(
              media: state?.media ?? widget.media,
              source: source,
              orderedChapters: ordered,
              initialChapterIndex: nextIdx,
              library: widget.library,
              prefs: prefs,
              anilistAuth: scope?.anilistAuth,
              pageLoader: (episode) => MahomiService.shared.getChapterPages(
                episode,
                prefs: prefs,
                sourceId: MahomiService.sourceIdFromExtension(source.id),
              ),
              primaryScanlator: cachedMatching.primaryScanlator,
              primaryScanlatorMaxChapter:
                  cachedMatching.primaryScanlatorMaxChapter,
              continuationScanlators: cachedMatching.continuationScanlators,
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
                    st.copyWith(
                      stickToScanlator: false,
                      clearPreferredScanlator: true,
                    ),
                  );
                }
                if (mounted) {
                  continueWithNextScanlator = true;
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                }
              },
            );
            try {
              await ReaderScreen.open(
                context,
                title: widget.media.title,
                controller: ctrl,
              );
            } finally {
              if (mounted) {
                _navigatingToChapters = false;
                _syncCachedFromShared();
              }
            }
            if (continueWithNextScanlator && mounted) {
              await _triggerLoadChapters(
                openReaderDirectly: true,
                overrideStickToScanlator: false,
              );
            }
            return;
          }
        } else {
          // Even without a chapter-list cache, if the next unread chapter is
          // stored offline on disk, launch it immediately with zero network.
          final offline = await ChapterDownloadService.shared
              .listDownloadedEpisodes(
                widget.media.id,
                title: widget.media.title,
              );
          if (offline.isNotEmpty && mounted) {
            final nextIdx = nextUnreadChapterIndex(
              offline,
              state?.chaptersRead ?? 0,
              chapterReadWatermark: state?.chapterReadWatermark,
              readKeys: state?.readChapterKeys ?? const {},
              unreadKeys: state?.unreadChapterKeys ?? const {},
              title: widget.media.title,
            );
            final ep = offline[nextIdx];
            final epRead = isChapterMarkedRead(
              ep,
              chaptersRead: state?.chaptersRead ?? 0,
              chapterReadWatermark: state?.chapterReadWatermark,
              readKeys: state?.readChapterKeys ?? const {},
              unreadKeys: state?.unreadChapterKeys ?? const {},
              title: widget.media.title,
            );
            if (!epRead) {
              const offlineSource = Source(
                id: 'offline',
                name: 'Offline Downloads',
                baseUrl: '',
                itemType: ItemType.manga,
              );
              _navigatingToChapters = true;
              final ctrl = ReadingSessionLauncher.buildController(
                media: state?.media ?? widget.media,
                source: offlineSource,
                orderedChapters: offline,
                initialChapterIndex: nextIdx,
                library: widget.library,
                prefs: prefs,
                anilistAuth: scope?.anilistAuth,
                pageLoader: (_) async => const [],
              );
              try {
                await ReaderScreen.open(
                  context,
                  title: widget.media.title,
                  controller: ctrl,
                );
              } finally {
                if (mounted) _navigatingToChapters = false;
              }
              return;
            }
          }
        }
      }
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
          _rebuild(() => _cachedChapters = updated);
        }
        return;
      }
    }
    _rebuild(() {
      _fetchingChapters = true;
      _chaptersError = false;
    });
    try {
      final state = widget.library.stateFor(widget.media.id);
      final prevSourceId = MahomiService.sourceIdFromExtension(
        state?.sourceExtensionId,
      );
      final rawSourceId = overrideSourceId ?? prevSourceId;
      final strictSource =
          overrideSourceId != null ||
          (!clearManualMatch && prevSourceId != null);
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

      final baseMedia = state?.media ?? widget.media;
      final result = await MahomiService.shared.loadChaptersForMedia(
        baseMedia,
        forcedSourceId: rawSourceId,
        strictSource: strictSource,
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
      final shouldApplyResultCount =
          result.confirmedChapterCount != null &&
          result.confirmedChapterCount! > 0 &&
          (result.confirmedByAniList ||
              result.anilistConfirmedNoCount ||
              baseMedia.totalChapters == null ||
              baseMedia.totalChaptersFromSource);
      final confirmedMedia = shouldApplyResultCount
          ? baseMedia.copyWith(
              totalChapters: result.confirmedChapterCount,
              totalChaptersFromSource: result.chapterCountFromSource,
            )
          : baseMedia;

      final cached = await persistMahomiLoadResult(
        media: baseMedia,
        result: result,
        library: widget.library,
        sourcePinned: strictSource,
        preferredLanguage: requestPreferenceLanguage,
        preferredScanlator: requestPreferenceScanlator,
        stickToScanlator: effectiveStick,
      );
      _cachedChapters = cached;

      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = true;
      _rebuild(() {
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
        var continueWithNextScanlator = false;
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
                st.copyWith(
                  stickToScanlator: false,
                  clearPreferredScanlator: true,
                ),
              );
            }
            if (mounted) {
              continueWithNextScanlator = true;
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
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
          if (mounted) {
            _navigatingToChapters = false;
            _syncCachedFromShared();
          }
        }
        if (continueWithNextScanlator && mounted) {
          await _triggerLoadChapters(
            openReaderDirectly: true,
            overrideStickToScanlator: false,
          );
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
          if (mounted) {
            _navigatingToChapters = false;
            _syncCachedFromShared();
          }
        }
      }
    } on MahomiChallengeException catch (e) {
      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = false;
      _rebuild(() {
        _fetchingChapters = false;
        _chaptersError = true;
      });
      final ok = await showMahomiChallengeDialog(context, e);
      if (ok == true && mounted) {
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
      } else if (ok == false && mounted) {
        showMangrinSnackBar(
          context,
          'Verification was not completed',
          isError: true,
        );
      }
    } on MahomiLanguageUnavailableException catch (e) {
      if (!mounted) return;
      _pullUpProgress.value = 0.0;
      _navigatingToChapters = false;
      _rebuild(() {
        _fetchingChapters = false;
        _chaptersError = false;
      });
      if (e.availableLanguages.isEmpty) {
        if (!mounted) return;
        showMangrinSnackBar(context, mahomiErrorMessage(e), isError: true);
        return;
      }
      final picked = await showMahomiLanguagePickerSheet(
        context,
        availableLanguages: e.availableLanguages,
        title:
            'No "${e.requestedLanguage.toUpperCase()}" chapters. Choose language:',
        reason:
            'The active source does not have this language. Switching resets saved page position.',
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
      final state = widget.library.stateFor(widget.media.id);
      final prevSourceId = MahomiService.sourceIdFromExtension(
        state?.sourceExtensionId,
      );
      if (prevSourceId != null &&
          overrideSourceId == null &&
          !clearManualMatch) {
        _pullUpProgress.value = 0.0;
        _navigatingToChapters = false;
        _rebuild(() => _fetchingChapters = false);
        final allowSwitch = await showSourceSwitchConsentDialog(
          context,
          currentSourceName: MahomiService.shared.sourceDisplayName(
            prevSourceId,
          ),
          reason: mahomiErrorMessage(e),
        );
        if (allowSwitch && mounted) {
          await _openManualMatchPicker(openReaderDirectly: openReaderDirectly);
          return;
        }
        _rebuild(() => _chaptersError = true);
        if (!mounted) return;
        showMangrinSnackBar(context, mahomiErrorMessage(e), isError: true);
        return;
      }
      final cached =
          _cachedChapters ??
          await StackContentCache.shared.get(widget.media.id);
      if (!mounted) return;
      if (!hasExplicitRequest &&
          cached != null &&
          cached.chapters.isNotEmpty &&
          _cachedMatchesBinding(cached, state) &&
          !openReaderDirectly) {
        _cachedChapters = cached;
        _pullUpProgress.value = 0.0;
        _navigatingToChapters = true;
        _rebuild(() {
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
      _rebuild(() {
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

}
