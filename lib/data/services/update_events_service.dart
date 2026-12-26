import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/chapter_utils.dart';
import '../models/chapter_release.dart';
import '../models/media_update_event.dart';

/// Shared persistent store backing the Home `Updates & News` squircle strip.
///
/// Collects both AniList metadata diffs and Mahomi chapter-release alerts so
/// every notification dispatched by the app also appears immediately inside
/// the strip and expires cleanly after 36 hours.
class UpdateEventsService extends ChangeNotifier {
  UpdateEventsService({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static final UpdateEventsService shared = UpdateEventsService();
  static const Duration expiry = Duration(hours: 36);

  final DateTime Function() _now;
  final List<MediaUpdateEvent> _events = [];
  bool _loaded = false;
  Future<void>? _loadFuture;

  List<MediaUpdateEvent> get events => List.unmodifiable(_events);

  Future<void> load() async {
    if (_loaded) return;
    return _loadFuture ??= _loadInternal();
  }

  Future<void> _loadInternal() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(AppConstants.updateEventsStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final now = _now();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map(
                (m) => MediaUpdateEvent.fromJson(Map<String, dynamic>.from(m)),
              )
              .where((e) => now.difference(e.detectedAt) <= expiry)
              .toList();
          for (final ev in parsed) {
            final exists = _events.any(
              (x) => x.mediaId == ev.mediaId && x.message == ev.message,
            );
            if (!exists) _events.add(ev);
          }
        }
      }
    } catch (_) {
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  /// Adds [incoming] events that aren't already recorded, persists them, and
  /// returns the list of newly added events.
  Future<List<MediaUpdateEvent>> addEvents(
    List<MediaUpdateEvent> incoming,
  ) async {
    if (incoming.isEmpty) return const [];
    await load();
    final added = <MediaUpdateEvent>[];
    for (final ev in incoming) {
      final exists = _events.any(
        (e) => e.mediaId == ev.mediaId && e.message == ev.message,
      );
      if (!exists) {
        _events.add(ev);
        added.add(ev);
      }
    }
    if (added.isNotEmpty) {
      _pruneExpired();
      notifyListeners();
      unawaited(_persist());
    }
    return added;
  }

  /// Converts Mahomi chapter-release alerts into strip events so notified
  /// series always show up in `Updates & News` on Home.
  Future<List<MediaUpdateEvent>> recordChapterReleases(
    List<ChapterReleaseAlert> alerts,
  ) {
    if (alerts.isEmpty) return Future.value(const []);
    final now = _now();
    final events = <MediaUpdateEvent>[];
    for (final alert in alerts) {
      final latest = alert.latestChapterNumber;
      final message = latest != null
          ? (alert.newChapterCount <= 1
                ? 'New Chapter ${formatChapterNumber(latest)} available'
                : '${alert.newChapterCount} new chapters · Latest Ch. ${formatChapterNumber(latest)}')
          : (alert.newChapterCount <= 1
                ? 'New chapter available'
                : '${alert.newChapterCount} new chapters available');
      events.add(
        MediaUpdateEvent(
          mediaId: alert.entryId,
          message: message,
          detectedAt: now,
        ),
      );
    }
    return addEvents(events);
  }

  void _pruneExpired() {
    final now = _now();
    _events.removeWhere((e) => now.difference(e.detectedAt) > expiry);
  }

  Future<void> _persist() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final payload = _events.map((e) => e.toJson()).toList(growable: false);
      await sp.setString(
        AppConstants.updateEventsStorageKey,
        jsonEncode(payload),
      );
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> clearForTest() async {
    _events.clear();
    _loaded = false;
    notifyListeners();
  }
}
