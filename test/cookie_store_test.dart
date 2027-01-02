import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mangrin/data/services/cookie_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('setCookieHeaders parses Set-Cookie lines with Domain/Max-Age', () async {
    final store = CookieStore();
    await store.load();
    await store.setCookieHeaders('https://www.example.com/', [
      'cf_clearance=abc123; Path=/; Domain=example.com; Secure',
      'session=x; Path=/; Domain=.example.com; Max-Age=3600',
      'gone=1; Max-Age=0',
    ]);
    final header = store.cookieHeaderForUrl('https://www.example.com/');
    expect(header, contains('cf_clearance=abc123'));
    expect(header, contains('session=x'));
    expect(header, isNot(contains('gone=')));
  });

  test('expired cookies (Expires in the past) are removed', () async {
    final store = CookieStore();
    await store.load();
    await store.setCookieHeaders('https://www.example.com/', [
      'old=1; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
    ]);
    final header = store.cookieHeaderForUrl('https://www.example.com/');
    expect(header, isNull);
  });

  test('setCookieHeader still stores merged name=value pairs', () async {
    final store = CookieStore();
    await store.load();
    await store.setCookieHeader('https://www.example.com/', 'a=1; Path=/');
    expect(store.cookieHeaderForUrl('https://www.example.com/'), 'a=1');
  });

  test('expiring Domain cookie removes it from the domain host', () async {
    final store = CookieStore();
    await store.load();
    await store.setCookieHeaders('https://sub.example.com/', [
      'cf_clearance=valid; Domain=.example.com; Max-Age=3600',
    ]);
    expect(
      store.cookieHeaderForUrl('https://sub.example.com/'),
      'cf_clearance=valid',
    );
    await store.setCookieHeaders('https://other.example.com/', [
      'cf_clearance=; Domain=.example.com; Max-Age=0',
    ]);
    expect(store.cookieHeaderForUrl('https://sub.example.com/'), isNull);
  });

  test('rejects cross-domain cookie writes and prunes expired finite TTLs', () async {
    var clock = DateTime.utc(2026, 12, 25, 0, 0);
    final store = CookieStore(now: () => clock);
    await store.load();
    await store.setCookieHeaders('https://a.example.com/', [
      'evil=1; Domain=victim.net; Max-Age=3600',
      'short=ok; Max-Age=60',
    ]);
    expect(store.cookieHeaderForUrl('https://victim.net/'), isNull);
    expect(store.cookieHeaderForUrl('https://a.example.com/'), 'short=ok');
    clock = clock.add(const Duration(seconds: 61));
    expect(store.cookieHeaderForUrl('https://a.example.com/'), isNull);
  });

  test('setCookieHeader clears stale finite expiry when updating cookie value',
      () async {
    var clock = DateTime.utc(2026, 12, 25, 0, 0);
    final store = CookieStore(now: () => clock);
    await store.load();
    await store.setCookieHeaders('https://www.example.com/', [
      'cf_clearance=old; Max-Age=60',
    ]);
    clock = clock.add(const Duration(seconds: 30));
    await store.setCookieHeader(
      'https://www.example.com/',
      'cf_clearance=fresh_from_webview',
    );
    clock = clock.add(const Duration(seconds: 45));
    expect(
      store.cookieHeaderForUrl('https://www.example.com/'),
      'cf_clearance=fresh_from_webview',
    );
  });
}
