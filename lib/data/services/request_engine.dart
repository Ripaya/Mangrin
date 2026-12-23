import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Centralized rate-limited network request engine with concurrency control,
/// minimum request spacing, exponential backoff on HTTP 429/5xx, and
/// in-flight deduplication.
class RequestEngine {
  RequestEngine({
    this.maxConcurrent = 2,
    this.minSpacing = const Duration(milliseconds: 260),
    this.maxRetries = 2,
  });

  /// Shared default engine managing all external API & RSS requests.
  static final RequestEngine shared = RequestEngine();

  final int maxConcurrent;
  final Duration minSpacing;
  final int maxRetries;

  final Queue<_QueuedTask<dynamic>> _queue = Queue<_QueuedTask<dynamic>>();
  final Map<String, Future<dynamic>> _inFlight = {};
  int _activeCount = 0;
  DateTime _lastLaunch = DateTime.fromMillisecondsSinceEpoch(0);
  bool _draining = false;

  /// Enqueues an HTTP or async operation, deduplicating identical [dedupeKey]s.
  Future<T> schedule<T>({
    String? dedupeKey,
    required Future<T> Function() task,
  }) {
    if (dedupeKey != null && _inFlight.containsKey(dedupeKey)) {
      return _inFlight[dedupeKey]! as Future<T>;
    }

    final completer = Completer<T>();
    _queue.add(_QueuedTask<T>(completer: completer, run: task));
    _pumpQueue();

    final future = completer.future;
    if (dedupeKey != null) {
      final tracked = future.whenComplete(() {
        _inFlight.remove(dedupeKey);
      });
      _inFlight[dedupeKey] = tracked;
      return tracked;
    }
    return future;
  }

  /// Executes an [http.Response]-producing call with automatic retry/backoff
  /// when rate-limited (429) or encountering transient 5xx responses.
  Future<http.Response> executeHttp(
    Future<http.Response> Function() send, {
    String? dedupeKey,
    bool retryOnRateLimit = true,
  }) {
    return schedule<http.Response>(
      dedupeKey: dedupeKey,
      task: () async {
        var attempt = 0;
        while (true) {
          http.Response response;
          try {
            response = await send();
          } on TimeoutException {
            if (attempt >= maxRetries) rethrow;
            attempt++;
            await Future<void>.delayed(
              Duration(milliseconds: 550 * attempt * attempt),
            );
            continue;
          } on SocketException {
            if (attempt >= maxRetries) rethrow;
            attempt++;
            await Future<void>.delayed(
              Duration(milliseconds: 550 * attempt * attempt),
            );
            continue;
          } on http.ClientException {
            if (attempt >= maxRetries) rethrow;
            attempt++;
            await Future<void>.delayed(
              Duration(milliseconds: 550 * attempt * attempt),
            );
            continue;
          }
          final isRateLimited = response.statusCode == 429;
          final shouldRetry =
              (isRateLimited && retryOnRateLimit) || response.statusCode >= 500;
          if (!shouldRetry || attempt >= maxRetries) {
            return response;
          }

          attempt++;
          final retryAfter = int.tryParse(
            response.headers['retry-after'] ?? '',
          );
          final delay = retryAfter != null
              ? Duration(seconds: retryAfter.clamp(1, 10))
              : Duration(milliseconds: 550 * attempt * attempt);
          await Future<void>.delayed(delay);
        }
      },
    );
  }

  Future<void> _pumpQueue() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty && _activeCount < maxConcurrent) {
        final now = DateTime.now();
        final elapsed = now.difference(_lastLaunch);
        if (elapsed < minSpacing) {
          await Future<void>.delayed(minSpacing - elapsed);
        }
        if (_queue.isEmpty || _activeCount >= maxConcurrent) break;

        final item = _queue.removeFirst();
        _activeCount++;
        _lastLaunch = DateTime.now();
        unawaited(_runItem(item));
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _runItem<T>(_QueuedTask<T> item) async {
    try {
      final result = await item.run();
      if (!item.completer.isCompleted) {
        item.completer.complete(result);
      }
    } catch (err, st) {
      if (!item.completer.isCompleted) {
        item.completer.completeError(err, st);
      }
    } finally {
      _activeCount--;
      if (_queue.isNotEmpty) {
        _pumpQueue();
      }
    }
  }
}

class _QueuedTask<T> {
  _QueuedTask({required this.completer, required this.run});

  final Completer<T> completer;
  final Future<T> Function() run;
}
