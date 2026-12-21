import 'package:novelai_harness/data/models/llm_models.dart';

/// 在线拉取结果：模型列表 + models.dev 元数据命中统计
class RemoteModelFetchResult {
  final List<LlmModelConfig> models;
  final int enrichedCount;

  const RemoteModelFetchResult({
    required this.models,
    required this.enrichedCount,
  });
}
