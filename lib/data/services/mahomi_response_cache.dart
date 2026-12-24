import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Small JSON response cache with an in-memory tier plus an on-disk tier and
/// per-entry TTLs. Used by [MahomiService] for chapter lists, search results,
/// and resolved page URL lists so repeated navigation stays instant and works
/// across app restarts until the TTL expires.
class MahomiResponseCache {
  MahomiResponseCache({
    Future<Directory> Function()? directoryProvider,
    DateTime Function()? clock,
  })  : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory,
        _clock = clock ?? DateTime.now;

  static final MahomiResponseCache shared = MahomiResponseCache();

  final Future<Directory> Function() _directoryProvider;
  final DateTime Function() _clock;
  final Map<String, _MahomiCacheEntry> _memory = {};
  Future<Directory>? _directoryFuture;

  int get _nowMs => _clock().millisecondsSinceEpoch;

  String _memoryKey(String namespace, String key) => '$namespace\u0000$key';

  String _hash(String input) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  Future<Directory> _cacheDir() async {
    try {
      final base = await (_directoryFuture ??= _directoryProvider());
      return Directory('${base.path}/mahomi_response_cache');
    } catch (_) {
      _directoryFuture = null;
      rethrow;
    }
  }

  Future<Directory> _dir() async {
    final dir = await _cacheDir();
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  File _fileIn(Directory dir, String namespace, String key) {
    final safeNs = namespace.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File('${dir.path}/${safeNs}_${_hash('$namespace\u0000$key')}.json');
  }

  Future<File> _fileFor(String namespace, String key) async {
    final dir = await _dir();
    return _fileIn(dir, namespace, key);
  }

  Future<Directory?> _existingDir() async {
    try {
      final dir = await _cacheDir();
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteFile(String namespace, String key) async {
    try {
      final dir = await _existingDir();
      if (dir == null) return;
      final file = _fileIn(dir, namespace, key);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Returns the cached [value] for [namespace]/[key], or `null` when missing
  /// or expired.
  Future<Object?> get(String namespace, String key) async {
    final memKey = _memoryKey(namespace, key);
    final nowMs = _nowMs;
    final mem = _memory[memKey];
    if (mem != null) {
      if (nowMs < mem.expiresAtMs) return mem.value;
      _memory.remove(memKey);
      unawaited(_deleteFile(namespace, key));
      return null;
    }
    try {
      final dir = await _existingDir();
      if (dir == null) return null;
      final file = _fileIn(dir, namespace, key);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.isEmpty) {
        unawaited(_deleteFile(namespace, key));
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        unawaited(_deleteFile(namespace, key));
        return null;
      }
      final expiresRaw = decoded['expiresAt'];
      if (expiresRaw is! num) {
        unawaited(_deleteFile(namespace, key));
        return null;
      }
      final expiresAtMs = expiresRaw.toInt();
      if (nowMs >= expiresAtMs) {
        unawaited(_deleteFile(namespace, key));
        return null;
      }
      final value = decoded['value'];
      _memory[memKey] = _MahomiCacheEntry(value, expiresAtMs);
      return value;
    } catch (_) {
      return null;
    }
  }

  Future<void> put(
    String namespace,
    String key,
    Object? value, {
    required Duration ttl,
  }) async {
    if (ttl <= Duration.zero) return;
    final expiresAtMs = _nowMs + ttl.inMilliseconds;
    _memory[_memoryKey(namespace, key)] = _MahomiCacheEntry(
      value,
      expiresAtMs,
    );
    try {
      final encoded = jsonEncode({
        'expiresAt': expiresAtMs,
        'value': value,
      });
      final file = await _fileFor(namespace, key);
      final tmp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await tmp.writeAsString(encoded, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // Disk persistence is best effort; memory cache still serves this run.
    }
  }

  Future<void> remove(String namespace, String key) async {
    _memory.remove(_memoryKey(namespace, key));
    await _deleteFile(namespace, key);
  }

  void clearMemory() => _memory.clear();

  Future<void> clear() async {
    _memory.clear();
    try {
      final dir = await _existingDir();
      if (dir != null) await dir.delete(recursive: true);
    } catch (_) {}
    _directoryFuture = null;
  }
}

class _MahomiCacheEntry {
  const _MahomiCacheEntry(this.value, this.expiresAtMs);

  final Object? value;
  final int expiresAtMs;
}
