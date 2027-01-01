/// LLM 供应商与模型配置 (协议、思考强度、模型元数据与出厂目录)。
library;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/core/utils/llm_endpoint_normalizer.dart';
import 'package:novelai_harness/data/models/llm_model_pricing.dart';
export 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
export 'package:novelai_harness/data/models/llm_model_pricing.dart';

part 'llm_provider_catalog.dart';
part 'llm_provider_migrations.dart';

/// LLM 接口协议类型 (纯结构化枚举，UI 展示名由 model_label_l10n 接管)
enum LlmProtocol {
  openAiChat('openai', '/chat/completions'),
  openAiResponses('responses', '/responses'),
  anthropicMessages('messages', '/messages'),
  googleInteractions('interactions', '/interactions'),
  openAiImages('images', '/images/generations');

  final String id;
  final String defaultPath;
  const LlmProtocol(this.id, this.defaultPath);

  static LlmProtocol fromId(String id) {
    return LlmProtocol.values.firstWhere(
      (p) => p.id == id,
      orElse: () => LlmProtocol.openAiChat,
    );
  }
}

/// 思考参数请求格式 (对齐 pi openai-completions 的 thinkingFormat 兼容矩阵)
///
/// 不同供应商用不同字段开关思维链，格式不匹配时思考会被上游静默丢弃。
/// 纯结构化枚举，UI 展示名由 model_label_l10n 接管。
enum ThinkingParamFormat {
  auto('auto'),
  openai('openai'),
  deepseek('deepseek'),
  qwen('qwen'),
  qwenChatTemplate('qwen_chat_template'),
  zai('zai'),
  openrouter('openrouter'),
  together('together');

  final String id;
  const ThinkingParamFormat(this.id);

  static ThinkingParamFormat fromId(String? id) {
    return ThinkingParamFormat.values.firstWhere(
      (f) => f.id == id,
      orElse: () => ThinkingParamFormat.auto,
    );
  }
}

/// LLM 思考强度等级 (Reasoning / Thinking Effort)。
/// 对齐业界通用六档 none / low / medium / high / xhigh / max。
/// 纯结构化枚举，UI 展示名由 l10n chatThinkingEffort* 词条接管。
enum ThinkingEffort {
  none('none'),
  low('low'),
  medium('medium'),
  high('high'),
  xhigh('xhigh'),
  max('max');

  final String id;
  const ThinkingEffort(this.id);

  static ThinkingEffort fromId(String? id) {
    // 旧配置持久化的 'off' 档位统一回读为 none
    if (id == 'off') return ThinkingEffort.none;
    return ThinkingEffort.values.firstWhere(
      (e) => e.id == id,
      orElse: () => ThinkingEffort.medium,
    );
  }
}

/// 单个 LLM 模型元数据与配置项 (对标 pi-ai ModelCatalog 规范)
@immutable
class LlmModelConfig {
  final String id;
  final String name;
  final bool reasoning;
  final List<String> input; // ['text'] 或 ['text', 'image'] (多模态视觉)
  final List<ThinkingEffort> supportedThinkingLevels; // 支持的思考等级梯度
  final ThinkingEffort? preferredThinkingEffort; // 供应商声明的默认思考等级
  final bool supportsThinkingOff; // 是否允许显式关闭思考
  final int contextWindow; // 上下文窗口大小 (tokens)
  final int maxTokens; // 最大输出 tokens
  final double temperature;

  /// 是否具备图像生成 / 整图编辑输出能力 (如 nano banana / gpt-image)
  final bool imageOutput;
  final LlmCacheConfig cacheConfig;

  /// 模型计费单价 (USD / 1M tokens)；为空时在账单页尝试回退 models.dev 参考价
  final LlmModelPricing? pricing;

  const LlmModelConfig({
    required this.id,
    required this.name,
    this.reasoning = false,
    this.input = const ['text'],
    this.supportedThinkingLevels = const [],
    this.preferredThinkingEffort,
    this.supportsThinkingOff = true,
    this.contextWindow = 128000,
    this.maxTokens = 8192,
    this.temperature = 1.0,
    this.imageOutput = false,
    this.cacheConfig = const LlmCacheConfig(),
    this.pricing,
  });

  /// 是否具备多模态 / 图像视觉理解能力
  bool get isMultimodal => input.contains('image');

  /// 是否支持深度思考 / 推理扩展
  bool get supportsThinking => reasoning || supportedThinkingLevels.isNotEmpty;

  /// 对话 UI 可选择的思考档位；始终思考的模型不暴露 none。
  List<ThinkingEffort> get availableThinkingLevels {
    if (!supportsThinking) return const [];
    final configured = supportedThinkingLevels.isNotEmpty
        ? supportedThinkingLevels.where((level) => level != ThinkingEffort.none)
        : ThinkingEffort.values.where((level) => level != ThinkingEffort.none);
    return [if (supportsThinkingOff) ThinkingEffort.none, ...configured];
  }

  /// 将会话恢复或外部传入的档位收敛到模型真实支持的集合。
  ThinkingEffort normalizeThinkingEffort(ThinkingEffort effort) =>
      availableThinkingLevels.contains(effort) ? effort : defaultThinkingEffort;

  /// 快捷思考梯度 (若支持思考且无细分梯度，默认返回 high)
  ThinkingEffort get defaultThinkingEffort {
    if (supportedThinkingLevels.isNotEmpty) {
      final preferred = preferredThinkingEffort;
      if (preferred != null && supportedThinkingLevels.contains(preferred)) {
        return preferred;
      }
      return supportedThinkingLevels.contains(ThinkingEffort.medium)
          ? ThinkingEffort.medium
          : supportedThinkingLevels.last;
    }
    return reasoning ? ThinkingEffort.high : ThinkingEffort.none;
  }

  /// 重建模型元数据时，仅保留新档位集合仍支持的默认档位。
  ThinkingEffort? preferredThinkingEffortFor(Iterable<ThinkingEffort> levels) {
    final preferred = preferredThinkingEffort;
    return preferred != null && levels.contains(preferred) ? preferred : null;
  }

  LlmModelConfig copyWith({
    String? id,
    String? name,
    bool? reasoning,
    List<String>? input,
    List<ThinkingEffort>? supportedThinkingLevels,
    ThinkingEffort? preferredThinkingEffort,
    bool? supportsThinkingOff,
    int? contextWindow,
    int? maxTokens,
    double? temperature,
    bool? imageOutput,
    LlmCacheConfig? cacheConfig,
    LlmModelPricing? pricing,
    bool clearPricing = false,
  }) {
    return LlmModelConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      reasoning: reasoning ?? this.reasoning,
      input: input ?? this.input,
      supportedThinkingLevels:
          supportedThinkingLevels ?? this.supportedThinkingLevels,
      preferredThinkingEffort:
          preferredThinkingEffort ?? this.preferredThinkingEffort,
      supportsThinkingOff: supportsThinkingOff ?? this.supportsThinkingOff,
      contextWindow: contextWindow ?? this.contextWindow,
      maxTokens: maxTokens ?? this.maxTokens,
      temperature: temperature ?? this.temperature,
      imageOutput: imageOutput ?? this.imageOutput,
      cacheConfig: cacheConfig ?? this.cacheConfig,
      pricing: clearPricing ? null : (pricing ?? this.pricing),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'reasoning': reasoning,
    'input': input,
    'supportedThinkingLevels': supportedThinkingLevels
        .map((e) => e.id)
        .toList(),
    if (preferredThinkingEffort != null)
      'preferredThinkingEffort': preferredThinkingEffort!.id,
    if (!supportsThinkingOff) 'supportsThinkingOff': false,
    'contextWindow': contextWindow,
    'maxTokens': maxTokens,
    'temperature': temperature,
    if (imageOutput) 'imageOutput': true,
    'cacheConfig': cacheConfig.toJson(),
    if (pricing != null && pricing!.hasAnyPrice) 'pricing': pricing!.toJson(),
  };

  factory LlmModelConfig.fromJson(Map<String, dynamic> json) {
    List<ThinkingEffort> levels = [];
    if (json['supportedThinkingLevels'] is List) {
      levels = (json['supportedThinkingLevels'] as List<dynamic>)
          .map((e) => ThinkingEffort.fromId(e as String?))
          .toList();
    } else if (json['thinkingEffort'] != null) {
      levels = [ThinkingEffort.fromId(json['thinkingEffort'] as String?)];
    }

    List<String> inputs = const ['text'];
    if (json['input'] is List) {
      inputs = (json['input'] as List<dynamic>)
          .map((e) => e.toString())
          .toList();
    }

    final isReasoning = json['reasoning'] as bool? ?? levels.isNotEmpty;

    return LlmModelConfig(
      id: json['id'] as String? ?? 'default',
      name:
          json['name'] as String? ?? (json['id'] as String? ?? 'Custom Model'),
      reasoning: isReasoning,
      input: inputs,
      supportedThinkingLevels: levels,
      preferredThinkingEffort: json['preferredThinkingEffort'] is String
          ? ThinkingEffort.fromId(json['preferredThinkingEffort'] as String?)
          : null,
      supportsThinkingOff: json['supportsThinkingOff'] as bool? ?? true,
      contextWindow: readJsonInt(json, 'contextWindow', 128000),
      maxTokens: readJsonInt(json, 'maxTokens', 8192),
      temperature: readJsonDouble(json, 'temperature', 1.0),
      imageOutput: json['imageOutput'] as bool? ?? false,
      cacheConfig: LlmCacheConfig.fromJson(json['cacheConfig']),
      pricing: LlmModelPricing.fromJson(json['pricing']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LlmModelConfig &&
          id == other.id &&
          name == other.name &&
          reasoning == other.reasoning &&
          listEquals(input, other.input) &&
          listEquals(supportedThinkingLevels, other.supportedThinkingLevels) &&
          preferredThinkingEffort == other.preferredThinkingEffort &&
          supportsThinkingOff == other.supportsThinkingOff &&
          contextWindow == other.contextWindow &&
          maxTokens == other.maxTokens &&
          temperature == other.temperature &&
          imageOutput == other.imageOutput &&
          cacheConfig == other.cacheConfig &&
          pricing == other.pricing;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    reasoning,
    Object.hashAll(input),
    Object.hashAll(supportedThinkingLevels),
    preferredThinkingEffort,
    supportsThinkingOff,
    contextWindow,
    maxTokens,
    temperature,
    imageOutput,
    cacheConfig,
    pricing,
  );
}

/// LLM 供应商配置模型
@immutable
class LlmProviderConfig {
  final String id;
  final String name;
  final String baseUrl;
  final LlmProtocol protocol;
  final String apiKey;
  final List<LlmModelConfig> models;
  final String activeModelId;

  /// 思考参数请求格式 (auto = 按 baseUrl 域名自动识别，中转站可手动指定)
  final ThinkingParamFormat thinkingParamFormat;

  /// 将工具协议转换成提示词与聊天文本，绕过渠道原生工具协议。
  final bool promptToolUse;

  /// 是否使用流式响应。关闭后等待完整结果，默认开启以保持现有行为。
  final bool streaming;

  /// 供应商级默认提示词缓存与会话亲和策略：新建或在线拉取新模型时自动继承，
  /// 也支持一键同步到该供应商下全部模型，避免中转站切模型时漏配亲和头。
  final LlmCacheConfig defaultCacheConfig;

  const LlmProviderConfig({
    required this.id,
    required this.name,
    this.baseUrl = 'https://api.deepseek.com',
    this.protocol = LlmProtocol.openAiChat,
    this.apiKey = '',
    this.models = const [],
    this.activeModelId = '',
    this.thinkingParamFormat = ThinkingParamFormat.auto,
    this.promptToolUse = false,
    this.streaming = true,
    this.defaultCacheConfig = const LlmCacheConfig(),
  });

  /// 获取当前激活的模型配置
  LlmModelConfig get activeModel {
    if (models.isEmpty) {
      return const LlmModelConfig(id: 'default', name: '默认模型');
    }
    return models.firstWhere(
      (m) => m.id == activeModelId,
      orElse: () => models.first,
    );
  }

  /// 动态计算最终完整的请求 API URL
  String get fullEndpointUrl => normalizeLlmProtocolEndpoint(
    baseUrl,
    defaultPath: protocol.defaultPath,
    isGoogleInteractions: protocol == LlmProtocol.googleInteractions,
    isOpenAiChat: protocol == LlmProtocol.openAiChat,
  );

  LlmProviderConfig copyWith({
    String? id,
    String? name,
    String? baseUrl,
    LlmProtocol? protocol,
    String? apiKey,
    List<LlmModelConfig>? models,
    String? activeModelId,
    ThinkingParamFormat? thinkingParamFormat,
    bool? promptToolUse,
    bool? streaming,
    LlmCacheConfig? defaultCacheConfig,
  }) {
    return LlmProviderConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      protocol: protocol ?? this.protocol,
      apiKey: apiKey ?? this.apiKey,
      models: models != null
          ? List<LlmModelConfig>.unmodifiable(models)
          : this.models,
      activeModelId: activeModelId ?? this.activeModelId,
      thinkingParamFormat: thinkingParamFormat ?? this.thinkingParamFormat,
      promptToolUse: promptToolUse ?? this.promptToolUse,
      streaming: streaming ?? this.streaming,
      defaultCacheConfig: defaultCacheConfig ?? this.defaultCacheConfig,
    );
  }

  /// 仅序列化非敏感元数据；`apiKey` 由 `ConfigService` 独立写入 `SecretStore`。
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'protocol': protocol.id,
    'models': models.map((m) => m.toJson()).toList(),
    'activeModelId': activeModelId.isNotEmpty
        ? activeModelId
        : (models.isNotEmpty ? models.first.id : ''),
    'thinkingParamFormat': thinkingParamFormat.id,
    'promptToolUse': promptToolUse,
    'streaming': streaming,
    'defaultCacheConfig': defaultCacheConfig.toJson(),
  };

  factory LlmProviderConfig.fromJson(Map<String, dynamic> json) {
    final baseUrl =
        json['baseUrl'] as String? ?? defaultDeepSeekProvider.baseUrl;
    final legacyModelValue = json['model'] as String?;
    final legacyModel = legacyModelValue == null || legacyModelValue.isEmpty
        ? null
        : legacyModelValue;
    final legacyTemperature = readJsonDouble(json, 'temperature', 1.0);

    List<LlmModelConfig> parsedModels = [];
    if (json['models'] is List) {
      parsedModels = (json['models'] as List<dynamic>)
          .map((e) => LlmModelConfig.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    if (parsedModels.isEmpty) {
      parsedModels = _buildLegacyFallbackModels(
        baseUrl: baseUrl,
        legacyModel: legacyModel,
        legacyTemperature: legacyTemperature,
      );
    }

    final savedActiveId = json['activeModelId'] as String?;
    final activeId = savedActiveId == null || savedActiveId.isEmpty
        ? (legacyModel ?? parsedModels.first.id)
        : savedActiveId;

    return _migrateLegacyLlmProvider(
      LlmProviderConfig(
        id:
            json['id'] as String? ??
            'provider_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? 'Custom Provider',
        baseUrl: baseUrl,
        protocol: LlmProtocol.fromId(json['protocol'] as String? ?? 'openai'),
        apiKey: json['apiKey'] as String? ?? '',
        models: parsedModels,
        activeModelId: activeId,
        thinkingParamFormat: ThinkingParamFormat.fromId(
          json['thinkingParamFormat'] as String?,
        ),
        promptToolUse: json['promptToolUse'] == true,
        // 旧配置没有该字段时保持流式，避免升级后请求行为变化。
        streaming: json['streaming'] is bool ? json['streaming'] as bool : true,
        defaultCacheConfig: LlmCacheConfig.fromJson(json['defaultCacheConfig']),
      ),
    );
  }

  /// 将指向本供应商模型的已存引用收敛到迁移后的正式 ID。
  String canonicalizeModelId(String modelId) =>
      _canonicalizeLlmProviderModelId(this, modelId);

  static const defaultDeepSeekProvider = kDefaultDeepSeekProvider;

  /// 内置出厂预设供应商与模型目录。
  static List<LlmProviderConfig> get defaultProviders =>
      buildDefaultLlmProviders();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LlmProviderConfig &&
          id == other.id &&
          name == other.name &&
          baseUrl == other.baseUrl &&
          protocol == other.protocol &&
          apiKey == other.apiKey &&
          listEquals(models, other.models) &&
          activeModelId == other.activeModelId &&
          thinkingParamFormat == other.thinkingParamFormat &&
          promptToolUse == other.promptToolUse &&
          streaming == other.streaming &&
          defaultCacheConfig == other.defaultCacheConfig;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    baseUrl,
    protocol,
    apiKey,
    Object.hashAll(models),
    activeModelId,
    thinkingParamFormat,
    promptToolUse,
    streaming,
    defaultCacheConfig,
  );
}
