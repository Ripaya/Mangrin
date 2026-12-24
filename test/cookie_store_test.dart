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
}
