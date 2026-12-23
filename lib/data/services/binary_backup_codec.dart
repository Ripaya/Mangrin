import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Compact binary backup encoder/decoder (`.mgb` format) for Mangrin user data.
///
/// Layout (big-endian):
/// - [0..3]   Magic bytes: `MGRB`
/// - [4..5]   Format version (`1`)
/// - [6..9]   Payload byte length (`uint32`)
/// - [10..13] Adler-32 checksum of compressed payload (`uint32`)
/// - [14..]   Zlib-compressed UTF-8 payload (profile, pfp, credentials, stack, settings)
class BinaryBackupCodec {
  const BinaryBackupCodec._();

  static const List<int> magic = [0x4D, 0x47, 0x52, 0x42]; // "MGRB"
  static const int formatVersion = 1;
  static const int headerSize = 14;

  static Uint8List encode(Map<String, dynamic> payload) {
    final jsonBytes = utf8.encode(jsonEncode(payload));
    final compressed = Uint8List.fromList(zlib.encode(jsonBytes));
    final checksum = _adler32(compressed);

    final out = BytesBuilder(copy: false);
    final header = ByteData(headerSize);
    for (var i = 0; i < 4; i++) {
      header.setUint8(i, magic[i]);
    }
    header.setUint16(4, formatVersion, Endian.big);
    header.setUint32(6, compressed.length, Endian.big);
    header.setUint32(10, checksum, Endian.big);

    out.add(header.buffer.asUint8List());
    out.add(compressed);
    return out.toBytes();
  }

  static Map<String, dynamic> decode(Uint8List bytes) {
    if (bytes.length < headerSize) {
      throw const FormatException('Invalid backup file.');
    }
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != magic[i]) {
        throw const FormatException('Unrecognized backup format.');
      }
    }

    final header = ByteData.sublistView(bytes, 0, headerSize);
    final version = header.getUint16(4, Endian.big);
    if (version != formatVersion) {
      throw FormatException('Unsupported backup version: $version');
    }

    final payloadLength = header.getUint32(6, Endian.big);
    final expectedChecksum = header.getUint32(10, Endian.big);
    if (bytes.length - headerSize != payloadLength) {
      throw const FormatException('Corrupted backup length.');
    }

    final compressed = Uint8List.sublistView(bytes, headerSize);
    if (_adler32(compressed) != expectedChecksum) {
      throw const FormatException('Backup checksum mismatch.');
    }

    const maxDecompressedBytes = 32 * 1024 * 1024;
    final builder = BytesBuilder(copy: false);
    final sink = ByteConversionSink.withCallback((bytes) {
      if (builder.length + bytes.length > maxDecompressedBytes) {
        throw const FormatException('Backup exceeds maximum allowed size.');
      }
      builder.add(bytes);
    });
    final decoder = zlib.decoder.startChunkedConversion(sink);
    const chunkSize = 16 * 1024;
    for (var offset = 0; offset < compressed.length; offset += chunkSize) {
      final end = offset + chunkSize < compressed.length
          ? offset + chunkSize
          : compressed.length;
      decoder.add(compressed.sublist(offset, end));
    }
    decoder.close();
    final decompressed = builder.takeBytes();
    final decoded = jsonDecode(utf8.decode(decompressed));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup payload.');
    }
    return decoded;
  }

  static int _adler32(Uint8List data) {
    const mod = 65521;
    var a = 1;
    var b = 0;
    for (final byte in data) {
      a = (a + byte) % mod;
      b = (b + a) % mod;
    }
    return (b << 16) | a;
  }
}
