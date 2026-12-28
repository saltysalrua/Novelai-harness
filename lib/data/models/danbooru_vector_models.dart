import 'dart:convert';

import 'package:novelai_harness/data/models/json_read_helpers.dart';

/// 向量压缩量化格式
enum VectorQuantizationType {
  /// 8-bit 有符号对称标量量化 (体积 ÷ 4，精度损失 < 0.5%)
  int8,

  /// 4-bit 有符号对称标量量化 (体积 ÷ 8，每字节存 2 维，精度损失约 2%)
  int4,

  /// 1-bit 符号二值化量化 (体积 ÷ 32，每字节存 8 维，适合超快粗排 + Rerank)
  binary,
}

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
    final quantStr = (json['quantization'] as String? ?? '')
        .trim()
        .toLowerCase();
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
      count: readJsonInt(json, 'count'),
      dimensions: readJsonInt(json, 'dimensions', 1024),
      quantization: quant,
      model: (json['model'] as String? ?? 'BAAI/bge-m3').trim(),
      provider: (json['provider'] as String? ?? 'openai_compatible').trim(),
      sizeBytes: readJsonInt(json, 'sizeBytes'),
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
  static const String defaultManifestUrl =
      '$defaultReleaseBaseUrl/manifest.json';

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
      downloadUrl: '$defaultReleaseBaseUrl/danbooru_bge_m3_50k_binary.nhvec.gz',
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
      downloadUrl: '$defaultReleaseBaseUrl/danbooru_bge_m3_80k_binary.nhvec.gz',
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
      downloadUrl: '$defaultReleaseBaseUrl/danbooru_bge_m3_full_int4.nhvec.gz',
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
