import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LibraryRepository tracks, increments, persists, and removes entries',
      () async {
    final repo = LibraryRepository();
    await repo.load();
    expect(repo.entries, isEmpty);

    const manhwa = MediaItem(
      id: 'anilist:105398',
      source: 'anilist',
      title: 'Solo Leveling',
      format: MediaFormat.manhwa,
      publishingStatus: PublishingStatus.finished,
      totalChapters: 2,
    );

    await repo.trackMedia(manhwa, status: ReadingStatus.planToRead);
    expect(repo.entries, hasLength(1));

    // +1 moves planToRead -> reading
    final afterFirst = await repo.incrementChapter(manhwa.id);
    expect(afterFirst?.chaptersRead, 1);
    expect(afterFirst?.status, ReadingStatus.reading);

    // +1 reaching totalChapters on finished series -> completed
    final afterSecond = await repo.incrementChapter(manhwa.id);
    expect(afterSecond?.chaptersRead, 2);
    expect(afterSecond?.status, ReadingStatus.completed);

    // Reload from persisted SharedPreferences
    final reloaded = LibraryRepository();
    await reloaded.load();
    expect(reloaded.entries, hasLength(1));
    expect(reloaded.entryFor(manhwa.id)?.chaptersRead, 2);
    expect(reloaded.entryFor(manhwa.id)?.status, ReadingStatus.completed);

    await reloaded.removeEntry(manhwa.id);
    expect(reloaded.entries, isEmpty);
  });
}
