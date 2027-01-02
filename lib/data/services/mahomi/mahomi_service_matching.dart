part of '../mahomi_service.dart';

/// Language resolution, title candidate search, and chapter-list orchestration
/// for [MahomiService].
extension MahomiServiceMatchingX on MahomiService {
  Future<String> resolveLanguage({
    String? overrideLanguage,
    AppPreferencesRepository? prefs,
  }) async {
    final ov = overrideLanguage?.trim().toLowerCase();
    if (ov != null && ov.isNotEmpty && ov != 'system') return ov;
    final pref = prefs?.defaultChapterLanguage.trim().toLowerCase() ?? 'system';
    if (pref != 'system' && pref.isNotEmpty) return pref;
    return NativePlatformService.instance.getSystemLanguageCode();
  }

  /// Public entry point for searching candidates for [media].
  ///
  /// When [forcedSourceId] is set (and [strictSource] is `true`, the default),
  /// searches ONLY that source — never searching other sources or switching
  /// to the preferred source. When [forcedSourceId] is `null` and
  /// [searchAllSources] is `true`, queries all usable candidate sources in
  /// parallel and merges results with each candidate retaining its `sourceId`.
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<List<MahomiSearchCandidate>> searchCandidatesForMedia(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    bool strictSource = true,
    bool searchAllSources = false,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) {
    return _withKeyRotationRecovery(
      () => _searchCandidatesForMediaImpl(
        media,
        customQuery: customQuery,
        forcedSourceId: forcedSourceId,
        strictSource: strictSource,
        searchAllSources: searchAllSources,
        expectedChapterCount: expectedChapterCount,
        prefs: prefs,
      ),
    );
  }

  /// Searches across normalized query variants and returns ranked candidates
  /// for both auto-selection and manual disambiguation.
  Future<List<MahomiSearchCandidate>> _searchCandidatesForMediaImpl(
    MediaItem media, {
    String? customQuery,
    String? forcedSourceId,
    bool strictSource = true,
    bool searchAllSources = false,
    int? expectedChapterCount,
    AppPreferencesRepository? prefs,
  }) async {
    await ensureBundleLoaded();
    if (_statuses.isEmpty && isBundleConfigured) {
      await refreshBundle(force: false);
    }
    final hasForced = forcedSourceId != null && forcedSourceId.isNotEmpty;
    final candidates = _candidateSourceIds(
      'search',
      forcedSourceId: forcedSourceId,
      strictSource: hasForced && strictSource,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      if (hasForced && strictSource) {
        throw StateError(
          'Source "${_sourceDisplayName(forcedSourceId)}" is not available in the loaded Mahomi bundle.',
        );
      }
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }

    if (searchAllSources && !hasForced && candidates.length > 1) {
      final merged = <MahomiSearchCandidate>[];
      MahomiChallengeException? challengeError;
      MahomiSourceException? keyRotationError;
      Object? firstError;
      await Future.wait(
        candidates.map((sourceId) async {
          try {
            final results = await _searchSourceCandidates(
              media,
              sourceId: sourceId,
              customQuery: customQuery,
              expectedChapterCount: expectedChapterCount,
            );
            merged.addAll(results);
          } on MahomiChallengeException catch (e) {
            challengeError ??= e;
          } on MahomiLanguageUnavailableException {
            // Skip in multi-source search.
          } on MahomiSourceException catch (e) {
            if (e.isKeyRotation) {
              keyRotationError ??= e;
            } else {
              firstError ??= e;
            }
          } catch (e) {
            firstError ??= e;
          }
        }),
      );
      if (merged.isNotEmpty) {
        merged.sort((a, b) => b.score.compareTo(a.score));
        return merged;
      }
      if (challengeError != null) throw challengeError!;
      if (keyRotationError != null) throw keyRotationError!;
      if (firstError != null) throw firstError!;
      return const [];
    }

    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;
    Object? firstError;
    for (final sourceId in candidates) {
      try {
        final results = await _searchSourceCandidates(
          media,
          sourceId: sourceId,
          customQuery: customQuery,
          expectedChapterCount: expectedChapterCount,
        );
        if (results.isNotEmpty || (hasForced && strictSource)) return results;
      } on MahomiChallengeException catch (e) {
        challengeError ??= e;
      } on MahomiLanguageUnavailableException {
        rethrow;
      } on MahomiSourceException catch (e) {
        if (e.isKeyRotation) {
          keyRotationError ??= e;
        } else {
          firstError ??= e;
        }
      } catch (e) {
        firstError ??= e;
      }
    }
    if (challengeError != null) throw challengeError;
    if (keyRotationError != null) throw keyRotationError;
    if (firstError != null) throw firstError;
    return const [];
  }

  Future<List<MahomiSearchCandidate>> _searchSourceCandidates(
    MediaItem media, {
    required String sourceId,
    String? customQuery,
    int? expectedChapterCount,
  }) async {
    _ensureSourceActive(sourceId, capability: 'search');
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      sourceId,
      customQuery?.trim() ?? '',
      expectedChapterCount?.toString() ?? '',
      media.id,
      media.title,
      media.subtitle ?? '',
      media.synonyms.join('|'),
    ].join('\u0001');
    final cached = decodeMahomiSearchCandidates(
      await _responseCache.get(MahomiService._searchCacheNamespace, cacheKey),
    );
    if (cached != null) return cached;
    final pending = _inFlightSearch[cacheKey];
    if (pending != null) return pending;
    final future = _searchSourceCandidatesUncached(
      media,
      sourceId: sourceId,
      customQuery: customQuery,
      expectedChapterCount: expectedChapterCount,
    );
    _inFlightSearch[cacheKey] = future;
    try {
      final results = await future;
      if (results.isNotEmpty) {
        await _responseCache.put(
          MahomiService._searchCacheNamespace,
          cacheKey,
          encodeMahomiSearchCandidates(results),
          ttl: MahomiService.searchCacheTtl,
        );
      }
      return results;
    } finally {
      if (identical(_inFlightSearch[cacheKey], future)) {
        _inFlightSearch.remove(cacheKey);
      }
    }
  }

  Future<List<MahomiSearchCandidate>> _searchSourceCandidatesUncached(
    MediaItem media, {
    required String sourceId,
    String? customQuery,
    int? expectedChapterCount,
  }) async {
    _ensureSourceActive(sourceId, capability: 'search');
    final client = _adapterFor(sourceId);
    await _cookieStore.load();
    final queries = customQuery != null && customQuery.trim().isNotEmpty
        ? buildSearchQueryVariants([customQuery])
        : buildSearchQueryVariants([
            media.title,
            media.subtitle,
            ...media.synonyms.take(3),
          ]);
    final targets = <String?>[
      media.title,
      media.subtitle,
      ...media.synonyms,
      ?customQuery,
    ];

    final seenIds = <String>{};
    final collected = <Map<String, dynamic>>[];
    Object? lastError;
    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;

    void ingest(EngineResult res) {
      for (final item in res.items) {
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty || !seenIds.add(id)) continue;
        collected.add(item);
      }
    }

    if (queries.isNotEmpty) {
      // Run primary query first with a tighter timeout; stop immediately on a
      // strong match instead of firing extra sequential searches.
      try {
        final res = await client
            .search(keyword: queries.first, page: 1, limit: 25)
            .timeout(const Duration(seconds: 8));
        _markSuccess(sourceId);
        ingest(res);
      } catch (e) {
        final mapped = _mapSourceFailure(e, sourceId, _originFor(sourceId));
        if (mapped is MahomiChallengeException) {
          _markBlocked(sourceId, mapped.message);
          throw mapped;
        }
        if (mapped is MahomiSourceException && mapped.isKeyRotation) {
          _handleKeysRotated(sourceId, mapped.message);
          throw mapped;
        }
        lastError = mapped;
      }

      final bestPrimaryScore = collected.isEmpty
          ? 0
          : collected
                .map(
                  (item) => scoreTitleMatch(
                    (item['title'] ?? '').toString(),
                    targets,
                  ),
                )
                .reduce((a, b) => a > b ? a : b);

      // Only fan out remaining query variants (in parallel) if the primary
      // query didn't already return a strong match.
      if (bestPrimaryScore < 82 && queries.length > 1) {
        final extras = queries.skip(1).take(3).toList();
        await Future.wait(
          extras.map((q) async {
            try {
              final res = await client
                  .search(keyword: q, page: 1, limit: 25)
                  .timeout(const Duration(seconds: 8));
              _markSuccess(sourceId);
              ingest(res);
            } catch (e) {
              final mapped = _mapSourceFailure(
                e,
                sourceId,
                _originFor(sourceId),
              );
              if (mapped is MahomiChallengeException) {
                _markBlocked(sourceId, mapped.message);
                challengeError ??= mapped;
              } else if (mapped is MahomiSourceException &&
                  mapped.isKeyRotation) {
                _handleKeysRotated(sourceId, mapped.message);
                keyRotationError ??= mapped;
              } else {
                lastError ??= mapped;
              }
            }
          }),
        );
        if (collected.isEmpty) {
          if (challengeError != null) throw challengeError!;
          if (keyRotationError != null) throw keyRotationError!;
        }
      }
    }

    if (collected.isEmpty) {
      final err = lastError;
      if (err != null) throw err;
      return const [];
    }
    final mediaList = collected
        .map(
          (item) => DMedia(
            title: (item['title'] ?? '').toString(),
            url: (item['url'] ?? item['id'] ?? '').toString(),
          ),
        )
        .toList();
    final ranked = rankMediaMatches(mediaList, targets);
    final candidates = ranked.map((r) {
      final item = collected[r.index];
      final latestCh = item['latest_chapter'] as num?;
      var adjusted = r.score;
      if (expectedChapterCount != null &&
          expectedChapterCount > 0 &&
          latestCh != null &&
          latestCh > 0 &&
          r.score >= 55) {
        final ratio = latestCh / expectedChapterCount;
        if (ratio >= 0.85 && ratio <= 1.2) {
          adjusted = (adjusted + 8).clamp(0, 100);
        } else if (ratio < 0.25 && expectedChapterCount >= 20) {
          adjusted = (adjusted - 10).clamp(0, 100);
        }
      }
      return MahomiSearchCandidate(
        id: item['id']?.toString() ?? '',
        title: (item['title'] ?? '').toString(),
        score: adjusted,
        sourceId: sourceId,
        slug: item['slug']?.toString(),
        url: item['url']?.toString(),
        posterUrl: item['poster_url']?.toString(),
        year: item['year'] is num ? (item['year'] as num).toInt() : null,
        latestChapter: latestCh,
      );
    }).toList();
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates;
  }

  /// Public entry point for loading chapters for [media].
  ///
  /// When [forcedSourceId] is supplied and [strictSource] is `true` (default),
  /// only that source is queried — no hedged racing and no silent failover to
  /// higher-ranked sources. Pass `strictSource: false` for auto-bound entries
  /// that the user did not manually pin so Auto mode can still recover if an
  /// auto-selected source goes down.
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<MahomiLoadResult> loadChaptersForMedia(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    bool strictSource = true,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
    bool forceRefresh = false,
  }) {
    return _withKeyRotationRecovery(
      () => _loadChaptersForMediaImpl(
        media,
        overrideLanguage: overrideLanguage,
        preferredScanlator: preferredScanlator,
        stickToScanlator: stickToScanlator,
        forcedSourceId: forcedSourceId,
        strictSource: strictSource,
        forcedMatchedId: forcedMatchedId,
        forcedMatchedUrl: forcedMatchedUrl,
        forcedMatchedSlug: forcedMatchedSlug,
        forcedMatchedTitle: forcedMatchedTitle,
        prefs: prefs,
        forceRefresh: forceRefresh,
      ),
    );
  }

  /// Searches and loads deduplicated chapters for [media] in the resolved
  /// language (or throws [MahomiLanguageUnavailableException] with available
  /// languages so the UI can ask the user to choose one for this title).
  ///
  /// Confirms chapter count against AniList first when applicable; if AniList
  /// has no chapter count, returns the scraped source's highest chapter count
  /// with `chapterCountFromSource == true`.
  ///
  /// When [preferredScanlator] is unset, selects the scanlator with the **most
  /// distinct chapters** and reports any other scanlators that have posted
  /// further ahead via `continuationScanlators` / `primaryScanlatorMaxChapter`.
  Future<MahomiLoadResult> _loadChaptersForMediaImpl(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    bool strictSource = true,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
    bool forceRefresh = false,
  }) async {
    await ensureBundleLoaded();
    if (_statuses.isEmpty && isBundleConfigured) {
      await refreshBundle(force: false);
    }
    final hasForced = forcedSourceId != null && forcedSourceId.isNotEmpty;
    final effectiveStrict = hasForced && strictSource;
    final candidates = _candidateSourceIds(
      'chapters',
      forcedSourceId: forcedSourceId,
      strictSource: effectiveStrict,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      if (effectiveStrict) {
        throw StateError(
          'Source "${_sourceDisplayName(forcedSourceId)}" is not available in the loaded Mahomi bundle.',
        );
      }
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }
    final language = await resolveLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      candidates.join(','),
      media.id,
      media.title,
      media.subtitle ?? '',
      media.synonyms.join('|'),
      media.totalChaptersFromSource
          ? 'src'
          : (media.totalChapters?.toString() ?? ''),
      language,
      preferredScanlator ?? '',
      stickToScanlator ? '1' : '0',
      forcedSourceId ?? '',
      effectiveStrict ? '1' : '0',
      forcedMatchedId ?? '',
      forcedMatchedUrl ?? '',
      forcedMatchedSlug ?? '',
      forcedMatchedTitle ?? '',
    ].join('\u0001');
    if (!forceRefresh) {
      final cached = decodeMahomiLoadResult(
        await _responseCache.get(MahomiService._chaptersCacheNamespace, cacheKey),
      );
      if (cached != null && cached.chapters.isNotEmpty) return cached;
      final pending = _inFlightChapters[cacheKey];
      if (pending != null) return pending;
    }
    final future = _loadChaptersForMediaUncached(
      media,
      overrideLanguage: language,
      preferredScanlator: preferredScanlator,
      stickToScanlator: stickToScanlator,
      forcedSourceId: forcedSourceId,
      strictSource: effectiveStrict,
      forcedMatchedId: forcedMatchedId,
      forcedMatchedUrl: forcedMatchedUrl,
      forcedMatchedSlug: forcedMatchedSlug,
      forcedMatchedTitle: forcedMatchedTitle,
      prefs: prefs,
    );
    _inFlightChapters[cacheKey] = future;
    try {
      final result = await future;
      if (result.chapters.isNotEmpty) {
        await _responseCache.put(
          MahomiService._chaptersCacheNamespace,
          cacheKey,
          encodeMahomiLoadResult(result),
          ttl: MahomiService.chaptersCacheTtl,
        );
      }
      return result;
    } finally {
      if (identical(_inFlightChapters[cacheKey], future)) {
        _inFlightChapters.remove(cacheKey);
      }
    }
  }

  Future<MahomiLoadResult> _loadChaptersForMediaUncached(
    MediaItem media, {
    String? overrideLanguage,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedSourceId,
    bool strictSource = true,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
    AppPreferencesRepository? prefs,
  }) async {
    await ensureBundleLoaded();
    if (_statuses.isEmpty && isBundleConfigured) {
      await refreshBundle(force: false);
    }
    final hasForced = forcedSourceId != null && forcedSourceId.isNotEmpty;
    final candidates = _candidateSourceIds(
      'chapters',
      forcedSourceId: forcedSourceId,
      strictSource: hasForced && strictSource,
      prefs: prefs,
    );
    if (candidates.isEmpty) {
      if (hasForced && strictSource) {
        throw StateError(
          'Source "${_sourceDisplayName(forcedSourceId)}" is not available in the loaded Mahomi bundle.',
        );
      }
      throw StateError(
        'No Mahomi sources loaded yet. Refresh the Mahomi bundle.',
      );
    }
    final language = await resolveLanguage(
      overrideLanguage: overrideLanguage,
      prefs: prefs,
    );

    // Only treat media.totalChapters as AniList-authoritative when it was not
    // previously populated from a scraped reading source.
    final int? confirmedAniListCount =
        (!media.totalChaptersFromSource &&
            media.totalChapters != null &&
            media.totalChapters! > 0)
        ? media.totalChapters
        : null;
    // Check AniList in parallel when no authoritative count is stored OR when
    // the title is still ongoing/hiatus/unknown (also heals legacy entries
    // whose totalChapters was previously frozen from a source fetch).
    final shouldVerifyAniListCount =
        media.id.startsWith('anilist:') &&
        (confirmedAniListCount == null ||
            media.publishingStatus != PublishingStatus.finished);
    Future<({bool reachable, int? count})>? remoteCountFuture;
    if (shouldVerifyAniListCount) {
      final anilistId = int.tryParse(media.id.substring('anilist:'.length));
      if (anilistId != null) {
        remoteCountFuture = _anilistSource
            .fetchChapterCountStatus(anilistId)
            .timeout(
              const Duration(milliseconds: 1800),
              onTimeout: () => (reachable: false, count: null),
            )
            .catchError((_) => (reachable: false, count: null));
      }
    }

    final boundMatchedUrlHost = _normalizedHost(forcedMatchedUrl);
    MahomiChallengeException? challengeError;
    MahomiSourceException? keyRotationError;
    MahomiLanguageUnavailableException? languageError;
    Object? firstError;

    Future<MahomiLoadResult?> trySource(String sourceId) async {
      // Only reuse a bound match on the source that produced it. If we cannot
      // identify that source (no explicit source and no matched URL host),
      // fall back to a fresh search instead of guessing on another source.
      final useForcedMatch =
          forcedMatchedId != null &&
          forcedMatchedId.isNotEmpty &&
          ((forcedSourceId != null && sourceId == forcedSourceId) ||
              (forcedSourceId == null &&
                  boundMatchedUrlHost != null &&
                  _sourceHostsFor(sourceId).contains(boundMatchedUrlHost)));
      try {
        final result = await _loadChaptersFromSource(
          media,
          sourceId: sourceId,
          language: language,
          confirmedAniListCount: confirmedAniListCount,
          preferredScanlator: preferredScanlator,
          stickToScanlator: stickToScanlator,
          forcedMatchedId: useForcedMatch ? forcedMatchedId : null,
          forcedMatchedUrl: useForcedMatch ? forcedMatchedUrl : null,
          forcedMatchedSlug: useForcedMatch ? forcedMatchedSlug : null,
          forcedMatchedTitle: useForcedMatch ? forcedMatchedTitle : null,
        );
        if (result.chapters.isNotEmpty) return result;
        firstError ??= StateError(
          'No chapters returned by ${_sourceDisplayName(sourceId)}.',
        );
      } on MahomiChallengeException catch (e) {
        challengeError ??= e;
      } on MahomiLanguageUnavailableException catch (e) {
        languageError ??= e;
      } on MahomiSourceException catch (e) {
        if (e.isKeyRotation) {
          keyRotationError ??= e;
        } else {
          firstError ??= e;
        }
      } catch (e) {
        firstError ??= e;
      }
      return null;
    }

    // Hedged source dispatch: start the primary source immediately, and if it
    // hasn't finished within 1.4s, launch the next candidate in parallel —
    // rescheduling the hedge timer on each launch so a pair of stalled sources
    // never blocks healthy fallbacks behind them.
    MahomiLoadResult? winningResult;
    if (candidates.length == 1) {
      winningResult = await trySource(candidates.first);
    } else {
      final completer = Completer<MahomiLoadResult?>();
      var remaining = candidates.length;
      var cancelled = false;
      var nextIndex = 0;
      Timer? hedgeTimer;
      late void Function() launchNext;

      void scheduleHedge() {
        hedgeTimer?.cancel();
        if (cancelled || completer.isCompleted || nextIndex >= candidates.length) {
          return;
        }
        hedgeTimer = Timer(const Duration(milliseconds: 1400), () {
          if (!cancelled && !completer.isCompleted) {
            launchNext();
          }
        });
      }

      launchNext = () {
        if (cancelled || nextIndex >= candidates.length) return;
        final sourceId = candidates[nextIndex++];
        scheduleHedge();
        trySource(sourceId).then((res) {
          remaining--;
          if (res != null && !completer.isCompleted) {
            cancelled = true;
            hedgeTimer?.cancel();
            completer.complete(res);
            return;
          }
          if (remaining == 0 && !completer.isCompleted) {
            hedgeTimer?.cancel();
            completer.complete(null);
            return;
          }
          if (!cancelled) launchNext();
        }, onError: (Object e) {
          remaining--;
          firstError ??= e;
          if (remaining == 0 && !completer.isCompleted) {
            hedgeTimer?.cancel();
            completer.complete(null);
            return;
          }
          if (!cancelled) launchNext();
        });
      };

      launchNext();
      winningResult = await completer.future;
      hedgeTimer?.cancel();
    }

    if (winningResult != null) {
      if (remoteCountFuture != null) {
        final remote = await remoteCountFuture;
        if (remote.reachable) {
          if (remote.count != null && remote.count! > 0) {
            return MahomiLoadResult(
              source: winningResult.source,
              chapters: winningResult.chapters,
              language: winningResult.language,
              availableLanguages: winningResult.availableLanguages,
              scanlators: winningResult.scanlators,
              matchedId: winningResult.matchedId,
              matchedTitle: winningResult.matchedTitle,
              matchedUrl: winningResult.matchedUrl,
              matchedSlug: winningResult.matchedSlug,
              primaryScanlator: winningResult.primaryScanlator,
              primaryScanlatorMaxChapter:
                  winningResult.primaryScanlatorMaxChapter,
              continuationScanlators: winningResult.continuationScanlators,
              scanlatorChapterCounts: winningResult.scanlatorChapterCounts,
              confirmedChapterCount: remote.count,
              sourceChapterCount: winningResult.sourceChapterCount,
              chapterCountFromSource: false,
              confirmedByAniList: true,
              anilistConfirmedNoCount: false,
            );
          }
          if (winningResult.sourceChapterCount != null &&
              winningResult.sourceChapterCount! > 0) {
            return MahomiLoadResult(
              source: winningResult.source,
              chapters: winningResult.chapters,
              language: winningResult.language,
              availableLanguages: winningResult.availableLanguages,
              scanlators: winningResult.scanlators,
              matchedId: winningResult.matchedId,
              matchedTitle: winningResult.matchedTitle,
              matchedUrl: winningResult.matchedUrl,
              matchedSlug: winningResult.matchedSlug,
              primaryScanlator: winningResult.primaryScanlator,
              primaryScanlatorMaxChapter:
                  winningResult.primaryScanlatorMaxChapter,
              continuationScanlators: winningResult.continuationScanlators,
              scanlatorChapterCounts: winningResult.scanlatorChapterCounts,
              confirmedChapterCount: winningResult.sourceChapterCount,
              sourceChapterCount: winningResult.sourceChapterCount,
              chapterCountFromSource: true,
              confirmedByAniList: false,
              anilistConfirmedNoCount: true,
            );
          }
        }
      }
      return winningResult;
    }

    // Only surface a challenge/key/error once no other source succeeded.
    final chErr = challengeError;
    if (chErr != null) throw chErr;
    final keyErr = keyRotationError;
    if (keyErr != null) throw keyErr;
    final langErr = languageError;
    if (langErr != null) throw langErr;
    final err = firstError;
    if (err != null) throw err;
    throw StateError(
      'No results found for "${media.title}". Try picking manually.',
    );
  }

}
