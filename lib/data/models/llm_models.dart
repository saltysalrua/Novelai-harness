/// LLM 供应商与模型配置 (协议、思考强度、模型元数据与出厂目录)。
library;

import 'package:novelai_harness/data/models/llm_cache_config.dart';
import 'package:novelai_harness/data/models/llm_model_pricing.dart';
export 'package:novelai_harness/data/models/llm_cache_config.dart';
export 'package:novelai_harness/data/models/llm_model_pricing.dart';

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

  /// 是否为图像生成 / 编辑模型 (可执行 AI 整图编辑)
  bool get isImageModel => imageOutput;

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
      contextWindow: (json['contextWindow'] as num?)?.toInt() ?? 128000,
      maxTokens: (json['maxTokens'] as num?)?.toInt() ?? 8192,
      temperature: (json['temperature'] as num?)?.toDouble() ?? 1.0,
      imageOutput: json['imageOutput'] as bool? ?? false,
      cacheConfig: LlmCacheConfig.fromJson(json['cacheConfig']),
      pricing: LlmModelPricing.fromJson(json['pricing']),
    );
  }
}

/// LLM 供应商配置模型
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
  String get fullEndpointUrl {
    var base = baseUrl.trim();
    if (base.isEmpty) return '';
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final path = protocol.defaultPath;
    if (base.endsWith(path)) return base;
    if (protocol == LlmProtocol.googleInteractions) {
      if (base.endsWith('/openai')) {
        base = base.substring(0, base.length - '/openai'.length);
      }
      final uri = Uri.tryParse(base);
      if (uri != null &&
          uri.host == 'generativelanguage.googleapis.com' &&
          (uri.path.isEmpty || uri.path == '/')) {
        return '$base/v1beta$path';
      }
    } else if (protocol == LlmProtocol.openAiChat) {
      final uri = Uri.tryParse(base);
      if (uri != null &&
          uri.host == 'generativelanguage.googleapis.com' &&
          (base.endsWith('/v1beta') || base.endsWith('/v1'))) {
        return '$base/openai$path';
      }
    }
    return '$base$path';
  }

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
      models: models ?? this.models,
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
    final isOfficialDeepSeek = _isOfficialDeepSeekBaseUrl(baseUrl);
    final legacyModelValue = json['model'] as String?;
    final legacyModel = legacyModelValue == null || legacyModelValue.isEmpty
        ? null
        : legacyModelValue;
    final legacyTemperature = (json['temperature'] as num?)?.toDouble() ?? 1.0;

    List<LlmModelConfig> parsedModels = [];
    if (json['models'] is List) {
      parsedModels = (json['models'] as List<dynamic>)
          .map((e) => LlmModelConfig.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    // 兼容旧版单模型字段：官方退役别名升级到当前目录，
    // 中转站与用户自定义模型仍按原值构造。
    if (parsedModels.isEmpty) {
      if (isOfficialDeepSeek &&
          (legacyModel == null ||
              _retiredDeepSeekAliases.contains(legacyModel))) {
        parsedModels = defaultDeepSeekProvider.models
            .map(
              (model) => model.id == defaultDeepSeekProvider.activeModelId
                  ? model.copyWith(temperature: legacyTemperature)
                  : model,
            )
            .toList();
      } else {
        final modelId = legacyModel ?? 'deepseek-chat';
        LlmModelConfig? defaultModel;
        if (isOfficialDeepSeek) {
          for (final candidate in defaultDeepSeekProvider.models) {
            if (candidate.id == modelId) {
              defaultModel = candidate;
              break;
            }
          }
        }
        parsedModels = [
          (defaultModel ?? LlmModelConfig(id: modelId, name: modelId)).copyWith(
            temperature: legacyTemperature,
          ),
        ];
      }
    }

    final savedActiveId = json['activeModelId'] as String?;
    final activeId = savedActiveId == null || savedActiveId.isEmpty
        ? (legacyModel ?? parsedModels.first.id)
        : savedActiveId;

    return LlmProviderConfig(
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
    )._migrateOfficialDeepSeekAliases()._migrateCanonicalChatBuiltins();
  }

  static const _retiredDeepSeekAliases = {
    'deepseek-chat',
    'deepseek-reasoner',
    'deepseek-v4-flash',
    'deepseek-v4-flash-vision-exp',
  };

  static bool _isOfficialDeepSeekBaseUrl(String baseUrl) =>
      Uri.tryParse(baseUrl)?.host == 'api.deepseek.com';

  /// 将指向本供应商模型的已存引用收敛到迁移后的正式 ID。
  String canonicalizeModelId(String modelId) {
    if (_isOfficialDeepSeekBaseUrl(baseUrl) &&
        _retiredDeepSeekAliases.contains(modelId) &&
        models.any(
          (model) => model.id == defaultDeepSeekProvider.activeModelId,
        )) {
      return defaultDeepSeekProvider.activeModelId;
    }
    if (id == 'anthropic' &&
        baseUrl == 'https://api.anthropic.com/v1' &&
        _legacyAnthropicModelIds.contains(modelId)) {
      final target = modelId == 'claude-3-5-haiku-20241022'
          ? 'claude-haiku-4-5-20251001'
          : 'claude-sonnet-5';
      if (models.any((model) => model.id == target)) return target;
    }
    return modelId;
  }

  /// 仅对官方主机的退役别名做就地迁移。
  ///
  /// 已有的正式模型、自定义模型与有效选中项保持不变；仅在没有
  /// deepseek-flash 时，用当前官方元数据替换别名并继承用户温度。
  LlmProviderConfig _migrateOfficialDeepSeekAliases() {
    if (!_isOfficialDeepSeekBaseUrl(baseUrl)) return this;

    final firstAliasIndex = models.indexWhere(
      (model) => _retiredDeepSeekAliases.contains(model.id),
    );
    if (firstAliasIndex < 0) {
      final hasActiveModel = models.any((model) => model.id == activeModelId);
      return hasActiveModel || models.isEmpty
          ? this
          : copyWith(activeModelId: models.first.id);
    }

    final hasCanonicalFlash = models.any(
      (model) => model.id == defaultDeepSeekProvider.activeModelId,
    );
    final migratedModels = models
        .where((model) => !_retiredDeepSeekAliases.contains(model.id))
        .toList();

    if (!hasCanonicalFlash) {
      final selectedAlias = models.where(
        (model) =>
            model.id == activeModelId &&
            _retiredDeepSeekAliases.contains(model.id),
      );
      final source = selectedAlias.isNotEmpty
          ? selectedAlias.first
          : models[firstAliasIndex];
      final flash = defaultDeepSeekProvider.activeModel.copyWith(
        temperature: source.temperature,
      );
      migratedModels.insert(firstAliasIndex, flash);
    }

    final migratedActiveId = _retiredDeepSeekAliases.contains(activeModelId)
        ? defaultDeepSeekProvider.activeModelId
        : activeModelId;
    final hasActiveModel = migratedModels.any(
      (model) => model.id == migratedActiveId,
    );
    return copyWith(
      models: migratedModels,
      activeModelId: hasActiveModel
          ? migratedActiveId
          : migratedModels.first.id,
    );
  }

  static const _legacyAnthropicModelIds = {
    'claude-3-7-sonnet-20250219',
    'claude-3-5-sonnet-20241022',
    'claude-3-5-haiku-20241022',
  };

  static const _currentAnthropicModels = [
    LlmModelConfig(
      id: 'claude-sonnet-5',
      name: 'Claude Sonnet 5',
      input: ['text', 'image'],
      contextWindow: 1000000,
      maxTokens: 128000,
      temperature: 1.0,
    ),
    LlmModelConfig(
      id: 'claude-haiku-4-5-20251001',
      name: 'Claude Haiku 4.5',
      input: ['text', 'image'],
      contextWindow: 200000,
      maxTokens: 64000,
      temperature: 1.0,
    ),
  ];

  /// 只迁移能精确识别的旧出厂预设；中转站与用户模型保持原样。
  LlmProviderConfig _migrateCanonicalChatBuiltins() {
    var migrated = this;
    if (migrated.id == 'anthropic' &&
        migrated.baseUrl == 'https://api.anthropic.com/v1' &&
        migrated.protocol == LlmProtocol.anthropicMessages &&
        _legacyAnthropicModelIds.every(
          (id) => migrated.models.any((model) => model.id == id),
        )) {
      LlmModelConfig? modelWithId(String id) {
        for (final model in migrated.models) {
          if (model.id == id) return model;
        }
        return null;
      }

      final activeLegacy = modelWithId(migrated.activeModelId);
      final sonnetSource =
          activeLegacy != null && activeLegacy.id.contains('sonnet')
          ? activeLegacy
          : modelWithId('claude-3-7-sonnet-20250219')!;
      final haikuSource = modelWithId('claude-3-5-haiku-20241022')!;
      final existingSonnet = modelWithId(_currentAnthropicModels[0].id);
      final existingHaiku = modelWithId(_currentAnthropicModels[1].id);
      final sonnet =
          existingSonnet ??
          _currentAnthropicModels[0].copyWith(
            temperature: sonnetSource.temperature,
            cacheConfig: sonnetSource.cacheConfig,
          );
      final haiku =
          existingHaiku ??
          _currentAnthropicModels[1].copyWith(
            temperature: haikuSource.temperature,
            cacheConfig: haikuSource.cacheConfig,
          );
      final firstLegacy = migrated.models.indexWhere(
        (model) => _legacyAnthropicModelIds.contains(model.id),
      );
      final replacementIds = {sonnet.id, haiku.id};
      final nextModels = migrated.models
          .where(
            (model) =>
                !_legacyAnthropicModelIds.contains(model.id) &&
                !replacementIds.contains(model.id),
          )
          .toList();
      final insertAt = firstLegacy > nextModels.length
          ? nextModels.length
          : firstLegacy;
      nextModels.insertAll(insertAt, [sonnet, haiku]);
      final nextActive = switch (migrated.activeModelId) {
        'claude-3-5-haiku-20241022' => haiku.id,
        final id when _legacyAnthropicModelIds.contains(id) => sonnet.id,
        final id => id,
      };
      migrated = migrated.copyWith(
        protocol: LlmProtocol.openAiChat,
        models: nextModels,
        activeModelId: nextModels.any((model) => model.id == nextActive)
            ? nextActive
            : sonnet.id,
      );
    }

    if (migrated.id == 'google' &&
        migrated.baseUrl ==
            'https://generativelanguage.googleapis.com/v1beta/openai' &&
        migrated.protocol == LlmProtocol.openAiChat) {
      LlmModelConfig? flash;
      LlmModelConfig? pro;
      for (final model in migrated.models) {
        if (model.id == 'gemini-2.5-flash') flash = model;
        if (model.id == 'gemini-2.5-pro') pro = model;
      }
      if (flash?.contextWindow == 1000000 && pro?.contextWindow == 2000000) {
        migrated = migrated.copyWith(
          models: migrated.models.map((model) {
            return switch (model.id) {
              'gemini-2.5-flash' => model.copyWith(
                contextWindow: 1048576,
                supportsThinkingOff: true,
              ),
              'gemini-2.5-pro' => model.copyWith(
                contextWindow: 1048576,
                supportsThinkingOff: false,
              ),
              _ => model,
            };
          }).toList(),
        );
      }
    }

    if (migrated.models.any(_needsGeminiThinkingMigration)) {
      migrated = migrated.copyWith(
        models: migrated.models.map(_migrateGeminiThinkingModel).toList(),
      );
    }
    return migrated;
  }

  static bool _needsGeminiThinkingMigration(LlmModelConfig model) {
    final lower = model.id.toLowerCase().replaceFirst(RegExp(r'^models/'), '');
    if (!lower.startsWith('gemini-4') && !lower.startsWith('gemini-3')) {
      return false;
    }
    if (lower.contains('image') ||
        lower.contains('tts') ||
        lower.contains('embedding')) {
      return false;
    }
    return !model.reasoning ||
        model.supportsThinkingOff ||
        model.supportedThinkingLevels.isEmpty;
  }

  static LlmModelConfig _migrateGeminiThinkingModel(LlmModelConfig model) {
    if (!_needsGeminiThinkingMigration(model)) return model;
    return model.copyWith(
      reasoning: true,
      supportsThinkingOff: false,
      supportedThinkingLevels: model.supportedThinkingLevels.isNotEmpty
          ? model.supportedThinkingLevels
                .where(
                  (e) =>
                      e == ThinkingEffort.low ||
                      e == ThinkingEffort.medium ||
                      e == ThinkingEffort.high,
                )
                .toList()
          : const [
              ThinkingEffort.low,
              ThinkingEffort.medium,
              ThinkingEffort.high,
            ],
      preferredThinkingEffort:
          model.preferredThinkingEffort ?? ThinkingEffort.medium,
    );
  }

  // 官方文档核验于 2026-09-17：
  // https://api-docs.deepseek.com/quick_start/pricing
  // https://api-docs.deepseek.com/guides/thinking_mode/
  // https://api-docs.deepseek.com/guides/vision/
  static const defaultDeepSeekProvider = LlmProviderConfig(
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com',
    protocol: LlmProtocol.openAiChat,
    activeModelId: 'deepseek-flash',
    models: [
      LlmModelConfig(
        id: 'deepseek-flash',
        name: 'DeepSeek V4.1 Flash',
        reasoning: true,
        input: ['text', 'image'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.high,
          ThinkingEffort.max,
        ],
        preferredThinkingEffort: ThinkingEffort.high,
        contextWindow: 1000000,
        maxTokens: 393216,
        temperature: 1.0,
      ),
      LlmModelConfig(
        id: 'deepseek-v4-pro',
        name: 'DeepSeek V4 Pro',
        reasoning: true,
        input: ['text'],
        supportedThinkingLevels: [
          ThinkingEffort.low,
          ThinkingEffort.high,
          ThinkingEffort.max,
        ],
        preferredThinkingEffort: ThinkingEffort.high,
        contextWindow: 1000000,
        maxTokens: 393216,
        temperature: 1.0,
      ),
    ],
  );

  /// 内置出厂预设供应商与模型目录。
  static List<LlmProviderConfig> get defaultProviders => [
    // 1. DeepSeek 官方
    defaultDeepSeekProvider,

    // 2. OpenAI 官方
    const LlmProviderConfig(
      id: 'openai',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'gpt-4o',
      models: [
        LlmModelConfig(
          id: 'gpt-4o',
          name: 'GPT-4o',
          reasoning: false,
          input: ['text', 'image'],
          contextWindow: 128000,
          maxTokens: 16384,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'gpt-4o-mini',
          name: 'GPT-4o Mini',
          reasoning: false,
          input: ['text', 'image'],
          contextWindow: 128000,
          maxTokens: 16384,
          temperature: 1.0,
        ),
      ],
    ),

    // 3. Anthropic 官方
    const LlmProviderConfig(
      id: 'anthropic',
      name: 'Anthropic',
      baseUrl: 'https://api.anthropic.com/v1',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'claude-sonnet-5',
      models: _currentAnthropicModels,
    ),

    // 4. Google (Gemini)
    const LlmProviderConfig(
      id: 'google',
      name: 'Google Gemini',
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'gemini-2.5-flash',
      models: [
        LlmModelConfig(
          id: 'gemini-2.5-flash',
          name: 'Gemini 2.5 Flash',
          reasoning: true,
          input: ['text', 'image'],
          supportedThinkingLevels: [
            ThinkingEffort.low,
            ThinkingEffort.medium,
            ThinkingEffort.high,
          ],
          contextWindow: 1048576,
          maxTokens: 65536,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'gemini-2.5-pro',
          name: 'Gemini 2.5 Pro',
          reasoning: true,
          input: ['text', 'image'],
          supportedThinkingLevels: [
            ThinkingEffort.low,
            ThinkingEffort.medium,
            ThinkingEffort.high,
          ],
          supportsThinkingOff: false,
          contextWindow: 1048576,
          maxTokens: 65536,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'gemini-4-argon',
          name: 'Gemini 4 Argon',
          reasoning: true,
          input: ['text', 'image'],
          supportedThinkingLevels: [
            ThinkingEffort.low,
            ThinkingEffort.medium,
            ThinkingEffort.high,
          ],
          preferredThinkingEffort: ThinkingEffort.medium,
          supportsThinkingOff: false,
          contextWindow: 1048576,
          maxTokens: 65536,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'gemini-3.8-flash',
          name: 'Gemini 3.8 Flash',
          reasoning: true,
          input: ['text', 'image'],
          supportedThinkingLevels: [
            ThinkingEffort.low,
            ThinkingEffort.medium,
            ThinkingEffort.high,
          ],
          preferredThinkingEffort: ThinkingEffort.medium,
          supportsThinkingOff: false,
          contextWindow: 1048576,
          maxTokens: 65536,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'gemini-nano-banana-3',
          name: 'Nano Banana 3',
          reasoning: true,
          input: ['text', 'image'],
          supportedThinkingLevels: [
            ThinkingEffort.low,
            ThinkingEffort.medium,
            ThinkingEffort.high,
          ],
          preferredThinkingEffort: ThinkingEffort.medium,
          contextWindow: 1048576,
          maxTokens: 65536,
          temperature: 1.0,
          imageOutput: true,
        ),
      ],
    ),

    // 5. SiliconFlow (硅基流动)
    const LlmProviderConfig(
      id: 'siliconflow',
      name: 'SiliconFlow',
      baseUrl: 'https://api.siliconflow.cn/v1',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'deepseek-ai/DeepSeek-V3',
      models: [
        LlmModelConfig(
          id: 'deepseek-ai/DeepSeek-V3',
          name: 'DeepSeek V3 (SiliconFlow)',
          reasoning: false,
          input: ['text'],
          contextWindow: 64000,
          maxTokens: 8192,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'deepseek-ai/DeepSeek-R1',
          name: 'DeepSeek R1 (SiliconFlow)',
          reasoning: true,
          input: ['text'],
          supportedThinkingLevels: [ThinkingEffort.high],
          contextWindow: 64000,
          maxTokens: 8192,
          temperature: 0.6,
        ),
      ],
    ),

    // 6. Ollama 本地模型
    const LlmProviderConfig(
      id: 'ollama',
      name: 'Ollama (Local)',
      baseUrl: 'http://localhost:11434/v1',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'llama3.3',
      models: [
        LlmModelConfig(
          id: 'llama3.3',
          name: 'Llama 3.3 70B',
          reasoning: false,
          input: ['text'],
          contextWindow: 128000,
          maxTokens: 8192,
          temperature: 1.0,
        ),
        LlmModelConfig(
          id: 'deepseek-r1:14b',
          name: 'DeepSeek R1 14B',
          reasoning: true,
          input: ['text'],
          supportedThinkingLevels: [ThinkingEffort.high],
          contextWindow: 64000,
          maxTokens: 8192,
          temperature: 0.6,
        ),
        LlmModelConfig(
          id: 'qwen2.5:7b',
          name: 'Qwen 2.5 7B',
          reasoning: false,
          input: ['text'],
          contextWindow: 32000,
          maxTokens: 8192,
          temperature: 1.0,
        ),
      ],
    ),

    // 7. VolcEngine Seedream (AgentPlan 图像生成与编辑)
    const LlmProviderConfig(
      id: 'volcengine_seedream',
      name: 'VolcEngine Seedream',
      baseUrl: 'https://ark.cn-beijing.volces.com/api/plan/v3',
      protocol: LlmProtocol.openAiImages,
      apiKey: '',
      activeModelId: 'doubao-seedream-5-0-flash',
      models: [
        LlmModelConfig(
          id: 'doubao-seedream-5-0-flash',
          name: 'Seedream 5.0 Flash',
          reasoning: false,
          input: ['text', 'image'],
          contextWindow: 32000,
          maxTokens: 4096,
          temperature: 1.0,
          imageOutput: true,
        ),
        LlmModelConfig(
          id: 'doubao-seedream-5.0-pro',
          name: 'Seedream 5.0 Pro',
          reasoning: false,
          input: ['text', 'image'],
          contextWindow: 32000,
          maxTokens: 4096,
          temperature: 1.0,
          imageOutput: true,
        ),
      ],
    ),
  ];
}
