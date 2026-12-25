part of 'studio_view_model.dart';

/// 各独立领域控制器的最小宿主适配器集合：
/// 每个适配器只暴露对应 Controller 所需的窄接口，阻断跨领域直接耦合 StudioViewModel 全貌。

/// 大画布领域控制器的宿主适配器
class _StudioBoardHost implements BoardControllerHost {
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
  void requestGlobalNotify() => _vm._notifyFromBoard();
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
  List<PromptComboEntry> get promptLibraryEntries => _vm.library.entries;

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
  Future<void> dispatchSlashCommand(String command) =>
      _vm._handleSlashCommand(command);

  @override
  void requestGlobalNotify() => _vm._notifyFromBoard();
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
class _StudioCloudSyncAdapter implements CloudSyncLocalAdapter {
  _StudioCloudSyncAdapter(this._vm);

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
      PromptLibraryVectorService.instance;

  @override
  Future<void> onPromptLibraryApplied() => _vm.library.reloadFromDisk();

  @override
  Future<void> onSessionsApplied() => _vm.chat.refreshSessions();

  @override
  Future<void> onUsageLedgerApplied() async {
    _vm._notifyFromBoard();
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
class _StudioInpaintHost implements InpaintControllerHost {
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
  void requestGlobalNotify() => _vm._notifyFromBoard();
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
  bool get isGenerating => _vm._isGenerating;

  @override
  ThinkingEffort get currentThinkingEffort => _vm._currentThinkingEffort;

  @override
  NovelAiRepository get repository => _vm._repository;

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
  void setGenerating(bool value) => _vm._isGenerating = value;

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
  }) => _vm.chat.confirmPaidGeneration(
    params: params,
    estimatedCost: estimatedCost,
  );

  @override
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
  }) => _vm.chat.confirmPaidUpscale(
    estimatedCost: estimatedCost,
    inputWidth: inputWidth,
    inputHeight: inputHeight,
  );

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
  void notifyHost() => _vm._notifyFromBoard();
}

/// 工作台参数/角色/参考领域控制器的宿主适配器
class _StudioWorkbenchHost implements WorkbenchControllerHost {
  _StudioWorkbenchHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm._config;

  @override
  InpaintParams get inpaintParams => _vm.inpaint.params;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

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
  void requestGlobalNotify() => _vm._notifyFromBoard();
}

/// ComfyUI 模式领域控制器的宿主适配器
class _StudioComfyUiHost implements ComfyUiControllerHost {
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
  LiveProgressController get liveProgressController =>
      _vm._liveProgressController;

  @override
  void setGenerating(bool value) => _vm._isGenerating = value;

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

  @override
  void requestGlobalNotify() => _vm._notifyFromBoard();
}

/// 布局持久化领域控制器的宿主适配器
class _StudioLayoutHost implements LayoutControllerHost {
  _StudioLayoutHost(this._vm);

  final StudioViewModel _vm;

  @override
  void syncUiZoomInMemory(double zoom) {
    _vm._config = _vm._config.copyWith(uiZoom: zoom);
  }

  @override
  void requestGlobalNotify() => _vm._notifyFromBoard();
}

/// 全局设置模块的窄宿主适配器：隔离 `settings` 特性对 `StudioViewModel` 的直接依赖。
class _StudioSettingsHost implements SettingsHost {
  _StudioSettingsHost(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig get config => _vm.config;

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  Future<void> closeWindow() => _vm.closeWindow();

  @override
  bool get isStudioLeftSidebarCollapsed => _vm.layout.isLeftSidebarCollapsed;

  @override
  Future<PromptLibraryVectorStats> getLibraryVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  }) => _vm.library.getVectorIndexStats(overrideConfig: overrideConfig);

  @override
  Future<PromptLibraryVectorSyncResult> syncLibraryVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    void Function(int completed, int total)? onProgress,
  }) => _vm.library.syncVectorIndexNow(
    overrideConfig: overrideConfig,
    onProgress: onProgress,
  );

  @override
  SettingsCloudSyncHost get cloudSync => _vm.cloudSync;

  @override
  Listenable get cloudSyncNotifier => _vm.cloudSyncNotifier;

  @override
  Future<void> persistLlmProviders(
    List<LlmProviderConfig> providers,
    String activeProviderId,
  ) => _vm.persistLlmProviders(providers, activeProviderId);

  @override
  BillSummary buildBillSummary(BillPeriod period) =>
      _vm.buildBillSummary(period);

  @override
  BillImageSummary buildImageBillSummary(BillPeriod period) =>
      _vm.buildImageBillSummary(period);

  @override
  List<Skill> get availableSkills => _vm.availableSkills;

  @override
  List<AgentTool> get availableTools => _vm.availableTools;

  @override
  bool isBuiltinSkillOverridden(String skillId) =>
      _vm.isBuiltinSkillOverridden(skillId);

  @override
  Future<void> resetBuiltinSkill(String skillId) =>
      _vm.resetBuiltinSkill(skillId);

  @override
  Future<Skill> importSkillPackage(SkillPackage package, Skill edited) =>
      _vm.importSkillPackage(package, edited);

  @override
  Future<void> saveCustomSkill(
    Skill skill, {
    String? originalId,
    bool requireNew = false,
  }) => _vm.saveCustomSkill(
    skill,
    originalId: originalId,
    requireNew: requireNew,
  );

  @override
  Future<void> deleteCustomSkill(String skillId) =>
      _vm.deleteCustomSkill(skillId);

  @override
  Future<SkillPackage> readSkillImportFile(String path, {String? filename}) =>
      _vm.readSkillImportFile(path, filename: filename);

  @override
  Future<List<SkillPackage>> readSkillImportFileAll(
    String path, {
    String? filename,
  }) => _vm.readSkillImportFileAll(path, filename: filename);

  @override
  Future<SkillPackage> readSkillImportBytes(Uint8List bytes, String filename) =>
      _vm.readSkillImportBytes(bytes, filename);

  @override
  Future<List<SkillPackage>> readSkillImportBytesAll(
    Uint8List bytes,
    String filename,
  ) => _vm.readSkillImportBytesAll(bytes, filename);

  @override
  Future<SkillPackage> readSkillImportDirectory(String path) =>
      _vm.readSkillImportDirectory(path);

  @override
  Future<List<SkillPackage>> readSkillImportDirectoryAll(String path) =>
      _vm.readSkillImportDirectoryAll(path);

  @override
  Future<List<SkillPackage>> readSkillImportPathAll(String path) =>
      _vm.readSkillImportPathAll(path);

  @override
  Future<Uint8List> readSkillResource(Skill skill, String path) =>
      _vm.readSkillResource(skill, path);

  @override
  Future<Uint8List> exportSkillPackage(Skill skill) =>
      _vm.exportSkillPackage(skill);

  @override
  Future<void> writeSkillExportFile(String path, Uint8List bytes) =>
      _vm.writeSkillExportFile(path, bytes);

  @override
  Future<void> saveCustomTool(CustomAgentTool tool) => _vm.saveCustomTool(tool);

  @override
  Future<void> deleteCustomTool(String toolName) =>
      _vm.deleteCustomTool(toolName);

  @override
  Future<PickedFilePayload?> pickLocalFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  }) => _vm.pickLocalFile(
    type: type,
    allowedExtensions: allowedExtensions,
    loadBytes: loadBytes,
  );

  @override
  Future<String?> pickLocalDirectory({String? dialogTitle}) =>
      _vm.pickLocalDirectory(dialogTitle: dialogTitle);

  @override
  List<McpServerConfig> get mcpServers => _vm.mcpServers;

  @override
  McpServerRuntimeState mcpServerState(String serverId) =>
      _vm.mcpServerState(serverId);

  @override
  List<McpToolDescriptor> get discoveredMcpTools => _vm.discoveredMcpTools;

  @override
  ValueListenable<int> get mcpStateNotifier => _vm.mcpStateNotifier;

  @override
  Future<void> saveMcpServer(McpServerConfig server, {String? originalId}) =>
      _vm.saveMcpServer(server, originalId: originalId);

  @override
  Future<int> importMcpServers(List<McpServerConfig> incoming) =>
      _vm.importMcpServers(incoming);

  @override
  Future<void> toggleMcpServer(String serverId, bool enabled) =>
      _vm.toggleMcpServer(serverId, enabled);

  @override
  Future<void> deleteMcpServer(String serverId) =>
      _vm.deleteMcpServer(serverId);

  @override
  Future<McpServerRuntimeState> reconnectMcpServer(String serverId) =>
      _vm.reconnectMcpServer(serverId);

  @override
  Future<void> reconnectAllMcpServers() => _vm.reconnectAllMcpServers();
}
