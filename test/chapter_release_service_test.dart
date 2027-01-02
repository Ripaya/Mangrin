import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/chapter_release.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/source_models.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/chapter_release_service.dart';
import 'package:mangrin/data/services/mahomi_service.dart';
import 'package:mangrin/features/you/settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _media(String id, String title) => MediaItem(
      id: id,
      source: 'anilist',
      title: title,
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      totalChapters: 20,
    );

MahomiLoadResult _result(
  List<double> chapters, {
  String sourceId = 'mangafire',
  String language = 'en',
  String matchedId = 'match-1',
  double? rawSourceChapterCount,
}) {
  final episodes = chapters
      .map(
        (n) => DEpisode(
          episodeNumber: n.toString(),
          name: 'Chapter $n',
          url: 'https://example.org/chapter/$n',
          scanlator: 'Group',
          language: language,
        ),
      )
      .toList();
  final latest = chapters.isEmpty ? null : chapters.reduce((a, b) => a > b ? a : b);
  return MahomiLoadResult(
    source: Source(
      id: sourceId,
      name: sourceId,
      baseUrl: 'https://example.org',
    ),
    chapters: episodes,
    language: language,
    availableLanguages: [language],
    scanlators: const ['Group'],
    matchedId: matchedId,
    primaryScanlator: 'Group',
    primaryScanlatorMaxChapter: latest,
    sourceChapterCount: rawSourceChapterCount?.toInt() ?? latest?.floor(),
    confirmedChapterCount: latest?.ceil(),
  );
}

MahomiLoadResult _resultWithLabels(
  List<String> labels, {
  String sourceId = 'mangafire',
  String language = 'en',
  String matchedId = 'match-1',
}) {
  final episodes = [
    for (var i = 0; i < labels.length; i++)
      DEpisode(
        episodeNumber: labels[i],
        name: labels[i],
        url: 'https://example.org/chapter/$i',
        scanlator: 'Group',
        language: language,
      ),
  ];
  return MahomiLoadResult(
    source: Source(
      id: sourceId,
      name: sourceId,
      baseUrl: 'https://example.org',
    ),
    chapters: episodes,
    language: language,
    availableLanguages: [language],
    scanlators: const ['Group'],
    matchedId: matchedId,
    primaryScanlator: 'Group',
  );
}

Future<({LibraryRepository library, AppPreferencesRepository prefs})>
    _repos() async {
  final library = LibraryRepository();
  final prefs = AppPreferencesRepository();
  await Future.wait([library.load(), prefs.load()]);
  // On branch `compability`, Mahomi defaults to disabled; opt in for
  // chapter-release service tests that exercise an active Mahomi source.
  await prefs.setMahomiEnabled(true);
  return (library: library, prefs: prefs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('notification preferences persist, restore, and reset on deleteAllData',
      () async {
    final repos = await _repos();
    final prefs = repos.prefs;
    expect(prefs.chapterNotificationsEnabled, isTrue);
    expect(prefs.chapterNotificationStatuses, {ReadingStatus.reading});
    expect(prefs.chapterCheckFrequency, ChapterCheckFrequency.every6Hours);
    expect(prefs.chapterCheckWifiOnly, isFalse);

    await prefs.setChapterNotificationsEnabled(false);
    await prefs.toggleChapterNotificationStatus(ReadingStatus.planToRead);
    await prefs.toggleChapterNotificationStatus(ReadingStatus.onHold);
    await prefs.toggleChapterNotificationStatus(ReadingStatus.reading);
    await prefs.setChapterCheckFrequency(ChapterCheckFrequency.every3Hours);
    await prefs.setChapterCheckWifiOnly(true);
    final checkedAt = DateTime(2026, 5, 1, 12, 30);
    await prefs.recordChapterCheck(
      checkedAt: checkedAt,
      newChapterCount: 2,
      error: null,
    );

    final reloaded = AppPreferencesRepository();
    await reloaded.load();
    expect(reloaded.chapterNotificationsEnabled, isFalse);
    expect(
      reloaded.chapterNotificationStatuses,
      {ReadingStatus.planToRead, ReadingStatus.onHold},
    );
    expect(reloaded.chapterCheckFrequency, ChapterCheckFrequency.every3Hours);
    expect(reloaded.chapterCheckWifiOnly, isTrue);
    expect(reloaded.lastChapterCheckAt, checkedAt);
    expect(reloaded.lastChapterCheckNewChapters, 2);
    expect(reloaded.lastChapterCheckError, isNull);

    await reloaded.deleteAllData(repos.library);
    expect(reloaded.chapterNotificationsEnabled, isTrue);
    expect(reloaded.chapterNotificationStatuses, {ReadingStatus.reading});
    expect(reloaded.chapterCheckFrequency, ChapterCheckFrequency.every6Hours);
    expect(reloaded.chapterCheckWifiOnly, isFalse);
    expect(reloaded.lastChapterCheckAt, isNull);
  });

  test('seeds silently, detects new chapters, and deduplicates repeats',
      () async {
    final repos = await _repos();
    final media = _media('anilist:1', 'Test Manga');
    await repos.library.trackMedia(media, status: ReadingStatus.reading);

    var chapters = <double>[9, 10];
    var now = DateTime(2026, 6, 1, 10);
    final alerts = <ChapterReleaseAlert>[];
    var loaderCalls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        loaderCalls++;
        return _result(chapters);
      },
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
      now: () => now,
    );

    final first =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(first.seeded, 1);
    expect(first.newChapters, 0);
    expect(alerts, isEmpty);
    expect(repos.prefs.lastChapterCheckAt, now);
    expect(repos.prefs.lastChapterCheckNewChapters, 0);
    expect(service.lastResult?.seeded, 1);

    chapters = [9, 10, 11.5];
    now = now.add(const Duration(hours: 1));
    final second =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(second.seeded, 0);
    expect(second.newChapters, 1);
    expect(second.updatedTitles, 1);
    expect(alerts, hasLength(1));
    expect(alerts.single.entryId, media.id);
    expect(alerts.single.title, 'Test Manga');
    expect(alerts.single.latestChapterNumber, 11.5);
    expect(alerts.single.newChapterCount, 1);
    expect(repos.prefs.lastChapterCheckAt, now);
    expect(repos.prefs.lastChapterCheckNewChapters, 1);

    now = now.add(const Duration(minutes: 10));
    final third =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(third.newChapters, 0);
    expect(alerts, hasLength(1));
    expect(loaderCalls, 3);
  });

  test('reports multiple new chapters since the previous baseline', () async {
    final repos = await _repos();
    await repos.library
        .trackMedia(_media('anilist:2', 'Batch Title'), status: ReadingStatus.reading);
    var chapters = <double>[4, 5];
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
              {overrideLanguage,
              preferredScanlator,
              stickToScanlator = false,
              forcedSourceId,
              forcedMatchedId,
              forcedMatchedUrl,
              forcedMatchedSlug,
              forcedMatchedTitle,
              prefs}) async =>
          _result(chapters),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
    );
    await service.checkNow(library: repos.library, prefs: repos.prefs);
    chapters = [4, 5, 6, 7, 7.5];
    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.newChapters, 3);
    expect(alerts.single.newChapterCount, 3);
    expect(alerts.single.latestChapterNumber, 7.5);
  });

  test('respects eligible statuses and passes saved Mahomi preferences',
      () async {
    final repos = await _repos();
    final reading = await repos.library
        .trackMedia(_media('anilist:3', 'Reading Title'), status: ReadingStatus.reading);
    await repos.library.upsertEntry(
      reading.copyWith(
        preferredLanguage: 'es',
        preferredScanlator: 'Latin Team',
        stickToScanlator: true,
        sourceExtensionId: 'mahomi:mangafire',
        matchedSourceId: 'forced-id',
        matchedTitle: 'Forced Title',
        matchedUrl: 'https://example.org/title/forced-id',
        matchedSlug: 'forced-slug',
      ),
    );
    await repos.library.trackMedia(
      _media('anilist:4', 'Plan Title'),
      status: ReadingStatus.planToRead,
    );
    await repos.library.trackMedia(
      _media('anilist:5', 'Hold Title'),
      status: ReadingStatus.onHold,
    );
    await repos.library.trackMedia(
      _media('anilist:6', 'Completed Title'),
      status: ReadingStatus.completed,
    );

    final calls = <Map<String, dynamic>>[];
    final service = ChapterReleaseService(
      loader: (media,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls.add({
          'id': media.id,
          'language': overrideLanguage,
          'scanlator': preferredScanlator,
          'stick': stickToScanlator,
          'source': forcedSourceId,
          'matchedId': forcedMatchedId,
          'matchedUrl': forcedMatchedUrl,
          'matchedSlug': forcedMatchedSlug,
          'matchedTitle': forcedMatchedTitle,
          'prefs': prefs,
        });
        return _result([1]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );

    await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(calls.map((c) => c['id']), ['anilist:3']);
    final call = calls.single;
    expect(call['language'], 'es');
    expect(call['scanlator'], 'Latin Team');
    expect(call['stick'], isTrue);
    expect(call['source'], 'mangafire');
    expect(call['matchedId'], 'forced-id');
    expect(call['matchedUrl'], 'https://example.org/title/forced-id');
    expect(call['matchedSlug'], 'forced-slug');
    expect(call['matchedTitle'], 'Forced Title');
    expect(call['prefs'], same(repos.prefs));

    calls.clear();
    await repos.prefs.toggleChapterNotificationStatus(ReadingStatus.planToRead);
    await repos.prefs.toggleChapterNotificationStatus(ReadingStatus.onHold);
    await repos.prefs.toggleChapterNotificationStatus(ReadingStatus.reading);
    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.checked, 2);
    expect(calls.map((c) => c['id']).toSet(), {'anilist:4', 'anilist:5'});
  });

  test('respects interval scheduling, disabled state, and Wi-Fi-only checks',
      () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:7', 'Scheduled Title'),
      status: ReadingStatus.reading,
    );
    var now = DateTime(2026, 6, 2, 8);
    var wifi = false;
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        return _result([1]);
      },
      notifier: (_) async {},
      wifiChecker: () async => wifi,
      now: () => now,
    );

    // Disabled feature skips immediately.
    await repos.prefs.setChapterNotificationsEnabled(false);
    final off = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(off.skipReason, 'disabled');
    expect(calls, 0);

    // Re-enable with Wi-Fi-only: skips until Wi-Fi is available.
    await repos.prefs.setChapterNotificationsEnabled(true);
    await repos.prefs.setChapterCheckWifiOnly(true);
    final noWifi = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(noWifi.skipReason, 'wifiRequired');
    expect(calls, 0);
    expect(repos.prefs.lastChapterCheckAt, isNull);

    final manualNoWifi =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(manualNoWifi.skipped, isTrue);
    expect(manualNoWifi.skipReason, 'wifiRequired');
    expect(service.lastResult?.skipMessage, contains('Wi-Fi'));

    // With Wi-Fi, the due check runs and records the timestamp.
    wifi = true;
    await repos.prefs.setChapterCheckFrequency(ChapterCheckFrequency.hourly);
    final due = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(due.skipped, isFalse);
    expect(calls, 1);
    expect(repos.prefs.lastChapterCheckAt, now);

    now = now.add(const Duration(minutes: 30));
    final tooSoon = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(tooSoon.skipped, isTrue);
    expect(tooSoon.skipReason, 'notDue');
    expect(calls, 1);

    now = now.add(const Duration(minutes: 45));
    final next = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(next.skipped, isFalse);
    expect(calls, 2);
  });

  test('source or match context changes reseed silently', () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:8', 'Context Title'),
      status: ReadingStatus.reading,
    );
    var sourceId = 'mangafire';
    var chapters = <double>[10];
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
              {overrideLanguage,
              preferredScanlator,
              stickToScanlator = false,
              forcedSourceId,
              forcedMatchedId,
              forcedMatchedUrl,
              forcedMatchedSlug,
              forcedMatchedTitle,
              prefs}) async =>
          _result(chapters, sourceId: sourceId, matchedId: 'match-$sourceId'),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
    );
    await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(alerts, isEmpty);

    sourceId = 'mangadex';
    chapters = [11];
    final reseeded =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(reseeded.seeded, 1);
    expect(reseeded.newChapters, 0);
    expect(alerts, isEmpty);

    chapters = [11, 12];
    final detected =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(detected.newChapters, 1);
    expect(alerts.single.latestChapterNumber, 12);
  });

  test('all-failed check surfaces friendly error without advancing schedule',
      () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:9', 'Failing Title'),
      status: ReadingStatus.reading,
    );
    var now = DateTime(2026, 6, 3, 9);
    var shouldFail = true;
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        if (shouldFail) {
          throw StateError('No results found for "Failing Title".');
        }
        return _result([3]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
      now: () => now,
      failureRetryDelay: const Duration(minutes: 15),
    );

    final failed =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(failed.failed, 1);
    expect(failed.hasError, isTrue);
    expect(failed.error, contains('No results found'));
    expect(repos.prefs.lastChapterCheckAt, isNull);
    expect(repos.prefs.lastChapterCheckError, contains('No results found'));
    expect(service.retryNotBefore, now.add(const Duration(minutes: 15)));

    final cooldown = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(cooldown.skipReason, 'retryCooldown');
    expect(calls, 1);

    now = now.add(const Duration(minutes: 16));
    shouldFail = false;
    final ok = await service.maybeRunDueCheck(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(ok.skipped, isFalse);
    expect(ok.newChapters, 0);
    expect(calls, 2);
    expect(repos.prefs.lastChapterCheckAt, now);
    expect(repos.prefs.lastChapterCheckError, isNull);
  });

  test('non-numeric chapter labels notify on each growth and keep high-water count',
      () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:150', 'Side Story Title'),
      status: ReadingStatus.reading,
    );
    var labels = <String>['Prologue', 'Extra A'];
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async =>
          _resultWithLabels(labels),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
    );

    final seeded =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(seeded.seeded, 1);
    expect(alerts, isEmpty);

    labels = ['Prologue', 'Extra A', 'Extra B'];
    final first =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(first.newChapters, 1);
    expect(alerts.single.newChapterCount, 1);
    expect(alerts.single.latestChapterNumber, isNull);
    expect(alerts.single.totalChapterCount, 3);

    labels = ['Prologue', 'Extra A', 'Extra B', 'Extra C'];
    final second =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(second.newChapters, 1);
    expect(alerts, hasLength(2));
    expect(alerts.last.totalChapterCount, 4);

    // Temporary source truncation does not alert or lower the high-water mark.
    labels = ['Prologue'];
    final truncated =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(truncated.newChapters, 0);
    expect(alerts, hasLength(2));

    labels = ['Prologue', 'Extra A', 'Extra B', 'Extra C'];
    final restored =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(restored.newChapters, 0);
    expect(alerts, hasLength(2));

    labels = ['Prologue', 'Extra A', 'Extra B', 'Extra C', 'Extra D'];
    final next =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(next.newChapters, 1);
    expect(alerts, hasLength(3));
    expect(alerts.last.totalChapterCount, 5);
  });

  test('skips without advancing baselines while notifications are denied',
      () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:180', 'Permission Title'),
      status: ReadingStatus.reading,
    );
    var allowed = false;
    var chapters = <double>[1];
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
              {overrideLanguage,
              preferredScanlator,
              stickToScanlator = false,
              forcedSourceId,
              forcedMatchedId,
              forcedMatchedUrl,
              forcedMatchedSlug,
              forcedMatchedTitle,
              prefs}) async =>
          _result(chapters),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
      notificationsAllowed: () async => allowed,
    );

    final denied =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(denied.skipped, isTrue);
    expect(denied.skipReason, 'notificationsDisabled');
    expect(repos.prefs.lastChapterCheckAt, isNull);
    expect(alerts, isEmpty);

    allowed = true;
    final seeded =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(seeded.seeded, 1);
    expect(alerts, isEmpty);

    chapters = [1, 2];
    final released =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(released.newChapters, 1);
    expect(alerts.single.latestChapterNumber, 2);
  });

  test('first check alerts past a chapter already known from the reader',
      () async {
    final repos = await _repos();
    final media = _media('anilist:190', 'Known Latest Title');
    final entry = await repos.library.trackMedia(
      media,
      status: ReadingStatus.reading,
    );
    await repos.library.upsertControlState(
      entry.copyWith(latestChapterNumber: 5),
    );
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
              {overrideLanguage,
              preferredScanlator,
              stickToScanlator = false,
              forcedSourceId,
              forcedMatchedId,
              forcedMatchedUrl,
              forcedMatchedSlug,
              forcedMatchedTitle,
              prefs}) async =>
          _result([4, 5, 6]),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
    );

    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.seeded, 0);
    expect(result.newChapters, 1);
    expect(alerts.single.latestChapterNumber, 6);
  });

  test('tracker status counts toward eligibility', () async {
    final repos = await _repos();
    final entry = await repos.library.trackMedia(
      _media('anilist:200', 'Tracker Status Title'),
      status: ReadingStatus.planToRead,
    );
    await repos.library.upsertControlState(
      entry.copyWith(
        trackerStates: {
          'AniList': TrackerServiceState(
            service: 'AniList',
            status: ReadingStatus.reading,
            chaptersRead: 3,
          ),
        },
      ),
    );
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        return _result([1]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );

    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.checked, 1);
    expect(calls, 1);
  });

  test('stops a pass after repeated failures and keeps remaining titles first',
      () async {
    final repos = await _repos();
    for (var i = 0; i < 10; i++) {
      await repos.library.trackMedia(
        _media('anilist:fail-$i', 'Failing Title $i'),
        status: ReadingStatus.reading,
      );
    }
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        throw StateError('source unavailable');
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );

    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.checked, 5);
    expect(result.total, 10);
    expect(result.failed, 5);
    expect(calls, 5);
    expect(result.error, contains('source unavailable'));
    expect(repos.prefs.lastChapterCheckAt, isNull);
  });

  test('default checks every eligible Stack title', () async {
    final repos = await _repos();
    for (var i = 0; i < 30; i++) {
      await repos.library.trackMedia(
        _media('anilist:$i', 'All Title $i'),
        status: ReadingStatus.reading,
      );
    }
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        return _result([1]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );
    expect(service.maxEntriesPerCheck, isNull);
    final result =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(result.checked, 30);
    expect(calls, 30);
  });

  test('first chapter after an empty baseline is announced', () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:170', 'Upcoming Title'),
      status: ReadingStatus.planToRead,
    );
    await repos.prefs.setChapterNotificationStatuses({
      ReadingStatus.planToRead,
    });
    var chapters = <double>[];
    final alerts = <ChapterReleaseAlert>[];
    final service = ChapterReleaseService(
      loader: (m,
              {overrideLanguage,
              preferredScanlator,
              stickToScanlator = false,
              forcedSourceId,
              forcedMatchedId,
              forcedMatchedUrl,
              forcedMatchedSlug,
              forcedMatchedTitle,
              prefs}) async =>
          _result(chapters),
      notifier: (items) async => alerts.addAll(items),
      wifiChecker: () async => true,
    );

    final seeded =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(seeded.seeded, 1);
    expect(alerts, isEmpty);

    chapters = [1];
    final released =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(released.newChapters, 1);
    expect(alerts.single.latestChapterNumber, 1);
    expect(alerts.single.newChapterCount, 1);
  });

  test('overlapping checks are rejected while a run is in progress', () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:160', 'Overlap Title'),
      status: ReadingStatus.reading,
    );
    final gate = Completer<MahomiLoadResult>();
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) {
        calls++;
        return gate.future;
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );

    final firstFuture =
        service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(service.isChecking, isTrue);
    await pumpEventQueue();
    final second =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(second.skipped, isTrue);
    expect(second.skipReason, 'alreadyRunning');
    expect(calls, 1);

    gate.complete(_result([1]));
    final first = await firstFuture;
    expect(first.skipped, isFalse);
    expect(service.isChecking, isFalse);
  });

  test('rotates capped checks toward least recently checked titles', () async {
    final repos = await _repos();
    for (var i = 0; i < 3; i++) {
      await repos.library.trackMedia(
        _media('anilist:10$i', 'Title $i'),
        status: ReadingStatus.reading,
      );
    }
    var now = DateTime(2026, 6, 4, 7);
    final checkedIds = <String>[];
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        checkedIds.add(m.id);
        return _result([1]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
      now: () => now,
      maxEntriesPerCheck: 2,
    );

    final first =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(first.checked, 2);
    expect(checkedIds, hasLength(2));

    now = now.add(const Duration(minutes: 1));
    final second =
        await service.checkNow(library: repos.library, prefs: repos.prefs);
    expect(second.checked, 2);
    expect(checkedIds, hasLength(4));
    expect(checkedIds.sublist(2).contains(checkedIds[0]), isFalse);
  });

  testWidgets('Settings exposes chapter notification controls and manual check',
      (tester) async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:200', 'Settings Title'),
      status: ReadingStatus.reading,
    );
    var calls = 0;
    final service = ChapterReleaseService(
      loader: (m,
          {overrideLanguage,
          preferredScanlator,
          stickToScanlator = false,
          forcedSourceId,
          forcedMatchedId,
          forcedMatchedUrl,
          forcedMatchedSlug,
          forcedMatchedTitle,
          prefs}) async {
        calls++;
        return _result([5]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: SettingsScreen(
          prefs: repos.prefs,
          library: repos.library,
          releaseService: service,
        ),
      ),
    );
    await tester.pump();

    final scrollable = find.byType(CustomScrollView);
    await tester.dragUntilVisible(
      find.text('Chapter notifications'),
      scrollable,
      const Offset(0, -300),
    );
    await tester.pump();
    expect(find.text('Chapter notifications'), findsOneWidget);

    await tester.dragUntilVisible(
      find.text('On Hold'),
      scrollable,
      const Offset(0, -250),
    );
    await tester.tap(find.text('On Hold'));
    await tester.pump();
    expect(
      repos.prefs.chapterNotificationStatuses,
      contains(ReadingStatus.onHold),
    );

    await tester.dragUntilVisible(
      find.text('Check now'),
      scrollable,
      const Offset(0, -250),
    );
    await tester.tap(find.text('Check now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, 1);
    expect(repos.prefs.lastChapterCheckAt, isNotNull);
    expect(find.textContaining('Up to date'), findsOneWidget);
  });

  test('chapter release check records exact failing content titles and reasons',
      () async {
    final repos = await _repos();
    await repos.library.trackMedia(
      _media('anilist:10', 'Berserk'),
      status: ReadingStatus.reading,
    );
    await repos.library.trackMedia(
      _media('anilist:11', 'Vagabond'),
      status: ReadingStatus.reading,
    );

    final service = ChapterReleaseService(
      loader: (
        media, {
        overrideLanguage,
        preferredScanlator,
        stickToScanlator = false,
        forcedSourceId,
        forcedMatchedId,
        forcedMatchedUrl,
        forcedMatchedSlug,
        forcedMatchedTitle,
        prefs,
      }) async {
        if (media.id == 'anilist:10') {
          throw Exception('Source timed out');
        }
        return _result([1, 2, 3]);
      },
      notifier: (_) async {},
      wifiChecker: () async => true,
      notificationsAllowed: () async => true,
    );

    final res = await service.checkNow(
      library: repos.library,
      prefs: repos.prefs,
    );
    expect(res.failed, 1);
    expect(res.failedTitles, ['Berserk']);
    expect(res.failures.single.title, 'Berserk');
    expect(res.error, contains('Berserk'));
  });
}
