part of 'settings_dialog.dart';

extension _SettingsDialogDirtyChecks on _SettingsDialogState {
  void _ensureBaseCache(AppConfig base) {
    if (identical(_cachedBaseConfig, base)) return;
    _cachedBaseConfig = base;
    _cachedBaseProviders = base.llmProviders.isNotEmpty
        ? base.llmProviders
        : LlmProviderConfig.defaultProviders;
    _cachedBaseActiveProviderId =
        _cachedBaseProviders.any((p) => p.id == base.activeLlmProviderId)
        ? base.activeLlmProviderId
        : _cachedBaseProviders.first.id;
    _cachedBasePresets = base.presets.isNotEmpty
        ? base.presets
        : BuiltinPresets.all;
    _cachedBaseActivePresetId =
        _cachedBasePresets.any((p) => p.id == base.activePresetId)
        ? base.activePresetId
        : _cachedBasePresets.first.id;
  }

  bool _isGeneralDirty(AppConfig base) {
    return _generalDraft.naiKeyController.text.trim() !=
            base.novelAiKey.trim() ||
        _generalDraft.anySearchKeyController.text.trim() !=
            base.anySearchApiKey.trim() ||
        _generalDraft.saveDirController.text.trim() !=
            base.saveDirectory.trim() ||
        _generalDraft.saveTemplateController.text.trim() !=
            base.imageSaveTemplate.trim() ||
        _generalDraft.opusFreeMode != base.opusFreeMode ||
        _generalDraft.themeMode != base.themeMode ||
        _generalDraft.accentMode != base.accentMode ||
        _generalDraft.accentVariant != base.accentVariant ||
        (_generalDraft.accentSeedColor ?? base.accentSeedColor) !=
            base.accentSeedColor ||
        _generalDraft.backgroundMode != base.backgroundMode ||
        _generalDraft.customLightBackgroundColor !=
            base.customLightBackgroundColor ||
        _generalDraft.customDarkBackgroundColor !=
            base.customDarkBackgroundColor ||
        _generalDraft.localePreference != base.localePreference ||
        _generalDraft.uiZoom != base.uiZoom ||
        _generalDraft.mobileDockConfig != base.mobileDockConfig ||
        _generalDraft.maxFrameRate != base.maxFrameRate ||
        _generalDraft.enableStreamPreview != base.enableStreamPreview ||
        _generalDraft.enableTagAutocomplete != base.enableTagAutocomplete ||
        _generalDraft.showTagTranslations != base.showTagTranslations ||
        _generalDraft.showTagCategoryColors != base.showTagCategoryColors ||
        _generalDraft.enableTagDictionaryAutoUpdate !=
            base.enableTagDictionaryAutoUpdate ||
        _generalDraft.enableImagePersistence != base.enableImagePersistence ||
        _generalDraft.maxPersistentImages != base.maxPersistentImages ||
        _generalDraft.autoSaveImages != base.autoSaveImages ||
        _generalDraft.androidGalleryExport != base.androidGalleryExport ||
        _generalDraft.androidExportTreeUri != base.androidExportTreeUri ||
        _generalDraft.rtxUpscaleScale != base.rtxUpscaleScale ||
        _generalDraft.comfyUiEnabled != base.comfyUiEnabled ||
        _generalDraft.comfyBaseUrlController.text.trim() !=
            base.comfyUiBaseUrl.trim() ||
        _generalDraft.comfyPromptNodeController.text.trim() !=
            base.comfyUiPromptNodeId.trim() ||
        _generalDraft.comfyResolutionNodeController.text.trim() !=
            base.comfyUiResolutionNodeId.trim() ||
        _generalDraft.comfyParamsNodeController.text.trim() !=
            base.comfyUiParamsNodeId.trim() ||
        _generalDraft.semanticSearch.toConfig() != base.semanticSearch;
  }

  bool _isDefaultsDirty(AppConfig base) {
    return _defaultsDraft.model != base.defaultModel ||
        _defaultsDraft.sampler != base.defaultSampler ||
        _defaultsDraft.noiseSchedule != base.defaultNoiseSchedule ||
        _defaultsDraft.steps != base.defaultSteps ||
        _defaultsDraft.scale != base.defaultScale ||
        _defaultsDraft.agentMaxTurns.clamp(1, 100) !=
            base.agentMaxTurns.clamp(1, 100) ||
        _defaultsDraft.compactionEnabled != base.agentCompactionEnabled ||
        _defaultsDraft.backgroundCompaction != base.agentBackgroundCompaction ||
        _defaultsDraft.persistentImages != base.agentPersistentImages ||
        _defaultsDraft.retainedHistoryImages.clamp(0, 10) !=
            base.agentRetainedHistoryImages.clamp(0, 10) ||
        _defaultsDraft.compactionProviderId != base.compactionProviderId ||
        _defaultsDraft.compactionModelId != base.compactionModelId ||
        _defaultsDraft.inboxOrganizerProviderId !=
            base.inboxOrganizerProviderId ||
        _defaultsDraft.inboxOrganizerModelId != base.inboxOrganizerModelId ||
        _defaultsDraft.inboxOrganizerThinkingEffort !=
            base.inboxOrganizerThinkingEffort ||
        _defaultsDraft.inboxAutoRerunPreview != base.inboxAutoRerunPreview ||
        !listEquals(
          _defaultsDraft.inboxOrganizerExcludedCategories,
          base.inboxOrganizerExcludedCategories,
        ) ||
        _defaultsDraft.inboxOrganizerPresetId != base.inboxOrganizerPresetId ||
        _defaultsDraft.inboxOrganizerCustomInstructions !=
            base.inboxOrganizerCustomInstructions;
  }

  bool _isModelsDirty(AppConfig base) {
    _ensureBaseCache(base);
    if (_modelsDraft.selectedProviderId != _cachedBaseActiveProviderId ||
        _modelsDraft.imageEditProviderId != base.imageEditProviderId ||
        _modelsDraft.imageEditModelId != base.imageEditModelId) {
      return true;
    }
    return !_providersEqual(
      _modelsDraft.snapshotProviders(),
      _cachedBaseProviders,
    );
  }

  bool _isPresetsDirty(AppConfig base) {
    _ensureBaseCache(base);
    if (_presetsDraft.activePresetId != _cachedBaseActivePresetId) {
      return true;
    }
    return !_presetsEqual(_presetsDraft.snapshotPresets(), _cachedBasePresets);
  }

  bool _modelsEqual(List<LlmModelConfig> a, List<LlmModelConfig> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final ma = a[i];
      final mb = b[i];
      if (identical(ma, mb)) continue;
      if (ma.id != mb.id ||
          ma.name != mb.name ||
          ma.reasoning != mb.reasoning ||
          ma.preferredThinkingEffort != mb.preferredThinkingEffort ||
          ma.supportsThinkingOff != mb.supportsThinkingOff ||
          ma.contextWindow != mb.contextWindow ||
          ma.maxTokens != mb.maxTokens ||
          ma.temperature != mb.temperature ||
          ma.imageOutput != mb.imageOutput ||
          ma.cacheConfig != mb.cacheConfig ||
          ma.pricing != mb.pricing ||
          !listEquals(ma.input, mb.input) ||
          !listEquals(ma.supportedThinkingLevels, mb.supportedThinkingLevels)) {
        return false;
      }
    }
    return true;
  }

  bool _providersEqual(List<LlmProviderConfig> a, List<LlmProviderConfig> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (identical(pa, pb)) continue;
      if (pa.id != pb.id ||
          pa.name != pb.name ||
          pa.baseUrl != pb.baseUrl ||
          pa.protocol != pb.protocol ||
          pa.apiKey != pb.apiKey ||
          pa.activeModelId != pb.activeModelId ||
          pa.thinkingParamFormat != pb.thinkingParamFormat ||
          pa.promptToolUse != pb.promptToolUse ||
          pa.streaming != pb.streaming ||
          pa.defaultCacheConfig != pb.defaultCacheConfig ||
          !_modelsEqual(pa.models, pb.models)) {
        return false;
      }
    }
    return true;
  }

  bool _presetsEqual(List<AgentPreset> a, List<AgentPreset> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (identical(pa, pb)) continue;
      if (pa.id != pb.id ||
          pa.name != pb.name ||
          pa.description != pb.description ||
          pa.systemPrompt != pb.systemPrompt ||
          pa.allowMcpTools != pb.allowMcpTools ||
          pa.isBuiltin != pb.isBuiltin ||
          !listEquals(pa.enabledSkillIds, pb.enabledSkillIds) ||
          !listEquals(pa.pinnedSkillIds, pb.pinnedSkillIds) ||
          !listEquals(pa.enabledToolNames, pb.enabledToolNames) ||
          !listEquals(pa.allowedModifiableParams, pb.allowedModifiableParams)) {
        return false;
      }
    }
    return true;
  }
}
