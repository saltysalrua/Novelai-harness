import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/mcp/local_mcp_server.dart';
import 'package:novelai_harness/core/harness/mcp/local_mcp_server_models.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_manager.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider_factory.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart';
import 'package:novelai_harness/core/harness/tools/context_memory_tool.dart';
import 'package:novelai_harness/core/harness/tools/describe_tools_tool.dart';
import 'package:novelai_harness/core/harness/tools/load_skill_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/annotation_overlay_renderer.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/session_export_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/data/services/workspace/managed_subprocess_runner.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/services/workspace/workspace_project_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:novelai_harness/data/tools/ai_edit_image_tool.dart';
import 'package:novelai_harness/data/tools/annotation_tools.dart';
import 'package:novelai_harness/data/tools/anysearch_tools.dart';
import 'package:novelai_harness/data/tools/canvas_view_tool.dart';
import 'package:novelai_harness/data/tools/character_prompt_tools.dart';
import 'package:novelai_harness/data/tools/danbooru_search_tools.dart';
import 'package:novelai_harness/data/tools/novelai_inpaint_tool.dart';
import 'package:novelai_harness/data/tools/novelai_tools.dart';
import 'package:novelai_harness/data/tools/prompt_library_tools.dart';
import 'package:novelai_harness/data/tools/reference_guide_tools.dart';
import 'package:novelai_harness/data/tools/send_chat_image_tool.dart';
import 'package:novelai_harness/data/tools/studio_params_tool.dart';
import 'package:novelai_harness/data/tools/workspace_tools.dart';
import 'package:novelai_harness/ui/features/studio/view_models/board/board_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/library/prompt_library_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';

/// Harness 工具与 Provider 装配宿主接口：将庞大的工具闭包注册从
/// StudioViewModel / _StudioCore 私有作用域中彻底解耦。
abstract interface class StudioToolAssemblerHost {
  AppConfig get config;
  NaiGenerationParams get params;
  NaiAccountInfo? get accountInfo;
  bool get isComfyUiMode;
  bool get isViewingLatest;
  bool get isViewingGeneratingPreview;
  bool get isGenerating;
  ThinkingEffort get currentThinkingEffort;

  NovelAiRepository get repository;
  List<NaiGeneratedImage> get canvasGallery;
  ConfigService get configService;
  SkillRegistry get skillRegistry;
  SkillPackageService get skillPackageService;
  McpManager get mcpManager;
  ToolRegistry get toolRegistry;
  AgentHarness get harness;
  http.Client get llmHttpClient;
  LiveProgressController get liveProgressController;
  BoardController get board;
  PromptLibraryController get library;

  void setGenerating(bool value, {bool? followPreview});
  void updateParams(NaiGenerationParams newParams);
  void setCharacterPrompts(List<NaiCharacterPrompt> characters);
  void applySeedMutationBefore();
  void applySeedMutationAfter(int generatedSeed);
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  });
  void setSelectedImage(NaiGeneratedImage image);
  void recordImageGeneration(NaiGeneratedImage image, {String? source});
  Future<void> refreshAccountInfo({bool showError = false});
  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image);
  Future<bool> ensurePendingVibesEncoded();
  Future<List<String>?> presentQuestionsToUser(List<AgentQuestion> questions);
  Future<bool> confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  });
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  });
  Future<bool> confirmPaidAiEdit({
    required String providerName,
    required String modelId,
    required AiImageEditTask task,
    Duration? timeout,
    Future<void>? cancelSignal,
    bool cancelOnChatAbort = true,
  });
  Future<T> runExclusiveStudioAction<T>(Future<T> Function() action);
  WorkspaceShellExecutor get workspaceShellExecutor;
  Future<WorkspaceApprovalDecision> confirmWorkspaceCommand({
    required String command,
    required String workingDir,
    required WorkspaceCommandAnalysis analysis,
    required bool canRemember,
  });
  Future<void> rememberWorkspaceCommands(List<String> executables);
  void addPreciseReferenceFromBytes(
    Uint8List bytes, {
    String? fileName,
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool replace = false,
    bool switchToTab = false,
  });
  void updatePreciseReference(
    String id, {
    NaiPreciseRefType? type,
    bool? preferSameOutfit,
    double? strength,
    double? fidelity,
    bool? enabled,
  });
  void removePreciseReference(String id);
  void clearPreciseReferences();
  Future<int> importVibeReferencesFromFile({
    required String fileName,
    required Uint8List bytes,
    double? strength,
    double? informationExtracted,
    bool replace = false,
    bool switchToTab = false,
  });
  void updateVibeReference(
    String id, {
    double? strength,
    double? informationExtracted,
    bool? enabled,
  });
  void removeVibeReference(String id);
  void clearVibeReferences();
  void setNormalizeVibeStrength(bool value);
  List<ResolutionEntry> get favoriteResolutions;
  List<ResolutionEntry> get recentResolutions;
  Future<ResolutionEntry> upsertFavoriteResolution({
    required int width,
    required int height,
    String? label,
  });
  Future<bool> removeFavoriteResolution(int width, int height);
  Future<void> recordRecentResolution(int width, int height);
  Future<ReferencedSessionRecord?> readReferencedSession(String sessionId);
  void requestGlobalNotify();
}

class _PinnedWorkspaceRootState {
  ({String workspaceDirectory, String activeProject})? pinnedConfig;
  Future<String>? pinnedRootFuture;
  ManagedSubprocessCancellationToken? activeCancellationToken;

  void pin(String workspaceDirectory, String activeProject) {
    pinnedConfig = (
      workspaceDirectory: workspaceDirectory,
      activeProject: activeProject,
    );
    pinnedRootFuture = null;
    activeCancellationToken?.cancel();
    activeCancellationToken = ManagedSubprocessCancellationToken();
  }

  void abortRun() {
    activeCancellationToken?.cancel();
  }

  void clear() {
    pinnedConfig = null;
    pinnedRootFuture = null;
    activeCancellationToken?.cancel();
    activeCancellationToken = null;
  }
}

class _StudioGenerationRunState {
  bool wasViewingLatest = false;
}

class _ExclusiveStudioTool extends AgentTool {
  static final Object _runStateZoneKey = Object();

  static _StudioGenerationRunState? get currentRunState =>
      Zone.current[_runStateZoneKey] as _StudioGenerationRunState?;

  final AgentTool _inner;
  final Future<T> Function<T>(Future<T> Function() action) _runExclusive;

  _ExclusiveStudioTool(this._inner, this._runExclusive)
    : super(
        name: _inner.name,
        label: _inner.label,
        description: _inner.description,
        parameters: _inner.parameters,
        executionMode: _inner.executionMode,
      );

  @override
  Future<ToolResult> execute(String toolCallId, Map<String, dynamic> args) {
    return _runExclusive(
      () => runZoned(
        () => _inner.execute(toolCallId, args),
        zoneValues: <Object?, Object?>{
          _runStateZoneKey: _StudioGenerationRunState(),
        },
      ),
    );
  }
}

/// 纯装配器：负责同步技能注册表、构建并注册全部内置/自定义/MCP 工具、
/// 以及按配置重建主 LLM Provider 与后台压缩 Provider。
class StudioToolAssembler {
  const StudioToolAssembler._();

  static const Duration _mcpPaidApprovalTimeout = Duration(seconds: 60);

  static final Expando<_PinnedWorkspaceRootState> _pinnedRoots =
      Expando<_PinnedWorkspaceRootState>('StudioToolAssemblerPinnedWorkspace');

  static bool canCreateChatProvider(LlmProviderConfig provider) =>
      provider.apiKey.trim().isNotEmpty ||
      OpenAiCompatibleProvider.acceptsEmptyApiKey(provider.fullEndpointUrl);

  /// 构造内部 Agent 与本机 MCP Server 共用的 15 个核心创作/画布/词库/技能工具。
  /// 双方通过注入不同的多模态判定、参数权限、技能范围与付费审批回调保持严格边界隔离。
  static ({
    List<AgentTool> tools,
    void Function(NaiGeneratedImage image) onExportedToCanvas,
  })
  _buildSharedStudioTools(
    StudioToolAssemblerHost host, {
    required bool Function() isMultimodal,
    required bool Function(String key) canModifyParam,
    required Skill? Function(String name) skillResolver,
    required List<String> Function() availableSkillIds,
    required OnConfirmPaidGenerationCallback confirmPaidGeneration,
    required OnConfirmPaidUpscaleCallback confirmPaidUpscale,
    OnConfirmPaidAiEditCallback? confirmPaidAiEdit,
  }) {
    // Agent / MCP 生图、修复与编辑共用的进度与落图回调（运行态绑定到每次独占调用的 Zone）
    void captureViewingLatest() {
      final runState = _ExclusiveStudioTool.currentRunState;
      if (runState != null) {
        runState.wasViewingLatest = host.isViewingLatest;
      }
    }

    bool currentWasViewingLatest() =>
        _ExclusiveStudioTool.currentRunState?.wasViewingLatest ??
        host.isViewingLatest;

    void handleProgress(NaiStreamProgress progress) {
      if (progress.isFinal) {
        host.liveProgressController.complete();
      } else {
        if (!host.isGenerating) {
          host.setGenerating(true, followPreview: currentWasViewingLatest());
          host.requestGlobalNotify();
        }
        host.liveProgressController.updateFrame(
          previewBytes: progress.previewImage,
          currentStep: progress.currentStep,
          totalSteps: progress.totalSteps,
          progress: progress.progress,
        );
      }
    }

    void handleGenerated(
      NaiGeneratedImage image, {
      bool applySeedAfter = false,
      bool refreshAccount = false,
    }) {
      final shouldSelectNew = host.isGenerating
          ? host.isViewingGeneratingPreview
          : (currentWasViewingLatest() || host.isViewingLatest);
      host.setGenerating(false);
      host.liveProgressController.clear();
      host.applyGeneratedImage(image, wasViewingLatest: shouldSelectNew);
      if (applySeedAfter && host.params.seedTiming == NaiSeedTiming.after) {
        host.applySeedMutationAfter(image.seed);
      }
      host.requestGlobalNotify();
      if (refreshAccount) {
        unawaited(host.refreshAccountInfo());
      }
    }

    final tools = <AgentTool>[
      _ExclusiveStudioTool(
        NovelAiGenerateTool(
          repository: host.repository,
          configService: host.configService,
          getCurrentParams: () => host.params,
          onBeforeGenerate: () {
            captureViewingLatest();
            if (host.params.seedTiming == NaiSeedTiming.before) {
              host.applySeedMutationBefore();
              host.requestGlobalNotify();
            }
          },
          onProgress: handleProgress,
          onGenerated: (image) => handleGenerated(
            image,
            applySeedAfter: true,
            refreshAccount: true,
          ),
          onConfirmPaidGeneration: confirmPaidGeneration,
          getAccountInfo: () => host.accountInfo,
          ensureVibesEncoded: host.ensurePendingVibesEncoded,
        ),
        host.runExclusiveStudioAction,
      ),
      _ExclusiveStudioTool(
        NovelAiUpscaleTool(
          repository: host.repository,
          configService: host.configService,
          onUpscaled: (image) {
            host.recordImageGeneration(image, source: ImageGenSource.upscale);
            host.setSelectedImage(image);
            host.requestGlobalNotify();
          },
          getAccountInfo: () => host.accountInfo,
          onConfirmPaidUpscale: confirmPaidUpscale,
        ),
        host.runExclusiveStudioAction,
      ),
      _ExclusiveStudioTool(
        NovelAiInpaintTool(
          repository: host.repository,
          configService: host.configService,
          getCurrentParams: () => host.params,
          onBeforeGenerate: captureViewingLatest,
          onProgress: handleProgress,
          onGenerated: (image) => handleGenerated(image, refreshAccount: true),
          onConfirmPaidGeneration: confirmPaidGeneration,
          getAccountInfo: () => host.accountInfo,
        ),
        host.runExclusiveStudioAction,
      ),
      _ExclusiveStudioTool(
        AiEditImageTool(
          repository: host.repository,
          configService: host.configService,
          onBeforeGenerate: captureViewingLatest,
          onGenerated: handleGenerated,
          onConfirmPaidEdit: confirmPaidAiEdit,
        ),
        host.runExclusiveStudioAction,
      ),
      DanbooruTagsTool(
        suggestTool: NovelAiSuggestTagsTool(
          repository: host.repository,
          configService: host.configService,
        ),
      ),
      WebResearchTool(apiKeyGetter: () => host.config.anySearchApiKey),
      NovelAiAccountInfoTool(
        repository: host.repository,
        configService: host.configService,
      ),
      NovelAiGetStudioParamsTool(
        getCurrentParams: () => host.params,
        resolveEffectivePrompts: (params) => resolveStudioEffectivePrompts(
          params,
          isComfyUi: host.isComfyUiMode,
        ),
        getFavoriteResolutions: () => host.favoriteResolutions,
        getRecentResolutions: () => host.recentResolutions,
      ),
      NovelAiUpdateParamsTool(
        getCurrentParams: () => host.params,
        onUpdateParams: host.updateParams,
        permissionChecker: canModifyParam,
        getDefaultOpusFreeMode: () => host.config.opusFreeMode,
        getFavoriteResolutions: () => host.favoriteResolutions,
        onUpsertFavoriteResolution: host.upsertFavoriteResolution,
        onRemoveFavoriteResolution: host.removeFavoriteResolution,
        onRecordRecentResolution: host.recordRecentResolution,
      ),
      CharacterPromptsTool(
        getCharacterPrompts: () => host.params.characterPrompts,
        updateCharacterPrompts: host.setCharacterPrompts,
        getAiPosition: () => host.params.characterAiPosition,
        getCharacterLimit: () => host.params.model.maxCharacterPrompts,
        sanitizeText: (text) => host.params.textForAgent(text),
        onCustomPositionUsed: () {
          if (host.params.characterAiPosition) {
            host.updateParams(host.params.copyWith(characterAiPosition: false));
          }
        },
      ),
      ViewCanvasImageTool(
        getHistory: () => host.repository.history,
        loadImageBytes: host.repository.loadHistoryImageBytes,
        isModelMultimodal: isMultimodal,
        renderOverlay: renderImageWithCharacterOverlay,
      ),
      ImageAnnotationsTool(
        getHistory: () => host.repository.history,
        loadImageBytes: host.repository.loadHistoryImageBytes,
        isModelMultimodal: isMultimodal,
        renderOverlay: renderImageWithAnnotationOverlay,
        writeAnnotations: host.board.replaceImageAnnotations,
      ),
      PromptLibraryTool(
        getEntries: () => host.library.entries,
        addEntry: host.library.addEntry,
        addEntries: host.library.addEntries,
        updateEntry: host.library.updateEntry,
        updateEntries: host.library.updateEntries,
        deleteEntry: host.library.deleteEntry,
        deleteEntries: host.library.deleteEntries,
        getInboxItems: () => host.library.inboxItems,
        deleteInboxItems: host.library.deleteInboxItems,
        isModelMultimodal: isMultimodal,
        getHistory: () => host.repository.history,
        loadImageBytes: host.ensureImageLoaded,
        savePreviewBytes: host.library.savePreviewFromBytes,
        downscalePreview: downscalePreviewBytes,
        copyPreviewFromPath: host.library.savePreviewFromPath,
        getAllowedImageDirs: () => [host.config.saveDirectory],
        snapshotWorkspacePrecise:
            host.library.snapshotWorkspacePreciseReferences,
        snapshotWorkspaceVibe: host.library.snapshotWorkspaceVibeReferences,
        applyEntry: host.library.applyComboSelective,
        hybridSearch: host.library.searchEntriesHybrid,
      ),
      ReferenceGuidesTool(
        getCurrentParams: () => host.params,
        addPreciseReference: host.addPreciseReferenceFromBytes,
        updatePreciseReference: host.updatePreciseReference,
        removePreciseReference: host.removePreciseReference,
        clearPreciseReferences: host.clearPreciseReferences,
        importVibeFromBytes: host.importVibeReferencesFromFile,
        updateVibeReference: host.updateVibeReference,
        removeVibeReference: host.removeVibeReference,
        clearVibeReferences: host.clearVibeReferences,
        setNormalizeVibeStrength: host.setNormalizeVibeStrength,
        getHistory: () => host.repository.history,
        loadImageBytes: host.ensureImageLoaded,
        getLibraryEntries: () => host.library.entries,
        applyLibraryReferences:
            (
              entry, {
              bool includePrecise = true,
              bool includeVibe = true,
              bool replace = false,
              Set<String>? preciseRefIds,
              Set<String>? vibeRefIds,
            }) async {
              final outcome = await host.library.applyComboSelective(
                entry,
                applyPrompt: false,
                applyPreciseReferences: includePrecise,
                applyVibeReferences: includeVibe,
                replaceReferences: replace,
                selectedPreciseRefIds: preciseRefIds,
                selectedVibeRefIds: vibeRefIds,
              );
              return (
                appliedPreciseCount: outcome.appliedPreciseCount,
                appliedVibeCount: outcome.appliedVibeCount,
              );
            },
      ),
      LoadSkillTool(
        skillResolver: skillResolver,
        availableSkillIds: availableSkillIds,
        readResource: host.skillPackageService.readResource,
        isModelMultimodal: isMultimodal,
      ),
    ];

    return (tools: tools, onExportedToCanvas: handleGenerated);
  }

  /// 装配面向外部 Agent 的本机 MCP Server 工具集（排除内部聊天、高危终端与外部 MCP 防套娃）。
  /// 参数修改权限同步遵循当前激活预设的 `allowedModifiableParams` 白名单。
  static List<AgentTool> assembleLocalMcpTools(
    StudioToolAssemblerHost host, {
    required LocalMcpPaidPolicy Function() getPaidPolicy,
  }) {
    final shared = _buildSharedStudioTools(
      host,
      isMultimodal: () => true,
      canModifyParam: (key) =>
          host.harness.currentPreset.isParamModifiable(key),
      skillResolver: (name) => host.skillRegistry.get(name),
      availableSkillIds: () =>
          host.skillRegistry.getAll().map((s) => s.id).toList(),
      confirmPaidGeneration:
          ({required NaiGenerationParams params, required int estimatedCost}) =>
              switch (getPaidPolicy()) {
                LocalMcpPaidPolicy.ask => host.confirmPaidGeneration(
                  params: params,
                  estimatedCost: estimatedCost,
                  timeout: _mcpPaidApprovalTimeout,
                  cancelSignal: LocalMcpServer.currentCallCancelSignal,
                  cancelOnChatAbort: false,
                ),
                LocalMcpPaidPolicy.freeOnly => Future<bool>.value(false),
                LocalMcpPaidPolicy.allowPaid => Future<bool>.value(true),
              },
      confirmPaidUpscale:
          ({
            required int estimatedCost,
            required int inputWidth,
            required int inputHeight,
          }) => switch (getPaidPolicy()) {
            LocalMcpPaidPolicy.ask => host.confirmPaidUpscale(
              estimatedCost: estimatedCost,
              inputWidth: inputWidth,
              inputHeight: inputHeight,
              timeout: _mcpPaidApprovalTimeout,
              cancelSignal: LocalMcpServer.currentCallCancelSignal,
              cancelOnChatAbort: false,
            ),
            LocalMcpPaidPolicy.freeOnly => Future<bool>.value(false),
            LocalMcpPaidPolicy.allowPaid => Future<bool>.value(true),
          },
      confirmPaidAiEdit:
          ({
            required String providerName,
            required String modelId,
            required AiImageEditTask task,
          }) => switch (getPaidPolicy()) {
            LocalMcpPaidPolicy.ask => host.confirmPaidAiEdit(
              providerName: providerName,
              modelId: modelId,
              task: task,
              timeout: _mcpPaidApprovalTimeout,
              cancelSignal: LocalMcpServer.currentCallCancelSignal,
              cancelOnChatAbort: false,
            ),
            LocalMcpPaidPolicy.freeOnly => Future<bool>.value(false),
            LocalMcpPaidPolicy.allowPaid => Future<bool>.value(true),
          },
    );
    return List<AgentTool>.unmodifiable(shared.tools);
  }

  static void assemble(StudioToolAssemblerHost host) {
    final config = host.config;
    final harness = host.harness;
    final registry = host.toolRegistry;

    // 动态同步 SkillRegistry (先重置为内置，再注入最新自定义技能)
    host.skillRegistry.resetToBuiltin();
    host.skillRegistry.registerAll(config.customSkills);

    // 配置更换使旧后台快照失效，并避免继续沿用旧模型用量。
    harness.memoryChanged();

    final rootPin =
        _pinnedRoots[harness] ??
        (_pinnedRoots[harness] = _PinnedWorkspaceRootState());
    harness.onRunStarted = () {
      rootPin.pin(
        host.config.workspaceDirectory,
        host.config.workspaceActiveProject,
      );
    };
    harness.onRunAborted = rootPin.abortRun;
    harness.onRunEnded = rootPin.clear;
    if (!harness.isRunning) {
      rootPin.clear();
    }

    Future<String> resolveWorkspaceRoot() {
      if (harness.isRunning) {
        final cfg =
            rootPin.pinnedConfig ??
            (
              workspaceDirectory: host.config.workspaceDirectory,
              activeProject: host.config.workspaceActiveProject,
            );
        rootPin.pinnedConfig = cfg;
        return rootPin.pinnedRootFuture ??= WorkspaceProjectService.instance
            .resolveActiveProjectRoot(
              workspaceDirectory: cfg.workspaceDirectory,
              activeProject: cfg.activeProject,
            );
      }
      rootPin.clear();
      return WorkspaceProjectService.instance.resolveActiveProjectRoot(
        workspaceDirectory: host.config.workspaceDirectory,
        activeProject: host.config.workspaceActiveProject,
      );
    }

    // 重置工具注册表并注册全部内置工具
    registry.clear();
    registry.register(
      ContextMemoryTool(
        harness,
        onExportContext: (request) async {
          final workspaceRoot = await resolveWorkspaceRoot();
          return SessionExportService.saveContextToWorkspace(
            workspaceRoot: workspaceRoot,
            request: request,
          );
        },
        onPackAssets: (request) async {
          final workspaceRoot = await resolveWorkspaceRoot();
          final canvasImages = _selectCanvasImagesForBundle(
            host.canvasGallery,
            includeCanvasImages: request.includeCanvasImages,
            canvasLimit: request.canvasLimit,
            canvasImageIds: request.canvasImageIds,
          );
          return SessionExportService.saveAssetBundleToWorkspace(
            workspaceRoot: workspaceRoot,
            request: request,
            canvasImages: canvasImages,
            config: host.config,
            loadCanvasBytes: host.ensureImageLoaded,
          );
        },
        onReadSession: host.readReferencedSession,
      ),
    );

    final shared = _buildSharedStudioTools(
      host,
      isMultimodal: () =>
          host.config.activeLlmProvider.activeModel.isMultimodal,
      canModifyParam: (key) => harness.currentPreset.isParamModifiable(key),
      skillResolver: (name) {
        final skill = host.skillRegistry.get(name);
        if (skill == null) return null;
        return harness.currentPreset.enabledSkillIds.contains(skill.id)
            ? skill
            : null;
      },
      availableSkillIds: () => harness.currentPreset.enabledSkillIds.toList(),
      confirmPaidGeneration: host.confirmPaidGeneration,
      confirmPaidUpscale: host.confirmPaidUpscale,
    );
    registry.registerAll(shared.tools);

    registry.register(
      WorkspaceFilesTool(resolveWorkspaceRoot: resolveWorkspaceRoot),
    );
    registry.register(
      WorkspaceExecTool(
        shellExecutor: host.workspaceShellExecutor,
        getConfig: () => host.config,
        resolveWorkspaceRoot: resolveWorkspaceRoot,
        onConfirmCommand: host.confirmWorkspaceCommand,
        onRememberCommands: host.rememberWorkspaceCommands,
        getCancellationToken: () => rootPin.activeCancellationToken,
      ),
    );
    registry.register(
      WorkspaceMediaBridgeTool(
        repository: host.repository,
        configService: host.configService,
        getCurrentParams: () => host.params,
        isModelMultimodal: () =>
            host.config.activeLlmProvider.activeModel.isMultimodal,
        resolveWorkspaceRoot: resolveWorkspaceRoot,
        onExportedToCanvas: shared.onExportedToCanvas,
        shellExecutor: host.workspaceShellExecutor,
        getConfig: () => host.config,
        getChatMessages: () => host.harness.messages,
      ),
    );
    registry.register(
      SendChatImageTool(
        repository: host.repository,
        configService: host.configService,
        resolveWorkspaceRoot: resolveWorkspaceRoot,
        shellExecutor: host.workspaceShellExecutor,
        getConfig: () => host.config,
      ),
    );
    registry.register(AskUserTool(onAsk: host.presentQuestionsToUser));
    registry.register(
      RunPipelineTool(
        registry: registry,
        isToolAllowed: harness.isToolExecutionAllowed,
        isCancelled: () => harness.isRunCancelled,
      ),
    );
    registry.register(
      DescribeToolsTool(
        registry: registry,
        isToolAllowed: harness.isToolExecutionAllowed,
        onToolsDescribed: (described) {
          harness.mountSecondaryTools(described.map((t) => t.name));
        },
      ),
    );

    // 注册自定义扩展工具
    for (final customTool in config.customTools) {
      registry.register(customTool);
    }

    // 注册已连接的 MCP 工具
    for (final mcpTool in host.mcpManager.buildAgentTools(
      isModelMultimodal: () =>
          host.config.activeLlmProvider.activeModel.isMultimodal,
    )) {
      registry.register(mcpTool);
    }

    // 配置主 LLM Provider
    final activeLlm = config.activeLlmProvider;
    final activeModel = activeLlm.activeModel;
    harness.providerLabel = activeLlm.name.isNotEmpty
        ? activeLlm.name
        : activeLlm.id;
    harness.provider?.close();
    if (canCreateChatProvider(activeLlm)) {
      final supportsThinking = activeModel.supportsThinking;
      final isReasoningActive =
          supportsThinking && host.currentThinkingEffort != ThinkingEffort.none;

      harness.provider = LlmProviderFactory.create(
        baseUrl: activeLlm.fullEndpointUrl,
        apiKey: activeLlm.apiKey,
        model: activeModel.id,
        reasoning: isReasoningActive,
        thinkingEffort: supportsThinking ? host.currentThinkingEffort.id : null,
        thinkingParamFormat: activeLlm.thinkingParamFormat.id,
        cacheConfig: activeModel.cacheConfig,
        providerLabel: harness.providerLabel,
        supportsVision: activeModel.isMultimodal,
        promptToolUse: activeLlm.promptToolUse,
        streaming: activeLlm.streaming,
        client: host.llmHttpClient,
      );
    } else {
      harness.provider = null;
    }

    // 动态同步当前生效预设实例到 harness
    final targetPresetId = config.activePresetId;
    final activePreset = config.presets.firstWhere(
      (p) => p.id == targetPresetId,
      orElse: () => config.presets.firstWhere(
        (p) => p.id == harness.currentPreset.id,
        orElse: () => config.presets.isNotEmpty
            ? config.presets.first
            : BuiltinPresets.v5Architect,
      ),
    );
    harness.setPreset(activePreset);
    harness.compactToolSurface = true;
    harness.maxTurns = null;
    harness.maxRetryAttempts = config.agentMaxRetries.clamp(0, 20) + 1;
    harness.contextWindowTokens = activeModel.contextWindow;
    harness.compactionEnabled = config.agentCompactionEnabled;
    harness.backgroundCompactionEnabled = config.agentBackgroundCompaction;
    harness.persistentImages = config.agentPersistentImages;
    harness.retainedHistoryImages = config.agentRetainedHistoryImages;

    // 配置独立压缩模型 Provider
    harness.compactionProvider?.close();
    harness.compactionProvider = null;
    harness.compactionModelWindowTokens = activeModel.contextWindow;
    final summaryProvider = config.llmProviders
        .where((p) => p.id == config.compactionProviderId)
        .firstOrNull;
    final summaryModel = summaryProvider?.models
        .where((m) => m.id == config.compactionModelId)
        .firstOrNull;
    if (summaryProvider != null &&
        summaryModel != null &&
        canCreateChatProvider(summaryProvider)) {
      final compactionEffort = summaryModel.supportsThinking
          ? (summaryModel.supportsThinkingOff
                ? ThinkingEffort.none
                : summaryModel.defaultThinkingEffort)
          : null;
      harness.compactionProvider = LlmProviderFactory.create(
        baseUrl: summaryProvider.fullEndpointUrl,
        apiKey: summaryProvider.apiKey,
        model: summaryModel.id,
        reasoning:
            compactionEffort != null && compactionEffort != ThinkingEffort.none,
        thinkingEffort: compactionEffort?.id,
        thinkingParamFormat: summaryProvider.thinkingParamFormat.id,
        cacheConfig: summaryModel.cacheConfig,
        promptToolUse: summaryProvider.promptToolUse,
        streaming: summaryProvider.streaming,
        client: host.llmHttpClient,
      );
      harness.compactionModelWindowTokens = summaryModel.contextWindow;
    }
  }

  static List<NaiGeneratedImage> _selectCanvasImagesForBundle(
    List<NaiGeneratedImage> history, {
    required bool includeCanvasImages,
    int? canvasLimit,
    List<String>? canvasImageIds,
  }) {
    if (!includeCanvasImages || history.isEmpty) return const [];
    if (canvasImageIds != null) {
      final wanted = canvasImageIds.toSet();
      return history
          .where((img) => wanted.contains(img.id))
          .toList(growable: false);
    }
    if (canvasLimit != null && canvasLimit > 0) {
      return history.take(canvasLimit).toList(growable: false);
    }
    return history;
  }
}
