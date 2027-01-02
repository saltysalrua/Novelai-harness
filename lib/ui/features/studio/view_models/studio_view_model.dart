import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/context_export_formatter.dart';
import 'package:novelai_harness/core/harness/mcp/local_mcp_server.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_manager.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart'
    show AgentQuestion;
import 'package:novelai_harness/core/harness/tools/context_memory_tool.dart'
    show ReferencedSessionRecord;
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/cloud_sync_service.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/services/danbooru_vector_index_service.dart';
import 'package:novelai_harness/data/services/local_file_picker_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart';
import 'package:novelai_harness/data/services/models_dev_catalog.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/palette_service.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/prompt_token_counter_service.dart';
import 'package:novelai_harness/data/services/rtx_upscale_service.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:novelai_harness/data/services/session_export_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_update_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/data/services/window_state_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_project_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart'
    show AppLocalizations, lookupAppLocalizations;
import 'package:novelai_harness/ui/core/app_controllers_sync.dart';
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/models/app_banner_models.dart';
import 'package:novelai_harness/ui/core/models/app_toast_tone.dart';
import 'package:novelai_harness/ui/core/pending_undo_registry.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/board/board_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_gallery_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_export_models.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/comfyui/comfyui_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/harness/studio_tool_assembler.dart';
import 'package:novelai_harness/ui/features/studio/view_models/inpaint/inpaint_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/layout/layout_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/library/inbox_organizer_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/library/prompt_library_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_dispatcher.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/cloud_sync_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/tag_search_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/workbench/workbench_controller.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';
import 'package:path/path.dart' as p;

export 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_gallery_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/chat/chat_export_models.dart';
export 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/comfyui/comfyui_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/inbox_organizer_models.dart';
export 'package:novelai_harness/ui/features/studio/view_models/inpaint/inpaint_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/layout/layout_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/library/inbox_organizer_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/library/prompt_library_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/sync/cloud_sync_controller.dart';
export 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';
export 'package:novelai_harness/ui/features/studio/view_models/workbench/workbench_controller.dart';

part 'studio_vm_core.dart';
part 'studio_vm_generation.dart';
part 'studio_vm_harness.dart';
part 'studio_vm_hosts.dart';
part 'studio_vm_slash.dart';

/// Studio 状态管理中枢 (MVVM)。
class StudioViewModel extends ChangeNotifier
    with
        SafeChangeNotifierMixin,
        _StudioCore,
        _StudioHarnessMixin,
        _StudioGenerationMixin,
        _StudioSlashMixin
    implements SettingsStudioHost {
  /// 公开入口在主类实现；本地 GPU 生命周期由生图分部管理。
  @override
  Future<void> upscaleRtx(NaiGeneratedImage image) {
    if (_isRtxUpscaling) return Future<void>.value();
    return _rtxOperation = _upscaleRtxImage(image);
  }

  StudioViewModel({
    ConfigService? configService,
    AppConfig? initialConfig,
    NovelAiRepository? repository,
    PromptLibraryService? promptLibraryService,
    PromptLibrarySyncService? promptLibrarySyncService,
    CloudSyncService? cloudSyncService,
    SkillPackageService? skillPackageService,
    LocalFilePickerService? filePickerService,
    MediaStoreService? mediaStoreService,
    DanbooruSearchService? danbooruSearchService,
    TagDictionaryService? tagDictionaryService,
    TagDictionaryUpdateService? tagDictionaryUpdateService,
    DanbooruVectorIndexService? danbooruVectorIndexService,
    WindowStateService? windowStateService,
    PromptTokenCounterService? promptTokenCounterService,
    PromptLibraryVectorService? promptLibraryVectorService,
    ModelsDevCatalog? modelsDevCatalog,
    PendingUndoRegistry? pendingUndoRegistry,
    PaletteService? paletteService,
    AppUiZoomController? uiZoomController,
    AppAccentController? accentController,
    TagSearchController? tagSearchController,
    WorkspaceShellExecutor? workspaceShellExecutor,
    String? sessionLogBaseDir,
  }) {
    _workspaceShellExecutor =
        workspaceShellExecutor ?? PlatformWorkspaceShellService();
    _filePickerService = filePickerService ?? LocalFilePickerService.instance;
    _configService = configService ?? ConfigService.instance;
    _mediaStoreService = mediaStoreService ?? MediaStoreService.instance;
    _danbooruSearchService =
        danbooruSearchService ?? DanbooruSearchService.instance;
    _tagDictionaryUpdateService =
        tagDictionaryUpdateService ?? TagDictionaryUpdateService.instance;
    _danbooruVectorIndexService =
        danbooruVectorIndexService ?? DanbooruVectorIndexService.instance;
    _windowStateService = windowStateService ?? WindowStateService.instance;
    _promptTokenCounterService =
        promptTokenCounterService ?? PromptTokenCounterService.instance;
    _promptLibraryVectorService =
        promptLibraryVectorService ?? PromptLibraryVectorService.instance;
    _modelsDevCatalog = modelsDevCatalog ?? ModelsDevCatalog.instance;
    _pendingUndoRegistry = pendingUndoRegistry ?? PendingUndoRegistry.instance;
    final resolvedTagDictionaryService =
        tagDictionaryService ?? TagDictionaryService.instance;
    final resolvedTagSearchController =
        tagSearchController ??
        TagSearchController(
          tagDictionaryService: resolvedTagDictionaryService,
          danbooruSearchService: _danbooruSearchService,
        );
    _initialConfig = initialConfig;
    if (initialConfig != null) {
      _config = initialConfig;
      _syncVmLocale();
    }
    _ownsRepository = repository == null;
    _repository = repository ?? NovelAiRepository();
    final resolvedLibraryService =
        promptLibraryService ?? PromptLibraryService.instance;
    _libraryService = resolvedLibraryService;
    _useLegacyLibrarySyncOnly =
        promptLibrarySyncService != null && cloudSyncService == null;
    final resolvedSyncService =
        promptLibrarySyncService ??
        (promptLibraryService == null
            ? PromptLibrarySyncService.instance
            : PromptLibrarySyncService(libraryService: resolvedLibraryService));
    final resolvedCloudSyncService =
        cloudSyncService ??
        (promptLibraryService == null
            ? CloudSyncService.instance
            : CloudSyncService(
                libraryService: resolvedLibraryService,
                legacyPromptSync: resolvedSyncService,
              ));
    _skillPackageService = skillPackageService ?? SkillPackageService();
    _mcpManager = McpManager(
      httpClient: _llmHttpClient,
      onStateChanged: () {
        if (!isAlive) return;
        _syncMcpToolsToRegistry();
        mcpStateNotifier.value++;
      },
    );
    _localMcpServer = LocalMcpServer(
      toolsProvider: () => _localMcpTools,
      sequentialExecutionGate: _runExclusiveStudioAction,
      onStateChanged: () {
        if (!isAlive) return;
        localMcpServerStateNotifier.value++;
      },
    );
    _sessionLogBaseDir = sessionLogBaseDir;
    _toolRegistry = ToolRegistry();
    _harness = AgentHarness(
      tools: _toolRegistry,
      skillRegistry: _skillRegistry,
      recorder: _sessionLog,
      initialPreset: BuiltinPresets.v5Architect,
    );
    _harness.onContextChanged = () {
      _sessionLog.saveContextState(_harness.exportContextState());
      chat.notifyMessagesChanged();
    };
    _harness.onMessagesUpdated = () {
      chat.notifyMessagesChanged();
    };
    _harness.onCompactionUsage = (usage, model) {
      final provider = _config.llmProviders
          .where((p) => p.id == _config.compactionProviderId)
          .firstOrNull;
      final label = _harness.compactionProvider == null
          ? (_harness.providerLabel ?? 'unknown')
          : (provider?.name ?? provider?.id ?? 'unknown');
      _usageLedger.record(
        key: 'compaction_${DateTime.now().microsecondsSinceEpoch}',
        provider: label,
        model: model,
        usage: usage,
      );
    };
    // 布局持久化独立领域控制器
    layout = LayoutController(
      host: _StudioLayoutHost(this),
      configService: _configService,
      uiZoomController: uiZoomController,
    );
    // ComfyUI 模式独立领域控制器
    comfyUi = ComfyUiController(
      host: _StudioComfyUiHost(this),
      repository: _repository,
    );
    // 工作台参数 / 多角色 / 参考引导独立领域控制器
    workbench = WorkbenchController(
      host: _StudioWorkbenchHost(this),
      configService: _configService,
      repository: _repository,
      canvasMode: canvasMode,
      tagSearchController: resolvedTagSearchController,
      promptTokenCounterService: _promptTokenCounterService,
    );
    // 词组合预设库与待整理区后台整理独立领域控制器
    library = PromptLibraryController(
      host: _StudioPromptLibraryHost(this),
      configService: _configService,
      libraryService: resolvedLibraryService,
      syncService: resolvedSyncService,
      syncChangeBus: _syncChangeBus,
      delegateAutoSyncToHost: !_useLegacyLibrarySyncOnly,
      tagDictionaryService: resolvedTagDictionaryService,
      vectorService: _promptLibraryVectorService,
    );
    // 全域云同步独立领域控制器（纯下游单向订阅 _syncChangeBus）
    cloudSync = CloudSyncController(
      host: _StudioCloudSyncHost(this),
      libraryService: resolvedLibraryService,
      syncService: resolvedCloudSyncService,
      syncChangeBus: _useLegacyLibrarySyncOnly ? null : _syncChangeBus,
    );
    inboxOrganizer = InboxOrganizerController(
      host: _StudioInboxOrganizerHost(this),
      library: library,
      repository: _repository,
      llmHttpClient: _llmHttpClient,
    );
    // 局部修复独立领域控制器
    inpaint = InpaintController(
      host: _StudioInpaintHost(this),
      repository: _repository,
      canvasMode: canvasMode,
    );
    // 大画布领域控制器
    board = BoardController(
      host: _StudioBoardHost(this),
      repository: _repository,
      canvasMode: canvasMode,
    );
    // 对话流与会话管理独立领域控制器
    chat = ChatSessionController(
      host: _StudioChatSessionHost(this),
      harness: _harness,
      sessionLog: _sessionLog,
      usageLedger: _usageLedger,
      configService: _configService,
      syncChangeBus: _syncChangeBus,
    );
    // 主画板选图、历史图库、自适应取色与水印导出独立领域控制器
    canvas = CanvasGalleryController(
      host: _StudioCanvasGalleryHost(this),
      repository: _repository,
      initialWatermarkConfig: _config.watermarkConfig,
      canvasMode: canvasMode,
      paletteService: paletteService,
      accentController: accentController,
      mediaStoreService: _mediaStoreService,
    );
  }

  /// 安卓公共图库导出钩子
  void _syncGalleryExportHook() {
    final mediaStore = _mediaStoreService;
    if (!mediaStore.isSupported || !_config.androidGalleryExport) {
      _repository.galleryExportFn = null;
      return;
    }
    final treeUri = _config.androidExportTreeUri;
    _repository.galleryExportFn = (bytes, relativePath) async {
      if (treeUri.isNotEmpty) {
        try {
          await mediaStore.saveImageToDirectory(bytes, treeUri, relativePath);
          return;
        } on MediaStoreException catch (error, stackTrace) {
          // 自选目录授权失效或写入失败：回退默认图库，保证成品始终可见
          DiagnosticLogger.logError(
            scope: 'StudioViewModel',
            operation: 'galleryExportToTreeFallback',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      final dir = p.dirname(relativePath);
      await mediaStore.saveImage(
        bytes,
        p.basename(relativePath),
        subDir: (dir == '.' || dir.isEmpty) ? 'NovelAI' : 'NovelAI/$dir',
      );
    };
  }

  // ------------------------- 初始化 -------------------------

  /// 初始化 Studio (分阶段并发恢复：先极速还原参数布局，再并行恢复会话/画板/词库/账本)
  Future<void> init() async {
    var storageDegraded = false;
    final preloadedConfig = _initialConfig;
    if (preloadedConfig != null) {
      _config = preloadedConfig;
    } else {
      try {
        _config = await _configService.loadConfig();
      } catch (_) {
        storageDegraded = true;
        try {
          _config = await _configService.loadConfigTolerant();
        } catch (_) {
          _config = const AppConfig();
        }
      }
    }
    if (!isAlive) return;

    canvas.syncWatermarkFromConfig(_config.watermarkConfig);
    _syncVmLocale();
    _danbooruSearchService.applyConfig(_config.semanticSearch);
    if (storageDegraded) {
      reportError(
        vmL10n.bootStorageFallbackBanner,
        source: AppNoticeSource.storage,
        level: AppNoticeLevel.warning,
        notify: false,
      );
    }
    final secretStoreWarning = _configService.secretStoreWarning;
    if (secretStoreWarning != null) {
      reportError(
        secretStoreWarning.message,
        source: AppNoticeSource.storage,
        level: AppNoticeLevel.warning,
        notify: false,
      );
    }
    _syncGalleryExportHook();

    // 阶段 1：单次读取全部布局、草稿与工作台参数，尽快呈现正确工作台骨架。
    final bootPrefs = await _configService.loadStudioBootPrefs(_config);
    if (!isAlive) return;

    layout.restoreLayout(
      splitLeftWidth: bootPrefs.splitLeftWidth,
      splitRightWidth: bootPrefs.splitRightWidth,
      sidebarActiveTab: bootPrefs.sidebarActiveTab,
      promptTabbedMode: bootPrefs.promptTabbedMode,
      promptActiveTab: bootPrefs.promptActiveTab,
      deckActiveTab: bootPrefs.deckActiveTab,
      canvasHistoryOpen: bootPrefs.canvasHistoryOpen,
      leftSidebarCollapsed: bootPrefs.leftSidebarCollapsed,
      resolutionRatioMpMode: bootPrefs.resolutionRatioMpMode,
      resolutionOpusFreeLocked: bootPrefs.resolutionOpusFreeLocked,
      promptStacked: bootPrefs.promptStacked,
      negativeStacked: bootPrefs.negativeStacked,
      promptTabbed: bootPrefs.promptTabbed,
      negativeTabbed: bootPrefs.negativeTabbed,
      prefixHeight: bootPrefs.prefixHeight,
      suffixHeight: bootPrefs.suffixHeight,
      characterPromptHeight: bootPrefs.characterPromptHeight,
      characterNegativeHeight: bootPrefs.characterNegativeHeight,
    );
    chat.restoreChatDraft(bootPrefs.chatDraft);
    _currentThinkingEffort =
        _config.activeLlmProvider.activeModel.defaultThinkingEffort;

    workbench.restoreParams(bootPrefs.generation);
    inpaint.restoreParams(bootPrefs.inpaint);
    _hasRestoredParameterState = true;

    // 参数时间轴基线：后续每轮对话发出前再各记一次快照，供回溯时回滚
    chat.resetParamJournal(_params);
    _harness.setPreset(_config.activePreset);
    _setupHarnessAndTools();
    notifyListeners();

    // 阶段 2：互不依赖的磁盘恢复任务全面并行，先到先渲染，打破串行瀑布。
    Future<void> restoreSessionAndLogs() async {
      try {
        final sessionDir = await SessionLogService.resolveBaseDir(
          baseDir: _sessionLogBaseDir,
        );
        final results = await Future.wait<Object?>([
          _sessionLog.initAndLoadLatest(
            baseDir: sessionDir,
            preferredSessionId: bootPrefs.activeSessionId,
          ),
          _usageLedger.init(baseDir: sessionDir),
          _notificationLog.init(baseDir: sessionDir),
        ]);
        if (!isAlive) return;
        _notifyNotificationChanged();

        final restored =
            results[0]
                as ({
                  SessionSnapshot? snapshot,
                  Map<String, Object?> contextState,
                });
        final snapshot = restored.snapshot;
        if (snapshot != null) {
          chat.restoreSessionSnapshot(snapshot, restored.contextState);
        }
        final resolvedSessionId = _sessionLog.currentSessionId;
        if (resolvedSessionId != null &&
            resolvedSessionId != bootPrefs.activeSessionId) {
          unawaited(_configService.saveActiveSessionId(resolvedSessionId));
        }
        _sessionLog.recordModelChange(
          _config.activeLlmProvider.id,
          _config.activeLlmProvider.activeModel.id,
        );
        _sessionLog.recordThinkingLevelChange(_currentThinkingEffort.id);
        notifyListeners();
      } catch (_) {
        if (!storageDegraded) rethrow;
      }
    }

    Future<void> restoreImageHistoryAndBoard() async {
      if (!_config.enableImagePersistence || _config.saveDirectory.isEmpty) {
        return;
      }
      final saveDir = _config.saveDirectory;
      await _repository.loadPersistedHistory(
        saveDir: saveDir,
        maxImages: _config.maxPersistentImages,
        includeThumbnails: false,
      );
      if (!isAlive) return;

      canvas.selectInitialHistoryImageIfEmpty();

      unawaited(
        _repository.loadHistoryThumbnails(
          saveDir: saveDir,
          onUpdated: canvas.notifyHistoryThumbnails,
          limit: NovelAiRepository.initialThumbnailPreloadCount,
        ),
      );

      // 恢复大画布布局 (节点位置尺寸/便利贴/连线/视口)
      final restoredBoard = await _repository.loadBoardLayout(saveDir: saveDir);
      if (isAlive &&
          restoredBoard != null &&
          (restoredBoard.imageNodes.isNotEmpty ||
              restoredBoard.noteNodes.isNotEmpty)) {
        board.restoreLayout(restoredBoard);
        notifyListeners();
      }
    }

    await Future.wait([
      restoreSessionAndLogs(),
      restoreImageHistoryAndBoard(),
      library.load(),
      cloudSync.loadState(),
    ]);
    if (!isAlive) return;

    notifyListeners();

    // 阶段 3：首屏内容全部到位后再启动后台网络查询与历史会话列表扫描。
    // 提示词分词器改为进入编辑界面时按需懒加载，不在冷启动预热。
    unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    unawaited(_syncLocalMcpServerOnStartup());
    unawaited(_promptAndroidStoragePermissionOnce());

    // 后台应用已安装的在线词库并按开关静默检查更新 (24 小时节流，不阻塞启动)
    if (!TagDictionaryUpdateService.shouldSkipStartupBackgroundSync) {
      unawaited(() async {
        await _tagDictionaryUpdateService.applyInstalledAtStartup();
        await _tagDictionaryUpdateService.maybeAutoUpdate(
          enabled: _config.enableTagDictionaryAutoUpdate,
        );
      }());
    }
    unawaited(_runStartupStorageHousekeeping(storageDegraded: storageDegraded));

    // 启动自动云同步调度器（已开启且已配置凭证时后台静默执行一次双向合并）
    if (_useLegacyLibrarySyncOnly) {
      library.reconfigureAutoSync(triggerImmediateIfEnabled: true);
    } else {
      cloudSync.reconfigureAutoSync(triggerImmediateIfEnabled: true);
    }

    // 历史会话列表与账号网络查询并行执行：首屏已完成渲染，此处等待仅确保 init() 完整收敛。
    await Future.wait([
      if (_sessionLog.isInitialized) chat.refreshSessions(),
      if (_config.novelAiKey.isNotEmpty) refreshAccountInfo(),
    ]);
  }

  /// 启动后非阻塞清理各服务异常中断残留的临时文件与孤儿资源
  Future<void> _runStartupStorageHousekeeping({
    required bool storageDegraded,
  }) async {
    final tasks = <Future<Object?>>[
      _danbooruVectorIndexService.cleanupStaleTempFiles(),
      if (_sessionLog.isInitialized) _sessionLog.cleanupStaleTempFiles(),
      if (_sessionLog.isInitialized) _sessionLog.pruneOrphanedAttachments(),
      if (supportsRtxUpscale) RtxUpscaleService.cleanupStaleTempDirs(),
      if (!storageDegraded)
        _skillPackageService.pruneOrphanedPackages(
          _config.customSkills
              .map((s) => s.packageId)
              .whereType<String>()
              .toSet(),
        ),
      if (!storageDegraded) _libraryService.cleanupStaleFiles(),
    ];
    await Future.wait(tasks.map((f) => f.catchError((Object _) => null)));
  }

  /// Android 首次启动时引导申请图片/存储运行时权限（非阻塞：拒绝仍可正常进入）。
  Future<void> _promptAndroidStoragePermissionOnce() async {
    final mediaStore = _mediaStoreService;
    if (!mediaStore.isSupported) return;
    try {
      if (await mediaStore.hasStoragePermission()) return;
      if (await _configService.hasPromptedAndroidStoragePermission()) return;
      await _configService.markAndroidStoragePermissionPrompted();
      await mediaStore.requestStoragePermission();
    } catch (e, st) {
      // 权限通道异常不阻塞工作台运行
      DiagnosticLogger.logError(
        scope: 'StudioViewModel',
        operation: 'promptAndroidStoragePermissionOnce',
        error: e,
        stackTrace: st,
      );
    }
  }

  // ------------------------- 配置 -------------------------

  void _syncVmLocale() {
    _vmLocale = switch (_config.localePreference) {
      AppLocalePreference.zh => const Locale('zh'),
      AppLocalePreference.en => const Locale('en'),
      AppLocalePreference.system => _resolveSystemLocale(),
    };
  }

  /// 解析 system 档位下的平台首选语言 (仅支持 zh/en，未知回退 zh)
  Locale _resolveSystemLocale() {
    final platform = PlatformDispatcher.instance.locale;
    final matched = AppLocalizations.supportedLocales
        .where((l) => l.languageCode == platform.languageCode)
        .firstOrNull;
    return matched ?? const Locale('zh');
  }

  static Map<String, String> _sortedStringMap(Map<String, String> input) {
    if (input.length <= 1) return input;
    final keys = input.keys.toList(growable: false)..sort();
    return {for (final k in keys) k: input[k]!};
  }

  static bool _jsonListChanged<T>(
    List<T> a,
    List<T> b,
    Map<String, dynamic> Function(T) toJson,
  ) {
    if (identical(a, b)) return false;
    if (a.length != b.length) return true;
    return jsonEncode(a.map(toJson).toList(growable: false)) !=
        jsonEncode(b.map(toJson).toList(growable: false));
  }

  @visibleForTesting
  static bool harnessConfigChanged(AppConfig old, AppConfig next) =>
      _harnessConfigChanged(old, next);

  static bool _harnessConfigChanged(AppConfig old, AppConfig next) {
    if (old.activeLlmProviderId != next.activeLlmProviderId ||
        old.activePresetId != next.activePresetId ||
        old.agentMaxRetries != next.agentMaxRetries ||
        old.agentCompactionEnabled != next.agentCompactionEnabled ||
        old.agentBackgroundCompaction != next.agentBackgroundCompaction ||
        old.agentPersistentImages != next.agentPersistentImages ||
        old.agentRetainedHistoryImages != next.agentRetainedHistoryImages ||
        old.compactionProviderId != next.compactionProviderId ||
        old.compactionModelId != next.compactionModelId) {
      return true;
    }
    return _jsonListChanged(
          old.llmProviders,
          next.llmProviders,
          (e) => {...e.toJson(), 'apiKey': e.apiKey},
        ) ||
        _jsonListChanged(old.presets, next.presets, (e) => e.toJson()) ||
        _jsonListChanged(
          old.customSkills,
          next.customSkills,
          (e) => e.toJson(),
        ) ||
        _jsonListChanged(old.customTools, next.customTools, (e) => e.toJson());
  }

  @visibleForTesting
  static bool mcpServersChanged(AppConfig old, AppConfig next) =>
      _mcpServersChanged(old, next);

  static bool _mcpServersChanged(AppConfig old, AppConfig next) =>
      _jsonListChanged(
        old.mcpServers,
        next.mcpServers,
        (e) => {
          ...e.toJson(),
          'headers': _sortedStringMap(e.headers),
          'env': _sortedStringMap(e.env),
        },
      );

  /// 快捷切换当前激活的 NovelAI API Key 并刷新点数与 V5 体力
  Future<void> switchNovelAiKey(String keyId) async {
    final keys = _config.effectiveNovelAiKeys;
    if (keys.isEmpty || !keys.any((k) => k.id == keyId)) return;
    if (_config.effectiveActiveNovelAiKeyId == keyId) {
      if (_accountInfo == null && _config.novelAiKey.trim().isNotEmpty) {
        await refreshAccountInfo(showError: true);
      }
      return;
    }
    _accountRefreshGuard.invalidate();
    await updateConfig(
      _config.copyWith(novelAiKeys: keys, activeNovelAiKeyId: keyId),
    );
  }

  /// 标记本机工作台导览已完成并单键落盘（不触发无关模型或工具重建）。
  Future<void> markStudioTourCompleted() async {
    if (_config.studioTourCompleted) return;
    _config = _config.copyWith(studioTourCompleted: true);
    _configSaveDebounce.cancel();
    _configDirty = false;
    _lastConfigSave = _configService.saveConfig(_config);
    try {
      await _lastConfigSave;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'StudioViewModel',
        operation: 'markStudioTourCompleted',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 保存全局配置
  @override
  Future<void> updateConfig(AppConfig newConfig) async {
    final oldConfig = _config;
    if (newConfig.saveDirectory != oldConfig.saveDirectory) {
      newConfig = newConfig.copyWith(
        saveDirectory: await _configService.resolveImageSaveDirectory(
          newConfig.saveDirectory,
        ),
      );
      if (!isAlive) return;
    }
    _config = newConfig;
    canvas.syncWatermarkFromConfig(newConfig.watermarkConfig);
    _syncGalleryExportHook();
    syncAppControllersFromConfig(newConfig);
    if (oldConfig.accentMode != newConfig.accentMode ||
        oldConfig.accentVariant != newConfig.accentVariant) {
      canvas.resetAdaptiveAccentCache();
    }
    _syncVmLocale();
    if (newConfig.comfyUiEnabled != oldConfig.comfyUiEnabled ||
        newConfig.comfyUiBaseUrl != oldConfig.comfyUiBaseUrl) {
      if (newConfig.comfyUiEnabled) {
        unawaited(comfyUi.refreshStatus());
      } else {
        comfyUi.resetDisconnectedState();
      }
    } else if (newConfig.comfyUiSampler != oldConfig.comfyUiSampler ||
        newConfig.comfyUiScheduler != oldConfig.comfyUiScheduler) {
      comfyUi.notifyConfigChanged();
    }
    if (newConfig.semanticSearch != oldConfig.semanticSearch) {
      _danbooruSearchService.applyConfig(newConfig.semanticSearch);
      if (newConfig.semanticSearch.isEmbeddingReady) {
        library.scheduleVectorSync();
      }
    }
    _applyChangedGenerationDefaults(oldConfig, newConfig);
    if (!listEquals(
          oldConfig.favoriteResolutions,
          newConfig.favoriteResolutions,
        ) ||
        !listEquals(oldConfig.recentResolutions, newConfig.recentResolutions) ||
        oldConfig.opusFreeMode != newConfig.opusFreeMode) {
      workbench.notifyConfigChanged();
    }
    notifyListeners();
    _configSaveDebounce.cancel();
    _configDirty = false;
    _lastConfigSave = _configService.saveConfig(newConfig);
    try {
      await _lastConfigSave;
    } on SecretStoreException catch (error) {
      if (!isAlive) return;
      reportError(
        error.message,
        source: AppNoticeSource.storage,
        level: AppNoticeLevel.warning,
      );
    }
    if (!isAlive) return;

    var needsPostSaveNotify = false;

    final oldActive = oldConfig.activeLlmProvider;
    final newActive = newConfig.activeLlmProvider;
    final llmChanged =
        oldActive.id != newActive.id ||
        oldActive.activeModelId != newActive.activeModelId;
    if (llmChanged) {
      _currentThinkingEffort = newActive.activeModel.defaultThinkingEffort;
      needsPostSaveNotify = true;
    } else {
      final normalizedEffort = newActive.activeModel.normalizeThinkingEffort(
        _currentThinkingEffort,
      );
      if (normalizedEffort != _currentThinkingEffort) {
        _currentThinkingEffort = normalizedEffort;
        needsPostSaveNotify = true;
      }
    }
    final harnessChanged = _harnessConfigChanged(oldConfig, newConfig);
    if (harnessChanged) {
      _setupHarnessAndTools();
      needsPostSaveNotify = true;
    }
    if (llmChanged || harnessChanged) {
      chat.notifyMessagesChanged();
    }
    if (_mcpServersChanged(oldConfig, newConfig)) {
      unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    }
    if (oldConfig.localMcpServer != newConfig.localMcpServer) {
      await updateLocalMcpServerConfig(newConfig.localMcpServer);
      if (!isAlive) return;
    }

    // 同步图片持久化状态与上限调整
    if (newConfig.enableImagePersistence != oldConfig.enableImagePersistence ||
        newConfig.maxPersistentImages != oldConfig.maxPersistentImages ||
        newConfig.saveDirectory != oldConfig.saveDirectory) {
      needsPostSaveNotify = true;
      if (newConfig.enableImagePersistence &&
          newConfig.saveDirectory.isNotEmpty) {
        if (_repository.history.isEmpty) {
          await _repository.loadPersistedHistory(
            saveDir: newConfig.saveDirectory,
            maxImages: newConfig.maxPersistentImages,
          );
          if (!isAlive) return;
          canvas.selectInitialHistoryImageIfEmpty();
        } else {
          await _repository.savePersistedHistory(
            saveDir: newConfig.saveDirectory,
            maxImages: newConfig.maxPersistentImages,
            enabled: true,
          );
          if (!isAlive) return;
        }
      } else {
        await _repository.trimHistory(
          maxImages: newConfig.maxPersistentImages,
          saveDir: newConfig.saveDirectory,
        );
        if (!isAlive) return;
        if (!newConfig.enableImagePersistence &&
            newConfig.saveDirectory.isNotEmpty) {
          board.discardLayout();
        }
      }
    }

    final oldKeysById = {
      for (final k in oldConfig.effectiveNovelAiKeys) k.id: k.apiKey.trim(),
    };
    final newKeysById = {
      for (final k in newConfig.effectiveNovelAiKeys) k.id: k.apiKey.trim(),
    };
    _accountInfoByKeyId.removeWhere(
      (id, _) =>
          !newKeysById.containsKey(id) || newKeysById[id] != oldKeysById[id],
    );
    _accountErrorByKeyId.removeWhere(
      (id, _) =>
          !newKeysById.containsKey(id) || newKeysById[id] != oldKeysById[id],
    );

    final keyChanged =
        oldConfig.novelAiKey.trim() != newConfig.novelAiKey.trim();
    if (keyChanged) {
      final nextActiveId = newConfig.effectiveActiveNovelAiKeyId;
      _accountInfo = nextActiveId.isNotEmpty
          ? _accountInfoByKeyId[nextActiveId]
          : null;
      needsPostSaveNotify = true;
    }

    if (needsPostSaveNotify) {
      notifyListeners();
    }

    if (keyChanged && _config.novelAiKey.trim().isNotEmpty) {
      await refreshAccountInfo(showError: true);
      if (!isAlive) return;
    }

    final cloudSyncConfigChanged =
        oldConfig.promptSyncEndpoint != newConfig.promptSyncEndpoint ||
        oldConfig.promptSyncToken != newConfig.promptSyncToken ||
        oldConfig.promptSyncNamespace != newConfig.promptSyncNamespace ||
        oldConfig.promptSyncAutoEnabled != newConfig.promptSyncAutoEnabled ||
        oldConfig.promptSyncAutoIntervalMinutes !=
            newConfig.promptSyncAutoIntervalMinutes ||
        !listEquals(
          oldConfig.cloudSyncEnabledScopes,
          newConfig.cloudSyncEnabledScopes,
        ) ||
        oldConfig.cloudSyncSecretsE2ee != newConfig.cloudSyncSecretsE2ee ||
        oldConfig.cloudSyncE2eePassphrase !=
            newConfig.cloudSyncE2eePassphrase ||
        oldConfig.cloudSyncIncludeSessionImages !=
            newConfig.cloudSyncIncludeSessionImages ||
        oldConfig.cloudSyncDailyRequestBudget !=
            newConfig.cloudSyncDailyRequestBudget;
    if (cloudSyncConfigChanged) {
      final justEnabled =
          !oldConfig.promptSyncAutoEnabled && newConfig.promptSyncAutoEnabled;
      if (_useLegacyLibrarySyncOnly) {
        library.reconfigureAutoSync(triggerImmediateIfEnabled: justEnabled);
      } else {
        cloudSync.reconfigureAutoSync(triggerImmediateIfEnabled: justEnabled);
      }
    } else {
      // 仅向底层总线发布配置脏信号；远端配置回写回声由 CloudSyncController 内部单向抑制。
      _syncChangeBus.markDirty(SyncChangeSource.config);
    }
  }

  /// 用户显式修改默认参数时应用改动项；保存主题等无关设置不能重置工作台。
  void _applyChangedGenerationDefaults(AppConfig old, AppConfig next) {
    if (old.defaultModel == next.defaultModel &&
        old.defaultSampler == next.defaultSampler &&
        old.defaultNoiseSchedule == next.defaultNoiseSchedule &&
        old.customWidth == next.customWidth &&
        old.customHeight == next.customHeight &&
        old.defaultSteps == next.defaultSteps &&
        old.defaultScale == next.defaultScale &&
        old.defaultCfgRescale == next.defaultCfgRescale &&
        old.negativePrompt == next.negativePrompt &&
        old.prefixPrompt == next.prefixPrompt &&
        old.suffixPrompt == next.suffixPrompt) {
      return;
    }
    updateParams(
      _params.copyWith(
        model: old.defaultModel != next.defaultModel ? next.defaultModel : null,
        sampler: old.defaultSampler != next.defaultSampler
            ? next.defaultSampler
            : null,
        noiseSchedule: old.defaultNoiseSchedule != next.defaultNoiseSchedule
            ? next.defaultNoiseSchedule
            : null,
        width: old.customWidth != next.customWidth ? next.customWidth : null,
        height: old.customHeight != next.customHeight
            ? next.customHeight
            : null,
        steps: old.defaultSteps != next.defaultSteps ? next.defaultSteps : null,
        scale: old.defaultScale != next.defaultScale ? next.defaultScale : null,
        cfgRescale: old.defaultCfgRescale != next.defaultCfgRescale
            ? next.defaultCfgRescale
            : null,
        negativePrompt: old.negativePrompt != next.negativePrompt
            ? next.negativePrompt
            : null,
        prefixPrompt: old.prefixPrompt != next.prefixPrompt
            ? next.prefixPrompt
            : null,
        suffixPrompt: old.suffixPrompt != next.suffixPrompt
            ? next.suffixPrompt
            : null,
      ),
    );
  }

  /// 关闭前冲刷工作台、布局、全局配置与对话日志，不能只 cancel 防抖计时器。
  Future<void> flushPendingSaves({bool waitForImageLoads = true}) async {
    await _pendingUndoRegistry.flushAll();
    if (_isRtxUpscaling) {
      _repository.cancelRtxUpscale();
      await _rtxOperation;
    }
    _repository.cancelPendingImageLoads();
    if (!_hasRestoredParameterState) return;

    final tasks = <Future<void>>[
      _skillWriteQueue,
      flushPendingParameterSave(),
      layout.flushPendingLayoutSave(),
      layout.flushPendingUiZoomSave(_config.uiZoom),
      chat.flushChatDraftIfDirty(),
      _flushPendingConfigSave(waitForLastSave: true),
    ];

    tasks.addAll([
      board.flushPendingSaves(),
      _configService.flushPendingWrites(),
      _sessionLog.flush(),
      _usageLedger.flush(),
      _notificationLog.flush(),
      if (waitForImageLoads) _repository.flushPendingImageLoads(),
    ]);

    await Future.wait(tasks);
  }

  /// 全部落盘成功后、真正销毁窗口前的资源回收：终止 MCP 子进程避免残留。
  Future<void> prepareForDestroy() async {
    await _pendingUndoRegistry.flushAll();
    await Future.wait([_mcpManager.dispose(), _localMcpServer.dispose()]);
  }

  /// 防抖保存全局配置 (避免滑块/高频拖拽频繁写盘)
  void _debounceSaveConfig() {
    _configDirty = true;
    _configSaveDebounce.schedule(() {
      _configDirty = false;
      final save = _configService.saveConfig(_config);
      _lastConfigSave = save.catchError((Object error, StackTrace stack) {
        _configDirty = true;
        DiagnosticLogger.logError(
          scope: 'StudioViewModel',
          operation: 'debounceSaveConfig',
          error: error,
          stackTrace: stack,
        );
      });
      _syncChangeBus.markDirty(SyncChangeSource.config);
    });
  }

  /// 切换 V5 Full 算力档位。
  void setEffort(NaiEffort effort) => workbench.setEffort(effort);

  /// 切换模型并跟随官方出厂默认值。
  void selectModel(NaiModel model) => workbench.selectModel(model);

  /// 仅应用选中的有效元数据；省略选项时保持原有全部回填行为。
  void applyMetadataToWorkbench(
    ImageMetadataResult metadata, {
    Set<MetadataImportField>? fields,
  }) => workbench.applyMetadataToWorkbench(metadata, fields: fields);

  /// 通过窗口状态服务关闭当前桌面窗口（落盘几何后销毁）。
  @override
  Future<void> closeWindow() => _windowStateService.closeWindow();

  // ------------------------- SettingsStudioHost 共享契约适配 -------------------------

  late final SettingsCloudSyncHost _settingsCloudSyncHost =
      _StudioSettingsCloudSyncHost(cloudSync);

  @override
  bool get isLeftSidebarCollapsed => layout.isLeftSidebarCollapsed;

  @override
  SettingsCloudSyncHost get settingsCloudSync => _settingsCloudSyncHost;

  @override
  Future<PromptLibraryVectorStats> getLibraryVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  }) => library.getVectorIndexStats(overrideConfig: overrideConfig);

  @override
  Future<PromptLibraryVectorSyncResult> syncLibraryVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    bool forceRebuild = false,
    void Function(int completed, int total)? onProgress,
  }) => library.syncVectorIndexNow(
    overrideConfig: overrideConfig,
    forceRebuild: forceRebuild,
    onProgress: onProgress,
  );

  @override
  int get discoveredMcpToolCount => discoveredMcpTools.length;

  @override
  SettingsMcpServerState settingsMcpServerState(String serverId) {
    final runtime = mcpServerState(serverId);
    return SettingsMcpServerState(
      serverId: runtime.serverId,
      status: switch (runtime.status) {
        McpConnectionStatus.disconnected =>
          SettingsMcpConnectionStatus.disconnected,
        McpConnectionStatus.connecting =>
          SettingsMcpConnectionStatus.connecting,
        McpConnectionStatus.connected => SettingsMcpConnectionStatus.connected,
        McpConnectionStatus.error => SettingsMcpConnectionStatus.error,
      },
      tools: [
        for (final t in runtime.tools)
          SettingsMcpToolSnapshot(
            exposedName: t.exposedName,
            description: t.description,
          ),
      ],
      errorMessage: runtime.errorMessage,
    );
  }

  @override
  SettingsLocalMcpState get settingsLocalMcpServerState {
    final runtime = localMcpServerState;
    return SettingsLocalMcpState(
      status: switch (runtime.status) {
        LocalMcpServerStatus.stopped => SettingsLocalMcpStatus.stopped,
        LocalMcpServerStatus.starting => SettingsLocalMcpStatus.starting,
        LocalMcpServerStatus.running => SettingsLocalMcpStatus.running,
        LocalMcpServerStatus.error => SettingsLocalMcpStatus.error,
      },
      boundPort: runtime.boundPort,
      totalRequests: runtime.totalRequests,
      lastToolCallName: runtime.lastToolCallName,
      errorMessage: runtime.errorMessage,
    );
  }

  static McpServerConfig _fromSettingsMcpInput(SettingsMcpServerInput input) =>
      McpServerConfig(
        id: input.id,
        name: input.name,
        transport: parseMcpTransportType(input.transportId),
        enabled: input.enabled,
        url: input.url,
        headers: input.headers,
        command: input.command,
        args: input.args,
        env: input.env,
        timeoutSeconds: input.timeoutSeconds,
      );

  @override
  Future<void> saveMcpServerInput(
    SettingsMcpServerInput server, {
    String? originalId,
  }) => saveMcpServer(_fromSettingsMcpInput(server), originalId: originalId);

  @override
  Future<int> importMcpServerInputs(List<SettingsMcpServerInput> incoming) =>
      importMcpServers(
        incoming.map(_fromSettingsMcpInput).toList(growable: false),
      );

  @override
  Future<void> updateLocalMcpServerPatch({
    int? port,
    String? paidPolicyStorage,
    List<String>? enabledTools,
  }) => updateLocalMcpServerConfig(
    localMcpServerConfig.copyWith(
      port: port,
      paidPolicy: paidPolicyStorage != null
          ? parseLocalMcpPaidPolicy(paidPolicyStorage)
          : null,
      enabledTools: enabledTools,
    ),
  );

  /// 绑定桌面窗口关闭/销毁前的生命周期钩子。
  void attachWindowLifecycle({
    required Future<void> Function() beforeClose,
    required Future<void> Function() beforeDestroy,
  }) {
    _windowStateService.beforeClose = beforeClose;
    _windowStateService.beforeDestroy = beforeDestroy;
  }

  /// 仅当当前钩子仍指向本视图回调时解绑，避免误清已切换的新实例。
  void detachWindowLifecycle({
    required Future<void> Function() beforeClose,
    required Future<void> Function() beforeDestroy,
  }) {
    if (_windowStateService.beforeClose == beforeClose) {
      _windowStateService.beforeClose = null;
    }
    if (_windowStateService.beforeDestroy == beforeDestroy) {
      _windowStateService.beforeDestroy = null;
    }
  }

  /// 内存告警或应用切后台时协调驱逐可重建的内存缓存与常驻向量 Worker。
  void evictMemoryCaches() {
    _promptTokenCounterService.evictAll();
    evictDecodedImageByteCache();
    _repository.evictImageCache();
    _promptLibraryVectorService.releaseMemoryCache();
    unawaited(_danbooruVectorIndexService.releaseMemoryCache());
  }

  @override
  void dispose() {
    markDisposed();
    _rtxDisposed = true;
    // 取消定时与订阅
    unawaited(_cancelGenerationStream?.call());
    _configSaveDebounce.dispose();
    // 按依赖拓扑：先销毁上层领域控制器与 Harness，再销毁底层共享客户端与仓储
    inboxOrganizer.dispose();
    cloudSync.dispose();
    board.dispose();
    inpaint.dispose();
    chat.dispose();
    canvas.dispose();
    workbench.dispose();
    comfyUi.dispose();
    library.dispose();
    layout.dispose();
    canvasMode.dispose();
    _syncChangeBus.dispose();
    _harness.dispose();
    unawaited(_mcpManager.dispose());
    unawaited(_localMcpServer.dispose());
    mcpStateNotifier.dispose();
    localMcpServerStateNotifier.dispose();
    notificationNotifier.dispose();
    _liveProgressController.dispose();
    bannerController.dispose();
    // 底层共享客户端与仓储最后关闭
    _llmHttpClient.close();
    if (_ownsRepository) {
      _repository.dispose();
    } else {
      _repository.cancelRtxUpscale();
    }
    unawaited(_sessionLog.flush());
    unawaited(_notificationLog.flush());
    unawaited(_usageLedger.flush());
    super.dispose();
  }
}

class _StudioSettingsCloudSyncHost implements SettingsCloudSyncHost {
  const _StudioSettingsCloudSyncHost(this._controller);

  final CloudSyncController _controller;

  @override
  bool get isSyncing => _controller.isSyncing;

  @override
  bool get isTesting => _controller.isTesting;

  @override
  bool get isCleaningUp => _controller.isCleaningUp;

  @override
  int get lastWorkerProtocolVersion => _controller.lastWorkerProtocolVersion;

  @override
  String? get syncStage => _controller.syncStage;

  @override
  DateTime? get lastSyncAt => _controller.lastSyncAt;

  @override
  CloudSyncResult? get lastSyncResult => _controller.lastSyncResult;

  @override
  int get dailyRequestsUsed => _controller.dailyRequestsUsed;

  @override
  int get pendingConflictCount => _controller.pendingConflictCount;

  @override
  bool get isAutoPausedByFailures => _controller.isAutoPausedByFailures;

  @override
  String? get lastSyncError => _controller.lastSyncError;

  @override
  CloudSyncWorkerVersionCheck get workerVersionCheck =>
      _controller.workerVersionCheck;

  @override
  int get remoteConfigApplyEpoch => _controller.remoteConfigApplyEpoch;

  @override
  List<CloudSyncHistoryRecord> get history => _controller.history;

  @override
  Future<List<CloudSyncHistoryRecord>> loadHistory() =>
      _controller.loadHistory();

  @override
  Future<void> saveConfig(CloudSyncConfig config) =>
      _controller.saveConfig(config);

  @override
  Future<CloudSyncHealth> testConnection([CloudSyncConfig? overrideConfig]) =>
      _controller.testConnection(overrideConfig);

  @override
  Future<int> runGarbageCollection([CloudSyncConfig? overrideConfig]) =>
      _controller.runGarbageCollection(overrideConfig);

  @override
  Future<CloudSyncPlan> previewSync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  }) => _controller.previewSync(mode: mode, overrideConfig: overrideConfig);

  @override
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  }) => _controller.applySyncPlan(
    plan,
    resolutions: resolutions,
    conflictPolicy: conflictPolicy,
  );

  @override
  ({String? scriptName, String? subdomain}) inferWorkerFromEndpoint(
    String endpoint,
  ) => _controller.inferWorkerFromEndpoint(endpoint);

  @override
  String generateWorkerSyncToken() => _controller.generateWorkerSyncToken();

  @override
  Future<CloudflareDeployProfile> loadDeployProfile() =>
      _controller.loadDeployProfile();

  @override
  Future<void> saveDeployProfile(CloudflareDeployProfile profile) =>
      _controller.saveDeployProfile(profile);

  @override
  Future<void> clearSavedDeployToken() => _controller.clearSavedDeployToken();

  @override
  Future<List<CloudflareAccountInfo>> fetchCloudflareAccounts(
    String apiToken,
  ) => _controller.fetchCloudflareAccounts(apiToken);

  @override
  Future<CloudflareAccountOverview> inspectCloudflareAccount({
    required String apiToken,
    required String accountId,
  }) => _controller.inspectCloudflareAccount(
    apiToken: apiToken,
    accountId: accountId,
  );

  @override
  Future<CloudflareWorkerDeployResult> upgradeCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    CloudSyncConfig? currentSyncConfig,
    bool allowDowngrade = false,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) => _controller.upgradeCloudflareWorker(
    apiToken: apiToken,
    accountId: accountId,
    scriptName: scriptName,
    currentSyncConfig: currentSyncConfig,
    allowDowngrade: allowDowngrade,
    onStage: onStage,
  );

  @override
  Future<CloudflareWorkerDeployResult> bootstrapCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    required String databaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    String namespace = 'default',
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) => _controller.bootstrapCloudflareWorker(
    apiToken: apiToken,
    accountId: accountId,
    scriptName: scriptName,
    syncToken: syncToken,
    databaseName: databaseName,
    existingDatabaseId: existingDatabaseId,
    registerSubdomain: registerSubdomain,
    namespace: namespace,
    onStage: onStage,
  );
}
