import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';

/// 解析后的内存态紧凑向量索引（向量保持单一连续字节块，零小对象 GC 压力）
class LoadedDanbooruIndex {
  final DanbooruVectorIndexInfo info;
  final List<String> tags;
  final Int32List counts;
  final Float64List popBoosts;
  final Uint8List categories;
  final List<String> zhNames;
  final Float32List? scales;
  final Uint8List vectorBytes;
  final Int8List? int8View;
  final int rowBytes;

  const LoadedDanbooruIndex({
    required this.info,
    required this.tags,
    required this.counts,
    required this.popBoosts,
    required this.categories,
    required this.zhNames,
    required this.scales,
    required this.vectorBytes,
    required this.int8View,
    required this.rowBytes,
  });
}

class DanbooruScanCandidate {
  final int index;
  final double rawSim;
  final double finalScore;

  const DanbooruScanCandidate(this.index, this.rawSim, this.finalScore);
}

class DanbooruWorkerScanHit {
  final int index;
  final double rawSim;
  final double finalScore;
  final String tag;
  final String zhName;
  final int category;
  final int count;

  const DanbooruWorkerScanHit({
    required this.index,
    required this.rawSim,
    required this.finalScore,
    required this.tag,
    required this.zhName,
    required this.category,
    required this.count,
  });
}

/// NHVEC1 量化向量包编解码器（纯 Dart，与 tool/build_danbooru_vector_index.py 字节级一致）
///
/// 布局 (Little-Endian)：
/// - `[0..5]`   ASCII `"NHVEC1"`
/// - `[6]`      uint8 quantType (`0=int8`, `1=int4`, `2=binary`)
/// - `[7]`      uint8 reserved (`0`)
/// - `[8..11]`  uint32 count
/// - `[12..15]` uint32 dim
/// - `[16..19]` uint32 metaJsonLen
/// - `[20..)`   UTF-8 meta JSON
/// - `[+0..+4)` uint32 tagTableLen
/// - `[+4..)`   UTF-8 TSV (`tag\tcount\tcat_code\tzh\n` × count)
/// - `[+..)`    scales (`float32 × count`, int8/int4 存在，binary 无)
/// - `[+..)`    vectors (`rowBytes × count`)
class NhvecCodec {
  const NhvecCodec._();

  static const List<int> magicBytes = [
    0x4E,
    0x48,
    0x56,
    0x45,
    0x43,
    0x31,
  ]; // NHVEC1

  static int quantToCode(VectorQuantizationType q) => switch (q) {
    VectorQuantizationType.int8 => 0,
    VectorQuantizationType.int4 => 1,
    VectorQuantizationType.binary => 2,
  };

  static VectorQuantizationType quantFromCode(int code) => switch (code) {
    0 => VectorQuantizationType.int8,
    1 => VectorQuantizationType.int4,
    2 => VectorQuantizationType.binary,
    _ => throw FormatException('不支持的量化类型编码: $code'),
  };

  static int rowByteLength(int dim, VectorQuantizationType q) => switch (q) {
    VectorQuantizationType.int8 => dim,
    VectorQuantizationType.int4 => (dim + 1) >> 1,
    VectorQuantizationType.binary => (dim + 7) >> 3,
  };

  /// 向量底包 GZip 解压上限 (256 MiB，兼容完整 182k/320k 词条 INT4 向量包并防御解压炸弹)
  static const int maxUncompressedVectorPackBytes = 256 * 1024 * 1024;

  /// 若输入为 GZip 压缩流（魔数 1F 8B）自动流式有界解压，否则原样返回
  static Uint8List maybeGunzip(
    Uint8List raw, {
    int maxBytes = maxUncompressedVectorPackBytes,
  }) {
    if (raw.length >= 2 && raw[0] == 0x1F && raw[1] == 0x8B) {
      return BoundedDecompression.gunzip(raw, maxBytes: maxBytes);
    }
    return raw;
  }

  /// 编码生成 NHVEC1 二进制数据（供工具与测试交叉验证使用）
  static Uint8List encode({
    required List<
      ({String tag, int count, DanbooruTagCategory category, String zh})
    >
    entries,
    required List<Float32List> vectors,
    required VectorQuantizationType quantization,
    String model = 'BAAI/bge-m3',
    String provider = 'openai_compatible',
    String? createdAt,
  }) {
    if (entries.length != vectors.length) {
      throw ArgumentError('词条数量与向量数量不一致');
    }
    if (entries.isEmpty) {
      throw ArgumentError('词条列表不能为空');
    }
    final count = entries.length;
    final dim = vectors.first.length;
    if (dim <= 0) throw ArgumentError('向量维度必须大于 0');

    final metaBytes = utf8.encode(
      jsonEncode({
        'model': model,
        'provider': provider,
        'createdAt': createdAt ?? DateTime.now().toUtc().toIso8601String(),
      }),
    );

    final tsvBuf = StringBuffer();
    for (final e in entries) {
      final cleanTag = e.tag.replaceAll('\t', ' ').replaceAll('\n', ' ').trim();
      final cleanZh = e.zh.replaceAll('\t', ' ').replaceAll('\n', ' ').trim();
      tsvBuf
        ..write(cleanTag)
        ..write('\t')
        ..write(e.count)
        ..write('\t')
        ..write(e.category.code)
        ..write('\t')
        ..write(cleanZh)
        ..write('\n');
    }
    final tagTableBytes = utf8.encode(tsvBuf.toString());

    final hasScales = quantization != VectorQuantizationType.binary;
    final rowBytes = rowByteLength(dim, quantization);
    final headerAndTablesLen = 20 + metaBytes.length + 4 + tagTableBytes.length;
    final scalesLen = hasScales ? count * 4 : 0;
    final totalLen = headerAndTablesLen + scalesLen + count * rowBytes;

    final out = Uint8List(totalLen);
    final bd = ByteData.sublistView(out);
    for (var i = 0; i < 6; i++) {
      out[i] = magicBytes[i];
    }
    out[6] = quantToCode(quantization);
    out[7] = 0;
    bd.setUint32(8, count, Endian.little);
    bd.setUint32(12, dim, Endian.little);
    bd.setUint32(16, metaBytes.length, Endian.little);

    var cursor = 20;
    out.setRange(cursor, cursor + metaBytes.length, metaBytes);
    cursor += metaBytes.length;

    bd.setUint32(cursor, tagTableBytes.length, Endian.little);
    cursor += 4;
    out.setRange(cursor, cursor + tagTableBytes.length, tagTableBytes);
    cursor += tagTableBytes.length;

    final scalesOffset = cursor;
    cursor += scalesLen;
    final vecOffset = cursor;

    for (var i = 0; i < count; i++) {
      final norm = VectorQuantizer.l2Normalize(vectors[i]);
      switch (quantization) {
        case VectorQuantizationType.int8:
          final q = VectorQuantizer.quantizeInt8(norm);
          bd.setFloat32(scalesOffset + i * 4, q.scale, Endian.little);
          final src = Uint8List.view(
            q.data.buffer,
            q.data.offsetInBytes,
            q.data.lengthInBytes,
          );
          out.setRange(
            vecOffset + i * rowBytes,
            vecOffset + (i + 1) * rowBytes,
            src,
          );
        case VectorQuantizationType.int4:
          final q = VectorQuantizer.quantizeInt4(norm);
          bd.setFloat32(scalesOffset + i * 4, q.scale, Endian.little);
          out.setRange(
            vecOffset + i * rowBytes,
            vecOffset + (i + 1) * rowBytes,
            q.packed,
          );
        case VectorQuantizationType.binary:
          final q = VectorQuantizer.quantizeBinary(norm);
          out.setRange(
            vecOffset + i * rowBytes,
            vecOffset + (i + 1) * rowBytes,
            q,
          );
      }
    }
    return out;
  }

  static void _validateSectionBounds({
    required int count,
    required int dim,
    required VectorQuantizationType quant,
    required int availablePayloadBytes,
  }) {
    if (count <= 0 || dim <= 0 || availablePayloadBytes < 0) {
      throw const FormatException('NHVEC1 文件头字段非法或截断');
    }
    final boundedAvailable = math.min(
      availablePayloadBytes,
      maxUncompressedVectorPackBytes,
    );
    final rowBytes = rowByteLength(dim, quant);
    if (rowBytes <= 0 || rowBytes > boundedAvailable) {
      throw const FormatException('NHVEC1 向量维度超出文件有效字节上限');
    }
    final scaleBytesPerEntry = quant == VectorQuantizationType.binary ? 0 : 4;
    final bytesPerEntry = rowBytes + scaleBytesPerEntry;
    if (bytesPerEntry <= 0 || count > boundedAvailable ~/ bytesPerEntry) {
      throw const FormatException('NHVEC1 词条数量与载荷字节长度不匹配或越界');
    }
  }

  /// 仅解析文件头（用于快速校验与设置页状态展示）
  static DanbooruVectorIndexInfo parseHeaderOnly(
    Uint8List rawBytes, {
    int? fileSizeBytes,
  }) {
    final bytes = maybeGunzip(rawBytes);
    if (bytes.length < 24) {
      throw const FormatException('文件过小，不是有效的 NHVEC1 向量包');
    }
    for (var i = 0; i < 6; i++) {
      if (bytes[i] != magicBytes[i]) {
        throw const FormatException('文件魔数不匹配，不是 NHVEC1 向量包');
      }
    }
    final bd = ByteData.sublistView(bytes);
    final quant = quantFromCode(bytes[6]);
    final count = bd.getUint32(8, Endian.little);
    final dim = bd.getUint32(12, Endian.little);
    final metaLen = bd.getUint32(16, Endian.little);
    if (count <= 0 || dim <= 0 || 20 + metaLen + 4 > bytes.length) {
      throw const FormatException('NHVEC1 文件头字段非法或截断');
    }

    final tagTableLen = bd.getUint32(20 + metaLen, Endian.little);
    final payloadStart = 20 + metaLen + 4 + tagTableLen;
    final wasDecompressed = !identical(bytes, rawBytes);
    final effectiveTotalBytes = wasDecompressed
        ? bytes.length
        : (fileSizeBytes != null
              ? math.max(fileSizeBytes, bytes.length)
              : bytes.length);
    if (payloadStart > effectiveTotalBytes) {
      throw const FormatException('NHVEC1 标签表区截断');
    }
    _validateSectionBounds(
      count: count,
      dim: dim,
      quant: quant,
      availablePayloadBytes: effectiveTotalBytes - payloadStart,
    );

    final metaText = utf8.decode(
      bytes.sublist(20, 20 + metaLen),
      allowMalformed: true,
    );
    var model = '';
    var provider = '';
    var createdAt = '';
    try {
      final decoded = jsonDecode(metaText);
      if (decoded is Map<String, dynamic>) {
        model = (decoded['model'] as String? ?? '').trim();
        provider = (decoded['provider'] as String? ?? '').trim();
        createdAt = (decoded['createdAt'] as String? ?? '').trim();
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DanbooruVectorCodec',
        operation: 'decodeMetadataJson',
        error: error,
        stackTrace: stackTrace,
      );
    }

    return DanbooruVectorIndexInfo(
      count: count,
      dimensions: dim,
      quantization: quant,
      model: model,
      provider: provider,
      createdAt: createdAt,
      fileSizeBytes: fileSizeBytes ?? rawBytes.length,
    );
  }

  /// 全量解码 NHVEC1 到紧凑内存结构（供本库服务与后台 Isolate 调用）
  static LoadedDanbooruIndex decode(Uint8List rawBytes, {int? fileSizeBytes}) {
    final bytes = maybeGunzip(rawBytes);
    final info = parseHeaderOnly(
      bytes,
      fileSizeBytes: fileSizeBytes ?? rawBytes.length,
    );
    final bd = ByteData.sublistView(bytes);
    final metaLen = bd.getUint32(16, Endian.little);
    var cursor = 20 + metaLen;

    final tagTableLen = bd.getUint32(cursor, Endian.little);
    cursor += 4;
    if (cursor + tagTableLen > bytes.length) {
      throw const FormatException('NHVEC1 标签表区截断');
    }
    final tsvText = utf8.decode(bytes.sublist(cursor, cursor + tagTableLen));
    cursor += tagTableLen;

    final count = info.count;
    final hasScales = info.quantization != VectorQuantizationType.binary;
    final rowBytes = rowByteLength(info.dimensions, info.quantization);
    final remainingBytes = bytes.length - cursor;
    _validateSectionBounds(
      count: count,
      dim: info.dimensions,
      quant: info.quantization,
      availablePayloadBytes: remainingBytes,
    );
    final scalesBytes = hasScales ? count * 4 : 0;
    final expectedVecBytes = count * rowBytes;
    if (scalesBytes > remainingBytes) {
      throw const FormatException('NHVEC1 scales 区截断');
    }
    if (scalesBytes + expectedVecBytes > remainingBytes) {
      throw const FormatException('NHVEC1 向量数据区截断');
    }

    final lines = const LineSplitter().convert(tsvText);
    if (lines.length < count) {
      throw FormatException('NHVEC1 标签行数不足: ${lines.length} < $count');
    }

    final tags = List<String>.filled(count, '', growable: false);
    final counts = Int32List(count);
    final popBoosts = Float64List(count);
    final categories = Uint8List(count);
    final zhNames = List<String>.filled(count, '', growable: false);

    for (var i = 0; i < count; i++) {
      final f = lines[i].split('\t');
      tags[i] = f.isNotEmpty ? f[0] : '';
      final c = f.length > 1 ? (int.tryParse(f[1]) ?? 0) : 0;
      counts[i] = c;
      popBoosts[i] = c > 0 ? math.log(c + 1) * 0.008 : 0.0;
      categories[i] = f.length > 2 ? (int.tryParse(f[2]) ?? 0) : 0;
      zhNames[i] = f.length > 3 ? f[3] : '';
    }

    Float32List? scales;
    if (hasScales) {
      scales = Float32List(count);
      for (var i = 0; i < count; i++) {
        scales[i] = bd.getFloat32(cursor + i * 4, Endian.little);
      }
      cursor += scalesBytes;
    }

    // sublist 已分配独立紧凑切片，释放原始大 buffer（特别是 gzip 解压后的临时字节）
    final vecSlice = bytes.sublist(cursor, cursor + expectedVecBytes);
    final int8View = info.quantization == VectorQuantizationType.int8
        ? Int8List.view(
            vecSlice.buffer,
            vecSlice.offsetInBytes,
            vecSlice.length,
          )
        : null;

    return LoadedDanbooruIndex(
      info: info,
      tags: tags,
      counts: counts,
      popBoosts: popBoosts,
      categories: categories,
      zhNames: zhNames,
      scales: scales,
      vectorBytes: vecSlice,
      int8View: int8View,
      rowBytes: rowBytes,
    );
  }
}
