import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/utils/chapter_utils.dart';
import '../models/chapter_release.dart';
import '../models/media_item.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../repositories/app_preferences_repository.dart';
import '../repositories/library_repository.dart';
import 'mahomi_service.dart';
import 'update_events_service.dart';

/// Loads chapter lists for a title using the same preference-aware Mahomi path
/// as the reader. Injectable for deterministic tests.
typedef ChapterReleaseLoader = Future<MahomiLoadResult> Function(
  MediaItem media, {
  String? overrideLanguage,
  String? preferredScanlator,
  bool stickToScanlator,
  String? forcedSourceId,
  String? forcedMatchedId,
  String? forcedMatchedUrl,
  String? forcedMatchedSlug,
  String? forcedMatchedTitle,
  AppPreferencesRepository? prefs,
});

typedef ChapterReleaseNotifier = Future<void> Function(
  List<ChapterReleaseAlert> alerts,
);

/// Whether Android will currently accept notifications. Non-Android hosts
/// (unit tests, desktop) are treated as allowed so checks still run there.
Future<bool> _defaultNotificationsAllowed() async {
  try {
    if (!Platform.isAndroid) return true;
  } catch (_) {
    return true;
  }
  try {
    return await Permission.notification.isGranted;
  } catch (_) {
    return true;
  }
}

/// Records which specific tracked title failed during a chapter-release check
/// so notifications and popups can name the exact failing content.
class ChapterCheckFailure {
  const ChapterCheckFailure({
    required this.entryId,
    required this.title,
    required this.reason,
  });

  final String entryId;
  final String title;
  final String reason;
}

/// Result of one automatic or manual chapter-release check pass.
class ChapterReleaseCheckResult {
  const ChapterReleaseCheckResult({
    required this.checked,
    required this.total,
    required this.newChapters,
    required this.updatedTitles,
    required this.seeded,
    required this.failed,
    required this.skipped,
    this.error,
    this.skipReason,
    this.skipMessage,
    this.completedAt,
    this.alerts = const [],
    this.failures = const [],
  });

  final int checked;
  final int total;
  final int newChapters;
  final int updatedTitles;
  final int seeded;
  final int failed;
  final bool skipped;
  final String? error;
  final String? skipReason;
  final String? skipMessage;
  final DateTime? completedAt;
  final List<ChapterReleaseAlert> alerts;
  final List<ChapterCheckFailure> failures;

  List<String> get failedTitles =>
      [for (final f in failures) f.title];

  bool get hasError => error != null && error!.isNotEmpty;
}

class _EntryBaseline {
  const _EntryBaseline({
    required this.fingerprint,
    required this.latestNumber,
    required this.chapterCount,
    required this.checkedAt,
  });

  final String fingerprint;
  final double? latestNumber;
  final int chapterCount;
  final DateTime checkedAt;

  Map<String, dynamic> toJson() => {
        'fingerprint': fingerprint,
        if (latestNumber != null) 'latest': latestNumber,
        'count': chapterCount,
        'checkedAt': checkedAt.toIso8601String(),
      };

  static _EntryBaseline? fromJson(Map<String, dynamic> json) {
    final fingerprint = json['fingerprint'];
    if (fingerprint is! String || fingerprint.isEmpty) return null;
    final rawLatest = json['latest'];
    final latest = rawLatest is num && rawLatest.isFinite
        ? rawLatest.toDouble()
        : null;
    final rawCount = json['count'];
    final count = rawCount is num ? rawCount.toInt() : 0;
    final rawCheckedAt = json['checkedAt'];
    final checkedAt = DateTime.tryParse(
          rawCheckedAt is String ? rawCheckedAt : '',
        ) ??
        DateTime.now();
    return _EntryBaseline(
      fingerprint: fingerprint,
      latestNumber: latest,
      chapterCount: count < 0 ? 0 : count,
      checkedAt: checkedAt,
    );
  }
}

/// Checks tracked Stack titles through Mahomi for newly released chapters and
/// dispatches notifications.
///
/// The first successful check for a title records a silent baseline (or a
/// chapter number already known from the reader) so enabling the feature never
/// floods the notification shade with old chapters. Baselines are stored per
/// title and reset silently when the selected source, language, scanlator, or
/// manual match changes. Every eligible Stack title is checked each pass,
/// least-recently-checked first.
class ChapterReleaseService extends ChangeNotifier {
  ChapterReleaseService({
    ChapterReleaseLoader? loader,
    ChapterReleaseNotifier? notifier,
    Future<bool> Function()? wifiChecker,
    Future<bool> Function()? notificationsAllowed,
    DateTime Function()? now,
    this.maxEntriesPerCheck,
    this.maxConsecutiveFailures = 5,
    this.failureRetryDelay = const Duration(minutes: 15),
  })  : _loader = loader ?? MahomiService.shared.loadChaptersForMedia,
        _notifier =
            notifier ?? NotificationService.shared.notifyChapterReleases,
        _wifiChecker =
            wifiChecker ?? NativePlatformService.instance.isWifiConnected,
        _notificationsAllowed =
            notificationsAllowed ?? _defaultNotificationsAllowed,
        _now = now ?? DateTime.now;

  static final ChapterReleaseService shared = ChapterReleaseService();

  final ChapterReleaseLoader _loader;
  final ChapterReleaseNotifier _notifier;
  final Future<bool> Function() _wifiChecker;
  final Future<bool> Function() _notificationsAllowed;
  final DateTime Function() _now;

  /// Optional safety cap for tests or custom callers. `null` checks every
  /// eligible Stack title.
  final int? maxEntriesPerCheck;

  /// Stops a pass after this many titles fail in a row so a dead source does
  /// not spend minutes timing out on every Stack entry.
  final int maxConsecutiveFailures;
  final Duration failureRetryDelay;

  bool _checking = false;
  int _checked = 0;
  int _total = 0;
  String? _currentTitle;
  DateTime? _retryNotBefore;
  ChapterReleaseCheckResult? _lastResult;

  bool get isChecking => _checking;
  int get checkedCount => _checked;
  int get totalCount => _total;
  String? get currentTitle => _currentTitle;
  ChapterReleaseCheckResult? get lastResult => _lastResult;
  DateTime? get retryNotBefore => _retryNotBefore;

  /// Automatic entry point used on launch, lifecycle resume, and while the app
  /// is open. Skips silently when disabled, not due, waiting for Wi-Fi, or
  /// already running.
  Future<ChapterReleaseCheckResult> maybeRunDueCheck({
    required LibraryRepository library,
    required AppPreferencesRepository prefs,
  }) async {
    if (_checking) {
      return _skipped('alreadyRunning', 'A chapter check is already running.');
    }
    if (!prefs.chapterNotificationsEnabled) {
      return _skipped('disabled', 'Chapter notifications are off.');
    }
    if (!prefs.mahomiEnabled) {
      return _skipped('mahomiDisabled', 'Mahomi is turned off in Settings.');
    }
    final now = _now();
    final last = prefs.lastChapterCheckAt;
    if (last != null) {
      final elapsed = now.difference(last);
      if (!elapsed.isNegative &&
          elapsed < prefs.chapterCheckFrequency.interval) {
        return _skipped('notDue', null);
      }
    }
    final retryAt = _retryNotBefore;
    if (retryAt != null && now.isBefore(retryAt)) {
      return _skipped('retryCooldown', null);
    }
    return _runCheck(library: library, prefs: prefs, manual: false);
  }

  /// Explicit user-triggered check from Settings. Bypasses the interval timer
  /// but still respects Mahomi availability and the Wi-Fi-only preference.
  Future<ChapterReleaseCheckResult> checkNow({
    required LibraryRepository library,
    required AppPreferencesRepository prefs,
  }) async {
    if (_checking) {
      return _skipped('alreadyRunning', 'A chapter check is already running.');
    }
    if (!prefs.mahomiEnabled) {
      final result = _skipped(
        'mahomiDisabled',
        'Mahomi is turned off in Settings.',
      );
      _lastResult = result;
      notifyListeners();
      return result;
    }
    return _runCheck(library: library, prefs: prefs, manual: true);
  }

  ChapterReleaseCheckResult _skipped(String reason, String? message) {
    return ChapterReleaseCheckResult(
      checked: 0,
      total: 0,
      newChapters: 0,
      updatedTitles: 0,
      seeded: 0,
      failed: 0,
      skipped: true,
      skipReason: reason,
      skipMessage: message,
    );
  }

  Future<ChapterReleaseCheckResult> _runCheck({
    required LibraryRepository library,
    required AppPreferencesRepository prefs,
    required bool manual,
  }) async {
    // Set the guard synchronously before any await so launch/resume/periodic
    // checks cannot overlap.
    _checking = true;
    _checked = 0;
    _total = 0;
    _currentTitle = null;
    notifyListeners();

    try {
      var notificationsAllowed = true;
      try {
        notificationsAllowed = await _notificationsAllowed();
      } catch (_) {
        notificationsAllowed = true;
      }
      if (!notificationsAllowed) {
        // Do not advance baselines or the schedule while alerts cannot be
        // delivered; the next check after permission is granted catches up.
        final result = _skipped(
          'notificationsDisabled',
          'Allow notifications to get chapter alerts.',
        );
        if (manual) {
          _lastResult = result;
        }
        return result;
      }

      if (prefs.chapterCheckWifiOnly) {
        var wifi = true;
        try {
          wifi = await _wifiChecker();
        } catch (_) {
          wifi = true;
        }
        if (!wifi) {
          final result = _skipped(
            'wifiRequired',
            'Connect to Wi-Fi to check for new chapters.',
          );
          if (manual) {
            _lastResult = result;
          }
          return result;
        }
      }

      final baselines = await _loadBaselines();
      final statuses = prefs.chapterNotificationStatuses;
      final eligible = <TrackedEntry>[];
      for (final entry in library.entries) {
        if (!_matchesStatus(entry, statuses)) continue;
        eligible.add(entry);
      }
      eligible.sort((a, b) {
        final ta = baselines[a.id]?.checkedAt;
        final tb = baselines[b.id]?.checkedAt;
        if (ta == null && tb == null) {
          final byUpdated = b.updatedAt.compareTo(a.updatedAt);
          if (byUpdated != 0) return byUpdated;
          return a.media.title.compareTo(b.media.title);
        }
        if (ta == null) return -1;
        if (tb == null) return 1;
        final byTime = ta.compareTo(tb);
        if (byTime != 0) return byTime;
        return a.media.title.compareTo(b.media.title);
      });
      final cap = maxEntriesPerCheck;
      final queue = cap == null
          ? eligible
          : eligible.take(cap < 1 ? 1 : cap).toList();

      if (queue.isEmpty) {
        final now = _now();
        try {
          await prefs.recordChapterCheck(
            checkedAt: now,
            newChapterCount: 0,
            error: null,
          );
        } catch (_) {}
        final result = ChapterReleaseCheckResult(
          checked: 0,
          total: 0,
          newChapters: 0,
          updatedTitles: 0,
          seeded: 0,
          failed: 0,
          skipped: false,
          completedAt: now,
        );
        _lastResult = result;
        return result;
      }

      final alerts = <ChapterReleaseAlert>[];
      final failures = <ChapterCheckFailure>[];
      var seeded = 0;
      var failed = 0;
      var processed = 0;
      var consecutiveFailures = 0;
      var stoppedEarly = false;
      String? firstError;

      _total = queue.length;
      notifyListeners();

      for (var i = 0; i < queue.length; i++) {
        final entry = queue[i];
        _currentTitle = entry.media.title;
        notifyListeners();
        try {
          final result = await _loader(
            entry.media,
            overrideLanguage: entry.preferredLanguage,
            preferredScanlator: entry.preferredScanlator,
            stickToScanlator: entry.stickToScanlator,
            forcedSourceId: _sourceIdOf(entry.sourceExtensionId),
            forcedMatchedId: entry.matchedSourceId,
            forcedMatchedUrl: entry.matchedUrl,
            forcedMatchedSlug: entry.matchedSlug,
            forcedMatchedTitle: entry.matchedTitle,
            prefs: prefs,
          );
          final outcome = _processEntry(entry, result, baselines);
          baselines[entry.id] = outcome.baseline;
          if (outcome.seeded) seeded++;
          if (outcome.alert != null) alerts.add(outcome.alert!);
          consecutiveFailures = 0;
        } catch (e) {
          final reason = mahomiErrorMessage(e);
          failed++;
          consecutiveFailures++;
          firstError ??= reason;
          failures.add(
            ChapterCheckFailure(
              entryId: entry.id,
              title: entry.media.title,
              reason: reason,
            ),
          );
        }
        processed = i + 1;
        _checked = processed;
        notifyListeners();
        final limit = maxConsecutiveFailures < 1 ? 1 : maxConsecutiveFailures;
        if (consecutiveFailures >= limit && processed < queue.length) {
          stoppedEarly = true;
          break;
        }
      }

      _pruneBaselines(baselines, library);
      await _saveBaselines(baselines);

      final totalNewChapters = alerts.fold<int>(
        0,
        (sum, alert) => sum + alert.newChapterCount,
      );
      final completedAt = _now();
      final allFailed = processed > 0 && failed == processed;
      String? errorToPersist;
      if (failures.isNotEmpty) {
        final preview = failures.take(3).map((f) => f.title).join(', ');
        final remaining = failures.length - 3;
        if (failures.length == 1) {
          final f = failures.first;
          errorToPersist = "Couldn't check ${f.title}: ${f.reason}";
        } else if (remaining > 0) {
          errorToPersist =
              "Couldn't check $preview (+$remaining more).";
        } else {
          errorToPersist = "Couldn't check $preview.";
        }
        if (allFailed && firstError != null && failures.length > 1) {
          errorToPersist = '$errorToPersist $firstError';
        }
      } else if (allFailed) {
        errorToPersist = firstError ?? 'Could not check for new chapters.';
      }
      if (stoppedEarly && !allFailed) {
        final base = errorToPersist == null ? '' : '$errorToPersist ';
        errorToPersist =
            '${base}Stopped after $failed failed check${failed == 1 ? '' : 's'}.';
      }

      if (alerts.isNotEmpty) {
        try {
          await UpdateEventsService.shared.recordChapterReleases(alerts);
        } catch (_) {}
        try {
          await _notifier(alerts);
        } catch (_) {}
      }

      try {
        await prefs.recordChapterCheck(
          checkedAt: allFailed ? null : completedAt,
          newChapterCount: allFailed ? 0 : totalNewChapters,
          error: errorToPersist,
        );
      } catch (_) {}

      if (allFailed) {
        _retryNotBefore = completedAt.add(failureRetryDelay);
      } else {
        _retryNotBefore = null;
      }

      final result = ChapterReleaseCheckResult(
        checked: processed,
        total: queue.length,
        newChapters: totalNewChapters,
        updatedTitles: alerts.length,
        seeded: seeded,
        failed: failed,
        skipped: false,
        error: errorToPersist,
        completedAt: completedAt,
        alerts: List.unmodifiable(alerts),
        failures: List.unmodifiable(failures),
      );
      _lastResult = result;
      return result;
    } finally {
      _checking = false;
      _currentTitle = null;
      notifyListeners();
    }
  }

  /// Stack status filters also honour AniList/tracker state, since specific
  /// tracking can leave the local status on Plan to Read while the title is
  /// actively being read on AniList.
  bool _matchesStatus(TrackedEntry entry, Set<ReadingStatus> statuses) {
    if (statuses.contains(entry.status)) return true;
    // Respect explicit local terminal states even if an isolated tracker
    // state in Specific mode is still marked Reading.
    if (entry.status == ReadingStatus.completed ||
        entry.status == ReadingStatus.dropped) {
      return false;
    }
    for (final state in entry.trackerStates.values) {
      if (statuses.contains(state.status)) return true;
    }
    return false;
  }

  ({_EntryBaseline baseline, ChapterReleaseAlert? alert, bool seeded})
      _processEntry(
    TrackedEntry entry,
    MahomiLoadResult result,
    Map<String, _EntryBaseline> baselines,
  ) {
    final uniqueNumbers = <double>[];
    for (final chapter in result.chapters) {
      final number = parseEpisodeNumber(chapter, title: entry.media.title);
      if (number == null || !number.isFinite || number <= 0) continue;
      uniqueNumbers.add(number);
    }
    uniqueNumbers.sort();
    final numbers = <double>[];
    for (final number in uniqueNumbers) {
      if (numbers.isEmpty || (number - numbers.last).abs() > 1e-9) {
        numbers.add(number);
      }
    }

    double? latest;
    if (numbers.isNotEmpty) {
      latest = numbers.last;
    } else if (result.sourceChapterCount != null &&
        result.sourceChapterCount! > 0) {
      latest = result.sourceChapterCount!.toDouble();
    }
    final chapterCount = result.chapters.length;
    final fingerprint = _fingerprint(entry, result);
    final checkedAt = _now();
    final previous = baselines[entry.id];

    if (previous == null || previous.fingerprint != fingerprint) {
      final known = entry.latestChapterNumber;
      // On a first check where the reader already recorded a known chapter,
      // alert past it — guarding against absurd parse glitches (e.g. a year
      // parsed as a chapter number). On source/match fingerprint changes, seed
      // silently at the higher value to avoid false alerts.
      if (previous == null &&
          latest != null &&
          known != null &&
          latest > known + 1e-9 &&
          !((latest - known) > 500 && chapterCount <= 25)) {
        final newNumbers = numbers.where((n) => n > known + 1e-9).length;
        return (
          baseline: _EntryBaseline(
            fingerprint: fingerprint,
            latestNumber: latest,
            chapterCount: chapterCount,
            checkedAt: checkedAt,
          ),
          alert: ChapterReleaseAlert(
            entryId: entry.id,
            title: entry.media.title,
            newChapterCount: newNumbers > 0 ? newNumbers : 1,
            latestChapterNumber: latest,
            totalChapterCount: chapterCount,
            sourceName: result.source.name,
            language: result.language,
          ),
          seeded: false,
        );
      }
      final seedLatest =
          latest != null && known != null && known > latest ? known : latest;
      return (
        baseline: _EntryBaseline(
          fingerprint: fingerprint,
          latestNumber: seedLatest,
          chapterCount: chapterCount,
          checkedAt: checkedAt,
        ),
        alert: null,
        seeded: true,
      );
    }

    ChapterReleaseAlert? alert;
    var nextLatest = previous.latestNumber;
    var nextCount = chapterCount;

    if (latest != null) {
      if (previous.latestNumber == null) {
        if (chapterCount > previous.chapterCount) {
          // Previously empty/unparseable baseline; real new chapter(s) arrived.
          alert = ChapterReleaseAlert(
            entryId: entry.id,
            title: entry.media.title,
            newChapterCount: chapterCount - previous.chapterCount,
            latestChapterNumber: latest,
            totalChapterCount: chapterCount,
            sourceName: result.source.name,
            language: result.language,
          );
          nextLatest = latest;
          nextCount = chapterCount;
        } else if (chapterCount == previous.chapterCount) {
          // Labels became parseable without adding chapters; adopt silently.
          nextLatest = latest;
          nextCount = chapterCount;
        } else {
          // Temporary truncation below the non-numeric high-water mark.
          nextLatest = null;
          nextCount = previous.chapterCount;
        }
      } else if (latest > previous.latestNumber! + 1e-9) {
        final jump = latest - previous.latestNumber!;
        final countDelta = chapterCount - previous.chapterCount;
        // Reject absurd single-check parse glitches (e.g. "Special 2026" parsed
        // as chapter 2026 when only 1 item was added).
        final looksLikeParseGlitch = jump > 500 && countDelta <= 25;
        if (!looksLikeParseGlitch) {
          final newNumbers =
              numbers.where((n) => n > previous.latestNumber! + 1e-9).length;
          alert = ChapterReleaseAlert(
            entryId: entry.id,
            title: entry.media.title,
            newChapterCount: newNumbers > 0 ? newNumbers : 1,
            latestChapterNumber: latest,
            totalChapterCount: chapterCount,
            sourceName: result.source.name,
            language: result.language,
          );
          nextLatest = latest;
        }
      }
      if (previous.latestNumber != null &&
          previous.latestNumber! > latest + 1e-9) {
        nextLatest = previous.latestNumber;
      }
    } else {
      if (previous.latestNumber == null &&
          chapterCount > previous.chapterCount) {
        alert = ChapterReleaseAlert(
          entryId: entry.id,
          title: entry.media.title,
          newChapterCount: chapterCount - previous.chapterCount,
          totalChapterCount: chapterCount,
          sourceName: result.source.name,
          language: result.language,
        );
      }
      if (previous.latestNumber == null) {
        // Preserve the high-water mark so temporary source truncation doesn't
        // cause duplicate or false non-numeric chapter alerts.
        nextCount =
            chapterCount > previous.chapterCount
                ? chapterCount
                : previous.chapterCount;
      } else {
        nextCount = chapterCount;
      }
    }

    return (
      baseline: _EntryBaseline(
        fingerprint: fingerprint,
        latestNumber: nextLatest,
        chapterCount: nextCount,
        checkedAt: checkedAt,
      ),
      alert: alert,
      seeded: false,
    );
  }

  String _fingerprint(TrackedEntry entry, MahomiLoadResult result) {
    final language = result.language.trim().toLowerCase();
    final scanlator = (entry.preferredScanlator ?? '').trim().toLowerCase();
    return [
      result.source.id ?? '',
      language,
      scanlator,
      entry.stickToScanlator ? '1' : '0',
      result.matchedId,
    ].join('|');
  }

  String? _sourceIdOf(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (!trimmed.startsWith('mahomi:')) return null;
    final id = trimmed.substring('mahomi:'.length).trim();
    return id.isEmpty ? null : id;
  }

  void _pruneBaselines(
    Map<String, _EntryBaseline> baselines,
    LibraryRepository library,
  ) {
    final validIds = library.allRecords.map((e) => e.id).toSet();
    baselines.removeWhere((id, _) => !validIds.contains(id));
  }

  Future<Map<String, _EntryBaseline>> _loadBaselines() async {
    final baselines = <String, _EntryBaseline>{};
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(AppConstants.chapterReleaseStateStorageKey);
      if (raw == null || raw.isEmpty) return baselines;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return baselines;
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final map = <String, dynamic>{};
        for (final field in value.entries) {
          if (field.key is String) {
            map[field.key as String] = field.value;
          }
        }
        final baseline = _EntryBaseline.fromJson(map);
        if (baseline != null) {
          baselines[entry.key.toString()] = baseline;
        }
      }
    } catch (_) {}
    return baselines;
  }

  Future<void> _saveBaselines(Map<String, _EntryBaseline> baselines) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        AppConstants.chapterReleaseStateStorageKey,
        jsonEncode({
          for (final entry in baselines.entries)
            entry.key: entry.value.toJson(),
        }),
      );
    } catch (_) {}
  }
}
