import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/media_update_event.dart';
import '../../data/models/news_item.dart';
import 'native_platform_service.dart';

/// Dispatches deduplicated Android device notifications for tracked content
/// updates and editorial news items via [NativePlatformService].
class NotificationService {
  NotificationService._();

  static final NotificationService shared = NotificationService._();

  static const String _notifiedUpdatesKey = 'mangrin_notified_updates_v1';
  static const String _notifiedNewsKey = 'mangrin_notified_news_v1';

  static const String updatesChannel = 'mangrin_updates';
  static const String newsChannel = 'mangrin_news';

  final Set<String> _notifiedUpdateKeys = {};
  final Set<String> _notifiedNewsKeys = {};
  bool _loaded = false;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      _notifiedUpdateKeys
          .addAll(sp.getStringList(_notifiedUpdatesKey) ?? const []);
      _notifiedNewsKeys.addAll(sp.getStringList(_notifiedNewsKey) ?? const []);
    } catch (_) {}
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

    final fresh = <MediaUpdateEvent>[];
    for (final e in events) {
      final key = '${e.mediaId}::${e.message}';
      if (_notifiedUpdateKeys.add(key)) {
        fresh.add(e);
      }
    }
    if (fresh.isEmpty) return;
    unawaited(_persistKeys(_notifiedUpdatesKey, _notifiedUpdateKeys));

    if (fresh.length == 1) {
      final e = fresh.first;
      await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: _stableId('${e.mediaId}:${e.message}'),
        title: titlesById[e.mediaId] ?? 'Content Update',
        body: e.message,
        groupKey: 'mangrin_updates_group',
      );
    } else {
      final summary = fresh
          .take(3)
          .map((e) => titlesById[e.mediaId] ?? e.message)
          .join(', ');
      await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: 42001,
        title: '${fresh.length} new content updates',
        body: summary,
        groupKey: 'mangrin_updates_group',
      );
    }
  }

  /// Sends a device notification for new editorial/MAL news items (skipping
  /// initial seed when the cache was empty so first launch isn't noisy).
  Future<void> notifyNews(
    List<NewsItem> items, {
    bool isInitialSeed = false,
  }) async {
    if (items.isEmpty) return;
    await _ensureLoaded();

    final fresh = <NewsItem>[];
    for (final item in items) {
      final key = item.url.isNotEmpty ? item.url : item.title;
      if (_notifiedNewsKeys.add(key)) {
        fresh.add(item);
      }
    }
    if (fresh.isEmpty) return;
    unawaited(_persistKeys(_notifiedNewsKey, _notifiedNewsKeys));
    if (isInitialSeed) return;

    final top = fresh.first;
    await NativePlatformService.instance.showNotification(
      channelId: newsChannel,
      id: _stableId('news:${top.url.isNotEmpty ? top.url : top.title}'),
      title: fresh.length == 1 ? 'News' : '${fresh.length} new stories',
      body: top.title,
      groupKey: 'mangrin_news_group',
    );
  }
}
