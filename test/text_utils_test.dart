import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/utils/text_utils.dart';

void main() {
  group('TextUtils.cleanHtmlText', () {
    test('strips HTML tags and decodes double-encoded MAL RSS entities', () {
      const raw =
          '<p>Sakana Sakatsuki&amp;#039;s <b>Hoshi Tabi</b> &amp;mdash; &amp;quot;Star Tripper&amp;quot; &amp;amp; Co.</p>';
      expect(
        TextUtils.cleanHtmlText(raw),
        "Sakana Sakatsuki's Hoshi Tabi — \"Star Tripper\" & Co.",
      );
    });

    test('decodes numeric and hex character references', () {
      expect(TextUtils.cleanHtmlText('Hello &#39;World&#x21;'), "Hello 'World!");
    });
  });

  group('TextUtils.parseRssDate & formatRelativeTime', () {
    test('parses RFC-822 pubDate with numeric timezone offset', () {
      final parsed = TextUtils.parseRssDate('Thu, 17 Dec 2026 04:21:23 -0800');
      expect(parsed, isNotNull);
      expect(parsed!.toUtc().year, 2026);
      expect(parsed.toUtc().month, 12);
      expect(parsed.toUtc().day, 17);
      expect(parsed.toUtc().hour, 12);
    });

    test('formats relative time accurately', () {
      final now = DateTime(2026, 12, 18, 12, 0);
      expect(
        TextUtils.formatRelativeTime(
          now.subtract(const Duration(minutes: 15)),
          now: now,
        ),
        '15m ago',
      );
      expect(
        TextUtils.formatRelativeTime(
          now.subtract(const Duration(hours: 4)),
          now: now,
        ),
        '4h ago',
      );
      expect(
        TextUtils.formatRelativeTime(
          now.subtract(const Duration(days: 10)),
          now: now,
        ),
        'Dec 8',
      );
    });
  });
}
