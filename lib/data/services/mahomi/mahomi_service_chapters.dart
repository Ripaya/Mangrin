part of '../mahomi_service.dart';

/// Per-source chapter loading, episode source mapping, and page loading
/// for [MahomiService].
extension MahomiServiceChaptersX on MahomiService {
  String? _hostOfUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final host = Uri.tryParse(raw.trim())?.host.trim().toLowerCase();
    return (host == null || host.isEmpty) ? null : host;
  }

  Future<MahomiLoadResult> _loadChaptersFromSource(
    MediaItem media, {
    required String sourceId,
    required String language,
    int? confirmedAniListCount,
    String? preferredScanlator,
    bool stickToScanlator = false,
    String? forcedMatchedId,
    String? forcedMatchedUrl,
    String? forcedMatchedSlug,
    String? forcedMatchedTitle,
  }) async {
    _ensureSourceActive(sourceId, capability: 'chapters');
    final client = _adapterFor(sourceId);
    final sourceOrigin = _originFor(sourceId);
    await _cookieStore.load();

    String? matchedId = forcedMatchedId;
    String? matchedSlug = forcedMatchedSlug;
    String? matchedUrl = forcedMatchedUrl;
    String? matchedTitle = forcedMatchedTitle;

    if (matchedId == null || matchedId.isEmpty) {
      final candidates = await _searchSourceCandidates(
        media,
        sourceId: sourceId,
        expectedChapterCount: confirmedAniListCount,
      );
      if (candidates.isEmpty) {
        throw StateError(
          'No results found for "${media.title}". Try picking manually.',
        );
      }
      final best = candidates.first;
      if (best.score < 32) {
        throw StateError(
          'Uncertain match for "${media.title}". Tap to pick manually.',
        );
      }
      matchedId = best.id;
      matchedSlug = best.slug;
      matchedUrl = best.url;
      matchedTitle = best.title;
    }

    List<Map<String, dynamic>> rawChapters;
    try {
      final chaptersRes = await client
          .getChapters(
            matchedId,
            language: language,
            pageLimit: 200,
            maxPages: 25,
          )
          .timeout(const Duration(seconds: 12));
      _markSuccess(sourceId);
      rawChapters = chaptersRes.items;
    } catch (e) {
      _throwMappedSourceFailure(e, sourceId, matchedUrl ?? sourceOrigin);
    }

    // If default language had zero chapters, probe title metadata for available
    // languages so the user can pick a fallback for this title only.
    if (rawChapters.isEmpty) {
      final available = <String>[];
      try {
        final meta = await client
            .getMetadata(matchedId)
            .timeout(const Duration(seconds: 6));
        final langs = meta.item?['languages'];
        if (langs is List) {
          for (final l in langs) {
            final code = l.toString().trim().toLowerCase();
            if (code.isNotEmpty && !available.contains(code)) {
              available.add(code);
            }
          }
        }
      } catch (_) {}
      // Also probe common English fallback if not already requested.
      if (language != 'en' && available.isEmpty) {
        try {
          final enRes = await client
              .getChapters(
                matchedId,
                language: 'en',
                pageLimit: 10,
                maxPages: 1,
              )
              .timeout(const Duration(seconds: 6));
          if (enRes.items.isNotEmpty) available.add('en');
        } catch (_) {}
      }
      throw MahomiLanguageUnavailableException(
        requestedLanguage: language,
        availableLanguages: available,
        matchedId: matchedId,
        matchedSlug: matchedSlug,
        matchedUrl: matchedUrl,
        matchedTitle: matchedTitle,
      );
    }

    // Normalize scanlator names across sources so sorting and grouping work
    // identically for MangaFire, MangaBall, MangaDex, and FanFox.
    final normalizedRawChapters = rawChapters.map((raw) {
      final scan = extractScanlatorName(raw);
      if (scan != null && raw['scanlator'] != scan) {
        return <String, dynamic>{...raw, 'scanlator': scan};
      }
      return raw;
    }).toList();

    final availableLangs = availableChapterLanguages(normalizedRawChapters);
    if (!availableLangs.contains(language)) {
      availableLangs.insert(0, language);
    }

    // Filter to language first, analyze scanlator coverage so we ALWAYS pick
    // the scanlator with the most chapters (and detect continuation groups).
    final langFiltered = normalizedRawChapters.where((raw) {
      final lang = raw['language']?.toString().trim().toLowerCase();
      if (lang == null || lang.isEmpty) return true;
      return lang == language || lang.startsWith('$language-');
    }).toList();

    final continuity = analyzeScanlatorContinuity(
      langFiltered.isNotEmpty ? langFiltered : normalizedRawChapters,
      preferredScanlator: preferredScanlator,
    );
    final chosenPrimary = continuity.primaryScanlator;

    // If user chose to strictly stick to their scanlator, exclude chapters
    // only uploaded by other groups beyond their limit.
    final dedupeInput =
        (stickToScanlator && chosenPrimary != null && chosenPrimary.isNotEmpty)
        ? (langFiltered.isNotEmpty ? langFiltered : normalizedRawChapters)
              .where((raw) {
                final s = (extractScanlatorName(raw) ?? '').trim();
                return s.isEmpty ||
                    s.toLowerCase() == chosenPrimary.toLowerCase();
              })
              .toList()
        : normalizedRawChapters;

    final deduped = dedupeChaptersByNumber(
      dedupeInput,
      language: language,
      preferredScanlator: preferredScanlator ?? chosenPrimary,
    );

    final sortedScanlators = availableScanlatorsForLanguage(
      normalizedRawChapters,
      language: language,
    );

    final baseUrl = (matchedUrl != null && matchedUrl.isNotEmpty)
        ? matchedUrl.replaceAll(RegExp(r'/$'), '')
        : '$sourceOrigin/title/$matchedId${matchedSlug != null && matchedSlug.isNotEmpty ? '-$matchedSlug' : ''}';

    int? sourceMaxChapter;
    final chapters = deduped.map((raw) {
      final id = raw['id']?.toString() ?? '';
      final number = raw['number']?.toString() ?? '';
      final numVal = parseChapterValue(
        number,
        fallbackText: raw['name']?.toString(),
      );
      if (numVal != null && numVal > 0) {
        final floored = numVal.floor();
        if (sourceMaxChapter == null || floored > sourceMaxChapter!) {
          sourceMaxChapter = floored;
        }
      }
      final name = raw['name']?.toString();
      final scanlator = raw['scanlator']?.toString();
      final label = (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : (number.isNotEmpty ? 'Chapter $number' : 'Chapter');
      final chapterUrl = id.isNotEmpty ? '$baseUrl/chapter/$id' : baseUrl;
      final altScans = raw['alt_scanlators'] is List
          ? (raw['alt_scanlators'] as List)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList(growable: false)
          : const <String>[];
      return DEpisode(
        episodeNumber: number,
        name: label,
        url: chapterUrl,
        scanlator: scanlator,
        language: raw['language']?.toString().trim().toLowerCase() ?? language,
        dateUpload:
            (raw['updated_at'] ?? raw['created_at'] ?? raw['date_upload'])
                ?.toString(),
        altScanlators: altScans,
      );
    }).toList();

    final effectiveSourceCount =
        (sourceMaxChapter != null && sourceMaxChapter! > 0)
        ? sourceMaxChapter
        : (chapters.isNotEmpty ? chapters.length : null);
    final fromSource =
        confirmedAniListCount == null &&
        effectiveSourceCount != null &&
        effectiveSourceCount > 0;
    final finalChapterCount = fromSource
        ? effectiveSourceCount
        : confirmedAniListCount;

    return MahomiLoadResult(
      source: createMahomiSource(sourceId: sourceId),
      chapters: chapters,
      language: language,
      availableLanguages: availableLangs,
      scanlators: sortedScanlators,
      matchedId: matchedId,
      matchedTitle: matchedTitle,
      matchedUrl: matchedUrl,
      matchedSlug: matchedSlug,
      primaryScanlator: chosenPrimary,
      primaryScanlatorMaxChapter: continuity.primaryMaxChapter,
      continuationScanlators: continuity.continuationScanlators,
      scanlatorChapterCounts: continuity.chapterCounts,
      confirmedChapterCount: finalChapterCount,
      sourceChapterCount: effectiveSourceCount,
      chapterCountFromSource: fromSource,
    );
  }


  String? _normalizedHost(String? raw) {
    final host = _hostOfUrl(raw);
    if (host == null) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// All hostnames that belong to [sourceId]: API origin, public origin,
  /// WebView fallback, domain override, and the bundle source config.
  Set<String> _sourceHostsFor(String sourceId) {
    final hosts = <String>{};
    void add(String? raw) {
      final host = _normalizedHost(raw);
      if (host != null && host.isNotEmpty) hosts.add(host);
    }

    add(_originFor(sourceId));
    add(_publicOriginFor(sourceId));
    add(_statuses[sourceId]?.origin);
    final ov = activeBundle?.domainOverrideFor(sourceId);
    add(ov?.apiOrigin);
    add(ov?.origin);
    final statusSources = activeBundle?.status['sources'];
    if (statusSources is Map && statusSources[sourceId] is Map) {
      final st = statusSources[sourceId] as Map;
      add(st['api_origin']?.toString());
      add(st['origin']?.toString());
      add(st['base_url']?.toString());
      add(st['webview_fallback_url']?.toString());
    }
    final configSources = activeBundle?.configs['sources'];
    List? entries;
    if (configSources is Map && configSources['sources'] is List) {
      entries = configSources['sources'] as List;
    } else if (configSources is List) {
      entries = configSources;
    }
    if (entries != null) {
      for (final entry in entries) {
        if (entry is Map &&
            (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                    ?.toString()
                    .trim() ==
                sourceId) {
          add(entry['api_origin']?.toString());
          add(entry['origin']?.toString());
          add(entry['base_url']?.toString());
          add(entry['webview_fallback_url']?.toString());
          break;
        }
      }
    }
    return hosts;
  }

  /// Resolves which source owns [episode] by matching the chapter URL host
  /// against each configured source origin/domain override. This keeps page
  /// loading pinned to the source that produced the chapters instead of the
  /// current global primary source.
  String? _sourceIdForEpisode(DEpisode episode, {String? explicitSourceId}) {
    if (explicitSourceId != null &&
        explicitSourceId.isNotEmpty &&
        _statuses.containsKey(explicitSourceId)) {
      return explicitSourceId;
    }
    final host = _normalizedHost(episode.url);
    if (host != null) {
      for (final id in _statuses.keys) {
        if (id == MahomiService.anilistMetadataId) continue;
        if (_sourceHostsFor(id).contains(host)) return id;
      }
    }
    return null;
  }

  /// Public entry point for loading a chapter's page URLs.
  ///
  /// If the first attempt fails because Mahomi signing keys rotated, the
  /// bundle is refreshed once (single-flight) and the operation is retried
  /// once.
  Future<List<PageUrl>> getChapterPages(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
    bool forceRefresh = false,
  }) {
    return _withKeyRotationRecovery(
      () => _getChapterPagesImpl(
        episode,
        prefs: prefs,
        sourceId: sourceId,
        forceRefresh: forceRefresh,
      ),
    );
  }

  Future<List<PageUrl>> _getChapterPagesImpl(
    DEpisode episode, {
    AppPreferencesRepository? prefs,
    String? sourceId,
    bool forceRefresh = false,
  }) async {
    await ensureBundleLoaded();
    if (_statuses.isEmpty && isBundleConfigured) {
      await refreshBundle(force: false);
    }
    final resolvedSourceId =
        _sourceIdForEpisode(episode, explicitSourceId: sourceId) ??
        _requireSourceId('pages', prefs: prefs);
    _ensureSourceActive(resolvedSourceId, capability: 'pages');
    final client = _adapterFor(resolvedSourceId);
    final sourceOrigin = _originFor(resolvedSourceId);
    await _cookieStore.load();
    final chapterId = MahomiService.extractChapterId(episode.url ?? episode.episodeNumber);
    if (chapterId.isEmpty) {
      throw StateError('Invalid Mahomi chapter ID');
    }
    final cacheKey = [
      _bundleCacheSignature(activeBundle),
      resolvedSourceId,
      chapterId,
    ].join('\u0001');
    List<String>? rawUrls;
    if (!forceRefresh) {
      rawUrls = decodeMahomiPageUrls(
        await _responseCache.get(MahomiService._pagesCacheNamespace, cacheKey),
      );
    }
    if (rawUrls == null) {
      Future<List<String>> fetchPages() async {
        try {
          final res = await client
              .getPages(chapterId)
              .timeout(const Duration(seconds: 22));
          _markSuccess(resolvedSourceId);
          return res.items
              .map((p) => (p['url'] ?? '').toString().trim())
              .where(
                (u) => u.startsWith('https://') || u.startsWith('http://'),
              )
              .toList(growable: false);
        } catch (e) {
          _throwMappedSourceFailure(
            e,
            resolvedSourceId,
            episode.url ?? sourceOrigin,
          );
        }
      }

      final pending = _inFlightPages[cacheKey];
      if (pending != null && !forceRefresh) {
        rawUrls = await pending;
      } else {
        final future = fetchPages();
        _inFlightPages[cacheKey] = future;
        try {
          final fetched = await future;
          if (fetched.isNotEmpty) {
            await _responseCache.put(
              MahomiService._pagesCacheNamespace,
              cacheKey,
              fetched,
              ttl: MahomiService.pagesCacheTtl,
            );
          }
          rawUrls = fetched;
        } finally {
          if (identical(_inFlightPages[cacheKey], future)) {
            _inFlightPages.remove(cacheKey);
          }
        }
      }
    }
    final referer = _refererFor(resolvedSourceId);
    final sourceHosts = _sourceHostsFor(resolvedSourceId);
    final sourceCookie = _cookieStore.cookieHeaderForUrl(sourceOrigin);
    final baseHeaders = <String, String>{
      if (referer.isNotEmpty) 'Referer': referer,
      'User-Agent': _effectiveUserAgent,
      'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    };
    return rawUrls.map((u) {
      final pageHost = _normalizedHost(u);
      final sameSource =
          pageHost != null &&
          sourceHosts.any((h) => pageHost == h || pageHost.endsWith('.$h'));
      final headers = <String, String>{
        ...baseHeaders,
        if (sameSource && sourceCookie != null && sourceCookie.isNotEmpty)
          'Cookie': sourceCookie,
      };
      return PageUrl(u, headers: headers);
    }).toList();
  }
}
