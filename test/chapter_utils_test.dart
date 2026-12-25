import 'package:mangrin/data/models/source_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/utils/chapter_utils.dart';

DEpisode episode(
  String number, {
  String? url,
  String? name,
}) {
  return DEpisode(
    url: url,
    name: name,
    episodeNumber: number,
  );
}

void main() {
  group('parseChapterValue / parseEpisodeNumber', () {
    test('parses numeric, labeled, volume-prefixed, and comma values', () {
      expect(parseChapterValue('12'), 12);
      expect(parseChapterValue('12.5'), 12.5);
      expect(parseChapterValue('12,5'), 12.5);
      expect(parseChapterValue('Chapter 7'), 7);
      expect(parseChapterValue('Ch. 4.5'), 4.5);
      expect(parseChapterValue('Episode #003'), 3);
      expect(parseChapterValue('Vol. 2 Chapter 3'), 3);
      expect(parseChapterValue('Season 2 Episode 5.5'), 5.5);
      expect(parseChapterValue(''), isNull);
      expect(parseChapterValue(null), isNull);
    });

    test('falls back to episode name when number field is empty', () {
      expect(
        parseChapterValue('', fallbackText: 'Chapter 9'),
        9,
      );
      expect(
        parseEpisodeNumber(episode('', name: 'Chapter 9')),
        9,
      );
      expect(
        parseEpisodeNumber(episode('Chapter 4.5', name: 'ignored')),
        4.5,
      );
    });
  });

  test('formatChapterNumber trims trailing decimal zeros', () {
    expect(formatChapterNumber(null), '');
    expect(formatChapterNumber(double.nan), '');
    expect(formatChapterNumber(12), '12');
    expect(formatChapterNumber(12.0), '12');
    expect(formatChapterNumber(12.5), '12.5');
    expect(formatChapterNumber(0.25), '0.25');
    expect(formatChapterNumber(12.500), '12.5');
  });

  test('chapterKey prefers url, then name, then episode number', () {
    expect(
      chapterKey(episode('1', url: 'https://a/1', name: 'One')),
      'https://a/1',
    );
    expect(chapterKey(episode('1', name: 'One')), 'One');
    expect(chapterKey(episode('1')), '1');
  });

  group('isChapterMarkedRead', () {
    test('uses progress and honours explicit read/unread overrides', () {
      final ch5 = episode('5', url: 'ch5');
      final ch55 = episode('5.5', url: 'ch55');

      expect(isChapterMarkedRead(ch5, chaptersRead: 5), isTrue);
      expect(isChapterMarkedRead(ch5, chaptersRead: 4.9), isFalse);
      expect(isChapterMarkedRead(ch55, chaptersRead: 5.5), isTrue);

      expect(
        isChapterMarkedRead(
          ch5,
          chaptersRead: 5,
          unreadKeys: const {'ch5'},
        ),
        isFalse,
      );
      expect(
        isChapterMarkedRead(
          ch55,
          chaptersRead: 5,
          readKeys: const {'ch55'},
        ),
        isTrue,
      );
      expect(
        isChapterMarkedRead(episode(''), chaptersRead: 10),
        isFalse,
      );
    });
  });

  group('advanceChapterReadWatermark', () {
    test('advances contiguously over canonical keys and stops at gaps', () {
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 0,
          chaptersRead: 10,
          readKeys: const {'ch:10'},
          unreadKeys: const {},
        ),
        0,
      );
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 0,
          chaptersRead: 0,
          readKeys: const {'ch:1', 'ch:2', 'ch:4'},
          unreadKeys: const {},
        ),
        2,
      );
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 2,
          chaptersRead: 3,
          readKeys: const {'ch:2', 'ch:3', 'ch:4', 'ch:6'},
          unreadKeys: const {},
        ),
        4,
      );
    });

    test('does not cross a chapter explicitly marked unread', () {
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 0,
          chaptersRead: 0,
          readKeys: const {'ch:1', 'ch:2', 'ch:3'},
          unreadKeys: const {'ch:2'},
        ),
        1,
      );
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 0,
          chaptersRead: 1,
          readKeys: const {},
          unreadKeys: const {'ch:1'},
        ),
        0,
      );
    });

    test('uses availableNumbers to cross missing gaps and protect decimals', () {
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 12,
          chaptersRead: 14,
          readKeys: const {'ch:12', 'ch:14'},
          unreadKeys: const {},
          availableNumbers: const [11, 12, 14, 15],
        ),
        14,
      );
      expect(
        advanceChapterReadWatermark(
          currentWatermark: 12,
          chaptersRead: 12,
          readKeys: const {'ch:12', 'ch:13'},
          unreadKeys: const {},
          availableNumbers: const [12, 12.5, 13],
        ),
        12,
      );
    });
  });

  test('computeUnreadCount prefers explicit count and uses watermark fallback',
      () {
    expect(
      computeUnreadCount(
        totalChapters: 20,
        chaptersRead: 10,
        chapterReadWatermark: 4,
      ),
      16,
    );
    expect(
      computeUnreadCount(
        totalChapters: 20,
        chaptersRead: 10,
        explicitUnreadCount: 3,
      ),
      3,
    );
    expect(
      computeUnreadCount(totalChapters: null, chaptersRead: 5),
      0,
    );
  });

  group('nextUnreadChapterIndex', () {
    test('returns 0 for an empty chapter list', () {
      expect(nextUnreadChapterIndex(const [], 0), 0);
    });

    test('selects the next chapter after decimal progress in either order',
        () {
      final oldestFirst = [
        episode('1', url: '1'),
        episode('2', url: '2'),
        episode('3', url: '3'),
      ];
      expect(
        nextUnreadChapterIndex(oldestFirst, 1.5),
        1,
      );

      final newestFirst = [
        episode('3', url: '3'),
        episode('2', url: '2'),
        episode('1', url: '1'),
      ];
      expect(
        nextUnreadChapterIndex(newestFirst, 1),
        1,
      );
      expect(
        nextUnreadChapterIndex(newestFirst, 0),
        2,
      );
    });

    test('skips chapters explicitly marked read and detects unread overrides',
        () {
      final newestFirst = [
        episode('3', url: '3'),
        episode('2', url: '2'),
        episode('1', url: '1'),
      ];
      // Progress 1 normally opens chapter 2; if chapter 2 was manually marked
      // read, continue at chapter 3.
      expect(
        nextUnreadChapterIndex(
          newestFirst,
          1,
          readKeys: const {'2'},
        ),
        0,
      );
      // With all chapters covered by progress, an explicit unread override
      // brings back that chapter as the next read target.
      expect(
        nextUnreadChapterIndex(
          newestFirst,
          3,
          unreadKeys: const {'2'},
        ),
        1,
      );
    });

    test('returns the first chapter in reading order when everything is read',
        () {
      final newestFirst = [episode('3'), episode('2'), episode('1')];
      expect(nextUnreadChapterIndex(newestFirst, 3), 0);
      final oldestFirst = [episode('1'), episode('2'), episode('3')];
      expect(nextUnreadChapterIndex(oldestFirst, 3), 2);
    });
  });

  group('chaptersUpToSelection', () {
    test('returns canonical chapters up to the highest selected chapter', () {
      final chapters = [
        episode('5', url: 's1/5'),
        episode('1', url: 's1/1'),
        episode('3', url: 's1/3'),
        episode('2', url: 's1/2'),
      ];
      final result = chaptersUpToSelection(
        chapters,
        {'s1/3'},
      );
      expect(
        result.map((e) => e.episodeNumber).toList(),
        equals(['1', '2', '3']),
      );
      expect(chaptersUpToSelection(chapters, const {}), isEmpty);
    });

    test('uses highest rank when multiple chapters are selected', () {
      final chapters = [
        episode('4', url: 's1/4'),
        episode('2', url: 's1/2'),
        episode('1', url: 's1/1'),
      ];
      final result = chaptersUpToSelection(
        chapters,
        {'s1/1', 's1/4'},
      );
      expect(result.length, 3);
      expect(result.last.episodeNumber, '4');
    });
  });

  group('sortChaptersAscending', () {
    test('places unparseable chapters at the end in stable order', () {
      final chapters = [
        episode('', name: 'Extra A', url: 'ex-a'),
        episode('3', url: '3'),
        episode('', name: 'Extra B', url: 'ex-b'),
        episode('1', url: '1'),
        episode('2', url: '2'),
      ];
      final sorted = sortChaptersAscending(chapters);
      expect(
        sorted.map((e) => e.url).toList(),
        equals(['1', '2', '3', 'ex-a', 'ex-b']),
      );
    });
  });

  test('advanceChapterReadWatermark does not skip unread decimal chapter', () {
    expect(
      advanceChapterReadWatermark(
        currentWatermark: 12,
        chaptersRead: 13,
        readKeys: const {'ch:12', 'ch:13'},
        unreadKeys: const {'ch:12.5'},
      ),
      12,
    );
  });
}
