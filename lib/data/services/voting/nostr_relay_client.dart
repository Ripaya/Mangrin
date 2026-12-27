import 'dart:async';
import 'dart:math' as math;

import 'package:dart_nostr/dart_nostr.dart';

import 'vote_models.dart';

/// Abstraction over Nostr relay network transport so voting logic can be
/// unit-tested cleanly without opening live WebSockets.
abstract interface class VoteRelayTransport {
  /// Queries events matching [filters] across [relays] lazily.
  ///
  /// Throws when zero relays are reachable.
  Future<List<NostrEvent>> queryEvents({
    required List<String> relays,
    required List<NostrFilter> filters,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration queryTimeout = const Duration(seconds: 6),
  });

  /// Publishes [event] to [relays] and returns per-relay acknowledgements.
  Future<Map<String, RelayAck>> publishEvent({
    required List<String> relays,
    required NostrEvent event,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration publishTimeout = const Duration(seconds: 6),
  });

  /// Closes active relay sockets cleanly without permanently disposing streams.
  Future<void> disconnect();
}

/// Lazy relay transport backed by `dart_nostr`'s `Nostr.instance.relays`.
class DefaultVoteRelayTransport implements VoteRelayTransport {
  DefaultVoteRelayTransport({Nostr? nostr}) : _nostr = nostr ?? Nostr.instance;

  final Nostr _nostr;
  bool _logsDisabled = false;
  int _subSeq = 0;
  final math.Random _random = math.Random.secure();

  static const Duration _postFirstEoseGrace = Duration(milliseconds: 1400);

  String _nextSubId() {
    _subSeq++;
    final nonce = _random.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return 'mv-$_subSeq-$nonce';
  }

  Future<List<String>> _ensureConnected(
    List<String> relays, {
    required Duration connectTimeout,
    NostrEventSigner? signer,
  }) async {
    if (!_logsDisabled) {
      _nostr.disableLogs();
      _logsDisabled = true;
    }

    final normalized = relays
        .map((r) => r.trim())
        .where((r) => r.startsWith('wss://') || r.startsWith('ws://'))
        .toSet()
        .toList(growable: false);
    if (normalized.isEmpty) return const [];

    final currentConnected = _nostr.relays.connectedRelayUrls.toSet();
    final needsConnect =
        normalized.any((url) => !currentConnected.contains(url));

    if (needsConnect) {
      await _nostr.relays.init(
        relaysUrl: normalized,
        connectionTimeout: connectTimeout,
        retryOnError: false,
        retryOnClose: false,
        ignoreConnectionException: true,
        ensureToClearRegistriesBeforeStarting: false,
        signer: signer,
      );
    }

    final afterConnected = _nostr.relays.connectedRelayUrls.toSet();
    return normalized
        .where((url) => afterConnected.contains(url))
        .toList(growable: false);
  }

  @override
  Future<List<NostrEvent>> queryEvents({
    required List<String> relays,
    required List<NostrFilter> filters,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration queryTimeout = const Duration(seconds: 6),
  }) async {
    final connected = await _ensureConnected(
      relays,
      connectTimeout: connectTimeout,
      signer: signer,
    );
    if (connected.isEmpty) {
      throw StateError('No Nostr relays reachable.');
    }

    final subId = _nextSubId();
    final request = NostrRequest(
      subscriptionId: subId,
      filters: filters,
    );
    final events = <NostrEvent>[];
    final pendingEose = connected.toSet();
    final doneCompleter = Completer<void>();
    Timer? hardTimer;
    Timer? graceTimer;

    void markRelayDone(String relayUrl) {
      if (doneCompleter.isCompleted) return;
      final hadPending = pendingEose.remove(relayUrl);
      if (pendingEose.isEmpty) {
        graceTimer?.cancel();
        doneCompleter.complete();
      } else if (hadPending && graceTimer == null) {
        graceTimer = Timer(_postFirstEoseGrace, () {
          if (!doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        });
      }
    }

    final sub = _nostr.relays.startEventsSubscription(
      request: request,
      relays: connected,
      onEose: (relayUrl, _) => markRelayDone(relayUrl),
    );
    final eventSub = sub.stream.listen(events.add);
    final closedSub = _nostr.relays.streamsController
        .closedSubscriptionsController.stream
        .listen((entry) {
      if (entry.subscriptionId == subId && !doneCompleter.isCompleted) {
        // One relay closed our REQ; keep waiting briefly for others.
        graceTimer ??= Timer(_postFirstEoseGrace, () {
          if (!doneCompleter.isCompleted) doneCompleter.complete();
        });
      }
    });

    hardTimer = Timer(queryTimeout, () {
      if (!doneCompleter.isCompleted) doneCompleter.complete();
    });

    try {
      await doneCompleter.future;
      return events;
    } finally {
      hardTimer.cancel();
      graceTimer?.cancel();
      await eventSub.cancel();
      await closedSub.cancel();
      try {
        _nostr.relays.closeEventsSubscription(subId);
      } catch (_) {}
    }
  }

  @override
  Future<Map<String, RelayAck>> publishEvent({
    required List<String> relays,
    required NostrEvent event,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration publishTimeout = const Duration(seconds: 6),
  }) async {
    final normalized = relays
        .map((r) => r.trim())
        .where((r) => r.startsWith('wss://') || r.startsWith('ws://'))
        .toSet()
        .toList(growable: false);

    final connected = await _ensureConnected(
      normalized,
      connectTimeout: connectTimeout,
      signer: signer,
    );
    final acks = <String, RelayAck>{
      for (final url in normalized)
        if (!connected.contains(url))
          url: RelayAck(
            relayUrl: url,
            accepted: false,
            connectionError: true,
            message: 'Unable to connect',
          ),
    };

    if (connected.isEmpty) return acks;

    final pending = connected.toSet();
    final allDone = Completer<void>();

    void finishRelay(String url, RelayAck ack) {
      acks[url] = ack;
      pending.remove(url);
      if (pending.isEmpty && !allDone.isCompleted) {
        allDone.complete();
      }
    }

    final timer = Timer(publishTimeout, () {
      for (final url in List<String>.from(pending)) {
        finishRelay(
          url,
          RelayAck(
            relayUrl: url,
            accepted: false,
            timedOut: true,
            message: 'Timed out waiting for OK',
          ),
        );
      }
    });

    try {
      await _nostr.relays.sendEventToRelays(
        event,
        relays: connected,
        onOk: (relayUrl, ok) {
          final accepted = ok.isEventAccepted == true;
          finishRelay(
            relayUrl,
            RelayAck(
              relayUrl: relayUrl,
              accepted: accepted,
              rejectedByRelay: ok.isEventAccepted == false,
              message: ok.message,
            ),
          );
        },
      );
      await allDone.future;
    } catch (e) {
      for (final url in List<String>.from(pending)) {
        finishRelay(
          url,
          RelayAck(
            relayUrl: url,
            accepted: false,
            connectionError: true,
            message: e.toString(),
          ),
        );
      }
    } finally {
      timer.cancel();
    }

    return acks;
  }

  @override
  Future<void> disconnect() async {
    try {
      await _nostr.relays.disconnectFromRelays();
    } catch (_) {}
  }
}
