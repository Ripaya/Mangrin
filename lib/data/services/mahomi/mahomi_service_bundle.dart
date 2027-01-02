part of '../mahomi_service.dart';

/// Bundle loading/refresh, signing-key self-healing, cookie/UA sync,
/// WebView challenge handling, and failure classification for [MahomiService].
extension MahomiServiceBundleX on MahomiService {
  Future<void> clearAllCookies() async {
    await _cookieStore.clear();
    await NativeWebViewService.instance.clearCookies();
    _userAgentOverride = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(MahomiService._userAgentOverrideStorageKey);
    } catch (_) {}
    _notify();
  }

  Future<void> _initUserAgentOverride() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(MahomiService._userAgentOverrideStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        _userAgentOverride = raw;
      }
    } catch (_) {}
  }

  Future<void> _persistUserAgentOverride(String userAgent) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(MahomiService._userAgentOverrideStorageKey, userAgent);
    } catch (_) {}
  }

  String get _effectiveUserAgent =>
      (_userAgentOverride != null && _userAgentOverride!.isNotEmpty)
      ? _userAgentOverride!
      : MangrinBridgeNetwork.defaultBrowserUserAgent;

  Map<String, dynamic>? _sourceConfigEntryFor(String sourceId) {
    final cfgRaw = activeBundle?.configs['sources'];
    List? entries;
    if (cfgRaw is Map && cfgRaw['sources'] is List) {
      entries = cfgRaw['sources'] as List;
    } else if (cfgRaw is List) {
      entries = cfgRaw;
    }
    if (entries == null) return null;
    for (final entry in entries) {
      if (entry is Map &&
          (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                  ?.toString()
                  .trim() ==
              sourceId) {
        return Map<String, dynamic>.from(entry);
      }
    }
    return null;
  }

  SourceKeySpec? _keySpecFor(String sourceId) {
    final entry = _sourceConfigEntryFor(sourceId);
    if (entry == null) return null;
    return SourceKeySpec.fromSourceConfig(entry);
  }

  SelfHealingSourceKeyProvider _keyProviderFor(String sourceId) {
    return _keyProviders.putIfAbsent(
      sourceId,
      () => SelfHealingSourceKeyProvider(
        sourceId: sourceId,
        originGetter: () => _publicOriginFor(sourceId),
        specGetter: () => _keySpecFor(sourceId),
        headersGetter: () => {'User-Agent': _effectiveUserAgent},
        bundleLoader: _bundleLoader,
        store: _keyStore,
        extractor: _keyExtractor,
        onKeysUpdated: (id, _) {
          _keysRotatedUntil.remove(id);
          final current = _statuses[id];
          if (current != null && (current.blocked || current.lastError != null)) {
            _statuses[id] = current.copyWith(blocked: false, clearError: true);
          }
          _notify();
        },
      ),
    );
  }

  /// Whether [sourceId] uses ephemeral request-signing/decryption keys.
  bool sourceRequiresKeys(String sourceId) {
    final entry = _sourceConfigEntryFor(sourceId);
    if (entry != null) {
      if (entry['requires_keys'] == true) return true;
      if (entry['key_spec'] is Map) return true;
      if (entry['requires_keys'] == false) return false;
    }
    return activeBundle?.keysFor(sourceId) != null;
  }

  /// Returns current on-device vs bundle signing key status for [sourceId].
  SourceKeyStatus keyStatusForSource(String sourceId) {
    final requires = sourceRequiresKeys(sourceId);
    final provider = _keyProviders[sourceId] ??
        (requires ? _keyProviderFor(sourceId) : null);
    if (provider == null) {
      return SourceKeyStatus(sourceId: sourceId, requiresKeys: false);
    }
    return provider.statusSnapshot(requiresKeys: requires);
  }

  /// Creates fresh signing keys for [sourceId] directly from its live origin
  /// on-device, persists them atomically, and clears any key-rotation cooldown.
  Future<SourceKeyRecord> regenerateKeysForSource(String sourceId) async {
    await ensureBundleLoaded();
    final provider = _keyProviderFor(sourceId);
    try {
      return await provider.generateLocalOnly();
    } catch (e) {
      final mapped = _mapSourceFailure(e, sourceId, _publicOriginFor(sourceId));
      if (mapped is MahomiChallengeException) {
        _markBlocked(sourceId, mapped.message);
        throw mapped;
      }
      if (identical(mapped, e)) rethrow;
      throw mapped;
    }
  }

  /// Removes all locally generated source signing keys from disk and memory.
  Future<void> clearGeneratedSourceKeys() async {
    await _keyStore.clearAll();
    for (final provider in _keyProviders.values) {
      provider.clearMemoryCache();
    }
    _notify();
  }

  MangafireClient _clientFor(String sourceId) {
    final targetOrigin = _originFor(sourceId);
    if (targetOrigin.isEmpty) {
      throw StateError(
        'No origin URL configured for source "$sourceId" in Mahomi bundle.',
      );
    }
    final cacheKey = '$sourceId|$targetOrigin|$_effectiveUserAgent';
    if (_clientInstance == null || _activeClientCacheKey != cacheKey) {
      _activeClientCacheKey = cacheKey;
      _clientInstance = MangafireClient(
        origin: targetOrigin,
        http: _http,
        keyProvider: _keyProviderFor(sourceId),
        headers: {'User-Agent': _effectiveUserAgent},
      );
    }
    return _clientInstance!;
  }

  MahomiAdapterClient _adapterFor(String sourceId) {
    final normalized = sourceId.trim().toLowerCase();
    final cfgRaw = activeBundle?.configs['sources'];
    String? adapterName;
    if (cfgRaw is Map) {
      final list = cfgRaw['sources'];
      if (list is List) {
        for (final entry in list) {
          if (entry is Map && entry['id']?.toString().trim() == sourceId) {
            adapterName = entry['adapter']?.toString().trim().toLowerCase();
            break;
          }
        }
      }
    }
    final kind = adapterName ?? normalized;
    if (kind == 'mangaball') {
      return MangaballAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    if (kind == 'mangadex') {
      return MangadexAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    if (kind == 'fanfox') {
      return FanfoxAdapterClient(
        origin: _publicOriginFor(sourceId),
        http: _http,
        userAgentGetter: () => _effectiveUserAgent,
      );
    }
    return MangafireAdapterClient(_clientFor(sourceId));
  }

  /// Loads cached `bundle.json` once without network calls so offline startup
  /// immediately uses the last valid bundle.
  Future<MahomiBundle?> ensureBundleLoaded() {
    return _loadBundleFuture ??= () async {
      await _initUserAgentOverride();
      final cached = await _bundleLoader.loadCached();
      if (cached != null) {
        _applyBundle(cached);
      }
      await _preloadLocalSourceKeys();
      return cached;
    }();
  }

  Future<void> _preloadLocalSourceKeys() async {
    var loadedAny = false;
    final ids = <String>{
      for (final id in _statuses.keys)
        if (sourceRequiresKeys(id)) id,
      if (activeBundle != null) ...activeBundle!.keys.keys,
    };
    for (final id in ids) {
      final rec = await _keyProviderFor(id).loadLocalCached();
      if (rec != null) loadedAny = true;
    }
    if (loadedAny) _notify();
  }

  /// Checks for a newer `bundle.json` only when the light check interval elapsed.
  Future<BundleRefreshResult> checkForBundleUpdateIfDue() async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(
      force: false,
      respectInterval: true,
    );
    // onBundleUpdated already calls _applyBundle when res.updated is true.
    if (!res.updated) {
      _notify();
    }
    return res;
  }

  /// Manually forces a fresh check against the configured Google Drive share link.
  ///
  /// Forced refreshes are single-flight: concurrent calls share one in-flight
  /// refresh instead of each hitting the network.
  Future<BundleRefreshResult> refreshBundle({bool force = true}) async {
    if (force) {
      return _refreshBundleSingleFlight();
    }
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(force: false);
    if (!res.updated) {
      _notify();
    }
    return res;
  }

  Future<BundleRefreshResult> _refreshBundleSingleFlight() {
    final existing = _forcedRefreshInFlight;
    if (existing != null) return existing;
    final future = _performForcedBundleRefresh();
    _forcedRefreshInFlight = future;
    future.whenComplete(() {
      if (identical(_forcedRefreshInFlight, future)) {
        _forcedRefreshInFlight = null;
      }
    });
    return future;
  }

  Future<BundleRefreshResult> _performForcedBundleRefresh() async {
    await ensureBundleLoaded();
    final res = await _bundleLoader.refresh(force: true);
    if (!res.updated) {
      _notify();
    }
    return res;
  }

  /// Runs [operation]; if it fails with a key rotation error, refreshes the
  /// bundle once (single-flight) and retries [operation] exactly once.
  Future<T> _withKeyRotationRecovery<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on MahomiSourceException catch (e) {
      if (!e.isKeyRotation) rethrow;
      await _refreshBundleSingleFlight();
      // The refreshed bundle may not have registered a new signature yet;
      // clear key cooldowns so the single retry can reach the sources again.
      _keysRotatedUntil.clear();
      return await operation();
    }
  }

  String _humanizeSourceId(String raw) {
    return raw
        .split(RegExp(r'[-_\s]+'))
        .where((p) => p.isNotEmpty)
        .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
        .join(' ');
  }

  String _bundleCacheSignature(MahomiBundle? bundle) {
    if (bundle == null) return 'none';
    var keysPart = '';
    try {
      keysPart = jsonEncode(bundle.keys);
    } catch (_) {
      keysPart = '';
    }
    final origins = (_statuses.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key)))
        .map((e) => '${e.key}=${e.value.origin}')
        .join(',');
    return '${bundle.bundleVersion}|${bundle.updatedAt}|$origins|$keysPart';
  }

  void _applyBundle(MahomiBundle bundle) {
    final mfReason = bundle.killSwitches.reason;
    final statusSources = bundle.status['sources'];
    final statusMap = statusSources is Map
        ? Map<String, dynamic>.from(statusSources)
        : const <String, dynamic>{};
    final configSourcesRaw = bundle.configs['sources'];
    final configSourcesMap = <String, Map<String, dynamic>>{};
    // Bundle configs.sources is {schema_version, description, rate_limit, sources: [...]}
    // not a flat map; extract the actual source entries from the nested 'sources' array.
    if (configSourcesRaw is Map) {
      final sourcesList = configSourcesRaw['sources'] as List?;
      if (sourcesList is List) {
        for (final entry in sourcesList) {
          if (entry is Map) {
            final id = (entry['id'] ?? entry['source_id'] ?? entry['provider'])
                ?.toString()
                .trim();
            if (id != null && id.isNotEmpty) {
              configSourcesMap[id] = Map<String, dynamic>.from(entry);
            }
          }
        }
      }
    } else if (configSourcesRaw is List) {
      for (final item in configSourcesRaw) {
        if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final id = (m['id'] ?? m['source_id'] ?? m['provider'])
              ?.toString()
              .trim();
          if (id != null && id.isNotEmpty) configSourcesMap[id] = m;
        }
      }
    }
    final bySourceScores = bundle.scores['by_source'] is Map
        ? Map<String, dynamic>.from(bundle.scores['by_source'] as Map)
        : const <String, dynamic>{};

    // Collect every source dynamically announced by the Mahomi bundle.
    final discoveredIds = <String>{
      ...statusMap.keys.map((k) => k.toString()),
      ...configSourcesMap.keys,
      ...bundle.domainOverrides.keys,
      ...bundle.keys.keys.map((k) => k.toString()),
      ...bySourceScores.keys.map((k) => k.toString()),
    };
    for (final dt in MahomiService.dataTypes) {
      for (final entry in bundle.rankingFor(dt)) {
        if (entry.source.isNotEmpty) discoveredIds.add(entry.source);
      }
    }

    final previous = Map<String, MahomiSourceStatus>.from(_statuses);
    _statuses.clear();

    for (final id in discoveredIds) {
      if (id.trim().isEmpty) continue;
      final existing = previous[id];
      final st = statusMap[id] is Map
          ? Map<String, dynamic>.from(statusMap[id] as Map)
          : const <String, dynamic>{};
      final cfg = configSourcesMap[id] ?? const <String, dynamic>{};
      final keyEntry = bundle.keysFor(id) ?? const <String, dynamic>{};
      final ov = bundle.domainOverrideFor(id);

      final name =
          (st['display_name'] ??
                  st['name'] ??
                  cfg['display_name'] ??
                  cfg['name'] ??
                  existing?.name ??
                  _humanizeSourceId(id))
              .toString()
              .trim();

      final origin =
          (ov?.apiOrigin ??
                  ov?.origin ??
                  st['api_origin'] ??
                  st['origin'] ??
                  st['base_url'] ??
                  cfg['api_origin'] ??
                  cfg['origin'] ??
                  cfg['base_url'] ??
                  keyEntry['api_origin'] ??
                  keyEntry['origin'] ??
                  st['webview_fallback_url'] ??
                  cfg['webview_fallback_url'] ??
                  existing?.origin ??
                  '')
              .toString()
              .trim()
              .replaceAll(RegExp(r'/+$'), '');

      final version =
          (st['version'] ??
                  cfg['version'] ??
                  keyEntry['version'] ??
                  (bundle.bundleVersion.isNotEmpty
                      ? bundle.bundleVersion
                      : null))
              ?.toString()
              .trim();

      final caps = <String>{};
      final rawCaps = st['capabilities'] ?? cfg['capabilities'];
      if (rawCaps is List) {
        for (final c in rawCaps) {
          final s = c?.toString().trim();
          if (s != null && s.isNotEmpty) caps.add(s);
        }
      }
      final scoreMap = bySourceScores[id] is Map
          ? Map<String, dynamic>.from(bySourceScores[id] as Map)
          : const <String, dynamic>{};
      if (caps.isEmpty) {
        for (final dt in MahomiService.dataTypes) {
          if (scoreMap.containsKey(dt)) caps.add(dt);
        }
      }

      double? overall;
      final rawOverall = scoreMap['overall'];
      if (rawOverall is num) overall = rawOverall.toDouble();

      final disabled = bundle.isSourceDisabled(id);
      final health = disabled ? 'disabled' : (st['status'] ?? 'ok').toString();
      final blocked = existing?.blocked ?? false;

      _statuses[id] = MahomiSourceStatus(
        id: id,
        name: name.isNotEmpty ? name : _humanizeSourceId(id),
        origin: origin,
        version: (version != null && version.isNotEmpty) ? version : null,
        capabilities: caps,
        blocked: blocked,
        disabled: disabled,
        healthStatus: health,
        overallScore: overall,
        lastError: disabled
            ? (mfReason ?? 'Disabled remotely by Mahomi bundle')
            : (blocked ? existing?.lastError : null),
      );
    }

    // Compute the cache signature after _statuses reflects the new bundle's
    // origins/domain overrides so origin changes invalidate caches right away.
    final signature = _bundleCacheSignature(bundle);
    final signatureChanged = _lastBundleCacheSignature != null &&
        _lastBundleCacheSignature != signature;
    if (signatureChanged) {
      _responseCache.clearMemory();
      unawaited(_responseCache.clear());
    }
    if (signatureChanged || _lastBundleCacheSignature == null) {
      _clientInstance = null;
      _activeClientCacheKey = '';
    }
    _lastBundleCacheSignature = signature;
    _keysRotatedUntil.clear();
    unawaited(_preloadLocalSourceKeys());

    _notify();
  }

  void _ensureSourceActive(String sourceId, {required String capability}) {
    final bundle = activeBundle;
    if (bundle == null) return;
    if (!bundle.killSwitches.mahomiEnabled) {
      final reason = bundle.killSwitches.reason;
      throw StateError(
        reason != null && reason.isNotEmpty
            ? 'Mahomi is temporarily disabled: $reason'
            : 'Mahomi is temporarily disabled remotely.',
      );
    }
    if (bundle.isCapabilityDisabled(sourceId, capability)) {
      final reason = bundle.killSwitches.reason;
      throw StateError(
        reason != null && reason.isNotEmpty
            ? 'Source "$sourceId" ($capability) is disabled: $reason'
            : 'Source "$sourceId" ($capability) is temporarily disabled remotely.',
      );
    }
  }


  /// Opens the native Cloudflare/CAPTCHA WebView for [sourceId], persists
  /// captured cookies & user-agent, and clears the blocked status on success.
  Future<bool> solveChallengeForSource(String sourceId) async {
    final status =
        _statuses[sourceId] ??
        (primarySourceId != null ? _statuses[primarySourceId!] : null);
    if (status == null || (status.origin.isEmpty && activeBundle == null)) {
      return false;
    }
    // Prefer the bundle's explicit webview fallback URL when present, then
    // fall back to the user-facing origin (never an API subdomain like
    // api.mangaball.net / api.mangadex.org which returns JSON or 404).
    var webUrl = '';
    final bundle = activeBundle;
    if (bundle != null) {
      final statusSources = bundle.status['sources'];
      if (statusSources is Map && statusSources[status.id] is Map) {
        final st = statusSources[status.id] as Map;
        webUrl = (st['webview_fallback_url'] ?? '').toString().trim();
      }
      if (webUrl.isEmpty) {
        final configSources = bundle.configs['sources'];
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
                    status.id) {
              webUrl = (entry['webview_fallback_url'] ?? '').toString().trim();
              break;
            }
          }
        }
      }
    }
    if (webUrl.isEmpty) webUrl = status.origin;
    if (webUrl.isEmpty) return false;
    final parsed = Uri.tryParse(webUrl);
    if (parsed != null && parsed.host.startsWith('api.')) {
      webUrl = parsed
          .replace(host: parsed.host.substring('api.'.length))
          .toString();
    }
    // Sync cookies back for every host that belongs to this source
    // (API origin, public origin, WebView fallback) except API subdomains
    // (they never receive browser cookies and are not webview targets).
    final sourceHosts = _sourceHostsFor(status.id);
    final extraSyncUrls = <String>{
      if (webUrl.isNotEmpty) webUrl,
      ...sourceHosts
          .where((h) => h.isNotEmpty && !h.startsWith('api.'))
          .map((h) => h.contains('://') ? h : 'https://$h/'),
    }.toList();
    final result = await NativeWebViewService.instance.openWebView(
      url: webUrl,
      title: status.name,
      extraSyncUrls: extraSyncUrls,
      cookieStore: _cookieStore,
    );
    // Treat verification as solved when completed normally OR when the user
    // cleared stale cookies and earned fresh cookies inside the same session.
    final solved =
        result.completed && (!result.cleared || result.cookies.isNotEmpty);
    if (solved) {
      if (result.userAgent != null && result.userAgent!.isNotEmpty) {
        _userAgentOverride = result.userAgent;
        await _persistUserAgentOverride(result.userAgent!);
        _activeClientCacheKey = '';
      }
      _markSuccess(status.id);
    }
    return solved;
  }

  void _markBlocked(String sourceId, String message) {
    final current = _statuses[sourceId];
    if (current == null) return;
    final alreadySame = current.blocked && current.lastError == message;
    _statuses[sourceId] = current.copyWith(blocked: true, lastError: message);
    if (!alreadySame) _notify();
  }

  void _markKeysRotated(String sourceId, String message) {
    _keysRotatedUntil[sourceId] = DateTime.now().add(
      const Duration(minutes: 10),
    );
    final current = _statuses[sourceId];
    if (current != null && !current.blocked) {
      _statuses[sourceId] = current.copyWith(lastError: message);
    }
    _notify();
  }

  /// Marks a source as having rotated signing keys. Automatic on-device key
  /// generation is attempted inside [SelfHealingSourceKeyProvider.refresh]
  /// before this fallback is reached.
  void _handleKeysRotated(String sourceId, String message) {
    _markKeysRotated(sourceId, message);
  }

  void _markSuccess(String sourceId) {
    _keysRotatedUntil.remove(sourceId);
    final current = _statuses[sourceId];
    if (current == null) return;
    if (current.blocked || current.lastError != null) {
      _statuses[sourceId] = current.copyWith(blocked: false, clearError: true);
      _notify();
    }
  }

  /// Human-readable display name for [sourceId].
  String sourceDisplayName(String sourceId) => _sourceDisplayName(sourceId);

  String _sourceDisplayName(String sourceId) =>
      _statuses[sourceId]?.name ?? _humanizeSourceId(sourceId);

  String _friendlyKeyRotationMessage(String sourceId) {
    return '${_sourceDisplayName(sourceId)} signing keys expired or rotated. '
        'Refresh the Mahomi bundle in You → Sources, generate new keys, or choose another source.';
  }

  /// Maps provider errors to either a WebView challenge or a friendly
  /// keys_rotated failure. Key rotation is explicitly never converted into a
  /// Cloudflare/WebView challenge even when the HTTP status is 403/503.
  Object _mapSourceFailure(Object error, String sourceId, String fallbackUrl) {
    if (error is MahomiChallengeException) return error;
    if (error is MahomiSourceException) {
      if (error.isKeyRotation) {
        return MahomiSourceException(
          error.kind,
          _friendlyKeyRotationMessage(sourceId),
          httpStatus: error.httpStatus,
          wafBlocked: false,
          retryable: error.retryable,
          detail: error.detail,
        );
      }
      final challenge = _asChallengeException(
        error,
        sourceId: sourceId,
        fallbackUrl: fallbackUrl,
      );
      return challenge ?? error;
    }
    return _asChallengeException(
          error,
          sourceId: sourceId,
          fallbackUrl: fallbackUrl,
        ) ??
        error;
  }

  MahomiChallengeException? _asChallengeException(
    Object error, {
    required String sourceId,
    required String fallbackUrl,
  }) {
    if (error is MahomiChallengeException) return error;
    if (error is MahomiSourceException) {
      if (error.isKeyRotation) return null;
      if (error.isWaf ||
          error.needsClient ||
          error.httpStatus == 403 ||
          error.httpStatus == 503) {
        return MahomiChallengeException(
          sourceId: sourceId,
          url: fallbackUrl,
          isWaf: error.isWaf,
          message: error.isWaf
              ? 'Cloudflare / bot protection blocked Mahomi. Open WebView to verify.'
              : 'Mahomi needs verification in WebView (${error.kind}).',
        );
      }
    }
    final raw = error.toString().toLowerCase();
    if (raw.contains('cloudflare') ||
        raw.contains('captcha') ||
        raw.contains('waf_blocked') ||
        raw.contains('anti-bot') ||
        raw.contains('cf-challenge')) {
      return MahomiChallengeException(
        sourceId: sourceId,
        url: fallbackUrl,
        isWaf: true,
        message: 'Cloudflare / bot protection blocked Mahomi. Open WebView to verify.',
      );
    }
    return null;
  }

  /// Executes [error] classification and marks the source state accordingly,
  /// always throwing the mapped error. Used by source attempts that are
  /// allowed to fail over.
  Never _throwMappedSourceFailure(
    Object error,
    String sourceId,
    String fallbackUrl,
  ) {
    final mapped = _mapSourceFailure(error, sourceId, fallbackUrl);
    if (mapped is MahomiChallengeException) {
      _markBlocked(sourceId, mapped.message);
      throw mapped;
    }
    if (mapped is MahomiSourceException && mapped.isKeyRotation) {
      _handleKeysRotated(sourceId, mapped.message);
      throw mapped;
    }
    if (identical(mapped, error)) {
      throw error;
    }
    throw mapped;
  }

}
