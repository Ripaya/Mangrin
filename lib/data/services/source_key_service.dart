import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:path_provider/path_provider.dart';

part 'source_keys/source_key_models.dart';
part 'source_keys/source_key_store.dart';
part 'source_keys/source_key_extractor.dart';


final RegExp _captchaHtmlPattern = RegExp(
  r'captcha|challenge|error 1010',
  caseSensitive: false,
);

String _sha256Short(String input, [int length = 16]) {
  final digest = sha256.convert(utf8.encode(input)).toString();
  return digest.length <= length ? digest : digest.substring(0, length);
}

String _isoNowUtc([DateTime? now]) {
  final utc = (now ?? DateTime.now()).toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  final ss = utc.second.toString().padLeft(2, '0');
  return '$y-$m-${d}T$hh:$mm:${ss}Z';
}

String _normalizeOrigin(String raw) =>
    raw.trim().replaceAll(RegExp(r'/+$'), '');

String? _hostOf(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final uri = Uri.tryParse(raw.trim());
  final host = uri?.host.trim().toLowerCase();
  return (host == null || host.isEmpty) ? null : host;
}

bool _isHexOfLength(String value, int expectedLength) {
  if (expectedLength <= 0 || value.length != expectedLength) return false;
  return RegExp('^[a-f0-9]{$expectedLength}\$', caseSensitive: false)
      .hasMatch(value);
}

/// Key provider that blends persisted on-device generated keys with bundle
/// keys (picking whichever valid record is fresher) and automatically creates
/// fresh signing keys directly from the live source origin using its Mahomi
/// [SourceKeySpec] when missing or rotated.
class SelfHealingSourceKeyProvider implements MangafireKeyProvider {
  SelfHealingSourceKeyProvider({
    required this.sourceId,
    required this.originGetter,
    required this.specGetter,
    required this.headersGetter,
    required this.bundleLoader,
    required this.store,
    required this.extractor,
    this.onKeysUpdated,
  });

  final String sourceId;
  final String Function() originGetter;
  final SourceKeySpec? Function() specGetter;
  final Map<String, String> Function() headersGetter;
  final MahomiBundleLoader bundleLoader;
  final SourceKeyStore store;
  final SourceKeyExtractor extractor;
  final void Function(String sourceId, SourceKeyRecord record)? onKeysUpdated;

  SourceKeyRecord? _localRecord;
  bool _localLoaded = false;
  Future<MangafireKeys>? _inFlightRefresh;
  Future<SourceKeyRecord>? _inFlightLocalGenerate;

  SourceKeyRecord? _bundleRecord() {
    final raw = bundleLoader.activeBundle?.keysFor(sourceId);
    if (raw == null) return null;
    return SourceKeyRecord.fromJson(
      sourceId,
      raw,
      defaultOriginType: 'bundle',
    );
  }

  bool _matchesCurrentOrigin(SourceKeyRecord record) {
    final currentHost = _hostOf(originGetter());
    final keyHost = _hostOf(record.keys.apiOrigin);
    if (currentHost == null || keyHost == null) return true;
    return currentHost == keyHost;
  }

  SourceKeyRecord? _usableLocalRecord() {
    final local = _localRecord;
    if (local == null) return null;
    return _matchesCurrentOrigin(local) ? local : null;
  }

  static bool _isSameKeySet(SourceKeyRecord a, SourceKeyRecord b) {
    if (a.keys.prefix != b.keys.prefix) return false;
    if (a.keys.keyId.isNotEmpty && b.keys.keyId.isNotEmpty) {
      return a.keys.keyId == b.keys.keyId;
    }
    return a.keys.signKeyHex == b.keys.signKeyHex &&
        a.keys.dataKeyHex == b.keys.dataKeyHex;
  }

  /// Picks the fresher valid key set between on-device generated keys and
  /// bundle keys. Local keys win ties or when either timestamp is unavailable.
  static SourceKeyRecord? selectPreferredRecord(
    SourceKeyRecord? local,
    SourceKeyRecord? bundle,
  ) {
    if (local == null) return bundle;
    if (bundle == null) return local;
    final localTime = local.generatedAt;
    final bundleTime = bundle.generatedAt;
    if (localTime != null && bundleTime != null) {
      if (bundleTime.isAfter(localTime)) return bundle;
      return local;
    }
    if (localTime != null) return local;
    if (bundleTime != null) return bundle;
    return local;
  }

  Future<SourceKeyRecord?> loadLocalCached() async {
    if (_localLoaded) return _usableLocalRecord();
    _localLoaded = true;
    _localRecord = await store.read(sourceId);
    return _usableLocalRecord();
  }

  void clearMemoryCache() {
    _localRecord = null;
    _localLoaded = false;
  }

  SourceKeyStatus statusSnapshot({required bool requiresKeys}) {
    final local = _usableLocalRecord();
    final bundle = _bundleRecord();
    final active = selectPreferredRecord(local, bundle);
    return SourceKeyStatus(
      sourceId: sourceId,
      requiresKeys: requiresKeys,
      activeOriginType: active?.originType,
      keyId: active?.keys.keyId,
      build: active?.keys.build,
      prefix: active?.keys.prefix,
      generatedAt: active?.generatedAt,
      hasLocalKeys: local != null,
      hasBundleKeys: bundle != null,
    );
  }

  @override
  Future<MangafireKeys> ensure() async {
    await bundleLoader.loadCached();
    await loadLocalCached();
    final preferred =
        selectPreferredRecord(_usableLocalRecord(), _bundleRecord());
    if (preferred != null) return preferred.keys;
    return refresh();
  }

  @override
  Future<MangafireKeys> refresh() {
    final existing = _inFlightRefresh;
    if (existing != null) return existing;
    late final Future<MangafireKeys> future;
    future = _doRefresh().whenComplete(() {
      if (identical(_inFlightRefresh, future)) {
        _inFlightRefresh = null;
      }
    });
    _inFlightRefresh = future;
    return future;
  }

  Future<MangafireKeys> _doRefresh() async {
    await bundleLoader.loadCached();
    await loadLocalCached();
    final previous =
        selectPreferredRecord(_usableLocalRecord(), _bundleRecord());

    final spec = specGetter();
    SourceKeyRecord? extracted;
    Object? localError;
    if (extractor.isSupported &&
        spec != null &&
        spec.isSupportedStrategy &&
        originGetter().trim().isNotEmpty) {
      try {
        extracted = await generateLocalOnly();
        if (previous == null || !_isSameKeySet(previous, extracted)) {
          return extracted.keys;
        }
      } catch (e) {
        localError = e;
      }
    }

    // Fall back to refreshing the remote bundle if no key_spec is available,
    // local extraction failed, or it returned the same key set that was rejected.
    final bundleRes = await bundleLoader.refresh(force: true);
    final refreshedBundle = _bundleRecord();
    if (refreshedBundle != null &&
        (previous == null || !_isSameKeySet(previous, refreshedBundle))) {
      return refreshedBundle.keys;
    }

    if (extracted != null) {
      return extracted.keys;
    }

    if (localError is MahomiSourceException &&
        (localError.isWaf || localError.needsClient)) {
      throw localError;
    }
    if (localError is MahomiSourceException && extractor.isSupported) {
      throw localError;
    }
    if (bundleRes.error is MahomiSourceException) {
      throw bundleRes.error as MahomiSourceException;
    }
    if (localError != null) {
      throw MahomiSourceException(
        'schema_error',
        'Could not create $sourceId signing keys: $localError',
      );
    }
    throw MahomiSourceException(
      'network_error',
      'No valid $sourceId signing keys available (${bundleRes.error ?? 'missing'})',
    );
  }

  /// Generates fresh signing keys directly from the live source origin on-device
  /// and persists them atomically. Single-flight per source.
  Future<SourceKeyRecord> generateLocalOnly() {
    final existing = _inFlightLocalGenerate;
    if (existing != null) return existing;
    late final Future<SourceKeyRecord> future;
    future = _doGenerateLocalOnly().whenComplete(() {
      if (identical(_inFlightLocalGenerate, future)) {
        _inFlightLocalGenerate = null;
      }
    });
    _inFlightLocalGenerate = future;
    return future;
  }

  Future<SourceKeyRecord> _doGenerateLocalOnly() async {
    final origin = _normalizeOrigin(originGetter());
    if (origin.isEmpty) {
      throw StateError('No origin URL configured for source "$sourceId".');
    }
    final spec = specGetter();
    if (spec == null) {
      throw MahomiSourceException(
        'schema_error',
        'No key_spec configured for source "$sourceId" in Mahomi bundle.',
      );
    }
    final next = await extractor.extract(
      sourceId: sourceId,
      origin: origin,
      spec: spec,
      headers: headersGetter(),
    );
    _localLoaded = true;
    _localRecord = next;
    await store.write(next);
    onKeysUpdated?.call(sourceId, next);
    return next;
  }
}
