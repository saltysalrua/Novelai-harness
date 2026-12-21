import 'dart:io' as io;
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 解压输出超过上限时抛出的类型化异常（实现 [FormatException] 便于现有调用方捕获）。
class DecompressionLimitExceededException implements FormatException {
  final int maxBytes;

  @override
  final String message;

  const DecompressionLimitExceededException({
    required this.maxBytes,
    this.message = 'Decompressed payload exceeds maximum allowed size.',
  });

  @override
  int? get offset => null;

  @override
  Object? get source => null;

  @override
  String toString() =>
      'DecompressionLimitExceededException: $message (maxBytes=$maxBytes)';
}

/// 流式字节上限接收器：一旦累计输出超过 [maxBytes] 立即抛出异常，避免分配完整解压缓冲区。
class LimitedByteSink implements Sink<List<int>> {
  final int maxBytes;
  final BytesBuilder bytes = BytesBuilder(copy: false);

  LimitedByteSink(this.maxBytes);

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > maxBytes) {
      throw DecompressionLimitExceededException(maxBytes: maxBytes);
    }
    bytes.add(data);
  }

  @override
  void close() {}
}

/// ZIP 解压后的单个文件条目。
typedef BoundedZipEntry = ({String name, Uint8List bytes});

/// 带流式输出上限的 GZip / ZLib / ZIP 解压工具，防止高压缩比解压炸弹导致 OOM (CWE-409)。
class BoundedDecompression {
  const BoundedDecompression._();

  static const int _defaultChunkSize = 4096;

  /// 流式解压 GZip 数据，输出超过 [maxBytes] 立即中止并抛出 [DecompressionLimitExceededException]。
  static Uint8List gunzip(
    List<int> bytes, {
    required int maxBytes,
    int chunkSize = _defaultChunkSize,
  }) {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be non-negative');
    }
    final output = LimitedByteSink(maxBytes);
    final sink = io.gzip.decoder.startChunkedConversion(output);
    _feedChunks(sink, bytes, chunkSize);
    return output.bytes.takeBytes();
  }

  /// 流式解压 ZLib / Raw Deflate 数据，输出超过 [maxBytes] 立即中止并抛出 [DecompressionLimitExceededException]。
  static Uint8List zlibDecode(
    List<int> bytes, {
    required int maxBytes,
    bool raw = false,
    int chunkSize = _defaultChunkSize,
  }) {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be non-negative');
    }
    final output = LimitedByteSink(maxBytes);
    final sink = io.ZLibDecoder(raw: raw).startChunkedConversion(output);
    _feedChunks(sink, bytes, chunkSize);
    return output.bytes.takeBytes();
  }

  /// 有界读取 ZIP 归档内的常规文件，按条目数、单文件上限与总输出上限流式校验，不信任头部声明大小。
  static List<BoundedZipEntry> extractZipEntries(
    Uint8List zipBytes, {
    required int maxEntries,
    required int maxEntryBytes,
    required int maxTotalBytes,
    int chunkSize = _defaultChunkSize,
  }) {
    final directory = ZipDirectory.read(InputStream(zipBytes));
    if (directory.fileHeaders.length > maxEntries) {
      throw FormatException(
        'ZIP entry count (${directory.fileHeaders.length}) exceeds limit ($maxEntries).',
      );
    }

    final entries = <BoundedZipEntry>[];
    var totalBytes = 0;

    for (final header in directory.fileHeaders) {
      final name = header.filename;
      if (name.endsWith('/')) continue;

      final declaredSize = header.uncompressedSize ?? -1;
      if (declaredSize < 0 ||
          declaredSize > maxEntryBytes ||
          totalBytes + declaredSize > maxTotalBytes) {
        throw DecompressionLimitExceededException(
          maxBytes: declaredSize > maxEntryBytes
              ? maxEntryBytes
              : maxTotalBytes,
          message: 'ZIP entry exceeds decompressed size limit.',
        );
      }

      final file = header.file;
      if (file == null || (file.flags & 1) != 0) {
        throw const FormatException(
          'Unsupported encrypted or malformed ZIP entry.',
        );
      }

      final compressed = file.rawContent?.toUint8List();
      if (compressed == null) {
        throw const FormatException('Missing ZIP entry data.');
      }

      final remainingBudget = maxTotalBytes - totalBytes;
      final effectiveLimit = remainingBudget < maxEntryBytes
          ? remainingBudget
          : maxEntryBytes;

      final Uint8List content;
      switch (file.compressionMethod) {
        case ZipFile.zipCompressionStore:
          if (compressed.length > effectiveLimit) {
            throw DecompressionLimitExceededException(
              maxBytes: effectiveLimit,
              message: 'Stored ZIP entry exceeds size limit.',
            );
          }
          content = Uint8List.fromList(compressed);
        case ZipFile.zipCompressionDeflate:
          content = zlibDecode(
            compressed,
            maxBytes: effectiveLimit,
            raw: true,
            chunkSize: chunkSize,
          );
        default:
          throw FormatException(
            'Unsupported ZIP compression method: ${file.compressionMethod}.',
          );
      }

      if (declaredSize >= 0 && content.length != declaredSize) {
        throw const FormatException('ZIP entry length mismatch.');
      }
      if (header.crc32 != null && getCrc32(content) != header.crc32) {
        throw const FormatException('ZIP entry CRC32 mismatch.');
      }

      totalBytes += content.length;
      entries.add((name: name, bytes: content));
    }

    return entries;
  }

  static void _feedChunks(
    Sink<List<int>> sink,
    List<int> bytes,
    int chunkSize,
  ) {
    final step = chunkSize > 0 ? chunkSize : _defaultChunkSize;
    final view = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    for (var start = 0; start < view.length; start += step) {
      final end = (start + step).clamp(0, view.length);
      sink.add(Uint8List.sublistView(view, start, end));
    }
    sink.close();
  }
}
