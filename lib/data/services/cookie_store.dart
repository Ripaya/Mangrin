import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Disk-persisted cookie jar keyed by host, shared between `MahomiService`,
/// `MangrinBridgeNetwork`, and the native Cloudflare challenge WebView.
class CookieStore {
  CookieStore({this._prefs});

  static final CookieStore shared = CookieStore();

  static const String _storageKey = 'mangrin_cookies_v1';

  static const Set<String> _cookieAttributes = {
    'path',
    'domain',
    'expires',
    'max-age',
    'samesite',
    'httponly',
    'secure',
    'priority',
    'partitioned',
  };

  SharedPreferences? _prefs;
  final Map<String, Map<String, String>> _store = {};
  Future<void>? _loadFuture;

  Future<void> load() => _loadFuture ??= _loadInternal();

  Future<void> _loadInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          _store[entry.key.toString()] = (entry.value as Map).map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          );
        }
      }
    } catch (_) {}
  }

  String _hostOf(String urlOrHost) {
    final uri = Uri.tryParse(urlOrHost);
    if (uri != null && uri.host.isNotEmpty) return uri.host.toLowerCase();
    return urlOrHost.trim().toLowerCase();
  }

  Map<String, String> cookiesForHost(String urlOrHost) {
    final host = _hostOf(urlOrHost);
    // Merge parent-domain cookies first so exact-host cookies override them
    // without dropping broader clearance cookies (e.g. cf_clearance).
    final merged = <String, String>{};
    final parents = _store.entries
        .where((e) => host != e.key && host.endsWith('.${e.key}'))
        .toList()
      ..sort((a, b) => a.key.length.compareTo(b.key.length));
    for (final entry in parents) {
      merged.addAll(entry.value);
    }
    final exact = _store[host];
    if (exact != null && exact.isNotEmpty) {
      merged.addAll(exact);
    }
    return Map.unmodifiable(merged);
  }

  String? cookieHeaderForUrl(String url) {
    final cookies = cookiesForHost(url);
    if (cookies.isEmpty) return null;
    return cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> setCookieHeader(String url, String rawHeader) async {
    await load();
    final host = _hostOf(url);
    if (host.isEmpty || rawHeader.trim().isEmpty) return;
    final jar = _store.putIfAbsent(host, () => {});
    var changed = false;
    final parts = rawHeader.split(RegExp(r';\s*'));
    for (final part in parts) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      final value = part.substring(eq + 1).trim();
      if (name.isEmpty || _cookieAttributes.contains(name.toLowerCase())) {
        continue;
      }
      if (value.isEmpty) {
        if (jar.remove(name) != null) changed = true;
      } else if (jar[name] != value) {
        jar[name] = value;
        changed = true;
      }
    }
    if (changed) await _persist();
  }

  Future<void> setResponseCookies(String url, List<String> setCookies) async {
    await load();
    final host = _hostOf(url);
    if (host.isEmpty || setCookies.isEmpty) return;
    final jar = _store.putIfAbsent(host, () => {});
    var changed = false;
    for (final raw in setCookies) {
      for (final line in raw.split('\n')) {
        final first = line.split(';').first.trim();
        final eq = first.indexOf('=');
        if (eq <= 0) continue;
        final name = first.substring(0, eq).trim();
        final value = first.substring(eq + 1).trim();
        if (name.isEmpty || _cookieAttributes.contains(name.toLowerCase())) {
          continue;
        }
        if (value.isEmpty) {
          if (jar.remove(name) != null) changed = true;
        } else if (jar[name] != value) {
          jar[name] = value;
          changed = true;
        }
      }
    }
    if (changed) await _persist();
  }

  Future<void> clear({String? url}) async {
    await load();
    if (url == null) {
      _store.clear();
    } else {
      _store.remove(_hostOf(url));
    }
    await _persist();
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(_storageKey, jsonEncode(_store));
    } catch (_) {}
  }
}
