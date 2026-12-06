import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/danbooru_search_models.dart';
import '../models/semantic_search_models.dart';
import '../models/tag_models.dart';
import 'embedding_service.dart';
import 'rerank_service.dart';
import 'vector_quantizer.dart';

/// 本地 Danbooru 向量底包 (`NHVEC1`) 文件头摘要（无需加载完整向量即可展示）
class DanbooruVectorIndexInfo {
  final int count;
  final int dimensions;
  final VectorQuantizationType quantization;
  final String model;
  final String provider;
  final String createdAt;
  final int fileSizeBytes;

  const DanbooruVectorIndexInfo({
    required this.count,
    required this.dimensions,
    required this.quantization,
    required this.model,
    required this.provider,
    required this.createdAt,
    required this.fileSizeBytes,
  });

  String get quantLabel => switch (quantization) {
    VectorQuantizationType.int8 => 'INT8',
    VectorQuantizationType.int4 => 'INT4',
    VectorQuantizationType.binary => '1-BIT',
  };
}

/// 单个可下载的预构建 Danbooru 向量底包描述
class DanbooruVectorPackOption {
  final String file;
  final String tier;
  final int count;
  final int dimensions;
  final VectorQuantizationType quantization;
  final String model;
  final String provider;
  final int sizeBytes;
  final String sha256;
  final String downloadUrl;

  const DanbooruVectorPackOption({
    required this.file,
    required this.tier,
    required this.count,
    required this.dimensions,
    required this.quantization,
    required this.model,
    required this.provider,
    required this.sizeBytes,
    required this.sha256,
    required this.downloadUrl,
  });

  String get quantLabel => switch (quantization) {
    VectorQuantizationType.int8 => 'INT8',
    VectorQuantizationType.int4 => 'INT4',
    VectorQuantizationType.binary => '1-BIT',
  };

  double get sizeMb => sizeBytes / (1024 * 1024);

  factory DanbooruVectorPackOption.fromManifestJson(
    Map<String, dynamic> json, {
    required String baseReleaseUrl,
  }) {
    final file = (json['file'] as String? ?? '').trim();
    final quantStr = (json['quantization'] as String? ?? '').trim().toLowerCase();
    final quant = switch (quantStr) {
      'int8' => VectorQuantizationType.int8,
      'binary' => VectorQuantizationType.binary,
      _ => VectorQuantizationType.int4,
    };
    final explicitUrl = (json['downloadUrl'] as String? ?? '').trim();
    final cleanBase = baseReleaseUrl.replaceAll(RegExp(r'/+$'), '');
    return DanbooruVectorPackOption(
      file: file,
      tier: (json['tier'] as String? ?? 'default').trim(),
      count: (json['count'] as num?)?.toInt() ?? 0,
      dimensions: (json['dimensions'] as num?)?.toInt() ?? 1024,
      quantization: quant,
      model: (json['model'] as String? ?? 'BAAI/bge-m3').trim(),
      provider: (json['provider'] as String? ?? 'openai_compatible').trim(),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] as String? ?? '').trim().toLowerCase(),
      downloadUrl: explicitUrl.isNotEmpty ? explicitUrl : '$cleanBase/$file',
    );
  }
}

/// 官方 GitHub Releases 向量底包目录（在线 manifest 优先，离线/失败自动回退内置列表）
class DanbooruVectorPackCatalog {
  const DanbooruVectorPackCatalog._();

  static const String releaseTag = 'danbooru-vectors-v1';
  static const String defaultReleaseBaseUrl =
      'https://github.com/saltysalrua/Novelai-harness/releases/download/$releaseTag';
  static const String defaultManifestUrl = '$defaultReleaseBaseUrl/manifest.json';

  static const List<DanbooruVectorPackOption> builtinPacks = [
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_50k_binary.nhvec.gz',
      tier: '50k',
      count: 50000,
      dimensions: 1024,
      quantization: VectorQuantizationType.binary,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 7512424,
      sha256:
          '579c8e21e95d0b8f98163d50ed19c151bde75de817cd7c76c45ca1599be130ba',
      downloadUrl:
          '$defaultReleaseBaseUrl/danbooru_bge_m3_50k_binary.nhvec.gz',
    ),
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_50k_int4.nhvec.gz',
      tier: '50k',
      count: 50000,
      dimensions: 1024,
      quantization: VectorQuantizationType.int4,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 15965226,
      sha256:
          'a815ff1d8f4928b06b1c7a03dece0b3e13ef0e66262d92ac77430a7dee095591',
      downloadUrl: '$defaultReleaseBaseUrl/danbooru_bge_m3_50k_int4.nhvec.gz',
    ),
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_80k_binary.nhvec.gz',
      tier: '80k',
      count: 80424,
      dimensions: 1024,
      quantization: VectorQuantizationType.binary,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 12177334,
      sha256:
          '39961174b3fd240c59024c5d88eb419182e1fd79868c5b8b21a9a7aa7acf7823',
      downloadUrl:
          '$defaultReleaseBaseUrl/danbooru_bge_m3_80k_binary.nhvec.gz',
    ),
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_80k_int4.nhvec.gz',
      tier: '80k',
      count: 80424,
      dimensions: 1024,
      quantization: VectorQuantizationType.int4,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 25738665,
      sha256:
          '0e64aed99e5229f3cfc83a4a89731279ff2ac9d287abdd788e480c4f022f1ae9',
      downloadUrl: '$defaultReleaseBaseUrl/danbooru_bge_m3_80k_int4.nhvec.gz',
    ),
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_full_binary.nhvec.gz',
      tier: 'full',
      count: 182657,
      dimensions: 1024,
      quantization: VectorQuantizationType.binary,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 27887821,
      sha256:
          '3183890736a53ce47d14d8f3d7df895b141589fc9999ceb868ee864d1a72d6dd',
      downloadUrl:
          '$defaultReleaseBaseUrl/danbooru_bge_m3_full_binary.nhvec.gz',
    ),
    DanbooruVectorPackOption(
      file: 'danbooru_bge_m3_full_int4.nhvec.gz',
      tier: 'full',
      count: 182657,
      dimensions: 1024,
      quantization: VectorQuantizationType.int4,
      model: 'BAAI/bge-m3',
      provider: 'openai_compatible',
      sizeBytes: 58482941,
      sha256:
          'b3be42e5f8e25ea3bc5ad0a0a64c4670072d9a88d4eab5b3f8aa5ddd419f3b91',
      downloadUrl:
          '$defaultReleaseBaseUrl/danbooru_bge_m3_full_int4.nhvec.gz',
    ),
  ];

  /// 解析 manifest.json 字节为档位列表（供在线拉取与单测共用）
  static List<DanbooruVectorPackOption> parseManifestJson(
    String rawJson, {
    String baseReleaseUrl = defaultReleaseBaseUrl,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return const [];
    final rawPacks = decoded['packs'];
    if (rawPacks is! List) return const [];
    final out = <DanbooruVectorPackOption>[];
    for (final item in rawPacks) {
      if (item is! Map<String, dynamic>) continue;
      final parsed = DanbooruVectorPackOption.fromManifestJson(
        item,
        baseReleaseUrl: baseReleaseUrl,
      );
      if (parsed.file.isNotEmpty && parsed.count > 0) {
        out.add(parsed);
      }
    }
    return out;
  }
}

/// 解析后的内存态紧凑向量索引（向量保持单一连续字节块，零小对象 GC 压力）
class _LoadedDanbooruIndex {
  final DanbooruVectorIndexInfo info;
  final List<String> tags;
  final Int32List counts;
  final Uint8List categories;
  final List<String> zhNames;
  final Float32List? scales;
  final Uint8List vectorBytes;
  final Int8List? int8View;
  final int rowBytes;

  const _LoadedDanbooruIndex({
    required this.info,
    required this.tags,
    required this.counts,
    required this.categories,
    required this.zhNames,
    required this.scales,
    required this.vectorBytes,
    required this.int8View,
    required this.rowBytes,
  });
}

class _ScanCandidate {
  final int index;
  final double rawSim;
  final double finalScore;

  const _ScanCandidate(this.index, this.rawSim, this.finalScore);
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

  static const List<int> magicBytes = [0x4E, 0x48, 0x56, 0x45, 0x43, 0x31]; // NHVEC1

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

  /// 若输入为 GZip 压缩流（魔数 1F 8B）自动解压，否则原样返回
  static Uint8List maybeGunzip(Uint8List raw) {
    if (raw.length >= 2 && raw[0] == 0x1F && raw[1] == 0x8B) {
      return Uint8List.fromList(GZipCodec().decode(raw));
    }
    return raw;
  }

  /// 编码生成 NHVEC1 二进制数据（供工具与测试交叉验证使用）
  static Uint8List encode({
    required List<({String tag, int count, DanbooruTagCategory category, String zh})>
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
    final headerAndTablesLen =
        20 + metaBytes.length + 4 + tagTableBytes.length;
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
          out.setRange(vecOffset + i * rowBytes, vecOffset + (i + 1) * rowBytes, src);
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
    } catch (_) {}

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
  static _LoadedDanbooruIndex _decode(Uint8List rawBytes, {int? fileSizeBytes}) {
    final bytes = maybeGunzip(rawBytes);
    final info = parseHeaderOnly(bytes, fileSizeBytes: fileSizeBytes ?? rawBytes.length);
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
    final tags = List<String>.filled(count, '', growable: false);
    final counts = Int32List(count);
    final categories = Uint8List(count);
    final zhNames = List<String>.filled(count, '', growable: false);

    final lines = const LineSplitter().convert(tsvText);
    if (lines.length < count) {
      throw FormatException('NHVEC1 标签行数不足: ${lines.length} < $count');
    }
    for (var i = 0; i < count; i++) {
      final f = lines[i].split('\t');
      tags[i] = f.isNotEmpty ? f[0] : '';
      counts[i] = f.length > 1 ? (int.tryParse(f[1]) ?? 0) : 0;
      categories[i] = f.length > 2 ? (int.tryParse(f[2]) ?? 0) : 0;
      zhNames[i] = f.length > 3 ? f[3] : '';
    }

    final hasScales = info.quantization != VectorQuantizationType.binary;
    Float32List? scales;
    if (hasScales) {
      final scalesBytes = count * 4;
      if (cursor + scalesBytes > bytes.length) {
        throw const FormatException('NHVEC1 scales 区截断');
      }
      scales = Float32List(count);
      for (var i = 0; i < count; i++) {
        scales[i] = bd.getFloat32(cursor + i * 4, Endian.little);
      }
      cursor += scalesBytes;
    }

    final rowBytes = rowByteLength(info.dimensions, info.quantization);
    final expectedVecBytes = count * rowBytes;
    if (cursor + expectedVecBytes > bytes.length) {
      throw const FormatException('NHVEC1 向量数据区截断');
    }
    // sublist 已分配独立紧凑切片，释放原始大 buffer（特别是 gzip 解压后的临时字节）
    final vecSlice = bytes.sublist(cursor, cursor + expectedVecBytes);
    final int8View = info.quantization == VectorQuantizationType.int8
        ? Int8List.view(vecSlice.buffer, vecSlice.offsetInBytes, vecSlice.length)
        : null;

    return _LoadedDanbooruIndex(
      info: info,
      tags: tags,
      counts: counts,
      categories: categories,
      zhNames: zhNames,
      scales: scales,
      vectorBytes: vecSlice,
      int8View: int8View,
      rowBytes: rowBytes,
    );
  }
}

/// 顶层后台解包函数（供 compute 在独立 Isolate 中执行，避免阻塞 UI 帧）
_LoadedDanbooruIndex _decodeIndexFromFileIsolate(String filePath) {
  final file = File(filePath);
  final raw = file.readAsBytesSync();
  return NhvecCodec._decode(raw, fileSizeBytes: raw.length);
}

/// 后台 Isolate 校验、解压并原子落盘 `.nhvec` 索引文件（避免主线程冻结）
_LoadedDanbooruIndex _installIndexFileIsolate(
  ({String sourcePath, String targetPath}) args,
) {
  final raw = File(args.sourcePath).readAsBytesSync();
  final plain = NhvecCodec.maybeGunzip(raw);
  final decoded = NhvecCodec._decode(plain, fileSizeBytes: plain.length);

  final targetDir = Directory(p.dirname(args.targetPath));
  if (!targetDir.existsSync()) {
    targetDir.createSync(recursive: true);
  }
  final tmpPath =
      '${args.targetPath}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp';
  final tmpFile = File(tmpPath);
  try {
    tmpFile.writeAsBytesSync(plain, flush: true);
    // 直接原子重命名覆盖目标文件，不先删旧文件避免崩溃丢库
    tmpFile.renameSync(args.targetPath);
  } catch (_) {
    try {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
    } catch (_) {}
    rethrow;
  }
  return decoded;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// 本地 Danbooru 量化向量索引服务
///
/// 职责：
/// - 管理本地按需下载或导入的 `.nhvec` / `.nhvec.gz` 向量底包（不进安装包）；
/// - 使用用户自配 Embedding API 算单条 Query 向量 + 本地极速量化扫描 + 可选免费 Rerank；
/// - 闲置 3 分钟自动释放内存中的大向量数组，对移动端内存与发热极度友好。
class DanbooruVectorIndexService {
  static final DanbooruVectorIndexService instance =
      DanbooruVectorIndexService._();

  DanbooruVectorIndexService._()
    : _embeddingService = EmbeddingService.instance,
      _rerankService = RerankService.instance,
      _httpClient = http.Client(),
      _customIndexPath = null;

  DanbooruVectorIndexService.forTesting({
    required this._embeddingService,
    required this._rerankService,
    http.Client? httpClient,
    String? indexPath,
    Uint8List? preloadedBytes,
  }) : _httpClient = httpClient ?? http.Client(),
       _customIndexPath = indexPath {
    if (preloadedBytes != null) {
      _loaded = NhvecCodec._decode(preloadedBytes);
      _headerCache = _loaded!.info;
    }
  }

  final EmbeddingService _embeddingService;
  final RerankService _rerankService;
  final http.Client _httpClient;
  final String? _customIndexPath;

  _LoadedDanbooruIndex? _loaded;
  DanbooruVectorIndexInfo? _headerCache;
  Future<_LoadedDanbooruIndex?>? _loadingFuture;
  Timer? _idleEvictTimer;

  static const Duration _idleEvictDelay = Duration(minutes: 3);

  Future<String> _resolveIndexPath() async {
    if (_customIndexPath != null && _customIndexPath.isNotEmpty) {
      return _customIndexPath;
    }
    final supportDir = await getApplicationSupportDirectory();
    return p.join(supportDir.path, 'semantic_index', 'danbooru_index.nhvec');
  }

  void _touchIdleTimer() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = Timer(_idleEvictDelay, () {
      _loaded = null;
    });
  }

  /// 是否有已安装的本地底包（同步快速判断：已读过头缓存或文件存在）
  Future<bool> hasInstalledIndex() async {
    if (_loaded != null || _headerCache != null) return true;
    final path = await _resolveIndexPath();
    return File(path).existsSync();
  }

  /// 读取已安装底包头信息（优先读缓存；未安装返回 null）
  Future<DanbooruVectorIndexInfo?> getInstalledInfo() async {
    if (_headerCache != null) return _headerCache;
    if (_loaded != null) {
      _headerCache = _loaded!.info;
      return _headerCache;
    }
    final path = await _resolveIndexPath();
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      final stat = file.statSync();
      // 仅读取文件前 8 KB 即可解析未压缩头，若是 gzip 才整文件读取
      final raf = file.openSync();
      Uint8List head;
      try {
        head = raf.readSync(math.min(8192, stat.size));
      } finally {
        raf.closeSync();
      }
      final isGzip = head.length >= 2 && head[0] == 0x1F && head[1] == 0x8B;
      final bytes = isGzip ? await file.readAsBytes() : head;
      final info = NhvecCodec.parseHeaderOnly(bytes, fileSizeBytes: stat.size);
      _headerCache = info;
      return info;
    } catch (_) {
      return null;
    }
  }

  /// 从本地文件导入 `.nhvec` 或 `.nhvec.gz` 向量底包
  Future<DanbooruVectorIndexInfo> installFromLocalFile(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw const SemanticSearchException('所选向量底包文件不存在');
    }
    return _validateAndInstallFromFile(sourcePath);
  }

  /// 在线拉取 GitHub Releases 向量包清单（超时或网络异常自动回退内置清单）
  Future<List<DanbooruVectorPackOption>> fetchAvailablePacks({
    String manifestUrl = DanbooruVectorPackCatalog.defaultManifestUrl,
  }) async {
    try {
      final resp = await _httpClient
          .get(Uri.parse(manifestUrl))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final baseUrl = manifestUrl.substring(
          0,
          math.max(0, manifestUrl.lastIndexOf('/')),
        );
        final parsed = DanbooruVectorPackCatalog.parseManifestJson(
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          baseReleaseUrl: baseUrl.isNotEmpty
              ? baseUrl
              : DanbooruVectorPackCatalog.defaultReleaseBaseUrl,
        );
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {}
    return DanbooruVectorPackCatalog.builtinPacks;
  }

  /// 从指定 URL（如 GitHub Releases 直链）下载并安装 `.nhvec` / `.nhvec.gz`
  ///
  /// 若传入 [expectedSha256]，会在解包前校验下载字节完整性，防止半截损包。
  Future<DanbooruVectorIndexInfo> installFromUrl(
    String url, {
    String? expectedSha256,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      throw const SemanticSearchException('请输入有效的向量底包下载地址');
    }
    final req = http.Request('GET', uri);
    final resp = await _httpClient
        .send(req)
        .timeout(const Duration(seconds: 45));
    if (resp.statusCode != 200) {
      throw SemanticSearchException(
        '下载向量底包失败: HTTP ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }
    final total = resp.contentLength;
    final targetPath = await _resolveIndexPath();
    final targetDir = Directory(p.dirname(targetPath));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final downloadTmp = File(
      '$targetPath.dl.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final expectHash = expectedSha256?.trim().toLowerCase() ?? '';
    final digestSink = _DigestSink();
    final hashInput = expectHash.isNotEmpty
        ? sha256.startChunkedConversion(digestSink)
        : null;
    final fileSink = downloadTmp.openWrite();
    var received = 0;
    try {
      await for (final chunk
          in resp.stream.timeout(const Duration(seconds: 45))) {
        fileSink.add(chunk);
        hashInput?.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await fileSink.flush();
      await fileSink.close();
      hashInput?.close();

      if (expectHash.isNotEmpty) {
        final actualHash = digestSink.value?.toString().toLowerCase() ?? '';
        if (actualHash != expectHash) {
          throw const SemanticSearchException('向量包 SHA-256 校验失败，请重试下载');
        }
      }
      return await _validateAndInstallFromFile(downloadTmp.path);
    } catch (_) {
      try {
        await fileSink.close();
      } catch (_) {}
      rethrow;
    } finally {
      try {
        if (await downloadTmp.exists()) {
          await downloadTmp.delete();
        }
      } catch (_) {}
    }
  }

  Future<DanbooruVectorIndexInfo> _validateAndInstallFromFile(
    String sourcePath,
  ) async {
    final targetPath = await _resolveIndexPath();
    final decoded = await compute(
      _installIndexFileIsolate,
      (sourcePath: sourcePath, targetPath: targetPath),
    );
    _loaded = decoded;
    _headerCache = decoded.info;
    _touchIdleTimer();
    return decoded.info;
  }

  /// 删除本地已安装的 Danbooru 向量底包并释放内存
  Future<void> deleteInstalledIndex() async {
    _idleEvictTimer?.cancel();
    _loaded = null;
    _headerCache = null;
    final path = await _resolveIndexPath();
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
  }

  Future<_LoadedDanbooruIndex?> _ensureLoaded() async {
    if (_loaded != null) {
      _touchIdleTimer();
      return _loaded;
    }
    final existing = _loadingFuture;
    if (existing != null) return existing;

    final task = () async {
      final path = await _resolveIndexPath();
      if (!File(path).existsSync()) return null;
      final decoded = await compute(_decodeIndexFromFileIsolate, path);
      _loaded = decoded;
      _headerCache = decoded.info;
      _touchIdleTimer();
      return decoded;
    }();
    _loadingFuture = task;
    unawaited(
      task.whenComplete(() {
        if (identical(_loadingFuture, task)) _loadingFuture = null;
      }),
    );
    return task;
  }

  /// 执行本地 Danbooru 向量语义检索（可选分段 + 可选在线 Rerank 精排）
  Future<List<DanbooruSearchResult>> search(
    String query, {
    required SemanticSearchConfig config,
    int limit = 20,
    List<DanbooruTagCategory>? categories,
    bool useSegmentation = false,
    bool allowRerank = true,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (!config.isEmbeddingReady) {
      throw const SemanticSearchException('Embedding 服务未启用或配置不完整');
    }

    final index = await _ensureLoaded();
    if (index == null) {
      throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
    }

    final allowedCatCodes = <int>{
      if (categories != null && categories.isNotEmpty)
        for (final c in categories) c.code
      else ...const [0, 3, 4], // 默认 General / Copyright / Character
    };

    // 长句轻量分段：仅在显式开启且包含标点分隔时拆最多 4 段
    final segments = _splitQuerySegments(q, useSegmentation: useSegmentation);
    final willRerank = allowRerank && config.isRerankReady;
    // Binary 量化过采样更多候选给 Rerank，Int8/Int4 适度过采样
    final oversampleCap = willRerank
        ? math.max(
            config.rerankTopK.clamp(10, 80),
            index.info.quantization == VectorQuantizationType.binary ? 60 : 30,
          )
        : math.max(limit, 20);

    final perSegRanked = <List<_ScanCandidate>>[];
    for (final seg in segments) {
      final qVec = await _embeddingService.embedQuery(seg, config: config);
      if (qVec.length != index.info.dimensions) {
        throw SemanticSearchException(
          '向量维度不匹配：本地底包为 ${index.info.dimensions} 维'
          '${index.info.model.isNotEmpty ? ' (${index.info.model})' : ''}，'
          '当前 Embedding 输出 ${qVec.length} 维',
        );
      }
      final segTop = _scanIndexTopK(
        index,
        qVec,
        allowedCatCodes: allowedCatCodes,
        topK: oversampleCap,
      );
      perSegRanked.add(segTop);
    }

    // 合并多分段结果
    List<_ScanCandidate> candidates;
    if (perSegRanked.length == 1) {
      candidates = perSegRanked.first;
    } else {
      final fused = VectorQuantizer.rrfFuse<_ScanCandidate>(
        perSegRanked,
        (c) => c.index.toString(),
        k: 40,
      );
      candidates = [
        for (final item in fused.take(oversampleCap))
          _ScanCandidate(item.item.index, item.item.rawSim, item.score * 40.0),
      ];
    }

    if (candidates.isEmpty) return const [];

    // 可选 Rerank 精排（仅 Agent / 显式搜索开启，补全框关闭）
    if (willRerank && candidates.length >= 2) {
      final rerankCap = math.min(
        candidates.length,
        config.rerankTopK.clamp(5, 80),
      );
      final head = candidates.take(rerankCap).toList(growable: false);
      final docs = [
        for (final c in head)
          _formatTagDocForRerank(
            index.tags[c.index],
            index.zhNames[c.index],
            index.categories[c.index],
          ),
      ];
      try {
        final ranked = await _rerankService.rerank(
          query: q,
          documents: docs,
          config: config,
          topN: math.min(limit, head.length),
        );
        if (ranked.isNotEmpty) {
          return [
            for (final item in ranked.take(limit))
              _toSearchResult(
                index,
                head[item.index].index,
                item.relevanceScore,
              ),
          ];
        }
      } catch (_) {
        // Rerank 限流或超时时静默降级回向量排序
      }
    }

    return [
      for (final c in candidates.take(limit))
        _toSearchResult(index, c.index, c.finalScore),
    ];
  }

  static List<String> _splitQuerySegments(
    String query, {
    required bool useSegmentation,
  }) {
    if (!useSegmentation) return [query];
    final parts = query
        .split(RegExp(r'[,，、;；\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.length <= 1) return [query];
    return parts.take(4).toList(growable: false);
  }

  static String _formatTagDocForRerank(String tag, String zh, int catCode) {
    final spaced = tag.replaceAll('_', ' ');
    final cat = DanbooruTagCategory.fromCode('$catCode').label;
    return zh.isNotEmpty ? '$spaced ($zh) [$cat]' : '$spaced [$cat]';
  }

  static DanbooruSearchResult _toSearchResult(
    _LoadedDanbooruIndex index,
    int rowIdx,
    double score,
  ) {
    return DanbooruSearchResult(
      tag: index.tags[rowIdx],
      cnName: index.zhNames[rowIdx],
      category: DanbooruTagCategory.fromCode('${index.categories[rowIdx]}'),
      count: index.counts[rowIdx],
      score: score,
    );
  }

  /// 高速本地向量扫描 + 最小堆 Top-K（支持 Int8 / Int4 / Binary 三格式）
  static List<_ScanCandidate> _scanIndexTopK(
    _LoadedDanbooruIndex index,
    Float32List queryVec, {
    required Set<int> allowedCatCodes,
    required int topK,
  }) {
    final n = index.info.count;
    final dim = index.info.dimensions;
    final quant = index.info.quantization;
    final rowBytes = index.rowBytes;
    final vecBytes = index.vectorBytes;
    final int8View = index.int8View;
    final scales = index.scales;
    final cats = index.categories;
    final counts = index.counts;

    final queryBinary = quant == VectorQuantizationType.binary
        ? VectorQuantizer.quantizeBinary(queryVec)
        : null;

    // 维护容量为 topK 的小顶堆
    final heap = <_ScanCandidate>[];
    for (var i = 0; i < n; i++) {
      if (!allowedCatCodes.contains(cats[i])) continue;

      final double rawSim;
      switch (quant) {
        case VectorQuantizationType.int8:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.dotFloat32Int8(
            queryVec,
            int8View!,
            scales![i],
            offset: offset,
          );
        case VectorQuantizationType.int4:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.dotFloat32Int4(
            queryVec,
            vecBytes,
            dim,
            scales![i],
            offset: offset,
          );
        case VectorQuantizationType.binary:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.hammingSimilarityBinary(
            queryBinary!,
            vecBytes,
            dim,
            bOffset: offset,
          );
      }

      // 轻微热度加权（log 压缩），避免生僻低频词盖过常见标准标签
      final popBoost = counts[i] > 0 ? math.log(counts[i] + 1) * 0.008 : 0.0;
      final score = rawSim + popBoost;

      if (heap.length < topK) {
        _heapPush(heap, _ScanCandidate(i, rawSim, score));
      } else if (score > heap[0].finalScore) {
        _heapReplaceRoot(heap, _ScanCandidate(i, rawSim, score));
      }
    }

    heap.sort((a, b) => b.finalScore.compareTo(a.finalScore));
    return heap;
  }

  static void _heapPush(List<_ScanCandidate> heap, _ScanCandidate item) {
    var i = heap.length;
    heap.add(item);
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (heap[i].finalScore >= heap[p].finalScore) break;
      final tmp = heap[i];
      heap[i] = heap[p];
      heap[p] = tmp;
      i = p;
    }
  }

  static void _heapReplaceRoot(List<_ScanCandidate> heap, _ScanCandidate item) {
    heap[0] = item;
    final len = heap.length;
    var i = 0;
    while (true) {
      final l = (i << 1) + 1;
      if (l >= len) break;
      final r = l + 1;
      final smallest = (r < len && heap[r].finalScore < heap[l].finalScore)
          ? r
          : l;
      if (heap[smallest].finalScore >= heap[i].finalScore) break;
      final tmp = heap[i];
      heap[i] = heap[smallest];
      heap[smallest] = tmp;
      i = smallest;
    }
  }

  void dispose() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _loaded = null;
    _headerCache = null;
    _httpClient.close();
  }
}
