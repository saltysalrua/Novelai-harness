part of 'studio_view_model.dart';

/// 各独立领域控制器的最小宿主适配器集合：
/// 每个适配器只暴露对应 Controller 所需的窄接口，阻断跨领域直接耦合 StudioViewModel 全貌。

/// 大画布领域控制器的宿主适配器
class _StudioBoardHost implements BoardHost {
  _StudioBoardHost(this._vm);

  final StudioViewModel _vm;

  @override
  NaiGeneratedImage? get boardSelectedImage => _vm.canvas.selectedImage;

  @override
  void onBoardSelectedImageChanged(NaiGeneratedImage image) {
    _vm.canvas.setSelectedImageQuietly(image);
  }

  @override
  Future<Uint8List?> ensureBoardImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  Future<void> sendChatMessage(
    String text, {
    List<AgentMessageImage>? images,
  }) => _vm.chat.sendChatMessage(text, images: images);

  @override
  void onBoardStatus(String message) => _vm._statusMessage = message;

  @override
  bool get boardImagePersistenceEnabled => _vm._config.enableImagePersistence;

  @override
  String get boardSaveDirectory => _vm._config.saveDirectory;

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}

/// 对话与会话领域控制器的宿主适配器
class _StudioChatSessionHost implements ChatSessionHost {
  _StudioChatSessionHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  PromptLibraryMentionIndex get promptLibraryMentionIndex =>
      _vm.library.mentionIndex;

  @override
  ThinkingEffort get currentThinkingEffort => _vm._currentThinkingEffort;

  @override
  void setThinkingEffortQuietly(ThinkingEffort effort) {
    _vm._currentThinkingEffort = effort;
  }

  @override
  void rebuildHarnessAndTools() => _vm._setupHarnessAndTools();

  @override
  void updateParams(NaiGenerationParams newParams) =>
      _vm.updateParams(newParams);

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void clearErrorMessage() => _vm._errorMessage = null;

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.agent,
    bool notify = true,
  }) => _vm.reportError(message, source: source, notify: notify);

  @override
  String displayNameForModelKey(String key) => _vm.displayNameForModelKey(key);

  @override
  Future<void> recordSessionTombstones(Iterable<String> sessionIds) =>
      _vm._libraryService.recordScopeTombstones(
        CloudSyncScope.sessions.id,
        sessionIds.map((id) => 'session:$id'),
      );

  @override
  Future<SlashDispatchResult> dispatchSlashCommand(String command) =>
      _vm._handleSlashCommand(command);

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}

/// 主画板与图库领域控制器的宿主适配器
class _StudioCanvasGalleryHost implements CanvasGalleryHost {
  _StudioCanvasGalleryHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  StudioSidebarTab get activeSidebarTab => _vm.layout.activeSidebarTab;

  @override
  NaiGeneratedImage? get pinnedInpaintSourceImage =>
      _vm.inpaint.pinnedSourceImage;

  @override
  void hydratePinnedInpaintSourceBytes(String imageId, Uint8List bytes) =>
      _vm.inpaint.hydratePinnedSourceBytes(imageId, bytes);

  @override
  void pruneBoardHistoryNodes(
    Set<String> removedIds, {
    NaiGeneratedImage? mainReplacement,
  }) =>
      _vm.board.pruneHistoryNodes(removedIds, mainReplacement: mainReplacement);

  @override
  void exitInpaintModeQuietly() =>
      _vm.layout.exitInpaintMode(expandSidebar: false);

  @override
  void replaceConfigInMemory(AppConfig next) {
    _vm._config = next;
  }

  @override
  void debounceSaveConfig() => _vm._debounceSaveConfig();

  @override
  Future<void> updateConfig(AppConfig nextConfig) =>
      _vm.updateConfig(nextConfig);

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void recordImageGeneration(NaiGeneratedImage image, {String? source}) =>
      _vm.recordGeneratedImageStat(image, source: source);

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.generation,
    bool notify = true,
  }) => _vm.reportError(message, source: source, notify: notify);
}

/// 词库领域控制器的宿主适配器
class _StudioPromptLibraryHost implements PromptLibraryHost {
  _StudioPromptLibraryHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  NaiGeneratedImage? get selectedImage => _vm.canvas.selectedImage;

  @override
  Uint8List? get livePreviewBytes => _vm._liveProgressController.previewBytes;

  @override
  Uint8List? getImageBytes(NaiGeneratedImage image) =>
      _vm.canvas.getImageBytes(image);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  void updateParams(NaiGenerationParams newParams) =>
      _vm.updateParams(newParams);

  @override
  void setCharacterPrompts(List<NaiCharacterPrompt> characters) =>
      _vm.workbench.setCharacterPrompts(characters);

  @override
  void mountPreciseReferences(
    List<NaiPreciseReference> refs, {
    bool replace = false,
    bool switchToTab = false,
  }) => _vm.workbench.mountPreciseReferences(
    refs,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  }) => _vm.workbench.mountVibeReferences(
    vibes,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);
}

/// 全域云同步领域控制器的本地数据宿主适配器
class _StudioCloudSyncHost implements CloudSyncHost {
  _StudioCloudSyncHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig readConfig() => _vm._config;

  @override
  Future<void> applyConfig(AppConfig nextConfig) =>
      _vm.updateConfig(nextConfig);

  @override
  UsageLedgerService? get usageLedger => _vm._usageLedger;

  @override
  SessionLogService? get sessionLog => _vm._sessionLog;

  @override
  SkillPackageService? get skillPackageService => _vm._skillPackageService;

  @override
  PromptLibraryVectorService? get vectorService =>
      _vm._promptLibraryVectorService;

  @override
  Future<void> onPromptLibraryApplied() => _vm.library.reloadFromDisk();

  @override
  Future<void> onSessionsApplied() => _vm.chat.refreshSessions();

  @override
  Future<void> onUsageLedgerApplied() async {
    _vm._notifyShell();
  }

  @override
  Future<void> onVectorsApplied() async {}
}

/// 待整理区后台整理 Agent 控制器的宿主适配器
class _StudioInboxOrganizerHost implements InboxOrganizerHost {
  _StudioInboxOrganizerHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  NaiAccountInfo? get accountInfo => _vm._accountInfo;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  void recordUsage({
    required String key,
    required String provider,
    required String model,
    required TokenUsage usage,
  }) => _vm._usageLedger.record(
    key: key,
    provider: provider,
    model: model,
    usage: usage,
  );

  @override
  void recordImageGeneration({
    required String key,
    required String source,
    required String model,
    required bool opusFree,
  }) => _vm._usageLedger.recordImageGeneration(
    key: key,
    source: source,
    model: model,
    opusFree: opusFree,
  );
}

/// 局部修复领域控制器的宿主适配器
class _StudioInpaintHost implements InpaintHost {
  _StudioInpaintHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get generationParams => _vm._params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  NaiGeneratedImage? get selectedImage => _vm.canvas.selectedImage;

  @override
  bool get isGenerating => _vm._isGenerating;

  @override
  void applySeedMutationBefore() => _vm._applySeedMutationBefore();

  @override
  void applySeedMutationAfter(int generatedSeed) =>
      _vm._applySeedMutationAfter(generatedSeed);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  void scheduleParameterSave() => _vm._scheduleParameterSave();

  @override
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  }) =>
      _vm.canvas.applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

  @override
  void switchToInpaintTab() =>
      _vm.layout.setActiveSidebarTab(StudioSidebarTab.inpaint);

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void clearErrorMessage() => _vm._errorMessage = null;

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.inpaint,
    bool notify = true,
  }) => _vm.reportError(message, source: source, notify: notify);

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}

/// Harness 工具装配器的宿主适配器
class _StudioToolAssemblerHost implements StudioToolAssemblerHost {
  _StudioToolAssemblerHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  NaiAccountInfo? get accountInfo => _vm._accountInfo;

  @override
  bool get isComfyUiMode => _vm.isComfyUiMode;

  @override
  bool get isViewingLatest => _vm.canvas.isViewingLatest;

  @override
  bool get isViewingGeneratingPreview => _vm.canvas.isViewingGeneratingPreview;

  @override
  bool get isGenerating => _vm._isGenerating;

  @override
  ThinkingEffort get currentThinkingEffort => _vm._currentThinkingEffort;

  @override
  NovelAiRepository get repository => _vm._repository;

  @override
  List<NaiGeneratedImage> get canvasGallery => _vm.canvas.gallery;

  @override
  ConfigService get configService => _vm._configService;

  @override
  SkillRegistry get skillRegistry => _vm._skillRegistry;

  @override
  SkillPackageService get skillPackageService => _vm._skillPackageService;

  @override
  McpManager get mcpManager => _vm._mcpManager;

  @override
  ToolRegistry get toolRegistry => _vm._toolRegistry;

  @override
  AgentHarness get harness => _vm._harness;

  @override
  http.Client get llmHttpClient => _vm._llmHttpClient;

  @override
  LiveProgressController get liveProgressController =>
      _vm._liveProgressController;

  @override
  BoardController get board => _vm.board;

  @override
  PromptLibraryController get library => _vm.library;

  @override
  void setGenerating(bool value, {bool? followPreview}) =>
      _vm._setGeneratingState(value, followPreview: followPreview);

  @override
  void updateParams(NaiGenerationParams newParams) =>
      _vm.updateParams(newParams);

  @override
  void setCharacterPrompts(List<NaiCharacterPrompt> characters) =>
      _vm.workbench.setCharacterPrompts(characters);

  @override
  void applySeedMutationBefore() => _vm._applySeedMutationBefore();

  @override
  void applySeedMutationAfter(int generatedSeed) =>
      _vm._applySeedMutationAfter(generatedSeed);

  @override
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  }) =>
      _vm.canvas.applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

  @override
  void setSelectedImage(NaiGeneratedImage image) =>
      _vm.canvas.setSelectedImageQuietly(image);

  @override
  void recordImageGeneration(NaiGeneratedImage image, {String? source}) =>
      _vm.recordGeneratedImageStat(image, source: source);

  @override
  Future<void> refreshAccountInfo({bool showError = false}) =>
      _vm.refreshAccountInfo(showError: showError);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  Future<bool> ensurePendingVibesEncoded() =>
      _vm.workbench.ensurePendingVibesEncoded();

  @override
  Future<List<String>?> presentQuestionsToUser(List<AgentQuestion> questions) =>
      _vm.chat.presentQuestionsToUser(questions);

  @override
  Future<bool> confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) => _vm.chat.confirmPaidGeneration(
    params: params,
    estimatedCost: estimatedCost,
    timeout: timeout,
    cancelSignal: cancelSignal,
    cancelOnChatAbort: cancelOnChatAbort,
  );

  @override
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) => _vm.chat.confirmPaidUpscale(
    estimatedCost: estimatedCost,
    inputWidth: inputWidth,
    inputHeight: inputHeight,
    timeout: timeout,
    cancelSignal: cancelSignal,
    cancelOnChatAbort: cancelOnChatAbort,
  );

  @override
  Future<bool> confirmPaidAiEdit({
    required String providerName,
    required String modelId,
    required AiImageEditTask task,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  }) => _vm.chat.confirmPaidAiEdit(
    providerName: providerName,
    modelId: modelId,
    task: task,
    timeout: timeout,
    cancelSignal: cancelSignal,
    cancelOnChatAbort: cancelOnChatAbort,
  );

  @override
  Future<T> runExclusiveStudioAction<T>(Future<T> Function() action) =>
      _vm._runExclusiveStudioAction(action);

  @override
  WorkspaceShellExecutor get workspaceShellExecutor =>
      _vm._workspaceShellExecutor;

  @override
  Future<WorkspaceApprovalDecision> confirmWorkspaceCommand({
    required String command,
    required String workingDir,
    required WorkspaceCommandAnalysis analysis,
    required bool canRemember,
  }) => _vm.chat.confirmWorkspaceCommand(
    command: command,
    workingDir: workingDir,
    analysis: analysis,
    canRemember: canRemember,
  );

  @override
  Future<void> rememberWorkspaceCommands(List<String> executables) async {
    final merged = WorkspaceCommandPolicy.mergeApprovedCommands(
      _vm._config.workspaceApprovedCommands,
      executables,
    );
    await _vm.updateConfig(
      _vm._config.copyWith(workspaceApprovedCommands: merged),
    );
  }

  @override
  void addPreciseReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool replace = false,
    bool switchToTab = false,
  }) => _vm.workbench.addPreciseReferenceFromBytes(
    bytes,
    fileName: fileName,
    type: type,
    preferSameOutfit: preferSameOutfit,
    strength: strength,
    fidelity: fidelity,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  void updatePreciseReference(
    String id, {
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  }) => _vm.workbench.updatePreciseReference(
    id,
    type: type,
    preferSameOutfit: preferSameOutfit,
    strength: strength,
    fidelity: fidelity,
    enabled: enabled,
  );

  @override
  void removePreciseReference(String id) =>
      _vm.workbench.removePreciseReference(id);

  @override
  void clearPreciseReferences() => _vm.workbench.clearPreciseReferences();

  @override
  Future<int> importVibeReferencesFromFile({
    required String fileName,
    required Uint8List bytes,
    double? strength,
    double? informationExtracted,
    bool replace = false,
    bool switchToTab = false,
  }) => _vm.workbench.importVibeReferencesFromFile(
    fileName: fileName,
    bytes: bytes,
    strength: strength,
    informationExtracted: informationExtracted,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  void updateVibeReference(
    String id, {
    double? strength,
    double? informationExtracted,
    bool? enabled,
  }) => _vm.workbench.updateVibeReference(
    id,
    strength: strength,
    informationExtracted: informationExtracted,
    enabled: enabled,
  );

  @override
  void removeVibeReference(String id) => _vm.workbench.removeVibeReference(id);

  @override
  void clearVibeReferences() => _vm.workbench.clearVibeReferences();

  @override
  void setNormalizeVibeStrength(bool value) =>
      _vm.workbench.setNormalizeVibeStrength(value);

  @override
  List<ResolutionEntry> get favoriteResolutions =>
      _vm.workbench.favoriteResolutions;

  @override
  List<ResolutionEntry> get recentResolutions =>
      _vm.workbench.recentResolutions;

  @override
  Future<ResolutionEntry> upsertFavoriteResolution({
    required int width,
    required int height,
    String? label,
  }) => _vm.workbench.upsertFavoriteResolution(
    width: width,
    height: height,
    label: label,
  );

  @override
  Future<bool> removeFavoriteResolution(int width, int height) =>
      _vm.workbench.removeFavoriteResolution(width, height);

  @override
  Future<void> recordRecentResolution(int width, int height) =>
      _vm.workbench.recordRecentResolution(width, height);

  @override
  Future<ReferencedSessionRecord?> readReferencedSession(
    String sessionId,
  ) async {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed == _vm.chat.currentSessionId) {
      var title = trimmed;
      for (final s in _vm.chat.sessions) {
        if (s.id == trimmed) {
          title = s.title;
          break;
        }
      }
      return ReferencedSessionRecord(
        sessionId: trimmed,
        title: title,
        messages: List<AgentMessage>.unmodifiable(_vm._harness.messages),
        notes: _vm._harness.memory.notes,
      );
    }
    final loaded = await _vm._sessionLog.readSessionSnapshotReadOnly(trimmed);
    final snapshot = loaded.snapshot;
    if (snapshot == null) return null;
    var title = snapshot.sessionTitle?.trim() ?? '';
    if (title.isEmpty) {
      for (final s in _vm.chat.sessions) {
        if (s.id == trimmed) {
          title = s.title;
          break;
        }
      }
    }
    return ReferencedSessionRecord(
      sessionId: trimmed,
      title: title.isEmpty ? trimmed : title,
      messages: List<AgentMessage>.unmodifiable(snapshot.messages),
      notes: loaded.notes,
    );
  }

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}

/// 工作台参数/角色/参考领域控制器的宿主适配器
class _StudioWorkbenchHost implements WorkbenchHost {
  _StudioWorkbenchHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  InpaintParams get inpaintParams => _vm.inpaint.params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  void updateConfigDebounced(AppConfig newConfig) {
    _vm._config = newConfig;
    _vm._debounceSaveConfig();
  }

  @override
  Uint8List? getImageBytes(NaiGeneratedImage image) =>
      _vm.canvas.getImageBytes(image);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.canvas.ensureImageLoaded(image);

  @override
  void switchToReferenceTab() =>
      _vm.layout.setActiveSidebarTab(StudioSidebarTab.reference);

  @override
  Future<void> refreshAccountInfo({bool showError = false}) =>
      _vm.refreshAccountInfo(showError: showError);

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.generation,
    bool notify = true,
  }) => _vm.reportError(message, source: source, notify: notify);

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}

/// ComfyUI 模式领域控制器的宿主适配器
class _StudioComfyUiHost implements ComfyUiHost {
  _StudioComfyUiHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  bool get isViewingLatest => _vm.canvas.isViewingLatest;

  @override
  bool get isViewingGeneratingPreview => _vm.canvas.isViewingGeneratingPreview;

  @override
  LiveProgressController get liveProgressController =>
      _vm._liveProgressController;

  @override
  void setGenerating(bool value, {bool? followPreview}) =>
      _vm._setGeneratingState(value, followPreview: followPreview);

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void clearErrorMessage() => _vm._errorMessage = null;

  @override
  void applySeedMutationBefore() => _vm._applySeedMutationBefore();

  @override
  void applySeedMutationAfter(int generatedSeed) =>
      _vm._applySeedMutationAfter(generatedSeed);

  @override
  void replaceParamsQuietly(NaiGenerationParams next) =>
      _vm.workbench.replaceParamsQuietly(next);

  @override
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  }) =>
      _vm.canvas.applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.comfyUi,
    bool notify = true,
  }) => _vm.reportError(message, source: source, notify: notify);
}

/// 布局持久化领域控制器的宿主适配器
class _StudioLayoutHost implements LayoutHost {
  _StudioLayoutHost(this._vm);

  final StudioViewModel _vm;

  @override
  void syncUiZoomInMemory(double zoom) {
    _vm._config = _vm._config.copyWith(uiZoom: zoom);
  }

  @override
  void requestGlobalNotify() => _vm._notifyShell();
}
