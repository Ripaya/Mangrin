import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/utils/media_match_utils.dart';

DMedia media(String title) => DMedia(title: title);

void main() {
  group('bestMediaMatchIndex', () {
    test('returns -1 when results or targets are empty', () {
      expect(bestMediaMatchIndex([], ['Solo Leveling']), -1);
      expect(bestMediaMatchIndex([media('Solo Leveling')], []), -1);
      expect(bestMediaMatchIndex([media('Solo Leveling')], [null, '  ']), -1);
    });

    test('matches exact titles regardless of case and punctuation', () {
      final results = [
        media('Unrelated Story'),
        media('Solo Leveling!'),
        media('Solo Leveling Side Story'),
      ];
      expect(bestMediaMatchIndex(results, ['solo leveling']), 1);
    });

    test('matches any subtitle or synonym target and picks the closest result',
        () {
      final results = [
        media('Other Title'),
        media('Na Honjaman Level Up'),
        media('Solo Leveling'),
      ];
      expect(
        bestMediaMatchIndex(
          results,
          ['Solo Leveling', null, 'Na Honjaman Level Up'],
        ),
        2,
      );
      expect(
        bestMediaMatchIndex(
          results,
          ['English Title', 'Na Honjaman Level Up'],
        ),
        1,
      );
    });

    test('rejects unrelated multi-result matches', () {
      final results = [
        media('Naruto'),
        media('Bleach'),
      ];
      expect(bestMediaMatchIndex(results, ['Solo Leveling']), -1);
    });

    test('accepts a lone loosely related result but not a lone unrelated one',
        () {
      expect(
        bestMediaMatchIndex([media('Solo')], ['Solo Leveling']),
        0,
      );
      expect(
        bestMediaMatchIndex([media('Bleach')], ['Solo Leveling']),
        -1,
      );
    });
  });
}
