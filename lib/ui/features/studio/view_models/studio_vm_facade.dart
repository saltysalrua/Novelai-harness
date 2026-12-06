part of 'studio_view_model.dart';

/// 向后兼容薄门面转发 Mixin：
/// 所有独立领域控制器的状态、生命周期与局部通知均归各 Controller 自身所有，
/// 本分部仅保留 1 行转发入口，保证既有 70+ 视图组件与 85+ 测试构造点零破坏平滑过渡。
mixin _StudioDomainFacadeMixin on _StudioCore {
  // ------------------------- 布局与 UI 缩放 (layout) -------------------------

  double get splitLeftWidth => layout.splitLeftWidth;
  double get splitRightWidth => layout.splitRightWidth;
  double get uiZoom => layout.uiZoom;
  double zoomInUi() => layout.zoomInUi();
  double zoomOutUi() => layout.zoomOutUi();
  void resetUiZoom() => layout.resetUiZoom();

  StudioSidebarTab get activeSidebarTab => layout.activeSidebarTab;
  bool get promptTabbedMode => layout.promptTabbedMode;
  int get promptActiveTab => layout.promptActiveTab;
  int get deckActiveTab => layout.deckActiveTab;
  bool get canvasHistoryOpen => layout.canvasHistoryOpen;
  bool get isLeftSidebarCollapsed => layout.isLeftSidebarCollapsed;

  double get promptHeightStacked => layout.promptHeightStacked;
  double get negativePromptHeightStacked => layout.negativePromptHeightStacked;
  double get promptHeightTabbed => layout.promptHeightTabbed;
  double get negativePromptHeightTabbed => layout.negativePromptHeightTabbed;
  double get prefixPromptHeight => layout.prefixPromptHeight;
  double get suffixPromptHeight => layout.suffixPromptHeight;
  double get characterPromptHeight => layout.characterPromptHeight;
  double get characterNegativePromptHeight =>
      layout.characterNegativePromptHeight;

  void updatePromptHeightStacked(double height) =>
      layout.updatePromptHeightStacked(height);
  void updateNegativePromptHeightStacked(double height) =>
      layout.updateNegativePromptHeightStacked(height);
  void updatePromptHeightTabbed(double height) =>
      layout.updatePromptHeightTabbed(height);
  void updateNegativePromptHeightTabbed(double height) =>
      layout.updateNegativePromptHeightTabbed(height);
  void updatePrefixPromptHeight(double height) =>
      layout.updatePrefixPromptHeight(height);
  void updateSuffixPromptHeight(double height) =>
      layout.updateSuffixPromptHeight(height);
  void updateCharacterPromptHeight(double height) =>
      layout.updateCharacterPromptHeight(height);
  void updateCharacterNegativePromptHeight(double height) =>
      layout.updateCharacterNegativePromptHeight(height);
  void updateSplitWidths(double left, double right) =>
      layout.updateSplitWidths(left, right);
  Future<void> flushPendingLayoutSave() => layout.flushPendingLayoutSave();
  void setActiveSidebarTab(StudioSidebarTab tab, {bool expandSidebar = true}) =>
      layout.setActiveSidebarTab(tab, expandSidebar: expandSidebar);
  void exitInpaintMode({bool expandSidebar = false}) =>
      layout.exitInpaintMode(expandSidebar: expandSidebar);
  void setPromptTabbedMode(bool isTabbed) =>
      layout.setPromptTabbedMode(isTabbed);
  void setPromptActiveTab(int tab) => layout.setPromptActiveTab(tab);
  void setDeckActiveTab(int tab) => layout.setDeckActiveTab(tab);
  void setCanvasHistoryOpen(bool isOpen) => layout.setCanvasHistoryOpen(isOpen);
  void setLeftSidebarCollapsed(bool collapsed) =>
      layout.setLeftSidebarCollapsed(collapsed);
  void toggleLeftSidebarCollapsed() => layout.toggleLeftSidebarCollapsed();

  // ------------------------- ComfyUI 模式 (comfyUi) -------------------------

  ComfyUiConnectionStatus get comfyConnectionStatus => comfyUi.connectionStatus;
  ComfyUiBridgeState? get comfyBridgeState => comfyUi.bridgeState;
  String? get comfyLastError => comfyUi.lastError;
  ComfyUiOptionCatalog? get comfyOptionCatalog => comfyUi.optionCatalog;
  String get comfySampler => comfyUi.sampler;
  String get comfyScheduler => comfyUi.scheduler;
  Future<void> setComfySampler(String value) => comfyUi.setSampler(value);
  Future<void> setComfyScheduler(String value) => comfyUi.setScheduler(value);
  Future<void> refreshComfyUiStatus() => comfyUi.refreshStatus();
  Future<void> refreshComfyUiOptions() => comfyUi.refreshOptions();
  @visibleForTesting
  void setComfyOptionCatalogForTesting(ComfyUiOptionCatalog? catalog) =>
      comfyUi.setOptionCatalogForTesting(catalog);
  Future<void> setComfyUiMode(bool enabled) => comfyUi.setMode(enabled);
  Future<void> generateImageViaComfyUi() => comfyUi.generateImage();

  // ------------------------- 工作台参数/角色/参考 (workbench) -------------------------

  int get characterPromptLimit => workbench.characterPromptLimit;
  bool get isCharacterPromptFull => workbench.isCharacterPromptFull;
  bool get isEditingCharacterPositions => workbench.isEditingCharacterPositions;
  String? get selectedCharacterId => workbench.selectedCharacterId;
  void setEditingCharacterPositions(bool editing) =>
      workbench.setEditingCharacterPositions(editing);
  void selectCharacterId(String? id) => workbench.selectCharacterId(id);
  void cycleSelectedCharacter(int delta) =>
      workbench.cycleSelectedCharacter(delta);
  void updateCharacterCoordinates(String id, double x, double y) =>
      workbench.updateCharacterCoordinates(id, x, y);
  void setCharacterAiPosition(bool aiPosition) =>
      workbench.setCharacterAiPosition(aiPosition);
  void addCharacterPrompt({
    String? name,
    NaiCharacterGender? gender,
    String? prompt,
    String? negativePrompt,
  }) => workbench.addCharacterPrompt(
    name: name,
    gender: gender,
    prompt: prompt,
    negativePrompt: negativePrompt,
  );
  void updateCharacterPrompt(NaiCharacterPrompt updated) =>
      workbench.updateCharacterPrompt(updated);
  void removeCharacterPrompt(String id) => workbench.removeCharacterPrompt(id);

  int get referenceSubTab => workbench.referenceSubTab;
  void setReferenceSubTab(int index) => workbench.setReferenceSubTab(index);
  List<NaiPreciseReference> get preciseReferences =>
      workbench.preciseReferences;
  List<NaiPreciseReference> get effectivePreciseReferences =>
      workbench.effectivePreciseReferences;
  int get effectivePreciseReferenceCount =>
      workbench.effectivePreciseReferenceCount;
  bool get isEffortForcedByPreciseReference =>
      workbench.isEffortForcedByPreciseReference;
  void addPreciseReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool replace = false,
    bool switchToTab = false,
  }) => workbench.addPreciseReferenceFromBytes(
    bytes,
    fileName: fileName,
    type: type,
    preferSameOutfit: preferSameOutfit,
    strength: strength,
    fidelity: fidelity,
    replace: replace,
    switchToTab: switchToTab,
  );
  void mountPreciseReferences(
    List<NaiPreciseReference> refs, {
    bool replace = false,
    bool switchToTab = false,
  }) => workbench.mountPreciseReferences(
    refs,
    replace: replace,
    switchToTab: switchToTab,
  );
  Future<bool> sendImageToPreciseReference(
    NaiGeneratedImage image, {
    NaiPreciseRefType? type,
  }) => workbench.sendImageToPreciseReference(image, type: type);
  void updatePreciseReference(
    String id, {
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  }) => workbench.updatePreciseReference(
    id,
    type: type,
    preferSameOutfit: preferSameOutfit,
    strength: strength,
    fidelity: fidelity,
    enabled: enabled,
  );
  void removePreciseReference(String id) =>
      workbench.removePreciseReference(id);
  void clearPreciseReferences() => workbench.clearPreciseReferences();

  List<NaiVibeReference> get vibeReferences => workbench.vibeReferences;
  List<NaiVibeReference> get effectiveVibeReferences =>
      workbench.effectiveVibeReferences;
  int get effectiveVibeReferenceCount => workbench.effectiveVibeReferenceCount;
  bool get hasActiveReferenceGuide => workbench.hasActiveReferenceGuide;
  bool get normalizeVibeStrength => workbench.normalizeVibeStrength;
  bool isEncodingVibe(String id) => workbench.isEncodingVibe(id);
  void setNormalizeVibeStrength(bool value) =>
      workbench.setNormalizeVibeStrength(value);
  Future<int> importVibeReferencesFromFile({
    required String fileName,
    required Uint8List bytes,
    double? strength,
    double? informationExtracted,
    bool replace = false,
    bool switchToTab = false,
  }) => workbench.importVibeReferencesFromFile(
    fileName: fileName,
    bytes: bytes,
    strength: strength,
    informationExtracted: informationExtracted,
    replace: replace,
    switchToTab: switchToTab,
  );
  void mountVibeReferences(
    List<NaiVibeReference> vibes, {
    bool replace = false,
    bool switchToTab = false,
  }) => workbench.mountVibeReferences(
    vibes,
    replace: replace,
    switchToTab: switchToTab,
  );
  Future<bool> sendImageToVibeTransfer(NaiGeneratedImage image) =>
      workbench.sendImageToVibeTransfer(image);
  void updateVibeReference(
    String id, {
    double? strength,
    double? informationExtracted,
    bool? enabled,
  }) => workbench.updateVibeReference(
    id,
    strength: strength,
    informationExtracted: informationExtracted,
    enabled: enabled,
  );
  void cacheVibeEncoding({
    required String vibeId,
    required NaiModel model,
    required String encoding,
    required double informationExtracted,
  }) => workbench.cacheVibeEncoding(
    vibeId: vibeId,
    model: model,
    encoding: encoding,
    informationExtracted: informationExtracted,
  );
  Future<bool> encodeVibeReference(String id) =>
      workbench.encodeVibeReference(id);
  Future<bool> ensurePendingVibesEncoded() =>
      workbench.ensurePendingVibesEncoded();
  void removeVibeReference(String id) => workbench.removeVibeReference(id);
  void clearVibeReferences() => workbench.clearVibeReferences();

  NaiImg2ImgReference? get img2imgReference => workbench.img2imgReference;
  bool get hasEffectiveImg2Img => workbench.hasEffectiveImg2Img;
  ({int width, int height})? get img2imgTargetResolution =>
      workbench.img2imgTargetResolution;
  Future<bool> setImg2ImgReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    double? strength,
    double? noise,
    bool switchToTab = false,
  }) => workbench.setImg2ImgReferenceFromBytes(
    bytes,
    fileName: fileName,
    strength: strength,
    noise: noise,
    switchToTab: switchToTab,
  );
  Future<bool> sendImageToImg2Img(NaiGeneratedImage image) =>
      workbench.sendImageToImg2Img(image);
  void updateImg2ImgReference({
    double? strength,
    double? noise,
    bool? enabled,
  }) => workbench.updateImg2ImgReference(
    strength: strength,
    noise: noise,
    enabled: enabled,
  );
  void clearImg2ImgReference() => workbench.clearImg2ImgReference();
  void applyImg2ImgTargetResolution() =>
      workbench.applyImg2ImgTargetResolution();

  // ------------------------- 局部修复 (inpaint) -------------------------

  InpaintParams get inpaintParams => inpaint.params;
  bool get isExecutingInpaint => inpaint.isExecutingInpaint;
  bool get isExecutingAiEdit => inpaint.isExecutingAiEdit;
  InpaintTool get inpaintTool => inpaint.tool;
  bool get canUndoInpaintMask => inpaint.canUndoMask;
  bool get canRedoInpaintMask => inpaint.canRedoMask;
  ({String providerName, String modelName, String modelId})?
  get imageEditModelInfo => inpaint.imageEditModelInfo;
  Uint8List? get inpaintPreviewBytes => inpaint.previewBytes;
  NaiGeneratedImage? get inpaintSourceImage => inpaint.sourceImage;
  InpaintGeometry get inpaintGeometry => inpaint.geometry;
  void updateInpaintParams(InpaintParams newParams) =>
      inpaint.updateParams(newParams);
  void setInpaintMode(InpaintMode mode) => inpaint.setMode(mode);
  void setInpaintTool(InpaintTool tool) => inpaint.setTool(tool);
  void setInpaintSelectionRect(Rect? rect) => inpaint.setSelectionRect(rect);
  void setInpaintContextPadding(double padding) =>
      inpaint.setContextPadding(padding);
  void setInpaintStrength(double strength) => inpaint.setStrength(strength);
  void setInpaintNoise(double noise) => inpaint.setNoise(noise);
  void setInpaintBrushRadius(double radius) => inpaint.setBrushRadius(radius);
  void commitInpaintStroke(List<Offset> points, {bool erase = false}) =>
      inpaint.commitStroke(points, erase: erase);
  void undoInpaintMask() => inpaint.undoMask();
  void redoInpaintMask() => inpaint.redoMask();
  void clearInpaintMask() => inpaint.clearMask();
  void setInpaintCustomPrompt(String prompt) =>
      inpaint.setCustomPrompt(prompt);
  void setInpaintCustomNegativePrompt(String negPrompt) =>
      inpaint.setCustomNegativePrompt(negPrompt);
  void setInpaintUseMainPrompt(bool use) => inpaint.setUseMainPrompt(use);
  void setInpaintUseMainNegative(bool use) => inpaint.setUseMainNegative(use);
  void setInpaintCustomModel(NaiModel? model) => inpaint.setCustomModel(model);
  void setInpaintAiEditAspectRatio(String ratio) =>
      inpaint.setAiEditAspectRatio(ratio);
  void setInpaintAiEditResolution(String resolution) =>
      inpaint.setAiEditResolution(resolution);
  void setInpaintSourceImage(NaiGeneratedImage? img) =>
      inpaint.setSourceImage(img);
  void useAnnotationAsInpaintRect(ImageAnnotation annotation) =>
      inpaint.useAnnotationAsRect(annotation);
  void sendImageToInpaint(NaiGeneratedImage image) => inpaint.sendImage(image);
  Future<bool> sendBytesToInpaint(Uint8List bytes, {String? fileName}) =>
      inpaint.sendBytes(bytes, fileName: fileName);
  void sendAnnotationToInpaint(
    NaiGeneratedImage sourceImage,
    ImageAnnotation annotation,
  ) => inpaint.sendAnnotation(sourceImage, annotation);
  Future<void> executeInpaint() => inpaint.executeInpaint();
  Future<void> executeAiImageEdit() => inpaint.executeAiImageEdit();

  // ------------------------- 全域云同步 (cloudSync) -------------------------

  bool get isCloudSyncing => cloudSync.isSyncing || library.isSyncing;
  String? get cloudSyncStage => cloudSync.syncStage ?? library.syncStage;
  DateTime? get lastCloudSyncAt => cloudSync.lastSyncAt ?? library.lastSyncAt;
  CloudSyncResult? get lastCloudSyncResult => cloudSync.lastSyncResult;
  CloudSyncHealth? get lastCloudSyncHealth => cloudSync.lastHealth;
  String? get lastCloudSyncError => cloudSync.lastSyncError;
  CloudSyncConfig get cloudSyncConfig => cloudSync.syncConfig;
  Future<void> saveCloudSyncConfig(CloudSyncConfig cfg) =>
      cloudSync.saveConfig(cfg);
  Future<CloudSyncHealth> testCloudSyncConnection([
    CloudSyncConfig? overrideConfig,
  ]) => cloudSync.testConnection(overrideConfig);
  Future<CloudSyncPlan> previewCloudSync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  }) => cloudSync.previewSync(mode: mode, overrideConfig: overrideConfig);
  Future<CloudSyncResult> applyCloudSyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  }) => cloudSync.applySyncPlan(
    plan,
    resolutions: resolutions,
    conflictPolicy: conflictPolicy,
  );
  Future<CloudSyncResult> syncCloudData({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  }) => cloudSync.sync(mode: mode, overrideConfig: overrideConfig);
  Future<List<CloudSyncHistoryRecord>> loadCloudSyncHistory() =>
      cloudSync.loadHistory();
  Future<int> runCloudSyncGarbageCollection([CloudSyncConfig? overrideConfig]) =>
      cloudSync.runGarbageCollection(overrideConfig);

  // ------------------------- 词库与后台整理 (library / inboxOrganizer) -------------------------

  List<PromptComboEntry> get promptLibraryEntries => library.entries;
  List<PromptInboxItem> get promptInboxItems => library.inboxItems;
  PromptLibrarySortMode get promptLibrarySortMode => library.sortMode;
  Future<void> setPromptLibrarySortMode(PromptLibrarySortMode mode) =>
      library.setSortMode(mode);
  bool get isSyncingPromptLibrary => library.isSyncing;
  String? get promptSyncStage => library.syncStage;
  DateTime? get lastPromptSyncAt => library.lastSyncAt;
  PromptLibrarySyncResult? get lastPromptSyncResult => library.lastSyncResult;
  String? get lastPromptSyncError => library.lastSyncError;
  bool get isPromptAutoSyncEnabled => library.isAutoSyncEnabled;
  int get promptAutoSyncIntervalMinutes => library.autoSyncIntervalMinutes;
  PromptLibrarySyncConfig get promptLibrarySyncConfig => library.syncConfig;
  @visibleForTesting
  set promptAutoSyncDebounceDelayForTest(Duration delay) =>
      library.setAutoSyncDebounceDelay(delay);
  Future<void> loadPromptLibrary() => library.load();
  Future<PromptComboEntry> addPromptCombo(PromptComboEntry entry) =>
      library.addEntry(entry);
  Future<void> updatePromptCombo(PromptComboEntry entry) =>
      library.updateEntry(entry);
  Future<void> deletePromptCombo(String id) => library.deleteEntry(id);
  Future<int> assignPromptCombosToSeries(
    Iterable<String> entryIds,
    String seriesName,
  ) => library.assignEntriesToSeries(entryIds, seriesName);
  Future<int> renamePromptLibrarySeries(
    String oldSeriesName,
    String newSeriesName,
  ) => library.renameSeries(oldSeriesName, newSeriesName);
  Future<PromptInboxItem?> saveImageToPromptInbox(NaiGeneratedImage image) =>
      library.saveImageToInbox(image);
  Future<void> updatePromptInboxItem(PromptInboxItem item) =>
      library.updateInboxItem(item);
  Future<void> deletePromptInboxItem(String id) => library.deleteInboxItem(id);
  Future<int> deletePromptInboxItems(Iterable<String> ids) =>
      library.deleteInboxItems(ids);
  Future<void> clearPromptInbox() => library.clearInbox();
  Future<String?> savePromptPreviewFromBytes(
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'preview',
  }) => library.savePreviewFromBytes(
    bytes,
    extension: extension,
    prefix: prefix,
  );
  Future<String?> savePromptPreviewFromPath(String path) =>
      library.savePreviewFromPath(path);
  Uint8List? getCurrentCanvasImageBytes() =>
      library.getCurrentCanvasImageBytes();
  void applyPromptCombo(
    PromptComboEntry combo, {
    bool replace = false,
    bool asCharacter = false,
    bool asStyle = false,
  }) => library.applyCombo(
    combo,
    replace: replace,
    asCharacter: asCharacter,
    asStyle: asStyle,
  );
  Future<List<PromptLibraryPreciseRef>> snapshotWorkspacePreciseReferences() =>
      library.snapshotWorkspacePreciseReferences();
  Future<List<PromptLibraryVibeRef>> snapshotWorkspaceVibeReferences() =>
      library.snapshotWorkspaceVibeReferences();
  Future<({bool appliedPrompt, int appliedPreciseCount, int appliedVibeCount})>
  applyPromptComboSelective(
    PromptComboEntry combo, {
    bool applyPrompt = true,
    bool replacePrompt = false,
    bool asCharacter = false,
    bool asStyle = false,
    bool applyPreciseReferences = false,
    bool applyVibeReferences = false,
    bool replaceReferences = false,
    Set<String>? selectedPreciseRefIds,
    Set<String>? selectedVibeRefIds,
    bool switchToReferenceTab = false,
  }) => library.applyComboSelective(
    combo,
    applyPrompt: applyPrompt,
    replacePrompt: replacePrompt,
    asCharacter: asCharacter,
    asStyle: asStyle,
    applyPreciseReferences: applyPreciseReferences,
    applyVibeReferences: applyVibeReferences,
    replaceReferences: replaceReferences,
    selectedPreciseRefIds: selectedPreciseRefIds,
    selectedVibeRefIds: selectedVibeRefIds,
    switchToReferenceTab: switchToReferenceTab,
  );
  Future<String> exportPromptLibraryJson() => library.exportJson();
  Future<int> importPromptLibraryJson(
    String jsonStr, {
    bool replaceAll = false,
  }) => library.importJson(jsonStr, replaceAll: replaceAll);
  Future<void> savePromptSyncConfig(PromptLibrarySyncConfig syncConfig) =>
      library.saveSyncConfig(syncConfig);
  Future<PromptLibrarySyncHealth> testPromptLibrarySyncConnection([
    PromptLibrarySyncConfig? overrideConfig,
  ]) => library.testSyncConnection(overrideConfig);
  Future<PromptLibrarySyncResult> syncPromptLibrary({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    PromptLibrarySyncConfig? overrideConfig,
  }) => library.sync(mode: mode, overrideConfig: overrideConfig);

  bool get isOrganizingInbox => inboxOrganizer.isOrganizing;
  String? get inboxOrganizerStatus => inboxOrganizer.status;
  String? get inboxOrganizerModelLabel => inboxOrganizer.modelLabel;
  List<InboxOrganizerLogEntry> get inboxOrganizerLogs => inboxOrganizer.logs;
  String get inboxOrganizerLiveThoughts => inboxOrganizer.liveThoughts;
  String get inboxOrganizerLiveContent => inboxOrganizer.liveContent;
  bool get hasInboxOrganizerLogs => inboxOrganizer.hasLogs;
  String get inboxOrganizerProviderId => inboxOrganizer.providerId;
  String get inboxOrganizerModelId => inboxOrganizer.modelId;
  String get inboxOrganizerThinkingEffort => inboxOrganizer.thinkingEffort;
  bool get inboxAutoRerunPreview => inboxOrganizer.autoRerunPreview;
  List<String> get inboxOrganizerExcludedCategories =>
      inboxOrganizer.excludedCategories;
  String get inboxOrganizerPresetId => inboxOrganizer.presetId;
  String get inboxOrganizerCustomInstructions =>
      inboxOrganizer.customInstructions;
  ThinkingEffort? resolveInboxOrganizerThinkingEffort(
    LlmModelConfig modelCfg,
  ) => inboxOrganizer.resolveThinkingEffort(modelCfg);
  ({LlmProviderConfig provider, LlmModelConfig model, bool isFollowingMain})
  resolveInboxOrganizerModel() => inboxOrganizer.resolveModel();
  Future<void> updateInboxOrganizerSettings({
    String? providerId,
    String? modelId,
    String? thinkingEffort,
    bool? autoRerunPreview,
    List<String>? excludedCategories,
    String? presetId,
    String? customInstructions,
  }) => inboxOrganizer.updateSettings(
    providerId: providerId,
    modelId: modelId,
    thinkingEffort: thinkingEffort,
    autoRerunPreview: autoRerunPreview,
    excludedCategories: excludedCategories,
    presetId: presetId,
    customInstructions: customInstructions,
  );
  void clearInboxOrganizerLogs() => inboxOrganizer.clearLogs();
  Future<void> abortInboxOrganizer() => inboxOrganizer.abort();
  Future<void> startBackgroundInboxOrganizer({
    String? inboxItemId,
    LlmProvider? overrideProviderForTest,
    bool? overrideMultimodalForTest,
  }) => inboxOrganizer.start(
    inboxItemId: inboxItemId,
    overrideProviderForTest: overrideProviderForTest,
    overrideMultimodalForTest: overrideMultimodalForTest,
  );
}
