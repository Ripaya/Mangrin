import 'dart:async';
import 'dart:convert';

import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../models/media_item.dart';
import 'nostr_relay_client.dart';
import 'vote_alias_resolver.dart';
import 'vote_event_codec.dart';
import 'vote_models.dart';

/// On-demand Nostr voting service for Mangrin content pages.
///
/// Key guarantees:
/// - Silent, locally persisted Nostr keypair signed via [NostrLocalKeySigner]
///   (no login, no signup).
/// - Zero startup network connections and no global `votes.json` file.
/// - Queries relays lazily only when a user opens a content view screen.
/// - Publishes custom addressable kind `31700` with light NIP-13 PoW
///   (`8..12` bits), falling back cleanly to NIP-25 kind `17` + NIP-09 kind `5`
///   deletion on unvote if target relays reject kind `31700`.
/// - Caches per-title tallies locally for [cacheTtl] and supports optimistic UI
///   updates with rollback on publish failure.
class NostrVoteService extends ChangeNotifier {
  NostrVoteService({
    this._prefs,
    VoteRelayTransport? transport,
    VoteAliasResolver? aliasResolver,
    List<String>? relays,
    this.cacheTtl = const Duration(minutes: 4),
    this.powBits = AppConstants.nostrVotePowBits,
    DateTime Function()? clock,
    this.verifySignatures = true,
  })  : _transport = transport ?? DefaultVoteRelayTransport(),
        _aliasResolver = aliasResolver ?? VoteAliasResolver(),
        _relays = List<String>.from(relays ?? AppConstants.defaultNostrRelays),
        _clock = clock ?? DateTime.now;

  static final NostrVoteService _defaultShared = NostrVoteService();
  static NostrVoteService? _sharedOverride;
  static NostrVoteService get shared => _sharedOverride ?? _defaultShared;

  @visibleForTesting
  static void setSharedForTesting(NostrVoteService? override) {
    _sharedOverride = override;
  }

  SharedPreferences? _prefs;
  final VoteRelayTransport _transport;
  final VoteAliasResolver _aliasResolver;
  List<String> _relays;
  final Duration cacheTtl;
  final int powBits;
  final DateTime Function() _clock;
  final bool verifySignatures;

  bool _loaded = false;
  Future<void>? _loadFuture;
  NostrKeyPairs? _keyPairs;
  NostrLocalKeySigner? _signer;

  final Map<String, VoteTally> _tallyCache = {};
  final Map<String, LocalVoteRecord> _localVotes = {};
  final Set<String> _publishingIds = {};

  /// Whether relays explicitly rejected kind `31700` during this session,
  /// causing fallback to NIP-25 kind `17` + NIP-09 kind `5`.
  bool _kind31700RejectedByRelays = false;
  bool get usingKind17Fallback => _kind31700RejectedByRelays;

  /// Last per-relay acknowledgement map captured for diagnostics/reporting.
  Map<String, RelayAck> _lastPublishAcks = const {};
  Map<String, RelayAck> get lastPublishAcks =>
      Map.unmodifiable(_lastPublishAcks);

  List<String> get relays => List.unmodifiable(_relays);

  bool isPublishing(String mediaId) => _publishingIds.contains(mediaId);

  /// Loads persisted local keypair, relay list override, cached tallies, and
  /// local vote states. Performs ZERO network connections.
  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();

      final savedRelays =
          _prefs!.getStringList(AppConstants.nostrRelaysStorageKey);
      if (savedRelays != null && savedRelays.isNotEmpty) {
        final cleaned = _sanitizeRelays(savedRelays);
        if (cleaned.isNotEmpty) {
          _relays = cleaned;
        }
      }

      final savedPrivKey =
          _prefs!.getString(AppConstants.nostrPrivateKeyStorageKey);
      if (savedPrivKey != null &&
          NostrKeyPairs.isValidPrivateKey(savedPrivKey)) {
        _keyPairs = NostrKeyPairs(private: savedPrivKey);
      } else {
        _keyPairs = NostrKeyPairs.generate();
        await _prefs!.setString(
          AppConstants.nostrPrivateKeyStorageKey,
          _keyPairs!.private,
        );
      }
      _signer = NostrLocalKeySigner(_keyPairs!);

      final rawCache =
          _prefs!.getString(AppConstants.nostrVoteCacheStorageKey);
      if (rawCache != null && rawCache.isNotEmpty) {
        final decoded = jsonDecode(rawCache);
        if (decoded is Map) {
          _tallyCache.clear();
          for (final entry in decoded.entries) {
            final tally = VoteTally.fromJson(entry.value);
            if (tally != null) {
              _tallyCache[entry.key.toString()] = tally;
            }
          }
        }
      }

      final rawLocal =
          _prefs!.getString(AppConstants.nostrLocalVotesStorageKey);
      if (rawLocal != null && rawLocal.isNotEmpty) {
        final decoded = jsonDecode(rawLocal);
        if (decoded is Map) {
          _localVotes.clear();
          for (final entry in decoded.entries) {
            final rec = LocalVoteRecord.fromJson(
              entry.key.toString(),
              entry.value,
            );
            if (rec != null) {
              _localVotes[rec.mediaId] = rec;
            }
          }
        }
      }
    } catch (_) {
      // Ensure an in-memory identity exists even if storage throws.
      if (_keyPairs == null) {
        _keyPairs = NostrKeyPairs.generate();
        _signer = NostrLocalKeySigner(_keyPairs!);
      }
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Future<({NostrKeyPairs keyPairs, NostrLocalKeySigner signer})>
      _ensureIdentity() async {
    if (!_loaded) await load();
    if (_keyPairs == null || _signer == null) {
      _keyPairs = NostrKeyPairs.generate();
      _signer = NostrLocalKeySigner(_keyPairs!);
      try {
        _prefs ??= await SharedPreferences.getInstance();
        await _prefs!.setString(
          AppConstants.nostrPrivateKeyStorageKey,
          _keyPairs!.private,
        );
      } catch (_) {}
    }
    return (keyPairs: _keyPairs!, signer: _signer!);
  }

  /// Updates the configurable relay list and disconnects stale connections so
  /// the next lazy operation connects to the updated relays.
  Future<void> setRelays(List<String> nextRelays) async {
    final cleaned = _sanitizeRelays(nextRelays);
    if (cleaned.isEmpty) return;
    _relays = cleaned;
    _kind31700RejectedByRelays = false;
    await _transport.disconnect();
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setStringList(AppConstants.nostrRelaysStorageKey, _relays);
    } catch (_) {}
  }

  static List<String> _sanitizeRelays(List<String> raw) {
    return raw
        .map((r) => r.trim())
        .where((r) => r.startsWith('wss://') || r.startsWith('ws://'))
        .toSet()
        .toList(growable: false);
  }

  /// Returns cached tally synchronously without triggering network traffic.
  VoteTally? peekTally(String mediaId) => _tallyCache[mediaId];

  /// Returns this device's persisted vote for [mediaId].
  TitleVote localVoteFor(String mediaId) =>
      _localVotes[mediaId]?.vote ?? TitleVote.none;

  /// Clears cached tallies, local vote records, and optionally regenerates the
  /// device's Nostr identity (used by Data & Security -> Delete All Data).
  Future<void> clearLocalData({bool clearKeypair = false}) async {
    _tallyCache.clear();
    _localVotes.clear();
    _aliasResolver.clearCache();
    _kind31700RejectedByRelays = false;
    _lastPublishAcks = const {};
    if (clearKeypair) {
      _keyPairs = null;
      _signer = null;
    }
    await _transport.disconnect();
    notifyListeners();
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.remove(AppConstants.nostrVoteCacheStorageKey);
      await _prefs!.remove(AppConstants.nostrLocalVotesStorageKey);
      if (clearKeypair) {
        await _prefs!.remove(AppConstants.nostrPrivateKeyStorageKey);
        _loaded = false;
      }
    } catch (_) {}
  }

  /// Queries relays on demand for [media]'s vote counts. Returns cached counts
  /// if within [cacheTtl] and `!forceRefresh`.
  Future<VoteTally> fetchVotes(
    MediaItem media, {
    bool forceRefresh = false,
    bool allowNetworkEnrichment = true,
  }) async {
    final identity = await _ensureIdentity();
    final now = _clock();
    final cached = _tallyCache[media.id];
    if (!forceRefresh &&
        cached != null &&
        cached.fetchedAt.millisecondsSinceEpoch > 0 &&
        now.difference(cached.fetchedAt) < cacheTtl) {
      return cached;
    }

    final aliases = await _aliasResolver.resolve(
      media,
      allowNetworkEnrichment: allowNetworkEnrichment,
    );
    if (aliases.isEmpty) {
      final fallback = VoteTally.empty(
        myVote: localVoteFor(media.id),
        fetchedAt: now,
      );
      _tallyCache[media.id] = fallback;
      notifyListeners();
      return fallback;
    }

    try {
      final filter = VoteEventCodec.buildQueryFilter(aliases);
      final events = await _transport.queryEvents(
        relays: _relays,
        filters: [filter],
        signer: identity.signer,
      );

      // Fetch NIP-09 deletions for any kind-17 events returned so minimal
      // deletions without `#i` tags are honored accurately.
      final kind17Ids = events
          .where(
            (e) =>
                e.kind == AppConstants.nostrVoteFallbackKind &&
                e.id != null &&
                e.id!.isNotEmpty,
          )
          .map((e) => e.id!)
          .toSet()
          .toList(growable: false);
      final allEvents = List<NostrEvent>.from(events);
      if (kind17Ids.isNotEmpty) {
        try {
          final deleteEvents = await _transport.queryEvents(
            relays: _relays,
            filters: [
              NostrFilter(
                kinds: const [AppConstants.nostrVoteDeleteKind],
                e: kind17Ids,
                limit: 200,
              ),
            ],
            signer: identity.signer,
            queryTimeout: const Duration(seconds: 3),
          );
          allEvents.addAll(deleteEvents);
        } catch (_) {
          // Best-effort deletion reconciliation.
        }
      }

      var tally = VoteEventCodec.deduplicateAndTally(
        allEvents,
        myPubkey: identity.keyPairs.public,
        verifySignatures: verifySignatures,
        fetchedAt: _clock(),
      );

      // If no relay had our own vote yet but we know it locally, preserve it.
      final local = _localVotes[media.id];
      if (tally.myVote == TitleVote.none &&
          local != null &&
          local.vote != TitleVote.none) {
        // Relay truth wins once we actually saw our own newer neutral event;
        // otherwise if this device never saw a deletion, leave relay tally as-is.
      }

      _tallyCache[media.id] = tally;
      await _persistCache();
      notifyListeners();
      return tally;
    } catch (_) {
      final fallback = cached ??
          VoteTally.empty(
            myVote: localVoteFor(media.id),
            fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
          );
      _tallyCache[media.id] = fallback;
      notifyListeners();
      return fallback;
    }
  }

  /// Publishes [targetVote] (`up`, `down`, or `none`) with optimistic UI
  /// update and automatic rollback if relays fail to accept the event.
  ///
  /// Uses kind `31700` first (with light NIP-13 PoW), falling back cleanly to
  /// NIP-25 kind `17` (`"+"` / `"-"`) paired with NIP-09 kind `5` deletion on
  /// unvote if target relays explicitly reject kind `31700`.
  Future<VoteTally> setVote(
    MediaItem media,
    TitleVote targetVote, {
    bool allowNetworkEnrichment = true,
  }) async {
    final identity = await _ensureIdentity();
    if (_publishingIds.contains(media.id)) {
      return _tallyCache[media.id] ??
          VoteTally.empty(myVote: localVoteFor(media.id));
    }

    final prevLocal = _localVotes[media.id];
    final prevTally = _tallyCache[media.id] ??
        VoteTally.empty(
          myVote: prevLocal?.vote ?? TitleVote.none,
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );

    if (prevTally.myVote == targetVote) {
      return prevTally;
    }

    // 1. Optimistic update immediately before hitting network.
    final optimistic = prevTally.applyOptimistic(targetVote);
    _tallyCache[media.id] = optimistic;
    _publishingIds.add(media.id);
    notifyListeners();

    try {
      final aliases = await _aliasResolver.resolve(
        media,
        allowNetworkEnrichment: allowNetworkEnrichment,
      );
      if (aliases.isEmpty) {
        throw const VotePublishException('No valid identifier for this title.');
      }

      final result = await _publishWithFallback(
        media: media,
        aliases: aliases,
        targetVote: targetVote,
        prevLocal: prevLocal,
        keyPairs: identity.keyPairs,
        signer: identity.signer,
      );
      _lastPublishAcks = result.relayAcks;

      if (!result.accepted) {
        throw VotePublishException(
          result.error ?? 'Could not publish vote to relays.',
          result: result,
        );
      }

      final now = _clock();
      final nextRecord = LocalVoteRecord(
        mediaId: media.id,
        vote: targetVote,
        updatedAt: now,
        lastEventKind: result.publishedKind,
        activeEventId: targetVote == TitleVote.none ? null : result.eventId,
        lastCreatedAtSeconds: result.createdAtSeconds,
      );
      if (targetVote == TitleVote.none) {
        _localVotes.remove(media.id);
      } else {
        _localVotes[media.id] = nextRecord;
      }

      final confirmed = VoteTally(
        upvotes: optimistic.upvotes,
        downvotes: optimistic.downvotes,
        myVote: targetVote,
        fetchedAt: prevTally.fetchedAt,
        usedFallback: result.usedFallback || prevTally.usedFallback,
      );
      _tallyCache[media.id] = confirmed;
      await Future.wait([
        _persistCache(),
        _persistLocalVotes(),
      ]);
      return confirmed;
    } catch (e) {
      // Rollback optimistic update on failure.
      _tallyCache[media.id] = prevTally;
      if (e is VotePublishException) rethrow;
      throw VotePublishException(e.toString());
    } finally {
      _publishingIds.remove(media.id);
      notifyListeners();
    }
  }

  Future<RelayPublishResult> _publishWithFallback({
    required MediaItem media,
    required ResolvedMediaAliases aliases,
    required TitleVote targetVote,
    required LocalVoteRecord? prevLocal,
    required NostrKeyPairs keyPairs,
    required NostrEventSigner signer,
  }) async {
    final minCreatedSec = prevLocal?.lastCreatedAtSeconds;

    // If unvoting a previously published fallback kind-17 event, emit a
    // NIP-09 deletion directly (never empty content "" on kind 17).
    if (targetVote == TitleVote.none &&
        prevLocal?.lastEventKind == AppConstants.nostrVoteFallbackKind &&
        prevLocal?.activeEventId != null &&
        prevLocal!.activeEventId!.isNotEmpty) {
      return _publishKind5Deletion(
        eventIdToDelete: prevLocal.activeEventId!,
        keyPairs: keyPairs,
        minCreatedAtSeconds: minCreatedSec,
      );
    }

    // Try custom addressable kind 31700 first unless relays already rejected it.
    if (!_kind31700RejectedByRelays) {
      final tags31700 = VoteEventCodec.buildKind31700Tags(aliases);
      final event31700 = await VoteEventCodec.buildSignedVoteEvent(
        keyPairs: keyPairs,
        signer: signer,
        kind: AppConstants.nostrVoteKind,
        content: targetVote.kind31700Content,
        tags: tags31700,
        powBits: powBits,
        minCreatedAtSeconds: minCreatedSec,
        now: _clock(),
        mediaForPrivacyCheck: media,
      );

      final acks31700 = await _transport.publishEvent(
        relays: _relays,
        event: event31700,
        signer: signer,
      );
      final accepted31700 = acks31700.values.any((a) => a.accepted);
      if (accepted31700) {
        // Best-effort cleanup of any prior fallback kind-17 vote from this device.
        if (prevLocal?.lastEventKind == AppConstants.nostrVoteFallbackKind &&
            prevLocal?.activeEventId != null &&
            prevLocal!.activeEventId!.isNotEmpty) {
          unawaited(
            _publishKind5Deletion(
              eventIdToDelete: prevLocal.activeEventId!,
              keyPairs: keyPairs,
              minCreatedAtSeconds: minCreatedSec,
            ),
          );
        }
        return RelayPublishResult(
          accepted: true,
          publishedKind: AppConstants.nostrVoteKind,
          relayAcks: acks31700,
          usedFallback: false,
          eventId: event31700.id,
          createdAtSeconds:
              (event31700.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 1000,
        );
      }

      final explicitlyRejected =
          acks31700.values.any((a) => a.rejectedByRelay);
      if (!explicitlyRejected) {
        return RelayPublishResult(
          accepted: false,
          publishedKind: AppConstants.nostrVoteKind,
          relayAcks: acks31700,
          error: 'Could not reach Nostr relays.',
        );
      }

      // Target relays explicitly rejected kind 31700 -> fall back cleanly.
      _kind31700RejectedByRelays = true;
    }

    // Fallback path: NIP-25 kind 17 for "+" / "-", NIP-09 kind 5 for unvote.
    if (targetVote == TitleVote.none) {
      final prevId = prevLocal?.activeEventId;
      if (prevLocal?.lastEventKind == AppConstants.nostrVoteFallbackKind &&
          prevId != null &&
          prevId.isNotEmpty) {
        return _publishKind5Deletion(
          eventIdToDelete: prevId,
          keyPairs: keyPairs,
          minCreatedAtSeconds: minCreatedSec,
        );
      }
      return RelayPublishResult(
        accepted: false,
        publishedKind: AppConstants.nostrVoteDeleteKind,
        relayAcks: const {},
        usedFallback: true,
        error: 'Relays rejected kind 31700 unvote.',
      );
    }

    final tags17 = VoteEventCodec.buildKind17Tags(aliases);
    final event17 = await VoteEventCodec.buildSignedVoteEvent(
      keyPairs: keyPairs,
      signer: signer,
      kind: AppConstants.nostrVoteFallbackKind,
      content: targetVote.kind17Content,
      tags: tags17,
      powBits: powBits,
      minCreatedAtSeconds: minCreatedSec,
      now: _clock(),
      mediaForPrivacyCheck: media,
    );

    final acks17 = await _transport.publishEvent(
      relays: _relays,
      event: event17,
      signer: signer,
    );
    final accepted17 = acks17.values.any((a) => a.accepted);
    if (accepted17 &&
        prevLocal?.lastEventKind == AppConstants.nostrVoteFallbackKind &&
        prevLocal?.activeEventId != null &&
        prevLocal!.activeEventId!.isNotEmpty) {
      // Remove previous reaction event after the replacement is accepted.
      unawaited(
        _publishKind5Deletion(
          eventIdToDelete: prevLocal.activeEventId!,
          keyPairs: keyPairs,
          minCreatedAtSeconds: minCreatedSec,
        ),
      );
    }

    return RelayPublishResult(
      accepted: accepted17,
      publishedKind: AppConstants.nostrVoteFallbackKind,
      relayAcks: acks17,
      usedFallback: true,
      eventId: event17.id,
      createdAtSeconds:
          (event17.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 1000,
      error: accepted17 ? null : 'Relays rejected vote event.',
    );
  }

  Future<RelayPublishResult> _publishKind5Deletion({
    required String eventIdToDelete,
    required NostrKeyPairs keyPairs,
    int? minCreatedAtSeconds,
  }) async {
    final deleteEvent = await VoteEventCodec.buildSignedDeleteEvent(
      keyPairs: keyPairs,
      eventIds: [eventIdToDelete],
      targetKind: AppConstants.nostrVoteFallbackKind,
      minCreatedAtSeconds: minCreatedAtSeconds,
      now: _clock(),
    );
    final acks = await _transport.publishEvent(
      relays: _relays,
      event: deleteEvent,
      signer: _signer,
    );
    final accepted = acks.values.any((a) => a.accepted);
    return RelayPublishResult(
      accepted: accepted,
      publishedKind: AppConstants.nostrVoteDeleteKind,
      relayAcks: acks,
      usedFallback: true,
      eventId: deleteEvent.id,
      createdAtSeconds:
          (deleteEvent.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 1000,
      error: accepted ? null : 'Relays rejected vote deletion.',
    );
  }

  Future<void> _persistCache() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      // Keep only the most recent 120 per-title count entries.
      if (_tallyCache.length > 120) {
        final entries = _tallyCache.entries.toList()
          ..sort((a, b) => b.value.fetchedAt.compareTo(a.value.fetchedAt));
        _tallyCache
          ..clear()
          ..addEntries(entries.take(120));
      }
      await _prefs!.setString(
        AppConstants.nostrVoteCacheStorageKey,
        jsonEncode({
          for (final e in _tallyCache.entries) e.key: e.value.toJson(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _persistLocalVotes() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(
        AppConstants.nostrLocalVotesStorageKey,
        jsonEncode({
          for (final e in _localVotes.entries) e.key: e.value.toJson(),
        }),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_transport.disconnect());
    super.dispose();
  }
}
