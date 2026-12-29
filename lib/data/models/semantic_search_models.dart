import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/data/models/json_read_helpers.dart';

/// 语义向量化协议类型
enum EmbeddingProviderType {
  openaiCompatible('openai_compatible'),
  gemini('gemini'),
  cohere('cohere');

  final String id;
  const EmbeddingProviderType(this.id);

  static EmbeddingProviderType fromId(String? raw) => switch (raw?.trim()) {
    'gemini' => EmbeddingProviderType.gemini,
    'cohere' => EmbeddingProviderType.cohere,
    _ => EmbeddingProviderType.openaiCompatible,
  };
}

/// Embedding 文本用途（影响 Gemini taskType 与 Cohere input_type）
enum EmbeddingInputType { document, query }

/// 语义检索引擎一键预设模板
class SemanticSearchPreset {
  final String id;
  final String label;
  final EmbeddingProviderType embeddingProvider;
  final String embeddingBaseUrl;
  final String embeddingModel;
  final int embeddingDimensions;
  final bool enableRerank;
  final String rerankBaseUrl;
  final String rerankModel;

  const SemanticSearchPreset({
    required this.id,
    required this.label,
    required this.embeddingProvider,
    required this.embeddingBaseUrl,
    required this.embeddingModel,
    this.embeddingDimensions = 0,
    this.enableRerank = false,
    this.rerankBaseUrl = '',
    this.rerankModel = '',
  });

  static const SemanticSearchPreset siliconFlow = SemanticSearchPreset(
    id: 'siliconflow',
    label: 'SiliconFlow (bge-m3)',
    embeddingProvider: EmbeddingProviderType.openaiCompatible,
    embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
    embeddingModel: 'BAAI/bge-m3',
    enableRerank: true,
    rerankBaseUrl: 'https://api.siliconflow.cn/v1/rerank',
    rerankModel: 'BAAI/bge-reranker-v2-m3',
  );

  static const SemanticSearchPreset gemini = SemanticSearchPreset(
    id: 'gemini',
    label: 'Google Gemini (768d)',
    embeddingProvider: EmbeddingProviderType.gemini,
    embeddingBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    embeddingModel: 'gemini-embedding-001',
    embeddingDimensions: 768,
    enableRerank: false,
  );

  static const SemanticSearchPreset cohere = SemanticSearchPreset(
    id: 'cohere',
    label: 'Cohere (embed-v4)',
    embeddingProvider: EmbeddingProviderType.cohere,
    embeddingBaseUrl: 'https://api.cohere.com/v2',
    embeddingModel: 'embed-v4.0',
    enableRerank: true,
    rerankBaseUrl: 'https://api.cohere.com/v2/rerank',
    rerankModel: 'rerank-v3.5',
  );

  static const SemanticSearchPreset ollama = SemanticSearchPreset(
    id: 'ollama',
    label: 'Ollama Local (bge-m3)',
    embeddingProvider: EmbeddingProviderType.openaiCompatible,
    embeddingBaseUrl: 'http://127.0.0.1:11434/v1',
    embeddingModel: 'bge-m3',
    enableRerank: false,
  );

  static const List<SemanticSearchPreset> all = [
    siliconFlow,
    gemini,
    cohere,
    ollama,
  ];
}

/// 语义检索、向量化与重排全局配置
///
/// 敏感密钥 ([embeddingApiKey] / [rerankApiKey]) 持久化时由 ConfigService
/// 写入 SecretStore，绝不混入普通偏好 JSON。
@immutable
class SemanticSearchConfig {
  static const String defaultDanbooruRemoteUrl =
      'https://sakizuki-danboorusearch.hf.space/api';

  // Embedding 设置
  final bool embeddingEnabled;
  final EmbeddingProviderType embeddingProvider;
  final String embeddingBaseUrl;
  final String embeddingApiKey;
  final String embeddingModel;

  /// 输出向量维度（0 = 使用模型默认维度；Gemini 推荐 768）
  final int embeddingDimensions;

  // Rerank 设置 (Cohere 兼容 /rerank 协议：支持硅基流动 / Cohere / Jina)
  final bool rerankEnabled;
  final String rerankBaseUrl;

  /// Rerank API Key（留空时自动复用 [embeddingApiKey]）
  final String rerankApiKey;
  final String rerankModel;

  /// 送入 Rerank 精排的候选条数上限（控制 Token 与延迟）
  final int rerankTopK;

  // Danbooru 在线检索控流与自定义端点
  final String danbooruRemoteUrl;

  /// Danbooru 本地向量底包 (.nhvec / .nhvec.gz) 下载地址（如 GitHub Releases 直链）
  final String danbooruVectorIndexUrl;

  /// 提示词输入框自动补全是否触发远程 Danbooru 语义增强
  final bool enableAutocompleteOnlineSemantic;

  const SemanticSearchConfig({
    this.embeddingEnabled = false,
    this.embeddingProvider = EmbeddingProviderType.openaiCompatible,
    this.embeddingBaseUrl = 'https://api.siliconflow.cn/v1',
    this.embeddingApiKey = '',
    this.embeddingModel = 'BAAI/bge-m3',
    this.embeddingDimensions = 0,
    this.rerankEnabled = false,
    this.rerankBaseUrl = 'https://api.siliconflow.cn/v1/rerank',
    this.rerankApiKey = '',
    this.rerankModel = 'BAAI/bge-reranker-v2-m3',
    this.rerankTopK = 25,
    this.danbooruRemoteUrl = defaultDanbooruRemoteUrl,
    this.danbooruVectorIndexUrl = '',
    this.enableAutocompleteOnlineSemantic = true,
  });

  /// 实际生效的 Rerank Key（留空时复用 Embedding Key）
  String get effectiveRerankApiKey {
    final own = rerankApiKey.trim();
    return own.isNotEmpty ? own : embeddingApiKey.trim();
  }

  /// 实际生效的 Danbooru 远程地址
  String get effectiveDanbooruRemoteUrl {
    final trimmed = danbooruRemoteUrl.trim();
    return trimmed.isEmpty ? defaultDanbooruRemoteUrl : trimmed;
  }

  /// 用于向量索引分区的模型指纹键（切换协议/模型/维度自动隔离索引）
  String get embeddingModelKey {
    final model = embeddingModel.trim().toLowerCase();
    final dim = embeddingDimensions > 0 ? embeddingDimensions : 0;
    return '${embeddingProvider.id}|$model|$dim';
  }

  /// 该地址是否允许空 API Key（本机 Ollama / LM Studio 等回环服务）
  static bool acceptsEmptyApiKey(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host == '0.0.0.0';
  }

  /// Embedding 是否已满足可用条件
  bool get isEmbeddingReady {
    if (!embeddingEnabled) return false;
    final url = embeddingBaseUrl.trim();
    final model = embeddingModel.trim();
    if (url.isEmpty || model.isEmpty) return false;
    if (embeddingApiKey.trim().isNotEmpty) return true;
    return embeddingProvider == EmbeddingProviderType.openaiCompatible &&
        acceptsEmptyApiKey(url);
  }

  /// Rerank 是否已满足可用条件
  bool get isRerankReady {
    if (!rerankEnabled) return false;
    final url = rerankBaseUrl.trim();
    final model = rerankModel.trim();
    if (url.isEmpty || model.isEmpty) return false;
    if (effectiveRerankApiKey.isNotEmpty) return true;
    return acceptsEmptyApiKey(url);
  }

  /// 套用快捷预设（保留已填 API Key，不清空 Danbooru 设置）
  SemanticSearchConfig applyPreset(SemanticSearchPreset preset) {
    return copyWith(
      embeddingEnabled: true,
      embeddingProvider: preset.embeddingProvider,
      embeddingBaseUrl: preset.embeddingBaseUrl,
      embeddingModel: preset.embeddingModel,
      embeddingDimensions: preset.embeddingDimensions,
      rerankEnabled: preset.enableRerank,
      rerankBaseUrl: preset.enableRerank ? preset.rerankBaseUrl : rerankBaseUrl,
      rerankModel: preset.enableRerank ? preset.rerankModel : rerankModel,
    );
  }

  SemanticSearchConfig copyWith({
    bool? embeddingEnabled,
    EmbeddingProviderType? embeddingProvider,
    String? embeddingBaseUrl,
    String? embeddingApiKey,
    String? embeddingModel,
    int? embeddingDimensions,
    bool? rerankEnabled,
    String? rerankBaseUrl,
    String? rerankApiKey,
    String? rerankModel,
    int? rerankTopK,
    String? danbooruRemoteUrl,
    String? danbooruVectorIndexUrl,
    bool? enableAutocompleteOnlineSemantic,
  }) {
    return SemanticSearchConfig(
      embeddingEnabled: embeddingEnabled ?? this.embeddingEnabled,
      embeddingProvider: embeddingProvider ?? this.embeddingProvider,
      embeddingBaseUrl: embeddingBaseUrl ?? this.embeddingBaseUrl,
      embeddingApiKey: embeddingApiKey ?? this.embeddingApiKey,
      embeddingModel: embeddingModel ?? this.embeddingModel,
      embeddingDimensions: embeddingDimensions ?? this.embeddingDimensions,
      rerankEnabled: rerankEnabled ?? this.rerankEnabled,
      rerankBaseUrl: rerankBaseUrl ?? this.rerankBaseUrl,
      rerankApiKey: rerankApiKey ?? this.rerankApiKey,
      rerankModel: rerankModel ?? this.rerankModel,
      rerankTopK: (rerankTopK ?? this.rerankTopK).clamp(5, 100),
      danbooruRemoteUrl: danbooruRemoteUrl ?? this.danbooruRemoteUrl,
      danbooruVectorIndexUrl:
          danbooruVectorIndexUrl ?? this.danbooruVectorIndexUrl,
      enableAutocompleteOnlineSemantic:
          enableAutocompleteOnlineSemantic ??
          this.enableAutocompleteOnlineSemantic,
    );
  }

  /// 仅导出非敏感配置字段（API Key 走 SecretStore 独立保存）
  Map<String, dynamic> toPublicJson() => {
    'embeddingEnabled': embeddingEnabled,
    'embeddingProvider': embeddingProvider.id,
    'embeddingBaseUrl': embeddingBaseUrl,
    'embeddingModel': embeddingModel,
    'embeddingDimensions': embeddingDimensions,
    'rerankEnabled': rerankEnabled,
    'rerankBaseUrl': rerankBaseUrl,
    'rerankModel': rerankModel,
    'rerankTopK': rerankTopK.clamp(5, 100),
    'danbooruRemoteUrl': danbooruRemoteUrl,
    'danbooruVectorIndexUrl': danbooruVectorIndexUrl,
    'enableAutocompleteOnlineSemantic': enableAutocompleteOnlineSemantic,
  };

  factory SemanticSearchConfig.fromPublicJson(
    Map<String, dynamic>? json, {
    String embeddingApiKey = '',
    String rerankApiKey = '',
  }) {
    if (json == null) {
      return SemanticSearchConfig(
        embeddingApiKey: embeddingApiKey,
        rerankApiKey: rerankApiKey,
      );
    }
    final rawDim = readJsonInt(json, 'embeddingDimensions');
    final rawTopK = readJsonInt(json, 'rerankTopK', 25);
    return SemanticSearchConfig(
      embeddingEnabled: json['embeddingEnabled'] == true,
      embeddingProvider: EmbeddingProviderType.fromId(
        json['embeddingProvider'] as String?,
      ),
      embeddingBaseUrl:
          (json['embeddingBaseUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['embeddingBaseUrl'] as String).trim()
          : 'https://api.siliconflow.cn/v1',
      embeddingApiKey: embeddingApiKey,
      embeddingModel:
          (json['embeddingModel'] as String?)?.trim().isNotEmpty == true
          ? (json['embeddingModel'] as String).trim()
          : 'BAAI/bge-m3',
      embeddingDimensions: rawDim < 0 ? 0 : rawDim.clamp(0, 4096),
      rerankEnabled: json['rerankEnabled'] == true,
      rerankBaseUrl:
          (json['rerankBaseUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['rerankBaseUrl'] as String).trim()
          : 'https://api.siliconflow.cn/v1/rerank',
      rerankApiKey: rerankApiKey,
      rerankModel: (json['rerankModel'] as String?)?.trim().isNotEmpty == true
          ? (json['rerankModel'] as String).trim()
          : 'BAAI/bge-reranker-v2-m3',
      rerankTopK: rawTopK.clamp(5, 100),
      danbooruRemoteUrl:
          (json['danbooruRemoteUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['danbooruRemoteUrl'] as String).trim()
          : defaultDanbooruRemoteUrl,
      danbooruVectorIndexUrl:
          (json['danbooruVectorIndexUrl'] as String?)?.trim() ?? '',
      enableAutocompleteOnlineSemantic:
          json['enableAutocompleteOnlineSemantic'] is bool
          ? json['enableAutocompleteOnlineSemantic'] as bool
          : true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SemanticSearchConfig &&
        other.embeddingEnabled == embeddingEnabled &&
        other.embeddingProvider == embeddingProvider &&
        other.embeddingBaseUrl == embeddingBaseUrl &&
        other.embeddingApiKey == embeddingApiKey &&
        other.embeddingModel == embeddingModel &&
        other.embeddingDimensions == embeddingDimensions &&
        other.rerankEnabled == rerankEnabled &&
        other.rerankBaseUrl == rerankBaseUrl &&
        other.rerankApiKey == rerankApiKey &&
        other.rerankModel == rerankModel &&
        other.rerankTopK == rerankTopK &&
        other.danbooruRemoteUrl == danbooruRemoteUrl &&
        other.danbooruVectorIndexUrl == danbooruVectorIndexUrl &&
        other.enableAutocompleteOnlineSemantic ==
            enableAutocompleteOnlineSemantic;
  }

  @override
  int get hashCode => Object.hash(
    embeddingEnabled,
    embeddingProvider,
    embeddingBaseUrl,
    embeddingApiKey,
    embeddingModel,
    embeddingDimensions,
    rerankEnabled,
    rerankBaseUrl,
    rerankApiKey,
    rerankModel,
    rerankTopK,
    danbooruRemoteUrl,
    danbooruVectorIndexUrl,
    enableAutocompleteOnlineSemantic,
  );
}

/// Rerank 精排单条评分结果
class RerankResultItem {
  final int index;
  final double relevanceScore;

  const RerankResultItem({required this.index, required this.relevanceScore});
}

/// 语义检索 / 向量化 / 重排服务异常
class SemanticSearchException implements Exception {
  final String message;
  final int? statusCode;

  const SemanticSearchException(this.message, {this.statusCode});

  @override
  String toString() => message;
}
