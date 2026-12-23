import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/crash/crash_guard.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/app_preferences_repository.dart';
import 'package:mangrin/data/services/history_service.dart';
import 'package:mangrin/data/services/trailer_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('CrashGuard classifies transient errors as non-fatal', () {
    expect(
      CrashGuard.isNonFatalError(const SocketException('No route')),
      isTrue,
    );
    expect(
      CrashGuard.isNonFatalError(
        const SocketException('Failed host lookup: m3z.mfcdn3.xyz'),
      ),
      isTrue,
    );
    expect(CrashGuard.isNonFatalError(TimeoutException('Timed out')), isTrue);
    expect(
      CrashGuard.isNonFatalError(
        StateError('setState() called after dispose()'),
      ),
      isTrue,
    );
    expect(
      CrashGuard.isNonFatalError(StateError('Critical invariant broken')),
      isFalse,
    );
  });

  test(
    'AppPreferencesRepository persists 3-mode background and hex colors',
    () async {
      final prefs = AppPreferencesRepository();
      await prefs.load();

      expect(prefs.backgroundMode, AppBackgroundMode.staticColor);
      expect(await prefs.setBackgroundHexColor('3b82f6'), isTrue);
      expect(prefs.backgroundHexColor, '#3B82F6');
      expect(await prefs.setBackgroundHexColor('not-a-color'), isFalse);

      await prefs.setBackgroundMode(AppBackgroundMode.vibrantGlow);
      final reloaded = AppPreferencesRepository();
      await reloaded.load();
      expect(reloaded.backgroundMode, AppBackgroundMode.vibrantGlow);
      expect(reloaded.backgroundHexColor, '#3B82F6');
    },
  );

  test(
    'HistoryService records visited, read, tracked and respects incognito',
    () async {
      final history = HistoryService();
      await history.load();
      const media = MediaItem(
        id: 'anilist:1',
        title: 'Test Manga',
        format: MediaFormat.manga,
        publishingStatus: PublishingStatus.releasing,
        source: 'anilist',
      );

      await history.recordVisited(media);
      await history.recordRead(
        media,
        chapterLabel: 'Chapter 5',
        chapterNumber: 5,
      );
      await history.recordTracked(media, statusLabel: 'Reading');
      await history.recordVisited(
        const MediaItem(
          id: 'anilist:2',
          title: 'Hidden',
          format: MediaFormat.manga,
          publishingStatus: PublishingStatus.releasing,
          source: 'anilist',
        ),
        incognito: true,
      );

      expect(history.entries.length, 3);
      expect(history.entries.first.type, HistoryEventType.tracked);
      await history.removeIds({'anilist:1:visited'});
      expect(history.entries.length, 2);
      await history.clearAll();
      expect(history.isEmpty, isTrue);
    },
  );

  test('TrailerService accepts only official publisher channels', () {
    expect(TrailerService.isOfficialChannel('WEBTOON'), isTrue);
    expect(TrailerService.isOfficialChannel('Tappytoon'), isTrue);
    expect(TrailerService.isOfficialChannel('VIZ Media'), isTrue);
    expect(TrailerService.isOfficialChannel('Jump Channel'), isTrue);
    expect(TrailerService.isOfficialChannel('Random Fan Reuploads'), isFalse);
  });
}
