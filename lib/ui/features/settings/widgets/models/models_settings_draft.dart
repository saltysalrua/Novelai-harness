part of '../models_settings_tab.dart';

/// Models 页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class ModelsSettingsDraft {
  ModelsSettingsDraft(AppConfig config, {this.onChanged}) {
    providers =
        (config.llmProviders.isNotEmpty
                ? config.llmProviders
                : LlmProviderConfig.defaultProviders)
            .map((p) => p.copyWith())
            .toList();
    selectedProviderId = config.activeLlmProviderId;
    if (!providers.any((p) => p.id == selectedProviderId)) {
      selectedProviderId = providers.first.id;
    }
    final active = currentProvider;
    nameController = TextEditingController(text: active.name);
    baseUrlController = TextEditingController(text: active.baseUrl);
    apiKeyController = TextEditingController(text: active.apiKey);
    protocol = active.protocol;
    thinkingParamFormat = active.thinkingParamFormat;
    promptToolUse = active.promptToolUse;
    streaming = active.streaming;
    defaultCacheConfig = active.defaultCacheConfig;
    imageEditProviderId = config.imageEditProviderId;
    imageEditModelId = config.imageEditModelId;
    _validateImageEditSelection();
    nameController.addListener(_handleFormFieldChanged);
    baseUrlController.addListener(_handleFormFieldChanged);
    apiKeyController.addListener(_handleFormFieldChanged);
  }

  final VoidCallback? onChanged;
  bool _loadingForm = false;

  void notifyChanged() => onChanged?.call();

  void _handleFormFieldChanged() {
    if (_loadingForm) return;
    notifyChanged();
  }

  late final List<LlmProviderConfig> providers;
  late String selectedProviderId;
  late final TextEditingController nameController;
  late final TextEditingController baseUrlController;
  late final TextEditingController apiKeyController;
  late LlmProtocol protocol;

  /// 思考参数请求格式 (不同供应商用不同字段开关思维链)
  late ThinkingParamFormat thinkingParamFormat;
  late bool promptToolUse;
  late bool streaming;
  late LlmCacheConfig defaultCacheConfig;

  /// AI 整图编辑：绘图模型供应商与模型 ID (独立于对话 LLM)
  late String imageEditProviderId;
  late String imageEditModelId;

  // 在线拉取状态
  bool isFetchingModels = false;
  String? fetchStatusMessage;
  bool isFetchSuccess = false;

  LlmProviderConfig get currentProvider => providers.firstWhere(
    (p) => p.id == selectedProviderId,
    orElse: () => providers.first,
  );

  /// 生成包含当前表单未提交编辑的只读供应商快照（用于脏检查，不修改草稿）。
  List<LlmProviderConfig> snapshotProviders([String? fallbackName]) {
    return providers
        .map((p) {
          if (p.id != selectedProviderId) return p;
          return p.copyWith(
            name: nameController.text.trim().isEmpty
                ? (fallbackName ?? '自定义供应商')
                : nameController.text.trim(),
            baseUrl: baseUrlController.text.trim(),
            protocol: protocol,
            apiKey: apiKeyController.text.trim(),
            thinkingParamFormat: thinkingParamFormat,
            promptToolUse: promptToolUse,
            streaming: streaming,
            defaultCacheConfig: defaultCacheConfig,
          );
        })
        .toList(growable: false);
  }

  /// 当前供应商下与默认缓存策略不一致（独立配置/历史残留）的模型数量。
  int get divergentCacheModelCount {
    final provider = currentProvider;
    var count = 0;
    for (final m in provider.models) {
      if (m.cacheConfig != defaultCacheConfig) count++;
    }
    return count;
  }

  /// 更新供应商默认缓存策略，并自动同步给所有未单独定制（等于旧默认策略）的模型；
  /// 已经单独定制了不同缓存策略的模型保持原样，避免误覆盖。
  ({int updatedCount, int totalCount, int divergentCount})
  updateDefaultCacheConfig(LlmCacheConfig next, [String? fallbackName]) {
    final previous = defaultCacheConfig;
    defaultCacheConfig = next;
    syncFromForm(fallbackName);
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) {
      notifyChanged();
      return (updatedCount: 0, totalCount: 0, divergentCount: 0);
    }
    final provider = providers[idx];
    var updatedCount = 0;
    var divergentCount = 0;
    final updatedModels = provider.models
        .map((m) {
          if (m.cacheConfig == previous) {
            updatedCount++;
            return m.copyWith(cacheConfig: next);
          }
          if (m.cacheConfig != next) {
            divergentCount++;
          }
          return m;
        })
        .toList();
    providers[idx] = provider.copyWith(
      models: updatedModels,
      defaultCacheConfig: next,
    );
    notifyChanged();
    return (
      updatedCount: updatedCount,
      totalCount: updatedModels.length,
      divergentCount: divergentCount,
    );
  }

  /// 将表单内容写回当前供应商条目 (切换 / 保存 / 拉取前调用)
  void syncFromForm([String? fallbackName]) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx >= 0) {
      providers[idx] = providers[idx].copyWith(
        name: nameController.text.trim().isEmpty
            ? (fallbackName ?? '自定义供应商')
            : nameController.text.trim(),
        baseUrl: baseUrlController.text.trim(),
        protocol: protocol,
        apiKey: apiKeyController.text.trim(),
        thinkingParamFormat: thinkingParamFormat,
        promptToolUse: promptToolUse,
        streaming: streaming,
        defaultCacheConfig: defaultCacheConfig,
      );
    }
  }

  /// 将当前供应商的默认缓存/亲和策略一键同步到该供应商下的全部模型。
  int applyDefaultCacheToAllModels([String? fallbackName]) {
    syncFromForm(fallbackName);
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) return 0;
    final provider = providers[idx];
    final updatedModels = provider.models
        .map((m) => m.copyWith(cacheConfig: defaultCacheConfig))
        .toList();
    providers[idx] = provider.copyWith(
      models: updatedModels,
      defaultCacheConfig: defaultCacheConfig,
    );
    notifyChanged();
    return updatedModels.length;
  }

  /// 载入指定供应商到表单
  void loadProviderToForm(LlmProviderConfig provider) {
    _loadingForm = true;
    try {
      selectedProviderId = provider.id;
      nameController.text = provider.name;
      baseUrlController.text = provider.baseUrl;
      protocol = provider.protocol;
      apiKeyController.text = provider.apiKey;
      thinkingParamFormat = provider.thinkingParamFormat;
      promptToolUse = provider.promptToolUse;
      streaming = provider.streaming;
      defaultCacheConfig = provider.defaultCacheConfig;
      fetchStatusMessage = null;
    } finally {
      _loadingForm = false;
    }
  }

  /// 切换当前编辑的供应商，切换前自动同步表单
  void switchProvider(String newProviderId, [String? fallbackName]) {
    if (newProviderId == selectedProviderId) return;
    syncFromForm(fallbackName);
    loadProviderToForm(providers.firstWhere((p) => p.id == newProviderId));
    notifyChanged();
  }

  /// 新建供应商并载入表单
  void addNewProvider({String? defaultName, String? fallbackName}) {
    syncFromForm(fallbackName);
    final newProvider = LlmProviderConfig(
      id: 'provider_${DateTime.now().millisecondsSinceEpoch}',
      name: defaultName ?? '新供应商 ${providers.length + 1}',
      baseUrl: 'https://api.openai.com/v1',
      protocol: LlmProtocol.openAiChat,
      apiKey: '',
      activeModelId: 'gpt-4o',
      models: const [
        LlmModelConfig(
          id: 'gpt-4o',
          name: 'GPT-4o',
          reasoning: false,
          temperature: 1.0,
        ),
      ],
    );
    providers.add(newProvider);
    loadProviderToForm(newProvider);
    notifyChanged();
  }

  /// 删除当前编辑的供应商 (至少保留一个)
  bool deleteCurrentProvider() {
    if (providers.length <= 1) return false;
    providers.removeWhere((p) => p.id == selectedProviderId);
    loadProviderToForm(providers.first);
    _validateImageEditSelection();
    notifyChanged();
    return true;
  }

  /// 点击模型卡片，切换为当前生效模型
  void setActiveModel(String modelId) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0 || providers[idx].activeModelId == modelId) return;
    providers[idx] = providers[idx].copyWith(activeModelId: modelId);
    notifyChanged();
  }

  /// 添加或替换同 ID 模型，并置为当前生效模型
  void upsertModel(LlmModelConfig newModel) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) return;
    final provider = providers[idx];
    final models = [
      ...provider.models.where((m) => m.id != newModel.id),
      newModel,
    ];
    providers[idx] = provider.copyWith(
      models: models,
      activeModelId: newModel.id,
    );
    notifyChanged();
  }

  /// 用编辑结果替换旧模型 (保留生效模型指向)
  void replaceModel(LlmModelConfig oldModel, LlmModelConfig updated) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) return;
    final provider = providers[idx];
    final models = provider.models
        .where((m) => m.id != updated.id || m.id == oldModel.id)
        .map((m) => m.id == oldModel.id ? updated : m)
        .toList();
    var activeId = provider.activeModelId;
    if (activeId == oldModel.id) activeId = updated.id;
    providers[idx] = provider.copyWith(models: models, activeModelId: activeId);
    notifyChanged();
  }

  /// 删除指定模型 (至少保留一个)
  void removeModel(String modelId) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) return;
    final provider = providers[idx];
    if (provider.models.length <= 1) return;
    final filtered = provider.models.where((m) => m.id != modelId).toList();
    if (filtered.length == provider.models.length) return;
    providers[idx] = provider.copyWith(
      models: filtered,
      activeModelId: provider.activeModelId == modelId
          ? filtered.first.id
          : provider.activeModelId,
    );
    notifyChanged();
  }

  /// 应用在线拉取结果 (尽量保留之前生效的模型指向)
  void applyFetchResult(RemoteModelFetchResult result) {
    final idx = providers.indexWhere((p) => p.id == selectedProviderId);
    if (idx < 0) return;
    final previousId = providers[idx].activeModelId;
    final targetActiveId = result.models.any((m) => m.id == previousId)
        ? previousId
        : (result.models.isNotEmpty ? result.models.first.id : '');
    providers[idx] = providers[idx].copyWith(
      models: result.models,
      activeModelId: targetActiveId,
    );
    _validateImageEditSelection();
    notifyChanged();
  }

  void dispose() {
    nameController.removeListener(_handleFormFieldChanged);
    baseUrlController.removeListener(_handleFormFieldChanged);
    apiKeyController.removeListener(_handleFormFieldChanged);
    nameController.dispose();
    baseUrlController.dispose();
    apiKeyController.dispose();
  }

  /// AI 整图编辑供应商下的模型列表 (仅显示具备图像输出能力的绘图模型；
  /// `/images/generations` 协议供应商天然为绘图接口，直接开放全部模型)
  List<LlmModelConfig> get imageEditProviderModels {
    final provider = providers.where((p) => p.id == imageEditProviderId);
    if (provider.isEmpty) return const [];
    final p = provider.first;
    if (p.protocol == LlmProtocol.openAiImages) {
      return List<LlmModelConfig>.unmodifiable(p.models);
    }
    return p.models.where((m) => m.imageOutput).toList();
  }

  /// 校验绘图模型选择：供应商不存在或模型不存在时自动回落到首个可用候选
  void _validateImageEditSelection() {
    final provider = providers.where((p) => p.id == imageEditProviderId);
    if (provider.isEmpty) {
      imageEditProviderId = '';
      imageEditModelId = '';
      return;
    }
    final p = provider.first;
    final models = p.models;
    if (!models.any((m) => m.id == imageEditModelId)) {
      // 优先回落到具备图像输出能力的模型；图像生成协议供应商直接回落首个模型
      final imageModel = p.protocol == LlmProtocol.openAiImages
          ? models.firstOrNull
          : models.where((m) => m.imageOutput).firstOrNull;
      imageEditModelId = imageModel?.id ?? '';
    }
  }

  /// 切换 AI 整图编辑供应商 (模型选择自动校验回落)
  void setImageEditProvider(String providerId) {
    imageEditProviderId = providerId;
    imageEditModelId = '';
    _validateImageEditSelection();
    notifyChanged();
  }

  /// 选择 AI 整图编辑模型
  void setImageEditModel(String modelId) {
    imageEditModelId = modelId;
    notifyChanged();
  }
}

/// 模型网格排序方式
enum ModelSortMode {
  nameAsc,
  nameDesc,
  contextDesc,
  maxTokensDesc,
  thinkingFirst,
  multimodalFirst,
  imageOutputFirst,
  defaultOrder,
}

int _compareModelNameAsc(LlmModelConfig a, LlmModelConfig b) {
  final nameCmp = a.name.trim().toLowerCase().compareTo(
    b.name.trim().toLowerCase(),
  );
  if (nameCmp != 0) return nameCmp;
  return a.id.toLowerCase().compareTo(b.id.toLowerCase());
}

/// 按指定排序方式整理模型列表，不修改原列表
List<LlmModelConfig> sortLlmModels(
  List<LlmModelConfig> models,
  ModelSortMode mode,
) {
  if (mode == ModelSortMode.defaultOrder) {
    return List<LlmModelConfig>.of(models);
  }
  final sorted = List<LlmModelConfig>.of(models);
  sorted.sort((a, b) {
    final primary = switch (mode) {
      ModelSortMode.defaultOrder => 0,
      ModelSortMode.nameAsc => _compareModelNameAsc(a, b),
      ModelSortMode.nameDesc => _compareModelNameAsc(b, a),
      ModelSortMode.contextDesc => b.contextWindow.compareTo(a.contextWindow),
      ModelSortMode.maxTokensDesc => b.maxTokens.compareTo(a.maxTokens),
      ModelSortMode.thinkingFirst => (b.supportsThinking ? 1 : 0).compareTo(
        a.supportsThinking ? 1 : 0,
      ),
      ModelSortMode.multimodalFirst => (b.isMultimodal ? 1 : 0).compareTo(
        a.isMultimodal ? 1 : 0,
      ),
      ModelSortMode.imageOutputFirst => (b.imageOutput ? 1 : 0).compareTo(
        a.imageOutput ? 1 : 0,
      ),
    };
    return primary != 0 ? primary : _compareModelNameAsc(a, b);
  });
  return sorted;
}
