part of '../source_key_service.dart';

abstract class SourceKeyStore {
  Future<SourceKeyRecord?> read(String sourceId);
  Future<void> write(SourceKeyRecord record);
  Future<void> delete(String sourceId);
  Future<void> clearAll();
}

class MemorySourceKeyStore implements SourceKeyStore {
  final Map<String, SourceKeyRecord> _records = {};

  @override
  Future<SourceKeyRecord?> read(String sourceId) async => _records[sourceId];

  @override
  Future<void> write(SourceKeyRecord record) async {
    _records[record.sourceId] = record;
  }

  @override
  Future<void> delete(String sourceId) async {
    _records.remove(sourceId);
  }

  @override
  Future<void> clearAll() async {
    _records.clear();
  }
}

/// Atomic on-device persistence for generated source signing keys.
class FileSourceKeyStore implements SourceKeyStore {
  FileSourceKeyStore({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directoryProvider;

  String _safeId(String sourceId) =>
      sourceId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  Future<Directory> _keysDir() async {
    final base = await _directoryProvider();
    final dir = Directory('${base.path}/mahomi/source_keys');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _activeFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json');
  Future<File> _backupFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json.bak');
  Future<File> _tempFile(String sourceId) async =>
      File('${(await _keysDir()).path}/${_safeId(sourceId)}.json.tmp');

  @override
  Future<SourceKeyRecord?> read(String sourceId) async {
    for (final fileFuture in [_activeFile(sourceId), _backupFile(sourceId)]) {
      try {
        final file = await fileFuture;
        if (!await file.exists()) continue;
        final raw = await file.readAsString();
        if (raw.trim().isEmpty) continue;
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final record = SourceKeyRecord.fromJson(
          sourceId,
          Map<String, dynamic>.from(decoded),
          defaultOriginType: 'local',
        );
        if (record != null) return record;
      } catch (_) {
        // Try backup file on corruption.
      }
    }
    return null;
  }

  @override
  Future<void> write(SourceKeyRecord record) async {
    final active = await _activeFile(record.sourceId);
    final backup = await _backupFile(record.sourceId);
    final temp = await _tempFile(record.sourceId);
    final encoded =
        '${const JsonEncoder.withIndent('  ').convert(record.toJson())}\n';

    await temp.writeAsString(encoded, flush: true);
    if (await active.exists()) {
      try {
        await active.copy(backup.path);
      } catch (_) {}
    }
    await temp.rename(active.path);
  }

  @override
  Future<void> delete(String sourceId) async {
    for (final fileFuture in [
      _activeFile(sourceId),
      _backupFile(sourceId),
      _tempFile(sourceId),
    ]) {
      try {
        final file = await fileFuture;
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      final dir = await _keysDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}

