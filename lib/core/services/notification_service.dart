import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/chapter_release.dart';
import '../../data/models/media_update_event.dart';
import '../../data/models/news_item.dart';
import '../utils/chapter_utils.dart';
import 'native_platform_service.dart';

/// Structured destination carried inside an Android notification intent.
class NotificationRoute {
  const NotificationRoute({
    required this.type,
    this.mediaId,
    this.mediaIds = const [],
    this.title,
    this.url,
    this.summary,
    this.imageUrl,
    this.publishedAt,
  });

  final String type;
  final String? mediaId;
  final List<String> mediaIds;
  final String? title;
  final String? url;
  final String? summary;
  final String? imageUrl;
  final DateTime? publishedAt;

  String toPayload() => jsonEncode({
    'type': type,
    if (mediaId != null && mediaId!.isNotEmpty) 'mediaId': mediaId,
    if (mediaIds.isNotEmpty) 'mediaIds': mediaIds,
    if (title != null && title!.isNotEmpty) 'title': title,
    if (url != null && url!.isNotEmpty) 'url': url,
    if (summary != null && summary!.isNotEmpty) 'summary': summary,
    if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
    if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
  });

  static NotificationRoute? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final type = decoded['type']?.toString().trim() ?? '';
      if (type.isEmpty) return null;
      final idsRaw = decoded['mediaIds'];
      return NotificationRoute(
        type: type,
        mediaId: decoded['mediaId']?.toString(),
        mediaIds: idsRaw is List
            ? idsRaw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
            : const [],
        title: decoded['title']?.toString(),
        url: decoded['url']?.toString(),
        summary: decoded['summary']?.toString(),
        imageUrl: decoded['imageUrl']?.toString(),
        publishedAt: DateTime.tryParse(decoded['publishedAt']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Dispatches deduplicated Android device notifications for tracked content
/// updates, editorial news items, and chapter releases with deep-link payloads.
class NotificationService {
  NotificationService._();

  static final NotificationService shared = NotificationService._();

  static const String _notifiedUpdatesKey = 'mangrin_notified_updates_v1';
  static const String _notifiedNewsKey = 'mangrin_notified_news_v1';
  static const String _notifiedChaptersKey = 'mangrin_notified_chapters_v1';
  static const String _lastCheckErrorKey = 'mangrin_last_check_error_at_v1';
  static const Duration _errorNotifyCooldown = Duration(hours: 6);

  static const String updatesChannel = 'mangrin_updates';
  static const String newsChannel = 'mangrin_news';
  static const String chaptersChannel = 'mangrin_chapters';

  /// Dispatches a cooldown-gated notification when an update/chapter check
  /// fails so users are informed exactly which content/service failed without
  /// being spammed on repeated retries.
  Future<void> notifyUpdateCheckFailed({
    required String title,
    required String message,
    String? notificationKey,
    bool force = false,
  }) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final stableSeed = notificationKey ?? '$title::$message';
      final key = '$_lastCheckErrorKey:${_stableId(stableSeed)}';
      if (!force) {
        final prevMs = sp.getInt(key) ?? 0;
        if (nowMs - prevMs < _errorNotifyCooldown.inMilliseconds) {
          return;
        }
      }
      final delivered = await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: _stableId('err:$stableSeed'),
        title: title,
        body: message,
        groupKey: 'mangrin_updates_group',
      );
      if (delivered) {
        await sp.setInt(key, nowMs);
      }
    } catch (_) {}
  }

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
      _notifiedUpdateKeys.addAll(
        sp.getStringList(_notifiedUpdatesKey) ?? const [],
      );
      _notifiedNewsKeys.addAll(sp.getStringList(_notifiedNewsKey) ?? const []);
      _notifiedChapterKeys.addAll(
        sp.getStringList(_notifiedChaptersKey) ?? const [],
      );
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
      final title = titlesById[e.mediaId] ?? 'Content Update';
      delivered = await NativePlatformService.instance.showNotification(
        channelId: updatesChannel,
        id: _stableId('${e.mediaId}:${e.message}'),
        title: title,
        body: e.message,
        groupKey: 'mangrin_updates_group',
        payload: NotificationRoute(
          type: 'update',
          mediaId: e.mediaId,
          title: title,
        ).toPayload(),
      );
    } else {
      final ids = fresh.map((f) => f.event.mediaId).toSet().toList();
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
        payload: NotificationRoute(
          type: 'updates_multi',
          mediaIds: ids,
        ).toPayload(),
      );
    }
    if (!delivered) return;
    _notifiedUpdateKeys.addAll(fresh.map((f) => f.key));
    unawaited(_persistKeys(_notifiedUpdatesKey, _notifiedUpdateKeys));
  }

  /// Sends a device notification for new editorial/MAL news items (skipping
  /// initial seed when the cache was empty so first launch isn't noisy).
  Future<void> notifyNews(
    List<NewsItem> items, {
    bool isInitialSeed = false,
    Map<String, String> mediaIdByNewsKey = const {},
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

    final topEntry = fresh.first;
    final top = topEntry.item;
    final matchedMediaId = mediaIdByNewsKey[topEntry.key];
    final delivered = await NativePlatformService.instance.showNotification(
      channelId: newsChannel,
      id: _stableId('news:${topEntry.key}'),
      title: fresh.length == 1 ? 'News' : '${fresh.length} new stories',
      body: top.title,
      groupKey: 'mangrin_news_group',
      payload: NotificationRoute(
        type: fresh.length == 1 ? 'news' : 'news_multi',
        mediaId: matchedMediaId,
        title: top.title,
        url: top.url,
        summary: top.summary,
        imageUrl: top.imageUrl,
        publishedAt: top.publishedAt,
      ).toPayload(),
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
        payload: NotificationRoute(
          type: 'chapters',
          mediaId: alert.entryId,
          title: alert.title,
        ).toPayload(),
      );
    } else {
      final ids = fresh.map((f) => f.alert.entryId).toSet().toList();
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
        payload: NotificationRoute(
          type: 'chapters_multi',
          mediaIds: ids,
        ).toPayload(),
      );
    }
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
