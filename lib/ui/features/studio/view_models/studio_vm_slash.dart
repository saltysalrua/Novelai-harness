part of 'studio_view_model.dart';

/// 斜杠指令分发（由 [SlashCommandDispatcher] 统一解析并执行已注册命令）
mixin _StudioSlashMixin on _StudioCore {
  Future<SlashDispatchResult> _handleSlashCommand(String command) =>
      SlashCommandDispatcher.dispatch(command, _StudioSlashHost(this));
}

class _StudioSlashHost implements SlashCommandHost {
  _StudioSlashHost(this._vm);

  final _StudioSlashMixin _vm;

  @override
  AppLocalizations get l10n => _vm.vmL10n;

  @override
  NaiGenerationParams get params => _vm._params;

  @override
  bool get isComfyUiMode => _vm.isComfyUiMode;

  @override
  List<AgentPreset> get presets => _vm.presets;

  @override
  List<Skill> get availableSkills => _vm.availableSkills;

  @override
  Skill? findSkill(String id) => _vm._skillRegistry.get(id);

  @override
  List<LlmProviderConfig> get llmProviders => _vm._config.llmProviders;

  @override
  LlmProviderConfig get activeLlmProvider => _vm._config.activeLlmProvider;

  @override
  ThinkingEffort get currentThinkingEffort => _vm._currentThinkingEffort;

  @override
  bool get hasProvider => _vm._harness.provider != null;

  @override
  bool get hasMessages => _vm._harness.messages.isNotEmpty;

  @override
  bool get canRetryLastTurn => _vm.chat.canRetryLastTurn;

  @override
  List<AgentMessage> get messages => _vm._harness.messages;

  @override
  List<AgentMessage> get activeUserSystemInstructions =>
      _vm._harness.activeUserSystemInstructions;

  @override
  Map<int, String> get contextNotes => _vm._harness.memory.notes;

  @override
  String? get currentSessionId => _vm.chat.currentSessionId;

  @override
  List<SessionInfo> get sessions => _vm.chat.sessions;

  @override
  NaiAccountInfo? get accountInfo => _vm._accountInfo;

  @override
  String? get errorMessage => _vm._errorMessage;

  @override
  NaiGeneratedImage? get selectedImage => _vm.canvas.selectedImage;

  @override
  bool get supportsRtxUpscale => _vm.supportsRtxUpscale;

  @override
  void addInfoMessage(String text) => _vm._harness.addInfoMessage(text);

  @override
  void addSystemInstruction(String text) =>
      _vm._harness.addSystemInstruction(text);

  @override
  int addContextNote(String text) {
    final id = _vm._harness.memory.addNote(text);
    _vm._harness.memoryChanged();
    return id;
  }

  @override
  bool deleteContextNote(int id) {
    final removed = _vm._harness.memory.deleteNote(id);
    if (removed) {
      _vm._harness.memoryChanged();
    }
    return removed;
  }

  @override
  void clearContextNotes() {
    _vm._harness.memory.clearNotes();
    _vm._harness.memoryChanged();
  }

  @override
  void grantSessionReference(String sessionId, String title) =>
      _vm.chat.grantSessionReference(sessionId, title);

  @override
  Future<void> refreshSessions() => _vm.chat.refreshSessions();

  @override
  void setStatusMessage(String? message) => _vm._statusMessage = message;

  @override
  void notifyView() {
    _vm.chat.notifyMessagesChanged();
    _vm._notifyShell();
  }

  @override
  void selectPreset(AgentPreset preset) => _vm.selectPreset(preset);

  @override
  void switchActiveProviderAndModel(String providerId, String modelId) =>
      (_vm as StudioViewModel).switchActiveProviderAndModel(
        providerId,
        modelId,
      );

  @override
  void setThinkingEffort(ThinkingEffort effort) =>
      (_vm as StudioViewModel).setThinkingEffort(effort);

  @override
  Future<CompactionEvent?> compactContext({bool force = false}) =>
      _vm._harness.compactContext(force: force);

  @override
  Future<void> createNewSession({String? title}) =>
      _vm.chat.createNewSession(title: title);

  @override
  Future<void> rewindToMessage(String messageId) async {
    await _vm.chat.rewindToMessage(messageId);
  }

  @override
  Future<void> retryLastTurn() => _vm.chat.retryLastTurn();

  @override
  Future<void> renameSession(String sessionId, String newTitle) =>
      _vm.chat.renameSession(sessionId, newTitle);

  @override
  Future<void> refreshAccountInfo() => _vm.refreshAccountInfo();

  @override
  Future<void> upscaleSelected() => _vm.upscaleSelected();

  @override
  Future<void> upscaleSelectedRtx() async {
    final img = _vm.canvas.selectedImage;
    if (img == null) return;
    await _vm.upscaleRtx(img);
  }

  @override
  void updateParams(NaiGenerationParams newParams) =>
      _vm.updateParams(newParams);

  @override
  Future<void> generateImage() => _vm.generateImage();
}
