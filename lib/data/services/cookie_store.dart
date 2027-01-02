import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Disk-persisted cookie jar keyed by host, shared between `MahomiService`,
/// `MangrinBridgeNetwork`, and the native Cloudflare challenge WebView.
class CookieStore {
  CookieStore({this._prefs, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  static final CookieStore shared = CookieStore();

  static const String _storageKey = 'mangrin_cookies_v1';
  static const String _expiryStorageKey = 'mangrin_cookie_expiry_v1';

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
  final DateTime Function() _now;
  final Map<String, Map<String, String>> _store = {};
  final Map<String, Map<String, int>> _expiry = {};
  Future<void>? _loadFuture;

  Future<void> load() => _loadFuture ??= _loadInternal();

  Future<void> _loadInternal() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final raw = _prefs!.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              _store[entry.key.toString()] = (entry.value as Map).map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              );
            }
          }
        }
      }
      final rawExp = _prefs!.getString(_expiryStorageKey);
      if (rawExp != null && rawExp.isNotEmpty) {
        final decodedExp = jsonDecode(rawExp);
        if (decodedExp is Map) {
          for (final entry in decodedExp.entries) {
            if (entry.value is Map) {
              final map = <String, int>{};
              for (final item in (entry.value as Map).entries) {
                final v = item.value;
                if (v is num) map[item.key.toString()] = v.toInt();
              }
              if (map.isNotEmpty) _expiry[entry.key.toString()] = map;
            }
          }
        }
      }
      if (_pruneExpired()) {
        await _persist();
      }
    } catch (_) {}
  }

  bool _pruneExpired() {
    final nowMs = _now().millisecondsSinceEpoch;
    var changed = false;
    for (final host in _expiry.keys.toList()) {
      final hostExp = _expiry[host];
      if (hostExp == null) continue;
      for (final name in hostExp.keys.toList()) {
        final expiresAt = hostExp[name];
        if (expiresAt != null && expiresAt <= nowMs) {
          hostExp.remove(name);
          if (_store[host]?.remove(name) != null) changed = true;
        }
      }
      if (hostExp.isEmpty) _expiry.remove(host);
      if (_store[host]?.isEmpty == true) _store.remove(host);
    }
    return changed;
  }

  String _hostOf(String urlOrHost) {
    final uri = Uri.tryParse(urlOrHost);
    if (uri != null && uri.host.isNotEmpty) return uri.host.toLowerCase();
    return urlOrHost.trim().toLowerCase();
  }

  bool _isValidDomainForHost(String requestHost, String domain) {
    final d = domain.trim().replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    if (d.isEmpty || !d.contains('.')) return false;
    return requestHost == d || requestHost.endsWith('.$d');
  }

  Map<String, String> cookiesForHost(String urlOrHost) {
    if (_pruneExpired()) {
      unawaited(_persist());
    }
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
    final expJar = _expiry[host];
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
        expJar?.remove(name);
      } else {
        if (jar[name] != value) {
          jar[name] = value;
          changed = true;
        }
        // Replacing a cookie via merged Cookie header (e.g. fresh WebView
        // challenge capture) must clear any stale finite expiry so the new
        // value isn't pruned immediately on the next read.
        if (expJar?.remove(name) != null) {
          changed = true;
        }
      }
    }
    if (expJar != null && expJar.isEmpty) _expiry.remove(host);
    if (jar.isEmpty) _store.remove(host);
    if (changed) await _persist();
  }

  Future<void> setResponseCookies(String url, List<String> setCookies) async {
    if (setCookies.isEmpty) return;
    final expanded = <String>[
      for (final raw in setCookies) ...raw.split('\n'),
    ];
    await setCookieHeaders(url, expanded);
  }

  /// Applies raw Set-Cookie header lines (multiple allowed) for [url].
  ///
  /// Handles Domain (validated against the request host), Expires, and
  /// Max-Age: expired cookies are removed from both the target domain and the
  /// exact host, domain cookies are stored under their domain host so
  /// parent-domain merging still applies, and attribute pairs are never
  /// treated as cookie names/values.
  Future<void> setCookieHeaders(String url, List<String> headers) async {
    await load();
    final host = _hostOf(url);
    if (host.isEmpty || headers.isEmpty) return;
    final now = _now();
    var changed = false;
    for (final raw in headers) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final parsed = _parseSetCookieLine(line, now: now);
      if (parsed == null) continue;
      final rawDomain = parsed.domain?.trim();
      final hasDomain = rawDomain != null && rawDomain.isNotEmpty;
      if (hasDomain && !_isValidDomainForHost(host, rawDomain)) {
        // Reject cross-domain cookie writes (e.g. a.com setting for b.com).
        continue;
      }
      final targetHost = hasDomain
          ? rawDomain.replaceFirst(RegExp(r'^\.'), '').toLowerCase()
          : host;
      if (parsed.expired || parsed.value.isEmpty) {
        if (_store[targetHost]?.remove(parsed.name) != null) changed = true;
        _expiry[targetHost]?.remove(parsed.name);
        if (_store[targetHost]?.isEmpty == true) _store.remove(targetHost);
        if (_expiry[targetHost]?.isEmpty == true) _expiry.remove(targetHost);
        if (targetHost != host) {
          if (_store[host]?.remove(parsed.name) != null) changed = true;
          _expiry[host]?.remove(parsed.name);
          if (_store[host]?.isEmpty == true) _store.remove(host);
          if (_expiry[host]?.isEmpty == true) _expiry.remove(host);
        }
        continue;
      }
      final jar = _store.putIfAbsent(targetHost, () => {});
      if (jar[parsed.name] != parsed.value) {
        jar[parsed.name] = parsed.value;
        changed = true;
      }
      if (parsed.expiresAtMs != null) {
        final expJar = _expiry.putIfAbsent(targetHost, () => {});
        if (expJar[parsed.name] != parsed.expiresAtMs) {
          expJar[parsed.name] = parsed.expiresAtMs!;
          changed = true;
        }
      } else if (_expiry[targetHost]?.remove(parsed.name) != null) {
        if (_expiry[targetHost]!.isEmpty) _expiry.remove(targetHost);
        changed = true;
      }
    }
    if (changed) await _persist();
  }

  Future<void> clear({String? url}) async {
    await load();
    if (url == null) {
      _store.clear();
      _expiry.clear();
    } else {
      final host = _hostOf(url);
      _store.remove(host);
      _expiry.remove(host);
    }
    await _persist();
  }

  Future<void> _persist() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs!.setString(_storageKey, jsonEncode(_store));
      await _prefs!.setString(_expiryStorageKey, jsonEncode(_expiry));
    } catch (_) {}
  }
}

class _ParsedSetCookie {
  const _ParsedSetCookie({
    required this.name,
    required this.value,
    this.domain,
    this.expiresAtMs,
    required this.expired,
  });

  final String name;
  final String value;
  final String? domain;
  final int? expiresAtMs;
  final bool expired;
}

DateTime? _parseExpiresDate(String val) {
  final trimmed = val.trim();
  if (trimmed.isEmpty) return null;
  final m = RegExp(
    r'^(?:[A-Za-z]+,\s*)?(\d{1,2})[\s\-]([A-Za-z]{3})[\s\-](\d{2,4})\s+(\d{1,2}):(\d{2}):(\d{2})(?:\s+(?:GMT|UTC|\+0000|-0000))?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (m == null) return DateTime.tryParse(trimmed)?.toUtc();
  const monthNames = <String>[
    'jan', 'feb', 'mar', 'apr', 'may', 'jun',
    'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
  ];
  final monthIdx = monthNames.indexOf(m.group(2)!.toLowerCase());
  if (monthIdx < 0) return null;
  var year = int.parse(m.group(3)!);
  if (year < 100) year += year >= 70 ? 1900 : 2000;
  return DateTime.utc(
    year,
    monthIdx + 1,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6)!),
  );
}

_ParsedSetCookie? _parseSetCookieLine(String line, {required DateTime now}) {
  final segments = line.split(';');
  final nv = segments.first.split('=');
  if (nv.length < 2) return null;
  final name = nv[0].trim();
  if (name.isEmpty ||
      CookieStore._cookieAttributes.contains(name.toLowerCase())) {
    return null;
  }
  final value = nv.sublist(1).join('=').trim();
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
  // Per RFC 6265, Max-Age takes precedence over Expires.
  int? expiresAtMs;
  bool expired = false;
  if (maxAge != null) {
    if (maxAge <= Duration.zero) {
      expired = true;
    } else {
      expiresAtMs = now.add(maxAge).millisecondsSinceEpoch;
    }
  } else if (expires != null) {
    if (!expires.isAfter(now)) {
      expired = true;
    } else {
      expiresAtMs = expires.millisecondsSinceEpoch;
    }
  }
  return _ParsedSetCookie(
    name: name,
    value: value,
    domain: domain,
    expiresAtMs: expiresAtMs,
    expired: expired,
  );
}
