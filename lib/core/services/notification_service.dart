import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/chapter_release.dart';
import '../../data/models/media_update_event.dart';
import '../../data/models/news_item.dart';
import '../utils/chapter_utils.dart';
import 'native_platform_service.dart';

/// Dispatches deduplicated Android device notifications for tracked content
/// updates and editorial news items via [NativePlatformService].
class NotificationService {
  NotificationService._();

  static final NotificationService shared = NotificationService._();

  static const String _notifiedUpdatesKey = 'mangrin_notified_updates_v1';
  static const String _notifiedNewsKey = 'mangrin_notified_news_v1';
  static const String _notifiedChaptersKey = 'mangrin_notified_chapters_v1';

  static const String updatesChannel = 'mangrin_updates';
  static const String newsChannel = 'mangrin_news';
  static const String chaptersChannel = 'mangrin_chapters';

  final Set<String> _notifiedUpdateKeys = {};
  final Set<String> _notifiedNewsKeys = {};
  final Set<String> _notifiedChapterKeys = {};
  bool _loaded = false;
  Future<void>? _loadFuture;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    return _loadFuture ??= _loadPersistedKeys();
  }

  Future<void> _loadPersistedKeys() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _notifiedUpdateKeys
          .addAll(sp.getStringList(_notifiedUpdatesKey) ?? const []);
      _notifiedNewsKeys.addAll(sp.getStringList(_notifiedNewsKey) ?? const []);
      _notifiedChapterKeys
          .addAll(sp.getStringList(_notifiedChaptersKey) ?? const []);
    } catch (_) {
    } finally {
      _loaded = true;
      _loadFuture = null;
    }
  }

  Future<void> _persistKeys(String prefKey, Set<String> values) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final list = values.toList();
      final trimmed = list.length > 150 ? list.sublist(list.length - 150) : list;
      await sp.setStringList(prefKey, trimmed);
    } catch (_) {}
  }

  int _stableId(String raw) {
    var hash = 0x811c9dc5;
    for (final code in raw.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash == 0 ? 1 : hash;
  }

  /// Sends device notifications for any newly detected [MediaUpdateEvent]s.
  Future<void> notifyUpdates(
    List<MediaUpdateEvent> events, {
    Map<String, String> titlesById = const {},
  }) async {
    if (events.isEmpty) return;
    await _ensureLoaded();

    final fresh = <({String key, MediaUpdateEvent event})>[];
    for (final e in events) {
      final key = '${e.mediaId}::${e.message}';
      if (!_notifiedUpdateKeys.contains(key)) {
        fresh.add((key: key, event: e));
      }
    }
    if (fresh.isEmpty) return;

    final bool delivered;
    if (fresh.length == 1) {
      final e = fresh.first.event;
      delivered = await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: _stableId('${e.mediaId}:${e.message}'),
        title: titlesById[e.mediaId] ?? 'Content Update',
        body: e.message,
        groupKey: 'mangrin_updates_group',
      );
    } else {
      final summary = fresh
          .take(3)
          .map((f) => titlesById[f.event.mediaId] ?? f.event.message)
          .join(', ');
      delivered = await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: 42001,
        title: '${fresh.length} new content updates',
        body: summary,
        groupKey: 'mangrin_updates_group',
      );
    }
    // Only remember keys once Android actually posted the notification, so a
    // denied permission or disabled channel can retry after the user fixes it.
    if (!delivered) return;
    _notifiedUpdateKeys.addAll(fresh.map((f) => f.key));
    unawaited(_persistKeys(_notifiedUpdatesKey, _notifiedUpdateKeys));
  }

  /// Sends a device notification for new editorial/MAL news items (skipping
  /// initial seed when the cache was empty so first launch isn't noisy).
  Future<void> notifyNews(
    List<NewsItem> items, {
    bool isInitialSeed = false,
  }) async {
    if (items.isEmpty) return;
    await _ensureLoaded();

    final fresh = <({String key, NewsItem item})>[];
    for (final item in items) {
      final key = item.url.isNotEmpty ? item.url : item.title;
      if (!_notifiedNewsKeys.contains(key)) {
        fresh.add((key: key, item: item));
      }
    }
    if (fresh.isEmpty) return;
    if (isInitialSeed) {
      _notifiedNewsKeys.addAll(fresh.map((f) => f.key));
      unawaited(_persistKeys(_notifiedNewsKey, _notifiedNewsKeys));
      return;
    }

    final top = fresh.first.item;
    final delivered = await NativePlatformService.instance.showNotification(
      channelId: newsChannel,
      id: _stableId('news:${top.url.isNotEmpty ? top.url : top.title}'),
      title: fresh.length == 1 ? 'News' : '${fresh.length} new stories',
      body: top.title,
      groupKey: 'mangrin_news_group',
    );
    if (!delivered) return;
    _notifiedNewsKeys.addAll(fresh.map((f) => f.key));
    unawaited(_persistKeys(_notifiedNewsKey, _notifiedNewsKeys));
  }

  /// Sends device notifications for newly detected Mahomi chapter releases.
  /// Each title/chapter version is deduplicated across app restarts.
  Future<void> notifyChapterReleases(List<ChapterReleaseAlert> alerts) async {
    if (alerts.isEmpty) return;
    await _ensureLoaded();

    final fresh = <({String key, ChapterReleaseAlert alert})>[];
    for (final alert in alerts) {
      final version = alert.latestChapterNumber != null
          ? 'ch:${formatChapterNumber(alert.latestChapterNumber)}'
          : 'n:${alert.totalChapterCount ?? alert.newChapterCount}';
      final key = '${alert.entryId}::$version';
      if (!_notifiedChapterKeys.contains(key)) {
        fresh.add((key: key, alert: alert));
      }
    }
    if (fresh.isEmpty) return;

    final bool delivered;
    if (fresh.length == 1) {
      final alert = fresh.first.alert;
      delivered = await NativePlatformService.instance.showNotification(
        channelId: chaptersChannel,
        id: _stableId('chapter:${alert.entryId}'),
        title: alert.title,
        body: _chapterReleaseBody(alert),
        groupKey: 'mangrin_chapters_group',
      );
    } else {
      final summary = fresh
          .take(3)
          .map((f) => '${f.alert.title} · ${_chapterReleaseSummary(f.alert)}')
          .join(', ');
      delivered = await NativePlatformService.instance.showNotification(
        channelId: chaptersChannel,
        id: 43001,
        title: '${fresh.length} series with new chapters',
        body: summary,
        groupKey: 'mangrin_chapters_group',
      );
    }
    // Never consume a release when Android could not post it (permission
    // denied, channel disabled); otherwise it could never be notified again.
    if (!delivered) return;
    _notifiedChapterKeys.addAll(fresh.map((f) => f.key));
    unawaited(_persistKeys(_notifiedChaptersKey, _notifiedChapterKeys));
  }

  String _chapterReleaseBody(ChapterReleaseAlert alert) {
    final latest = alert.latestChapterNumber;
    if (alert.newChapterCount <= 1 && latest != null) {
      return 'New chapter ${formatChapterNumber(latest)} is available';
    }
    if (latest != null) {
      return '${alert.newChapterCount} new chapters · latest ${formatChapterNumber(latest)}';
    }
    return alert.newChapterCount <= 1
        ? 'New chapter available'
        : '${alert.newChapterCount} new chapters available';
  }

  String _chapterReleaseSummary(ChapterReleaseAlert alert) {
    final latest = alert.latestChapterNumber;
    if (latest != null) {
      return 'Ch. ${formatChapterNumber(latest)}';
    }
    return '${alert.newChapterCount} new';
  }
}
