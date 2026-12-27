import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Minimal package metadata extracted directly from an APK's binary
/// `AndroidManifest.xml` (either locally or via HTTP `Range` requests).
class ApkManifestInfo {
  const ApkManifestInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
  });

  final String packageName;
  final String versionName;
  final int versionCode;

  String get versionKey => '$versionName+$versionCode';
}

/// Fetches a slice `[start, end]` (inclusive) of a remote file.
typedef RangeFetcher = Future<Uint8List?> Function(int start, int end);

/// Lightweight APK inspector that peeks into `AndroidManifest.xml` over HTTP
/// `Range` requests without downloading the whole APK.
class ApkManifestInspector {
  const ApkManifestInspector._();

  static const int _eocdSignature = 0x06054b50;
  static const int _cdHeaderSignature = 0x02014b50;
  static const int _localHeaderSignature = 0x04034b50;
  static const int _maxTailBytes = 65536;
  static const int _maxCentralDirBytes = 2 * 1024 * 1024;
  static const int _maxManifestCompressedBytes = 512 * 1024;

  /// Inspects `AndroidManifest.xml` from a `Range`-supporting remote APK.
  /// Returns `null` if the server does not return expected slices or the APK
  /// structure cannot be parsed safely.
  static Future<ApkManifestInfo?> inspectRemote({
    required int totalBytes,
    required RangeFetcher fetchRange,
  }) async {
    if (totalBytes < 22) return null;

    final tailLen = totalBytes < _maxTailBytes ? totalBytes : _maxTailBytes;
    final tailStart = totalBytes - tailLen;
    final tail = await fetchRange(tailStart, totalBytes - 1);
    if (tail == null || tail.length < 22) return null;

    final eocd = _findEndOfCentralDirectory(tail);
    if (eocd == null) return null;
    if (eocd.cdSize <= 0 ||
        eocd.cdSize > _maxCentralDirBytes ||
        eocd.cdOffset < 0 ||
        eocd.cdOffset + eocd.cdSize > totalBytes) {
      return null;
    }

    final cd = await fetchRange(eocd.cdOffset, eocd.cdOffset + eocd.cdSize - 1);
    if (cd == null || cd.length < eocd.cdSize) return null;

    final entry = _findCentralDirEntry(cd, 'AndroidManifest.xml');
    if (entry == null) return null;
    if (entry.compressedSize <= 0 ||
        entry.compressedSize > _maxManifestCompressedBytes ||
        (entry.compressionMethod != 0 && entry.compressionMethod != 8)) {
      return null;
    }

    // Read the 30-byte local file header to find the exact variable header size.
    final localEnd = entry.localHeaderOffset + 29;
    if (entry.localHeaderOffset < 0 || localEnd >= totalBytes) return null;
    final localHeader = await fetchRange(entry.localHeaderOffset, localEnd);
    if (localHeader == null || localHeader.length < 30) return null;

    final lh = ByteData.sublistView(localHeader);
    if (lh.getUint32(0, Endian.little) != _localHeaderSignature) return null;
    final fileNameLen = lh.getUint16(26, Endian.little);
    final extraLen = lh.getUint16(28, Endian.little);
    final dataStart = entry.localHeaderOffset + 30 + fileNameLen + extraLen;
    final dataEnd = dataStart + entry.compressedSize - 1;
    if (dataEnd >= totalBytes) return null;

    final compressed = await fetchRange(dataStart, dataEnd);
    if (compressed == null || compressed.length < entry.compressedSize) {
      return null;
    }

    final Uint8List xmlBytes;
    try {
      if (entry.compressionMethod == 0) {
        xmlBytes = compressed;
      } else {
        xmlBytes = Uint8List.fromList(
          ZLibCodec(raw: true).decoder.convert(compressed),
        );
      }
    } catch (_) {
      return null;
    }

    return parseAndroidBinaryManifest(xmlBytes);
  }

  static ({int cdOffset, int cdSize})? _findEndOfCentralDirectory(
    Uint8List tail,
  ) {
    final bd = ByteData.sublistView(tail);
    for (var i = tail.length - 22; i >= 0; i--) {
      if (bd.getUint32(i, Endian.little) == _eocdSignature) {
        final commentLen = bd.getUint16(i + 20, Endian.little);
        if (i + 22 + commentLen <= tail.length) {
          final cdSize = bd.getUint32(i + 12, Endian.little);
          final cdOffset = bd.getUint32(i + 16, Endian.little);
          return (cdOffset: cdOffset, cdSize: cdSize);
        }
      }
    }
    return null;
  }

  static ({int compressionMethod, int compressedSize, int localHeaderOffset})?
      _findCentralDirEntry(Uint8List cd, String targetName) {
    final bd = ByteData.sublistView(cd);
    var offset = 0;
    while (offset + 46 <= cd.length) {
      if (bd.getUint32(offset, Endian.little) != _cdHeaderSignature) break;
      final method = bd.getUint16(offset + 10, Endian.little);
      final compressedSize = bd.getUint32(offset + 20, Endian.little);
      final fileNameLen = bd.getUint16(offset + 28, Endian.little);
      final extraLen = bd.getUint16(offset + 30, Endian.little);
      final commentLen = bd.getUint16(offset + 32, Endian.little);
      final localHeaderOffset = bd.getUint32(offset + 42, Endian.little);
      final nameStart = offset + 46;
      final nameEnd = nameStart + fileNameLen;
      if (nameEnd > cd.length) break;
      final name = utf8.decode(
        Uint8List.sublistView(cd, nameStart, nameEnd),
        allowMalformed: true,
      );
      if (name == targetName) {
        return (
          compressionMethod: method,
          compressedSize: compressedSize,
          localHeaderOffset: localHeaderOffset,
        );
      }
      offset = nameEnd + extraLen + commentLen;
    }
    return null;
  }

  /// Parses `package`, `android:versionName`, and `android:versionCode` from
  /// Android binary XML (`AXML`) bytes.
  static ApkManifestInfo? parseAndroidBinaryManifest(Uint8List bytes) {
    if (bytes.length < 8) return null;
    final bd = ByteData.sublistView(bytes);
    const resXmlType = 0x0003;
    const resStringPoolType = 0x0001;
    const resXmlStartElementType = 0x0102;
    const typeString = 0x03;
    const typeIntDec = 0x10;
    const typeIntHex = 0x11;

    if (bd.getUint16(0, Endian.little) != resXmlType) return null;
    final totalSize = bd.getUint32(4, Endian.little);
    final limit = totalSize <= bytes.length ? totalSize : bytes.length;
    var offset = bd.getUint16(2, Endian.little);

    var strings = const <String>[];

    while (offset + 8 <= limit) {
      final chunkType = bd.getUint16(offset, Endian.little);
      final headerSize = bd.getUint16(offset + 2, Endian.little);
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      if (chunkSize < 8 || offset + chunkSize > limit) break;

      if (chunkType == resStringPoolType) {
        strings = _parseStringPool(bytes, bd, offset, chunkSize);
      } else if (chunkType == resXmlStartElementType) {
        if (offset + headerSize + 20 > offset + chunkSize) break;
        final body = offset + headerSize;
        final nameIdx = bd.getUint32(body + 4, Endian.little);
        final elementName = nameIdx < strings.length ? strings[nameIdx] : '';
        if (elementName == 'manifest') {
          final attrStart = bd.getUint16(body + 8, Endian.little);
          final attrSize = bd.getUint16(body + 10, Endian.little);
          final attrCount = bd.getUint16(body + 12, Endian.little);
          if (attrSize < 20) return null;

          var packageName = '';
          var versionName = '';
          int? versionCode;

          var attrOff = body + attrStart;
          for (var i = 0; i < attrCount; i++, attrOff += attrSize) {
            if (attrOff + 20 > offset + chunkSize) break;
            final attrNameIdx = bd.getUint32(attrOff + 4, Endian.little);
            final rawValIdx = bd.getInt32(attrOff + 8, Endian.little);
            final valType = bytes[attrOff + 15];
            final valData = bd.getInt32(attrOff + 16, Endian.little);
            final attrName =
                attrNameIdx < strings.length ? strings[attrNameIdx] : '';

            String? readString() {
              if (rawValIdx >= 0 && rawValIdx < strings.length) {
                return strings[rawValIdx];
              }
              if (valType == typeString &&
                  valData >= 0 &&
                  valData < strings.length) {
                return strings[valData];
              }
              return null;
            }

            if (attrName == 'package') {
              packageName = readString() ?? '';
            } else if (attrName == 'versionName') {
              final s = readString();
              if (s != null) {
                versionName = s;
              } else if (valType == typeIntDec || valType == typeIntHex) {
                versionName = '$valData';
              }
            } else if (attrName == 'versionCode') {
              if (valType == typeIntDec || valType == typeIntHex) {
                versionCode = valData;
              } else {
                versionCode = int.tryParse(readString() ?? '');
              }
            }
          }

          if (packageName.isNotEmpty &&
              versionName.isNotEmpty &&
              versionCode != null) {
            return ApkManifestInfo(
              packageName: packageName,
              versionName: versionName,
              versionCode: versionCode,
            );
          }
          return null;
        }
      }
      offset += chunkSize;
    }
    return null;
  }

  static List<String> _parseStringPool(
    Uint8List bytes,
    ByteData bd,
    int poolOffset,
    int chunkSize,
  ) {
    if (chunkSize < 28) return const [];
    final stringCount = bd.getUint32(poolOffset + 8, Endian.little);
    final flags = bd.getUint32(poolOffset + 16, Endian.little);
    final stringsStart = bd.getUint32(poolOffset + 20, Endian.little);
    final isUtf8 = (flags & (1 << 8)) != 0;
    final poolEnd = poolOffset + chunkSize;
    final offsetsBase = poolOffset + 28;
    final dataBase = poolOffset + stringsStart;
    if (dataBase >= poolEnd) return const [];

    final out = <String>[];
    for (var i = 0; i < stringCount; i++) {
      final entryPtr = offsetsBase + (i * 4);
      if (entryPtr + 4 > poolEnd) break;
      final rel = bd.getUint32(entryPtr, Endian.little);
      var pos = dataBase + rel;
      if (pos >= poolEnd) {
        out.add('');
        continue;
      }
      if (isUtf8) {
        // UTF-8 strings prefix char length then byte length (1 or 2 bytes each).
        final charLen = bytes[pos++];
        if ((charLen & 0x80) != 0 && pos < poolEnd) pos++;
        if (pos >= poolEnd) {
          out.add('');
          continue;
        }
        var byteLen = bytes[pos++];
        if ((byteLen & 0x80) != 0 && pos < poolEnd) {
          byteLen = ((byteLen & 0x7F) << 8) | bytes[pos++];
        }
        if (pos + byteLen > poolEnd) {
          out.add('');
          continue;
        }
        out.add(
          utf8.decode(
            Uint8List.sublistView(bytes, pos, pos + byteLen),
            allowMalformed: true,
          ),
        );
      } else {
        if (pos + 2 > poolEnd) {
          out.add('');
          continue;
        }
        var charLen = bd.getUint16(pos, Endian.little);
        pos += 2;
        if ((charLen & 0x8000) != 0 && pos + 2 <= poolEnd) {
          charLen = ((charLen & 0x7FFF) << 16) | bd.getUint16(pos, Endian.little);
          pos += 2;
        }
        final byteLen = charLen * 2;
        if (pos + byteLen > poolEnd) {
          out.add('');
          continue;
        }
        final units = List<int>.generate(
          charLen,
          (j) => bd.getUint16(pos + (j * 2), Endian.little),
        );
        out.add(String.fromCharCodes(units));
      }
    }
    return out;
  }
}
