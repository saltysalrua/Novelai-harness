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

  bool _isDrawingDirty(AppConfig base) {
    return _drawingDraft.isNovelAiKeysDirty(base) ||
        _drawingDraft.saveDirController.text.trim() !=
            base.saveDirectory.trim() ||
        _drawingDraft.saveTemplateController.text.trim() !=
            base.imageSaveTemplate.trim() ||
        _drawingDraft.opusFreeMode != base.opusFreeMode ||
        _drawingDraft.enableStreamPreview != base.enableStreamPreview ||
        _drawingDraft.model != base.defaultModel ||
        _drawingDraft.sampler != base.defaultSampler ||
        _drawingDraft.noiseSchedule != base.defaultNoiseSchedule ||
        _drawingDraft.steps != base.defaultSteps ||
        _drawingDraft.scale != base.defaultScale ||
        _drawingDraft.enableImagePersistence != base.enableImagePersistence ||
        _drawingDraft.maxPersistentImages != base.maxPersistentImages ||
        _drawingDraft.autoSaveImages != base.autoSaveImages ||
        _drawingDraft.androidGalleryExport != base.androidGalleryExport ||
        _drawingDraft.androidExportTreeUri != base.androidExportTreeUri ||
        _drawingDraft.rtxUpscaleScale != base.rtxUpscaleScale ||
        _drawingDraft.comfyUiEnabled != base.comfyUiEnabled ||
        _drawingDraft.comfyBaseUrlController.text.trim() !=
            base.comfyUiBaseUrl.trim() ||
        _drawingDraft.comfyPromptNodeController.text.trim() !=
            base.comfyUiPromptNodeId.trim() ||
        _drawingDraft.comfyResolutionNodeController.text.trim() !=
            base.comfyUiResolutionNodeId.trim() ||
        _drawingDraft.comfyParamsNodeController.text.trim() !=
            base.comfyUiParamsNodeId.trim();
  }

  bool _isLibrarySearchDirty(AppConfig base) {
    return _librarySearchDraft.enableTagAutocomplete !=
            base.enableTagAutocomplete ||
        _librarySearchDraft.showTagTranslations != base.showTagTranslations ||
        _librarySearchDraft.showTagCategoryColors !=
            base.showTagCategoryColors ||
        _librarySearchDraft.enableTagDictionaryAutoUpdate !=
            base.enableTagDictionaryAutoUpdate ||
        _librarySearchDraft.semanticSearch.toConfig() != base.semanticSearch ||
        _librarySearchDraft.inboxOrganizerProviderId !=
            base.inboxOrganizerProviderId ||
        _librarySearchDraft.inboxOrganizerModelId !=
            base.inboxOrganizerModelId ||
        _librarySearchDraft.inboxOrganizerThinkingEffort !=
            base.inboxOrganizerThinkingEffort ||
        _librarySearchDraft.inboxAutoRerunPreview !=
            base.inboxAutoRerunPreview ||
        !listEquals(
          _librarySearchDraft.inboxOrganizerExcludedCategories,
          base.inboxOrganizerExcludedCategories,
        ) ||
        _librarySearchDraft.inboxOrganizerPresetId !=
            base.inboxOrganizerPresetId ||
        _librarySearchDraft.inboxOrganizerCustomInstructions !=
            base.inboxOrganizerCustomInstructions;
  }

  bool _isAssistantRuntimeDirty(AppConfig base) {
    return _assistantRuntimeDraft.agentMaxTurns.clamp(1, 100) !=
            base.agentMaxTurns.clamp(1, 100) ||
        _assistantRuntimeDraft.agentMaxRetries.clamp(0, 20) !=
            base.agentMaxRetries.clamp(0, 20) ||
        _assistantRuntimeDraft.compactionEnabled !=
            base.agentCompactionEnabled ||
        _assistantRuntimeDraft.backgroundCompaction !=
            base.agentBackgroundCompaction ||
        _assistantRuntimeDraft.persistentImages != base.agentPersistentImages ||
        _assistantRuntimeDraft.retainedHistoryImages.clamp(0, 10) !=
            base.agentRetainedHistoryImages.clamp(0, 10) ||
        _assistantRuntimeDraft.compactionProviderId !=
            base.compactionProviderId ||
        _assistantRuntimeDraft.compactionModelId != base.compactionModelId ||
        _assistantRuntimeDraft.anySearchKeyController.text.trim() !=
            base.anySearchApiKey.trim();
  }

  bool _isWorkspaceDirty(AppConfig base) {
    return _workspaceDraft.workspaceDirController.text.trim() !=
            base.workspaceDirectory.trim() ||
        _workspaceDraft.activeProject != base.workspaceActiveProject ||
        _workspaceDraft.approvalMode != base.workspaceApprovalMode ||
        !listEquals(
          _workspaceDraft.approvedCommands,
          base.workspaceApprovedCommands,
        ) ||
        _workspaceDraft.androidLinuxDistro != base.androidLinuxDistro;
  }

  bool _isAppearanceDirty(AppConfig base) {
    return _appearanceDraft.themeMode != base.themeMode ||
        _appearanceDraft.accentMode != base.accentMode ||
        _appearanceDraft.accentVariant != base.accentVariant ||
        (_appearanceDraft.accentSeedColor ?? base.accentSeedColor) !=
            base.accentSeedColor ||
        _appearanceDraft.backgroundMode != base.backgroundMode ||
        _appearanceDraft.customLightBackgroundColor !=
            base.customLightBackgroundColor ||
        _appearanceDraft.customDarkBackgroundColor !=
            base.customDarkBackgroundColor ||
        _appearanceDraft.shadowIntensity != base.shadowIntensity ||
        _appearanceDraft.showSurfaceBorders != base.showSurfaceBorders ||
        _appearanceDraft.enableGlassEffect != base.enableGlassEffect ||
        _appearanceDraft.enableGlassTint != base.enableGlassTint ||
        _appearanceDraft.glassBlurIntensity != base.glassBlurIntensity ||
        _appearanceDraft.glassRefractionIntensity !=
            base.glassRefractionIntensity ||
        _appearanceDraft.localePreference != base.localePreference ||
        (_appearanceDraft.uiZoom - base.uiZoom).abs() >= 0.001 ||
        _appearanceDraft.mobileDockConfig != base.mobileDockConfig ||
        _appearanceDraft.maxFrameRate != base.maxFrameRate ||
        _appearanceDraft.reduceMotion != base.reduceMotion ||
        _appearanceDraft.disableHaptics != base.disableHaptics;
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
