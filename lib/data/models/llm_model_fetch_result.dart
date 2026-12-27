import 'package:novelai_harness/data/models/llm_models.dart';

/// 远程模型目录与模型列表拉取异常（配置缺失、网络错误、HTTP 状态错误或格式异常）。
class ModelCatalogException implements Exception {
  final String message;

  /// HTTP 状态码（非 HTTP 错误时为 null）
  final int? statusCode;

  const ModelCatalogException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// 在线拉取结果：模型列表 + models.dev 元数据命中统计
class RemoteModelFetchResult {
  final List<LlmModelConfig> models;
  final int enrichedCount;

  const RemoteModelFetchResult({
    required this.models,
    required this.enrichedCount,
  });
}
