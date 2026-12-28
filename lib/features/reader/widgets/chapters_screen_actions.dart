part of '../chapters_screen.dart';

/// Chapter refresh, read/bookmark mutations, downloads, swipe actions,
/// and range selection helpers for [_ChaptersScreenState].
extension _ChaptersScreenActionsX on _ChaptersScreenState {
  Future<TrackedEntry> _ensureEntry({
    ReadingStatus status = ReadingStatus.planToRead,
  }) async {
    return widget.library.ensureState(widget.media, status: status);
  }

  Future<void> _refreshChapters({
    String? overrideSourceId,
    bool clearSource = false,
    String? overrideLanguage,
    bool clearLanguage = false,
    String? overrideScanlator,
    bool clearScanlator = false,
    bool? overrideStickToScanlator,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    bool clearManualMatch = false,
    bool forceRefresh = false,
    bool rethrowOnError = false,
  }) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final state = widget.library.stateFor(widget.media.id);
    final prevSourceId = MahomiService.sourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final rawSourceId = clearSource ? null : (overrideSourceId ?? prevSourceId);
    final strictSource =
        overrideSourceId != null ||
        (!clearSource && prevSourceId != null);
    final hasForcedMatch =
        forcedMatchedId != null && forcedMatchedId.trim().isNotEmpty;
    final rawSourceChanged =
        clearSource ||
        (overrideSourceId != null && overrideSourceId != prevSourceId);
    final dropMatch =
        clearManualMatch || (rawSourceChanged && !hasForcedMatch);
    final requestLanguage = clearLanguage
        ? null
        : (overrideLanguage ?? state?.preferredLanguage ?? _activeLanguage);
    final requestPreferenceLanguage = clearLanguage
        ? null
        : (overrideLanguage ?? state?.preferredLanguage);
    final requestScanlator = clearScanlator
        ? null
        : (overrideScanlator ?? _selectedScanlator ?? state?.preferredScanlator);
    final requestPreferenceScanlator = clearScanlator
        ? null
        : (overrideScanlator ?? state?.preferredScanlator);
    final requestStick =
        overrideStickToScanlator ?? state?.stickToScanlator ?? false;
    final requestMatchedId = dropMatch
        ? null
        : (forcedMatchedId ?? _matchedId ?? state?.matchedSourceId);
    final requestMatchedUrl =
        dropMatch ? null : (forcedMatchedUrl ?? state?.matchedUrl);
    final requestMatchedSlug =
        dropMatch ? null : (forcedMatchedSlug ?? state?.matchedSlug);
    final requestMatchedTitle = dropMatch
        ? null
        : (forcedMatchedTitle ?? _matchedTitle ?? state?.matchedTitle);
    if (mounted) _rebuild(() => _refreshing = true);
    try {
      final baseMedia = state?.media ?? widget.media;
      final result = await MahomiService.shared.loadChaptersForMedia(
        baseMedia,
        forcedSourceId: rawSourceId,
        strictSource: strictSource,
        overrideLanguage: requestLanguage,
        preferredScanlator: requestScanlator,
        stickToScanlator: requestStick,
        forcedMatchedId: requestMatchedId,
        forcedMatchedUrl: requestMatchedUrl,
        forcedMatchedSlug: requestMatchedSlug,
        forcedMatchedTitle: requestMatchedTitle,
        prefs: prefs,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      final validKeys = {for (final ep in result.chapters) chapterKey(ep)};
      _rebuild(() {
        _chapters = result.chapters;
        _selectedIds.retainAll(validKeys);
        if (_lastSelectedKey != null &&
            !_selectedIds.contains(_lastSelectedKey)) {
          _lastSelectedKey = null;
        }
        _showFloatingPill = false;
        _filterSortVisible = true;
        _activeSource = result.source;
        _activeLanguage = result.language;
        _availableLanguages = result.availableLanguages;
        _scanlators = result.scanlators;
        _scanlatorChapterCounts = result.scanlatorChapterCounts;
        _primaryScanlator = result.primaryScanlator;
        _primaryScanlatorMaxChapter = result.primaryScanlatorMaxChapter;
        _continuationScanlators = result.continuationScanlators;
        _matchedId = result.matchedId;
        _matchedTitle = result.matchedTitle;
        _confirmedChapterCount = result.confirmedChapterCount;
        _chapterCountFromSource = result.chapterCountFromSource;
      });
      await persistMahomiLoadResult(
        media: baseMedia,
        result: result,
        library: widget.library,
        sourcePinned: overrideSourceId != null
            ? true
            : (!clearSource && (state?.sourcePinned == true)),
        fallbackSourceId: rawSourceId,
        preferredLanguage: requestPreferenceLanguage,
        preferredScanlator: requestPreferenceScanlator,
        stickToScanlator: requestStick,
      );
    } on MahomiChallengeException catch (e) {
      if (rethrowOnError) rethrow;
      if (!mounted) return;
      final ok = await showMahomiChallengeDialog(
        context,
        e,
        title: 'Verification Needed',
      );
      if (ok == true && mounted) {
        await _refreshChapters(
          overrideSourceId: overrideSourceId,
          clearSource: clearSource,
          overrideLanguage: overrideLanguage,
          clearLanguage: clearLanguage,
          overrideScanlator: overrideScanlator,
          clearScanlator: clearScanlator,
          overrideStickToScanlator: overrideStickToScanlator,
          forcedMatchedId: forcedMatchedId,
          forcedMatchedUrl: forcedMatchedUrl,
          forcedMatchedSlug: forcedMatchedSlug,
          forcedMatchedTitle: forcedMatchedTitle,
          clearManualMatch: clearManualMatch,
          forceRefresh: forceRefresh,
        );
      } else if (ok == false && mounted) {
        _showMessage('Verification was not completed');
      }
    } on MahomiLanguageUnavailableException catch (e) {
      if (rethrowOnError) rethrow;
      if (!mounted) return;
      await _pickLanguage(
        e.availableLanguages,
        reason: prevSourceId != null
            ? 'No "${e.requestedLanguage.toUpperCase()}" chapters on ${MahomiService.shared.sourceDisplayName(prevSourceId)}. Switching language resets saved page position.'
            : 'Switching language resets saved page position.',
        onPicked: (picked) => _refreshChapters(
          overrideSourceId: overrideSourceId,
          clearSource: clearSource,
          overrideLanguage: picked,
          overrideScanlator: overrideScanlator,
          clearScanlator: clearScanlator,
          overrideStickToScanlator: overrideStickToScanlator,
          forcedMatchedId: e.matchedId,
          forcedMatchedUrl: e.matchedUrl ?? forcedMatchedUrl,
          forcedMatchedSlug: e.matchedSlug ?? forcedMatchedSlug,
          forcedMatchedTitle: e.matchedTitle ?? forcedMatchedTitle,
          clearManualMatch: clearManualMatch,
          forceRefresh: forceRefresh,
        ),
      );
    } catch (e) {
      if (rethrowOnError) rethrow;
      if (mounted && prevSourceId != null && overrideSourceId == null && !clearSource) {
        final allowSwitch = await showSourceSwitchConsentDialog(
          context,
          currentSourceName: MahomiService.shared.sourceDisplayName(prevSourceId),
          reason: mahomiErrorMessage(e),
        );
        if (allowSwitch && mounted) {
          await _refreshChapters(
            clearSource: true,
            overrideLanguage: overrideLanguage,
            clearLanguage: clearLanguage,
            overrideScanlator: overrideScanlator,
            clearScanlator: clearScanlator,
            overrideStickToScanlator: overrideStickToScanlator,
            clearManualMatch: true,
            forceRefresh: true,
          );
          return;
        }
      }
      _showMessage(mahomiErrorMessage(e));
    } finally {
      if (mounted) _rebuild(() => _refreshing = false);
    }
  }

  Future<void> _pickLanguage(
    List<String> options, {
    String? reason,
    required Future<void> Function(String picked) onPicked,
  }) async {
    final langs = options.isNotEmpty
        ? options
        : MahomiService.knownLanguages.keys.where((k) => k != 'system').toList();
    final picked = await showMahomiLanguagePickerSheet(
      context,
      availableLanguages: langs,
      title: 'Language for this title',
      reason: reason,
      selectedLanguage: _activeLanguage,
    );
    if (picked == null) return;
    await onPicked(picked);
  }

  List<DEpisode> _canonicalAscendingChapters() =>
      sortChaptersAscending(_chapters, title: widget.media.title);

  Future<void> _markChaptersRead(
    Set<String> keys, {
    bool updateWatermark = false,
  }) async {
    if (keys.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final auth = widget.anilistAuth ?? scope?.anilistAuth;

    final effectiveKeys = Set<String>.from(keys);
    final episodes = <DEpisode>[
      for (final ep in _chapters)
        if (keys.contains(chapterKey(ep))) ep,
    ];

    // Add canonical `ch:<num>` keys when auto-marking duplicates so read state
    // stays consistent across scanlators and source refreshes.
    final syncDupes = prefs?.autoMarkDuplicateChapters != false;
    final readNums = <double>{
      for (final ep in episodes)
        if (parseEpisodeNumber(ep, title: widget.media.title) != null)
          parseEpisodeNumber(ep, title: widget.media.title)!,
    };
    if (syncDupes) {
      for (final n in readNums) {
        final nk = canonicalNumberKey(n);
        if (nk != null) effectiveKeys.add(nk);
      }
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n != null && readNums.contains(n)) {
          effectiveKeys.add(chapterKey(ep));
        }
      }
    }

    final existing = await _ensureEntry();
    var progress = existing.chaptersRead;
    var watermark = existing.chapterReadWatermark ?? existing.chaptersRead;
    var maxNumMarked = 0.0;
    for (final n in readNums) {
      if (n > maxNumMarked) maxNumMarked = n;
    }

    final mergedReadKeys = {...existing.readChapterKeys, ...effectiveKeys};
    final mergedUnreadKeys = {...existing.unreadChapterKeys}
      ..removeAll(effectiveKeys);

    if (updateWatermark && maxNumMarked > 0) {
      if (maxNumMarked > watermark) watermark = maxNumMarked;
      if (maxNumMarked > progress) progress = maxNumMarked;
    } else if (readNums.isNotEmpty || mergedReadKeys.isNotEmpty) {
      watermark = advanceChapterReadWatermark(
        currentWatermark: watermark,
        chaptersRead: progress,
        readKeys: mergedReadKeys,
        unreadKeys: mergedUnreadKeys,
      );
      if (watermark > progress) progress = watermark;
    }

    final nextStatus = (existing.inStack &&
            existing.status == ReadingStatus.planToRead &&
            progress > 0)
        ? ReadingStatus.reading
        : existing.status;
    final now = DateTime.now();
    final autoStart =
        existing.startDate ??
        (progress > 0 ? DateTime(now.year, now.month, now.day) : null);

    final updated = existing.copyWith(
      status: nextStatus,
      chaptersRead: progress,
      chapterReadWatermark: watermark,
      startDate: autoStart,
      readChapterKeys: mergedReadKeys,
      unreadChapterKeys: mergedUnreadKeys,
      lastReadAt:
          prefs?.incognitoMode == true ? existing.lastReadAt : now,
    );

    final progressChanged =
        existing.chaptersRead != progress || existing.status != nextStatus;
    if (progressChanged) {
      unawaited(
        PersonalizationService.shared.recordRead(
          widget.media,
          enabled: prefs?.personalizationEnabled ?? true,
          incognito: prefs?.incognitoMode ?? false,
        ),
      );
      if (progress > existing.chaptersRead) {
        unawaited(
          OnDevicePersonalizationEngine.shared.recordChapterRead(
            widget.media,
            chapterKey: 'ch_${progress.toStringAsFixed(1)}',
            enabled: prefs?.personalizationEnabled ?? true,
            incognito: prefs?.incognitoMode ?? false,
            library: widget.library,
          ),
        );
      }
      if (nextStatus == ReadingStatus.completed &&
          existing.status != ReadingStatus.completed) {
        unawaited(
          OnDevicePersonalizationEngine.shared.recordFavoriteOrComplete(
            widget.media,
            enabled: prefs?.personalizationEnabled ?? true,
            incognito: prefs?.incognitoMode ?? false,
            library: widget.library,
          ),
        );
      } else if (nextStatus == ReadingStatus.dropped &&
          existing.status != ReadingStatus.dropped) {
        unawaited(
          OnDevicePersonalizationEngine.shared.recordEarlyDrop(
            widget.media,
            chaptersRead: progress,
            enabled: prefs?.personalizationEnabled ?? true,
            incognito: prefs?.incognitoMode ?? false,
            library: widget.library,
          ),
        );
      }
    }
    if (existing.anilistTrackingEnabled &&
        progressChanged &&
        prefs?.incognitoMode != true &&
        prefs?.syncOnManualMarkRead != false) {
      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: prefs,
        anilistAuth: auth,
      );
      if (result.hasError && result.error != null) {
        _showMessage(result.error!);
      }
    } else {
      await widget.library.upsertControlState(updated);
    }
  }

  Future<void> _markChaptersUnread(Set<String> keys) async {
    if (keys.isEmpty) return;
    final entry = await _ensureEntry();
    final effectiveKeys = Set<String>.from(keys);
    double? lowestUnreadNum;
    for (final ep in _chapters) {
      if (!keys.contains(chapterKey(ep))) continue;
      final numVal = parseEpisodeNumber(ep, title: widget.media.title);
      if (numVal != null &&
          (lowestUnreadNum == null || numVal < lowestUnreadNum)) {
        lowestUnreadNum = numVal;
      }
      final nk = canonicalChapterNumberKey(ep, title: widget.media.title);
      if (nk != null) effectiveKeys.add(nk);
    }
    var nextWatermark = entry.chapterReadWatermark;
    var nextChaptersRead = entry.chaptersRead;
    final nextReadKeys = {...entry.readChapterKeys}..removeAll(effectiveKeys);
    final nextUnreadKeys = {...entry.unreadChapterKeys, ...effectiveKeys};
    if (lowestUnreadNum != null &&
        nextWatermark != null &&
        lowestUnreadNum <= nextWatermark + 1e-9) {
      // Lower the contiguous watermark to the highest chapter strictly below
      // the newly-unread chapter so progress reflects the gap.
      var lowered = 0.0;
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n != null && n < lowestUnreadNum - 1e-9 && n > lowered) {
          lowered = n;
        }
      }
      nextWatermark = lowered;
    }
    if (lowestUnreadNum != null &&
        lowestUnreadNum <= nextChaptersRead + 1e-9) {
      // Lower highest numeric progress when no chapter above the unread one
      // remains explicitly marked read.
      var highestReadAbove = -1.0;
      for (final ep in _chapters) {
        final n = parseEpisodeNumber(ep, title: widget.media.title);
        if (n == null || n <= lowestUnreadNum + 1e-9) continue;
        if (isChapterMarkedRead(
          ep,
          chaptersRead: 0,
          chapterReadWatermark: 0,
          readKeys: nextReadKeys,
          unreadKeys: nextUnreadKeys,
          title: widget.media.title,
        )) {
          if (n > highestReadAbove) highestReadAbove = n;
        }
      }
      if (highestReadAbove < 0) {
        nextChaptersRead = nextWatermark ?? 0.0;
      }
    }
    await widget.library.upsertControlState(
      entry.copyWith(
        chaptersRead: nextChaptersRead,
        chapterReadWatermark: nextWatermark,
        readChapterKeys: nextReadKeys,
        unreadChapterKeys: nextUnreadKeys,
      ),
    );
  }

  Future<void> _markPreviousRead(DEpisode targetEp) async {
    final ordered = _canonicalAscendingChapters();
    final targetKey = chapterKey(targetEp);
    final idx = ordered.indexWhere((ep) => chapterKey(ep) == targetKey);
    if (idx < 0) return;
    final keys = {for (var i = 0; i <= idx; i++) chapterKey(ordered[i])};
    await _markChaptersRead(keys, updateWatermark: true);
  }

  Future<void> _markReadTillSelection() async {
    if (_selectedIds.isEmpty) return;
    final targets = chaptersUpToSelection(
      _chapters,
      _selectedIds,
      title: widget.media.title,
    );
    if (targets.isEmpty) return;
    if (mounted) {
      _rebuild(() {
        _selectedIds.clear();
        _lastSelectedKey = null;
      });
    }
    await _markChaptersRead(
      {for (final ep in targets) chapterKey(ep)},
      updateWatermark: true,
    );
  }

  Future<void> _toggleRead(DEpisode ep) async {
    final key = chapterKey(ep);
    final existing = widget.library.stateFor(widget.media.id);
    final currentlyRead = isChapterMarkedRead(
      ep,
      chaptersRead: existing?.chaptersRead ?? 0,
      chapterReadWatermark: existing?.chapterReadWatermark,
      readKeys: existing?.readChapterKeys ?? const {},
      unreadKeys: existing?.unreadChapterKeys ?? const {},
      title: widget.media.title,
    );
    if (!currentlyRead) {
      await _markChaptersRead({key});
    } else {
      await _markChaptersUnread({key});
    }
  }

  Future<void> _toggleBookmark(DEpisode ep) async {
    final key = chapterKey(ep);
    final entry = await _ensureEntry();
    final tags = {...entry.bookmarkedChapterKeys};
    if (!tags.add(key)) tags.remove(key);
    await widget.library.upsertControlState(
      entry.copyWith(bookmarkedChapterKeys: tags),
    );
  }

  Future<void> _maybePromptBatteryOptimization(
    AppPreferencesRepository? prefs,
  ) async {
    if (prefs == null || prefs.batteryOptPrompted) return;
    final ignoring =
        await NativePlatformService.instance.isIgnoringBatteryOptimizations();
    await prefs.markBatteryOptPrompted();
    if (ignoring || !mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Background Downloads'),
        content: const Text(
          'Allow unrestricted battery usage so Mangrin can finish downloading chapters reliably in the background.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allow == true) {
      await NativePlatformService.instance.requestIgnoreBatteryOptimizations();
    }
  }

  Future<void> _toggleDownload(DEpisode ep) async {
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final key = chapterKey(ep);
    final canonical = canonicalChapterNumberKey(ep, title: widget.media.title);
    final entry = await _ensureEntry();
    final isDl = isChapterDownloaded(
          ep,
          entry.downloadedChapterKeys,
          title: widget.media.title,
        ) ||
        await _downloads.isChapterDownloadedOnDisk(
          entry.id,
          key,
          canonicalKey: canonical,
        );
    if (isDl) {
      await _downloads.deleteDownloadedChapter(
        mediaId: entry.id,
        key: key,
        canonicalKey: canonical,
        library: widget.library,
      );
      _showMessage('Download removed');
    } else {
      final activeSource = _activeSource ?? widget.source;
      final dlSourceId = MahomiService.sourceIdFromExtension(
        activeSource?.id ?? entry.sourceExtensionId,
      );
      if (activeSource?.id == 'offline' && dlSourceId == null) {
        _showMessage('Connect to a source first to download chapters');
        return;
      }
      await _maybePromptBatteryOptimization(prefs);
      final queued = await _downloads.enqueueChapter(
        entry: entry,
        episode: ep,
        library: widget.library,
        prefs: prefs,
        sourceId: dlSourceId,
        pageLoader: _downloadPageLoader(prefs),
      );
      _showMessage(
        queued ? 'Added to download queue' : 'Already downloaded or queued',
      );
    }
  }

  Future<void> _runSwipeAction(ChapterSwipeAction action, DEpisode ep) async {
    switch (action) {
      case ChapterSwipeAction.disabled:
        break;
      case ChapterSwipeAction.toggleBookmark:
        await _toggleBookmark(ep);
        break;
      case ChapterSwipeAction.toggleRead:
        await _toggleRead(ep);
        break;
      case ChapterSwipeAction.download:
        await _toggleDownload(ep);
        break;
    }
  }

  void _selectRange(List<DEpisode> visible, String tappedKey) {
    final prevKey = _lastSelectedKey;
    if (prevKey == null) {
      _rebuild(() {
        _selectedIds.add(tappedKey);
        _lastSelectedKey = tappedKey;
      });
      return;
    }
    final a = visible.indexWhere((e) => chapterKey(e) == prevKey);
    final b = visible.indexWhere((e) => chapterKey(e) == tappedKey);
    if (a < 0 || b < 0) return;
    final start = a < b ? a : b;
    final end = a < b ? b : a;
    _rebuild(() {
      for (var i = start; i <= end; i++) {
        _selectedIds.add(chapterKey(visible[i]));
      }
      _lastSelectedKey = tappedKey;
    });
  }

  Future<void> _downloadSelected() async {
    if (_selectedIds.isEmpty) return;
    final scope = MangrinShellScope.maybeOf(context);
    final prefs = widget.prefs ?? scope?.prefs;
    final entry = await _ensureEntry();
    final episodes = _chapters
        .where((e) => _selectedIds.contains(chapterKey(e)))
        .toList();
    if (!mounted) return;
    _rebuild(() {
      _selectedIds.clear();
      _lastSelectedKey = null;
    });
    final activeSource = _activeSource ?? widget.source;
    final dlSourceId = MahomiService.sourceIdFromExtension(
      activeSource?.id ?? entry.sourceExtensionId,
    );
    if (activeSource?.id == 'offline' && dlSourceId == null) {
      _showMessage('Connect to a source first to download chapters');
      return;
    }
    await _maybePromptBatteryOptimization(prefs);
    final added = await _downloads.enqueueMultiple(
      entry: entry,
      episodes: episodes,
      library: widget.library,
      prefs: prefs,
      sourceId: dlSourceId,
      pageLoader: _downloadPageLoader(prefs),
    );
    if (added == 0) {
      _showMessage('Selected chapters are already downloaded or queued');
    } else if (added < episodes.length) {
      _showMessage(
        'Queued $added chapter(s) (${episodes.length - added} already saved/queued)',
      );
    } else {
      _showMessage('Queued $added chapter(s)');
    }
  }

  Future<void> _deleteSelectedDownloads() async {
    if (_selectedIds.isEmpty) return;
    final keys = Set<String>.from(_selectedIds);
    final selectedEpisodes = _chapters
        .where((e) => keys.contains(chapterKey(e)))
        .toList();
    _rebuild(() {
      _selectedIds.clear();
      _lastSelectedKey = null;
    });
    var removed = 0;
    final handled = <String>{};
    final trackedDlKeys =
        widget.library.stateFor(widget.media.id)?.downloadedChapterKeys ??
        const <String>{};
    for (final ep in selectedEpisodes) {
      final k = chapterKey(ep);
      final canonical = canonicalChapterNumberKey(ep, title: widget.media.title);
      handled.add(k);
      final hadDl =
          isChapterDownloaded(ep, trackedDlKeys, title: widget.media.title) ||
          await _downloads.isChapterDownloadedOnDisk(
            widget.media.id,
            k,
            canonicalKey: canonical,
          );
      if (!hadDl) continue;
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: k,
        canonicalKey: canonical,
        library: widget.library,
      );
      removed++;
    }
    for (final k in keys) {
      if (handled.contains(k)) continue;
      final hadDl =
          trackedDlKeys.contains(k) ||
          await _downloads.isChapterDownloadedOnDisk(widget.media.id, k);
      if (!hadDl) continue;
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: k,
        library: widget.library,
      );
      removed++;
    }
    _showMessage(
      removed > 0
          ? 'Removed $removed download(s)'
          : 'No downloaded chapters in selection',
    );
  }

}
