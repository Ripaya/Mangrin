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

  /// Applies raw Set-Cookie header lines (multiple allowed) for [url].
  ///
  /// Handles Domain, Expires and Max-Age: expired cookies are removed,
  /// domain cookies are stored under their domain host (so parent-domain
  /// merging still applies), and attribute pairs are never treated as
  /// cookie names/values.
  Future<void> setCookieHeaders(String url, List<String> headers) async {
    await load();
    final host = _hostOf(url);
    if (host.isEmpty || headers.isEmpty) return;
    var changed = false;
    for (final raw in headers) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final parsed = _parseSetCookieLine(line);
      if (parsed == null) continue;
      if (parsed.expired) {
        final jar = _store.putIfAbsent(host, () => {});
        if (jar.remove(parsed.name) != null) changed = true;
        continue;
      }
      final targetHost = parsed.domain != null && parsed.domain!.isNotEmpty
          ? parsed.domain!.replaceFirst(RegExp(r'^\.'), '').toLowerCase()
          : host;
      final jar = _store.putIfAbsent(targetHost, () => {});
      if (jar[parsed.name] != parsed.value) {
        jar[parsed.name] = parsed.value;
        changed = true;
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

class _ParsedSetCookie {
  const _ParsedSetCookie({
    required this.name,
    required this.value,
    this.domain,
    required this.expired,
  });

  final String name;
  final String value;
  final String? domain;
  final bool expired;
}

DateTime? _parseExpiresDate(String val) {
  final trimmed = val.trim();
  final m = RegExp(
    r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun),\s+(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
  ).firstMatch(trimmed);
  if (m == null) return DateTime.tryParse(trimmed);
  const monthNames = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return DateTime.utc(
    int.parse(m.group(4)!),
    monthNames.indexOf(m.group(3)!) + 1,
    int.parse(m.group(2)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6)!),
    int.parse(m.group(7)!),
  );
}

_ParsedSetCookie? _parseSetCookieLine(String line) {
  final segments = line.split(';');
  final nv = segments.first.split('=');
  if (nv.length < 2) return null;
  final name = nv[0].trim();
  if (name.isEmpty || CookieStore._cookieAttributes.contains(name.toLowerCase())) return null;
  var value = nv.sublist(1).join('=').trim();
  String? domain;
  DateTime? expires;
  Duration? maxAge;
  for (final seg in segments.skip(1)) {
    final eq = seg.indexOf('=');
    final key = (eq >= 0 ? seg.substring(0, eq) : seg).trim().toLowerCase();
    final val = eq >= 0 ? seg.substring(eq + 1).trim() : '';
    switch (key) {
      case 'domain':
        domain = val;
        break;
      case 'expires':
        final d = _parseExpiresDate(val);
        if (d != null) expires = d;
        break;
      case 'max-age':
        final n = int.tryParse(val);
        if (n != null) maxAge = Duration(seconds: n);
        break;
      default:
        break;
    }
  }
  final now = DateTime.now();
  final expired = (expires != null && expires.isBefore(now)) ||
      (maxAge != null && maxAge <= Duration.zero) ||
      (maxAge != null && now.isAfter(now.add(maxAge)));
  return _ParsedSetCookie(
    name: name,
    value: value,
    domain: domain,
    expired: expired,
  );
}
