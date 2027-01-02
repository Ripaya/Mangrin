import 'dart:io';

import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:path_provider/path_provider.dart';

/// Persistent on-device cache for Mahomi's single `bundle.json`.
/// Stores the active file plus a `.bak` copy of the previous valid bundle and
/// replaces the active file atomically via `.tmp` write + rename.
class FileMahomiBundleStore implements BundleCacheStore {
  FileMahomiBundleStore({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directoryProvider;

  Future<Directory> _bundleDir() async {
    final base = await _directoryProvider();
    final dir = Directory('${base.path}/mahomi');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _activeFile() async => File('${(await _bundleDir()).path}/bundle.json');
  Future<File> _backupFile() async => File('${(await _bundleDir()).path}/bundle.json.bak');
  Future<File> _tempFile() async => File('${(await _bundleDir()).path}/bundle.json.tmp');

  @override
  Future<String?> readActive() async {
    try {
      final file = await _activeFile();
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> readBackup() async {
    try {
      final file = await _backupFile();
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeAtomic(String rawJson) async {
    final active = await _activeFile();
    final backup = await _backupFile();
    final temp = await _tempFile();

    await temp.writeAsString(rawJson, flush: true);
    if (await active.exists()) {
      try {
        await active.copy(backup.path);
      } catch (_) {}
    }
    await temp.rename(active.path);
  }
}
