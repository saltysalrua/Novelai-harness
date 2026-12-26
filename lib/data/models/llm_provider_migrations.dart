part of 'llm_models.dart';

const Set<String> _retiredDeepSeekAliases = {
  'deepseek-chat',
  'deepseek-reasoner',
  'deepseek-v4-flash',
  'deepseek-v4-flash-vision-exp',
};

const Set<String> _legacyAnthropicModelIds = {
  'claude-3-7-sonnet-20250219',
  'claude-3-5-sonnet-20241022',
  'claude-3-5-haiku-20241022',
};

bool _isOfficialDeepSeekBaseUrl(String baseUrl) =>
    Uri.tryParse(baseUrl)?.host == 'api.deepseek.com';

/// 兼容旧版单模型字段：官方退役别名升级到当前目录，
/// 中转站与用户自定义模型仍按原值构造。
List<LlmModelConfig> _buildLegacyFallbackModels({
  required String baseUrl,
  required String? legacyModel,
  required double legacyTemperature,
}) {
  final isOfficialDeepSeek = _isOfficialDeepSeekBaseUrl(baseUrl);
  if (isOfficialDeepSeek &&
      (legacyModel == null || _retiredDeepSeekAliases.contains(legacyModel))) {
    return kDefaultDeepSeekProvider.models
        .map(
          (model) => model.id == kDefaultDeepSeekProvider.activeModelId
              ? model.copyWith(temperature: legacyTemperature)
              : model,
        )
        .toList();
  }
  final modelId = legacyModel ?? 'deepseek-chat';
  LlmModelConfig? defaultModel;
  if (isOfficialDeepSeek) {
    for (final candidate in kDefaultDeepSeekProvider.models) {
      if (candidate.id == modelId) {
        defaultModel = candidate;
        break;
      }
    }
  }
  return [
    (defaultModel ?? LlmModelConfig(id: modelId, name: modelId)).copyWith(
      temperature: legacyTemperature,
    ),
  ];
}

/// 将指向供应商模型的已存引用收敛到迁移后的正式 ID。
String _canonicalizeLlmProviderModelId(
  LlmProviderConfig provider,
  String modelId,
) {
  if (_isOfficialDeepSeekBaseUrl(provider.baseUrl) &&
      _retiredDeepSeekAliases.contains(modelId) &&
      provider.models.any(
        (model) => model.id == kDefaultDeepSeekProvider.activeModelId,
      )) {
    return kDefaultDeepSeekProvider.activeModelId;
  }
  if (provider.id == 'anthropic' &&
      provider.baseUrl == 'https://api.anthropic.com/v1' &&
      _legacyAnthropicModelIds.contains(modelId)) {
    final target = modelId == 'claude-3-5-haiku-20241022'
        ? 'claude-haiku-4-5-20251001'
        : 'claude-sonnet-5';
    if (provider.models.any((model) => model.id == target)) return target;
  }
  return modelId;
}

/// 顺序执行供应商历史版本就地迁移（DeepSeek 退役别名、Anthropic/Gemini 旧出厂预设与思考默认档位）。
LlmProviderConfig _migrateLegacyLlmProvider(LlmProviderConfig provider) =>
    _migrateCanonicalChatBuiltins(_migrateOfficialDeepSeekAliases(provider));

/// 仅对官方主机的退役别名做就地迁移。
///
/// 已有的正式模型、自定义模型与有效选中项保持不变；仅在没有
/// deepseek-flash 时，用当前官方元数据替换别名并继承用户温度。
LlmProviderConfig _migrateOfficialDeepSeekAliases(LlmProviderConfig provider) {
  if (!_isOfficialDeepSeekBaseUrl(provider.baseUrl)) return provider;

  final firstAliasIndex = provider.models.indexWhere(
    (model) => _retiredDeepSeekAliases.contains(model.id),
  );
  if (firstAliasIndex < 0) {
    final hasActiveModel = provider.models.any(
      (model) => model.id == provider.activeModelId,
    );
    return hasActiveModel || provider.models.isEmpty
        ? provider
        : provider.copyWith(activeModelId: provider.models.first.id);
  }

  final hasCanonicalFlash = provider.models.any(
    (model) => model.id == kDefaultDeepSeekProvider.activeModelId,
  );
  final migratedModels = provider.models
      .where((model) => !_retiredDeepSeekAliases.contains(model.id))
      .toList();

  if (!hasCanonicalFlash) {
    final selectedAlias = provider.models.where(
      (model) =>
          model.id == provider.activeModelId &&
          _retiredDeepSeekAliases.contains(model.id),
    );
    final source = selectedAlias.isNotEmpty
        ? selectedAlias.first
        : provider.models[firstAliasIndex];
    final flash = kDefaultDeepSeekProvider.activeModel.copyWith(
      temperature: source.temperature,
    );
    migratedModels.insert(firstAliasIndex, flash);
  }

  final migratedActiveId =
      _retiredDeepSeekAliases.contains(provider.activeModelId)
      ? kDefaultDeepSeekProvider.activeModelId
      : provider.activeModelId;
  final hasActiveModel = migratedModels.any(
    (model) => model.id == migratedActiveId,
  );
  return provider.copyWith(
    models: migratedModels,
    activeModelId: hasActiveModel ? migratedActiveId : migratedModels.first.id,
  );
}

/// 只迁移能精确识别的旧出厂预设；中转站与用户模型保持原样。
LlmProviderConfig _migrateCanonicalChatBuiltins(LlmProviderConfig provider) {
  var migrated = provider;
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
    final existingSonnet = modelWithId(kCurrentAnthropicModels[0].id);
    final existingHaiku = modelWithId(kCurrentAnthropicModels[1].id);
    final sonnet =
        existingSonnet ??
        kCurrentAnthropicModels[0].copyWith(
          temperature: sonnetSource.temperature,
          cacheConfig: sonnetSource.cacheConfig,
        );
    final haiku =
        existingHaiku ??
        kCurrentAnthropicModels[1].copyWith(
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

bool _needsGeminiThinkingMigration(LlmModelConfig model) {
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

LlmModelConfig _migrateGeminiThinkingModel(LlmModelConfig model) {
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
