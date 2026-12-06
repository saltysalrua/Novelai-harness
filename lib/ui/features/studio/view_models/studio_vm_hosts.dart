part of 'studio_view_model.dart';

/// 各独立领域控制器的最小宿主适配器集合：
/// 每个适配器只暴露对应 Controller 所需的窄接口，阻断跨领域直接耦合 StudioViewModel 全貌。

/// 大画布领域控制器的宿主适配器
class _StudioBoardHost implements BoardControllerHost {
  _StudioBoardHost(this._vm);

  final StudioViewModel _vm;

  @override
  NaiGeneratedImage? get boardSelectedImage => _vm._selectedImage;

  @override
  void onBoardSelectedImageChanged(NaiGeneratedImage image) {
    _vm._selectedImage = image;
  }

  @override
  Future<Uint8List?> ensureBoardImageLoaded(NaiGeneratedImage image) =>
      _vm.ensureImageLoaded(image);

  @override
  Future<void> sendChatMessage(
    String text, {
    List<AgentMessageImage>? images,
  }) => _vm.sendChatMessage(text, images: images);

  @override
  void exitOtherCanvasEditModes() {
    _vm.workbench.exitCharacterPositionEditingQuietly();
    if (_vm._isEditingWatermarkPosition) {
      _vm._isEditingWatermarkPosition = false;
    }
  }

  @override
  void onBoardStatus(String message) => _vm._statusMessage = message;

  @override
  bool get boardImagePersistenceEnabled => _vm._config.enableImagePersistence;

  @override
  String get boardSaveDirectory => _vm._config.saveDirectory;

  @override
  void requestGlobalNotify() => _vm._notifyFromBoard();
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
  NaiGeneratedImage? get selectedImage => _vm._selectedImage;

  @override
  Uint8List? get livePreviewBytes => _vm._liveProgressController.previewBytes;

  @override
  bool get isOrganizingInbox => _vm.inboxOrganizer.isOrganizing;

  @override
  Uint8List? getImageBytes(NaiGeneratedImage image) => _vm.getImageBytes(image);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.ensureImageLoaded(image);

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
  }) => _vm.mountPreciseReferences(
    refs,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  }) => _vm.mountVibeReferences(
    vibes,
    replace: replace,
    switchToTab: switchToTab,
  );

  @override
  Future<void> updateConfig(AppConfig newConfig) => _vm.updateConfig(newConfig);

  @override
  void onLibraryDataChanged() => _vm.cloudSync.scheduleAutoSync();
}

/// 全域云同步领域控制器的本地数据宿主适配器
class _StudioCloudSyncAdapter implements CloudSyncLocalAdapter {
  _StudioCloudSyncAdapter(this._vm);

  final StudioViewModel _vm;

  @override
  AppConfig readConfig() => _vm._config;

  @override
  Future<void> applyConfig(AppConfig nextConfig) => _vm.updateConfig(nextConfig);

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
  Future<void> onSessionsApplied() => _vm.refreshSessions();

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
      _vm.ensureImageLoaded(image);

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
  NaiGeneratedImage? get selectedImage => _vm._selectedImage;

  @override
  bool get isGenerating => _vm._isGenerating;

  @override
  bool get isBoardAnnotating => _vm.board.isAnnotatingImage;

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.ensureImageLoaded(image);

  @override
  void scheduleParameterSave() => _vm._scheduleParameterSave();

  @override
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  }) => _vm._applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

  @override
  void setBoardAnnotating(bool annotating) =>
      _vm.board.setAnnotatingImage(annotating);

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
  bool get isViewingLatest => _vm.isViewingLatest;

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
  }) => _vm._applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

  @override
  void setSelectedImage(NaiGeneratedImage image) => _vm._selectedImage = image;

  @override
  Future<void> refreshAccountInfo({bool showError = false}) =>
      _vm.refreshAccountInfo(showError: showError);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.ensureImageLoaded(image);

  @override
  Future<bool> ensurePendingVibesEncoded() =>
      _vm.workbench.ensurePendingVibesEncoded();

  @override
  Future<List<String>?> presentQuestionsToUser(
    List<AgentQuestion> questions,
  ) => _vm._presentQuestionsToUser(questions);

  @override
  Future<bool> confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
  }) => _vm._confirmPaidGeneration(params: params, estimatedCost: estimatedCost);

  @override
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
  }) => _vm._confirmPaidUpscale(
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
  bool get isEditingWatermarkPosition => _vm._isEditingWatermarkPosition;

  @override
  void exitWatermarkPositionEditingQuietly() {
    _vm._isEditingWatermarkPosition = false;
  }

  @override
  Uint8List? getImageBytes(NaiGeneratedImage image) => _vm.getImageBytes(image);

  @override
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image) =>
      _vm.ensureImageLoaded(image);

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
  bool get isViewingLatest => _vm.isViewingLatest;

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
  }) => _vm._applyGeneratedImage(image, wasViewingLatest: wasViewingLatest);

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
  Future<void> flushChatDraftIfDirty() async {
    final draftTimer = _vm._chatDraftSaveTimer;
    if (draftTimer != null && draftTimer.isActive) {
      draftTimer.cancel();
      _vm._chatDraftSaveTimer = null;
      await _vm._configService.saveChatDraft(_vm._chatDraft);
    }
  }

  @override
  void requestGlobalNotify() => _vm._notifyFromBoard();
}
