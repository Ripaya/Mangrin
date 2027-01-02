import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_item.dart';

enum HistoryEventType {
  visited('Visited'),
  read('Read'),
  tracked('Tracked');

  const HistoryEventType(this.label);
  final String label;

  static HistoryEventType fromKey(String? key) {
    return HistoryEventType.values.firstWhere(
      (v) => v.name == key,
      orElse: () => HistoryEventType.visited,
    );
  }
}

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.media,
    required this.type,
    required this.timestamp,
    this.chapterLabel,
    this.chapterNumber,
    this.statusLabel,
  });

  final String id;
  final MediaItem media;
  final HistoryEventType type;
  final DateTime timestamp;
  final String? chapterLabel;
  final double? chapterNumber;
  final String? statusLabel;

  String get subtitleText {
    return switch (type) {
      HistoryEventType.read =>
        chapterLabel != null && chapterLabel!.trim().isNotEmpty
            ? 'Read $chapterLabel'
            : (chapterNumber != null
                ? 'Read Ch ${chapterNumber!.toStringAsFixed(chapterNumber! == chapterNumber!.roundToDouble() ? 0 : 1)}'
                : 'Read chapter'),
      HistoryEventType.tracked =>
        statusLabel != null && statusLabel!.trim().isNotEmpty
            ? 'Tracked • $statusLabel'
            : 'Updated in Stack',
      HistoryEventType.visited => 'Visited page',
    };
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'media': media.toJson(),
        'type': type.name,
        'timestamp': timestamp.toUtc().toIso8601String(),
        if (chapterLabel != null) 'chapterLabel': chapterLabel,
        if (chapterNumber != null) 'chapterNumber': chapterNumber,
        if (statusLabel != null) 'statusLabel': statusLabel,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['media'];
    return HistoryEntry(
      id: json['id']?.toString() ?? '',
      media: MediaItem.fromJson(
        rawMedia is Map ? Map<String, dynamic>.from(rawMedia) : const {},
      ),
      type: HistoryEventType.fromKey(json['type']?.toString()),
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '')
              ?.toLocal() ??
          DateTime.now(),
      chapterLabel: json['chapterLabel']?.toString(),
      chapterNumber: json['chapterNumber'] is num
          ? (json['chapterNumber'] as num).toDouble()
          : null,
      statusLabel: json['statusLabel']?.toString(),
    );
  }
}

/// Persistent history log for content the user visited, read, or tracked.
class HistoryService extends ChangeNotifier {
  HistoryService({this._prefs});

  static final HistoryService shared = HistoryService();
  static const int maxEntries = 300;

  SharedPreferences? _prefs;
  final List<HistoryEntry> _entries = [];
  Future<void>? _loadFuture;

  List<HistoryEntry> get entries => List.unmodifiable(_entries);
  bool get isEmpty => _entries.isEmpty;

  Future<void> load() => _loadFuture ??= _loadInternal();

  Future<void> _loadInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(AppConstants.historyStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _entries.clear();
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          final entry = HistoryEntry.fromJson(Map<String, dynamic>.from(item));
          if (entry.id.isNotEmpty && entry.media.id.isNotEmpty) {
            _entries.add(entry);
          }
        } catch (_) {}
      }
      _entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      notifyListeners();
    } catch (_) {
      // Never crash startup on corrupt history cache.
    }
  }

  Future<void> _record(HistoryEntry entry, {bool incognito = false}) async {
    if (incognito) return;
    await load();
    // Deduplicate same (mediaId, type) by moving it to the top.
    _entries.removeWhere(
      (e) => e.media.id == entry.media.id && e.type == entry.type,
    );
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> recordVisited(MediaItem media, {bool incognito = false}) {
    final now = DateTime.now();
    return _record(
      HistoryEntry(
        id: '${media.id}:visited',
        media: media,
        type: HistoryEventType.visited,
        timestamp: now,
      ),
      incognito: incognito,
    );
  }

  Future<void> recordRead(
    MediaItem media, {
    String? chapterLabel,
    double? chapterNumber,
    bool incognito = false,
  }) {
    final now = DateTime.now();
    return _record(
      HistoryEntry(
        id: '${media.id}:read',
        media: media,
        type: HistoryEventType.read,
        timestamp: now,
        chapterLabel: chapterLabel,
        chapterNumber: chapterNumber,
      ),
      incognito: incognito,
    );
  }

  Future<void> recordTracked(
    MediaItem media, {
    String? statusLabel,
    bool incognito = false,
  }) {
    final now = DateTime.now();
    return _record(
      HistoryEntry(
        id: '${media.id}:tracked',
        media: media,
        type: HistoryEventType.tracked,
        timestamp: now,
        statusLabel: statusLabel,
      ),
      incognito: incognito,
    );
  }

  Future<void> removeIds(Set<String> ids) async {
    if (ids.isEmpty) return;
    await load();
    final before = _entries.length;
    _entries.removeWhere((e) => ids.contains(e.id));
    if (_entries.length == before) return;
    notifyListeners();
    await _persist();
  }

  Future<void> clearAll() async {
    await load();
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(
        AppConstants.historyStorageKey,
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }
}
