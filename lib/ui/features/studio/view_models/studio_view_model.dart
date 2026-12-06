import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../../../core/harness/agent_harness.dart';
import '../../../../core/harness/mcp/mcp_manager.dart';
import '../../../../core/harness/mcp/mcp_models.dart';
import '../../../../core/harness/presets/agent_preset.dart';
import '../../../../core/harness/providers/openai_provider.dart';
import '../../../../core/harness/skills/skills.dart';
import '../../../../core/harness/tools/agent_tool.dart';
import '../../../../core/harness/tools/ask_user_tool.dart' show AgentQuestion;
import '../../../core/locale/app_locale_controller.dart';
import '../../../core/theme/app_accent_controller.dart';
import '../../../core/theme/frame_rate_controller.dart';
import '../../../core/theme/theme_mode_controller.dart';
import '../../../core/theme/ui_zoom_controller.dart';
import '../../../../core/harness/types.dart';
import '../../../../data/models/novelai_models.dart';
import '../../../../data/models/prompt_library_models.dart';
import '../../../../data/models/skill_package.dart';
import '../../../../data/repositories/novelai_repository.dart';
import '../../../../data/services/anlas_calculator.dart';
import '../../../../data/services/cloud_sync_service.dart';
import '../../../../data/services/config_service.dart';
import '../../../../data/services/danbooru_search_service.dart';
import '../../../../data/services/media_store_service.dart';
import '../../../../data/services/notification_history_service.dart';
import '../../../../data/services/rtx_upscale_service.dart';
import '../../../../data/services/prompt_library_service.dart';
import '../../../../data/services/prompt_library_sync_service.dart';
import '../../../../data/services/prompt_library_vector_service.dart';
import '../../../../data/services/session_log_service.dart';
import '../../../../data/services/skill_package_service.dart';
import '../../../../data/services/tag_dictionary_update_service.dart';
import '../../../../data/services/usage_ledger_service.dart';
import '../../../../l10n/app_localizations.dart'
    show AppLocalizations, lookupAppLocalizations;
import '../../../core/widgets/app_toast.dart';
import 'board/board_controller.dart';
import 'canvas/canvas_gallery_controller.dart';
import 'canvas/canvas_mode_controller.dart';
import 'chat/chat_session_controller.dart';
import 'comfyui/comfyui_controller.dart';
import 'harness/studio_tool_assembler.dart';
import 'inpaint/inpaint_controller.dart';
import 'layout/layout_controller.dart';
import 'library/inbox_organizer_controller.dart';
import 'library/prompt_library_controller.dart';
import 'slash_command_dispatcher.dart';
import 'streaming_controllers.dart';
import 'sync/cloud_sync_controller.dart';
import 'sync/sync_change_bus.dart';
import 'workbench/workbench_controller.dart';

export 'canvas/canvas_gallery_controller.dart';
export 'canvas/canvas_mode_controller.dart';
export 'chat/chat_session_controller.dart';
export 'comfyui/comfyui_controller.dart';
export 'inbox_organizer_models.dart';
export 'inpaint/inpaint_controller.dart';
export 'layout/layout_controller.dart';
export 'library/inbox_organizer_controller.dart';
export 'library/prompt_library_controller.dart';
export 'sync/cloud_sync_controller.dart';
export 'sync/sync_change_bus.dart';
export 'workbench/workbench_controller.dart';

part 'studio_vm_generation.dart';
part 'studio_vm_harness.dart';
part 'studio_vm_hosts.dart';
part 'studio_vm_slash.dart';

/// 核心状态 Mixin：集中声明根协调器共享底座与各独立领域控制器引用。
///
/// 领域控制器架构（全部为独立 ChangeNotifier，按域隔离重建）：
/// - [layout]         布局持久化与 UI 缩放 ([LayoutController])
/// - [comfyUi]        ComfyUI Bridge 连接与队列出图 ([ComfyUiController])
/// - [workbench]      生图参数、多角色与精准参考/Vibe/图生图 ([WorkbenchController])
/// - [library]        词组合预设库、待整理区与旧版同步 ([PromptLibraryController])
/// - [cloudSync]      全域云同步 v2 ([CloudSyncController])
/// - [inboxOrganizer] 待整理区后台整理 Agent ([InboxOrganizerController])
/// - [inpaint]        局部修复与 AI 整图编辑 ([InpaintController])
/// - [board]          自由大画布与批注连线 ([BoardController])
/// - [chat]           对话流、会话管理、回溯与提问卡片 ([ChatSessionController])
/// - [canvas]         主画板选图、历史图库、自适应取色与水印导出 ([CanvasGalleryController])
mixin _StudioCore on ChangeNotifier {
  late final ConfigService _configService;
  late final NovelAiRepository _repository;
  late final bool _ownsRepository;
  late final SkillPackageService _skillPackageService;
  late final McpManager _mcpManager;
  final ValueNotifier<int> mcpStateNotifier = ValueNotifier<int>(0);
  Future<void> _skillWriteQueue = Future<void>.value();
  final SessionLogService _sessionLog = SessionLogService();
  final UsageLedgerService _usageLedger = UsageLedgerService();
  final NotificationHistoryService _notificationLog =
      NotificationHistoryService();
  final AppBannerController bannerController = AppBannerController();
  late final ToolRegistry _toolRegistry;
  late final AgentHarness _harness;
  final http.Client _llmHttpClient = http.Client();

  /// 底层互斥画布交互模式状态机 (零上层业务依赖，解耦 canvas/board/workbench/inpaint 互锁环)
  final CanvasModeController canvasMode = CanvasModeController();

  /// 底层可同步业务域脏信号总线 (零上层业务依赖，解耦 cloudSync 与 config/library/chat 反馈环)
  final SyncChangeBus _syncChangeBus = SyncChangeBus();

  /// 词组合预设库独立领域控制器 (独立 ChangeNotifier，隔离词库与工作台重建)
  late final PromptLibraryController library;

  /// 全域云同步独立领域控制器 (Cloudflare Workers + D1 v2)
  late final CloudSyncController cloudSync;
  late final bool _useLegacyLibrarySyncOnly;
  late final PromptLibraryService _libraryService;

  /// 待整理区后台整理 Agent 独立领域控制器
  late final InboxOrganizerController inboxOrganizer;

  /// 全域云同步状态独立通知器
  Listenable get cloudSyncNotifier => cloudSync;

  /// 词库条目列表独立通知器 (直接指向 [library])
  Listenable get promptLibraryNotifier => library;

  /// 待整理区后台整理实时日志通知器 (直接指向 [inboxOrganizer])
  Listenable get inboxOrganizerNotifier => inboxOrganizer;

  AppConfig _config = const AppConfig();

  /// 工作台参数、多角色与参考引导独立领域控制器
  late final WorkbenchController workbench;

  NaiGenerationParams get _params => workbench.params;

  /// VM 侧本地化取词入口
  Locale _vmLocale = const Locale('zh');
  AppLocalizations get vmL10n => lookupAppLocalizations(_vmLocale);

  NaiAccountInfo? _accountInfo;
  bool _isLoadingAccount = false;
  bool _isGenerating = false;
  bool _isRtxUpscaling = false;
  bool _rtxDisposed = false;
  Future<void>? _rtxOperation;
  bool get supportsRtxUpscale => _repository.supportsRtxUpscale;

  /// 宿主已 dispose。异步回调不得再 notifyListeners。
  bool _disposed = false;

  /// 生图/修复实时进度控制器：去噪预览帧与步数只驱动占位卡/缩略图/按钮局部刷新
  final LiveProgressController _liveProgressController =
      LiveProgressController();

  String? _statusMessage;
  String? _errorMessage;

  /// 局部修复 / AI 整图编辑独立领域控制器
  late final InpaintController inpaint;

  /// 修复执行中的中间帧预览通知器 (直接指向 [inpaint.previewNotifier])
  ValueNotifier<Uint8List?> get inpaintPreviewNotifier =>
      inpaint.previewNotifier;

  /// 布局持久化独立领域控制器
  late final LayoutController layout;

  /// ComfyUI 模式独立领域控制器
  late final ComfyUiController comfyUi;

  /// 对话流与会话管理独立领域控制器
  late final ChatSessionController chat;

  /// 主画板选图、历史图库、自适应取色与水印导出独立领域控制器
  late final CanvasGalleryController canvas;

  /// 自由大画布领域控制器
  late final BoardController board;

  /// 实时生图预览流订阅
  StreamSubscription<NaiStreamProgress>? _generationSubscription;

  ThinkingEffort _currentThinkingEffort = ThinkingEffort.high;

  /// 全局配置防抖保存计时器
  Timer? _configSaveDebounceTimer;

  /// 配置保存按调用顺序串行，旧快照不可晚到覆盖新值。
  Future<void> _lastConfigSave = Future<void>.value();
  bool _configDirty = false;
  bool _hasRestoredParameterState = false;
  late final AppConfig? _initialConfig;

  /// 测试注入用：会话日志根目录 (默认走系统 Documents/NovelAI_Sessions)
  late final String? _sessionLogBaseDir;

  // 动态注册中心
  final SkillRegistry _skillRegistry = SkillRegistry();

  // ------------------------- Getters -------------------------

  SkillRegistry get skillRegistry => _skillRegistry;
  List<Skill> get availableSkills => _skillRegistry.getAll();
  List<AgentTool> get availableTools => _toolRegistry.getAll();

  AppConfig get config => _config;
  NaiGenerationParams get params => _params;
  NaiAccountInfo? get accountInfo => _accountInfo;

  @visibleForTesting
  OpenAiCompatibleProvider? get providerForTesting =>
      _harness.provider is OpenAiCompatibleProvider
      ? _harness.provider as OpenAiCompatibleProvider
      : null;

  @visibleForTesting
  OpenAiCompatibleProvider? get compactionProviderForTesting =>
      _harness.compactionProvider is OpenAiCompatibleProvider
      ? _harness.compactionProvider as OpenAiCompatibleProvider
      : null;

  @visibleForTesting
  void setAccountInfoForTest(NaiAccountInfo? info) {
    _accountInfo = info;
    notifyListeners();
  }

  /// ComfyUI 模式开关
  bool get isComfyUiMode => _config.comfyUiEnabled;

  /// 当前工作台参数的预计 Anlas 消耗；ComfyUI 模式下恒为 0
  int get estimatedGenerationCost => isComfyUiMode
      ? 0
      : AnlasCalculator.estimateGenerationCost(
          params: _params,
          isOpus: _accountInfo?.isOpus ?? false,
          opusQuotaExhausted: _accountInfo?.v5QuotaExhausted ?? false,
        );
  bool get isLoadingAccount => _isLoadingAccount;
  bool get isGenerating => _isGenerating;

  /// 生图/修复实时进度控制器 (视图局部监听用)
  LiveProgressController get liveProgressController => _liveProgressController;

  List<AgentPreset> get presets =>
      _config.presets.isNotEmpty ? _config.presets : BuiltinPresets.all;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  List<AppNoticeRecord> get notificationHistory => _notificationLog.records;
  int get unreadNotificationCount => _notificationLog.unreadCount;

  /// 实时生图预览 Getters (委托 LiveProgressController)
  Uint8List? get livePreviewBytes => _liveProgressController.previewBytes;
  int get liveCurrentStep => _liveProgressController.currentStep;
  int get liveTotalSteps => _liveProgressController.totalSteps;
  double get liveProgress => _liveProgressController.progress;
  DateTime? get generationStartTime => _liveProgressController.startTime;

  ThinkingEffort get currentThinkingEffort => _currentThinkingEffort;

  /// Token 用量账本 (供设置页 Bill 页与统计使用)
  UsageLedgerService get usageLedger => _usageLedger;

  /// 将 "provider/model" 用量键中的供应商 id 映射为用户设定的供应商名称。
  String displayNameForModelKey(String key) {
    final slash = key.indexOf('/');
    if (slash <= 0) return key;
    final providerPart = key.substring(0, slash);
    for (final p in _config.llmProviders) {
      if (p.id == providerPart && p.name.isNotEmpty) {
        return '${p.name}${key.substring(slash)}';
      }
    }
    return key;
  }

  /// 按周期聚合账单 (供应商 id 自动映射为名称，同名行合并)
  BillSummary buildBillSummary(BillPeriod period) {
    final summary = _usageLedger.aggregate(period);
    if (summary.models.isEmpty) return summary;

    final merged = <String, BillModelUsage>{};
    var remapped = false;
    for (final row in summary.models) {
      final displayName = displayNameForModelKey(row.name);
      if (displayName != row.name) remapped = true;
      final existing = merged[displayName];
      merged[displayName] = BillModelUsage(
        name: displayName,
        requests: (existing?.requests ?? 0) + row.requests,
        usage: (existing?.usage ?? const TokenUsage()).add(row.usage),
      );
    }
    if (!remapped) return summary;

    final models = merged.values.toList()
      ..sort((a, b) => b.usage.total.compareTo(a.usage.total));
    return BillSummary(
      period: period,
      requests: summary.requests,
      usage: summary.usage,
      models: models,
    );
  }

  // ------------------------- 核心参数快捷入口 (转发至 workbench) -------------------------

  void updateParams(NaiGenerationParams newParams) =>
      workbench.updateParams(newParams);

  void _scheduleParameterSave() => workbench.scheduleParameterSave();

  Future<void> flushPendingParameterSave() =>
      workbench.flushPendingParameterSave();

  void updatePrompt(String prompt) => workbench.updatePrompt(prompt);

  void updateNegativePrompt(String negativePrompt) =>
      workbench.updateNegativePrompt(negativePrompt);

  void setSeedMode(NaiSeedMode mode) => workbench.setSeedMode(mode);

  void setSeedTiming(NaiSeedTiming timing) => workbench.setSeedTiming(timing);

  // ------------- 跨分部方法签名 (由各分部 Mixin 实现) -------------

  Future<void> updateConfig(AppConfig newConfig);
  void selectPreset(AgentPreset preset);
  Future<void> generateImage();
  Future<void> upscaleSelected();
  Future<void> upscaleRtx(NaiGeneratedImage image);
  Future<void> refreshAccountInfo({bool showError = false});

  String _noticeSourceTitle(AppNoticeSource source) => switch (source) {
    AppNoticeSource.generation => vmL10n.notificationSourceGeneration,
    AppNoticeSource.inpaint => vmL10n.notificationSourceInpaint,
    AppNoticeSource.agent => vmL10n.notificationSourceAgent,
    AppNoticeSource.account => vmL10n.notificationSourceAccount,
    AppNoticeSource.comfyUi => vmL10n.notificationSourceComfyUi,
    AppNoticeSource.storage => vmL10n.notificationSourceStorage,
    AppNoticeSource.system => vmL10n.notificationSourceSystem,
  };

  /// 统一上报错误/通知：同步更新最新 errorMessage、写入持久化历史，并推送右上角悬浮通知卡片。
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.system,
    AppNoticeLevel level = AppNoticeLevel.error,
    bool notify = true,
    Duration? autoDismiss = const Duration(seconds: 6),
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    _errorMessage = trimmed;
    final record = _notificationLog.record(
      message: trimmed,
      level: level,
      source: source,
    );
    final tone = switch (level) {
      AppNoticeLevel.error => AppToastTone.error,
      AppNoticeLevel.warning => AppToastTone.warning,
      AppNoticeLevel.info => AppToastTone.info,
    };
    bannerController.push(
      id: record.id,
      title: _noticeSourceTitle(source),
      message: trimmed,
      tone: tone,
      autoDismiss: autoDismiss,
    );
    if (notify) {
      notifyListeners();
    }
  }

  void markAllNotificationsRead() {
    if (_notificationLog.markAllRead()) {
      notifyListeners();
    }
  }

  void removeNotification(String id) {
    if (_notificationLog.remove(id)) {
      bannerController.dismiss(id);
      notifyListeners();
    }
  }

  void clearNotificationHistory() {
    final hadBanner = bannerController.items.isNotEmpty;
    final clearedLog = _notificationLog.clear();
    if (hadBanner) bannerController.clear();
    if (_errorMessage != null) _errorMessage = null;
    if (hadBanner || clearedLog) {
      notifyListeners();
    }
  }

  void clearError() {
    _errorMessage = null;
    bannerController.clear();
    notifyListeners();
  }
}

/// Studio 状态管理中枢 (MVVM)。
class StudioViewModel extends ChangeNotifier
    with
        _StudioCore,
        _StudioHarnessMixin,
        _StudioGenerationMixin,
        _StudioSlashMixin {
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
    String? sessionLogBaseDir,
  }) {
    _configService = configService ?? ConfigService.shared;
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
        if (_disposed) return;
        _syncMcpToolsToRegistry();
        mcpStateNotifier.value++;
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
    );
    // 词组合预设库与待整理区后台整理独立领域控制器
    library = PromptLibraryController(
      host: _StudioPromptLibraryHost(this),
      configService: _configService,
      libraryService: resolvedLibraryService,
      syncService: resolvedSyncService,
      syncChangeBus: _syncChangeBus,
      delegateAutoSyncToHost: !_useLegacyLibrarySyncOnly,
    );
    // 全域云同步独立领域控制器（纯下游单向订阅 _syncChangeBus）
    cloudSync = CloudSyncController(
      adapter: _StudioCloudSyncAdapter(this),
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
    );
  }

  /// 安卓公共图库导出钩子
  void _syncGalleryExportHook() {
    final mediaStore = MediaStoreService.instance;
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
        } on MediaStoreException {
          // 自选目录授权失效或写入失败：回退默认图库，保证成品始终可见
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
    if (_disposed) return;

    canvas.syncWatermarkFromConfig(_config.watermarkConfig);
    _syncVmLocale();
    DanbooruSearchService.instance.applyConfig(_config.semanticSearch);
    if (storageDegraded) {
      reportError(
        vmL10n.bootStorageFallbackBanner,
        source: AppNoticeSource.storage,
        level: AppNoticeLevel.warning,
        notify: false,
      );
    }
    _syncGalleryExportHook();

    // 阶段 1：单次读取全部布局、草稿与工作台参数，尽快呈现正确工作台骨架。
    final bootPrefs = await _configService.loadStudioBootPrefs(_config);
    if (_disposed) return;

    layout.restoreLayout(
      splitLeftWidth: bootPrefs.splitLeftWidth,
      splitRightWidth: bootPrefs.splitRightWidth,
      sidebarActiveTab: bootPrefs.sidebarActiveTab,
      promptTabbedMode: bootPrefs.promptTabbedMode,
      promptActiveTab: bootPrefs.promptActiveTab,
      deckActiveTab: bootPrefs.deckActiveTab,
      canvasHistoryOpen: bootPrefs.canvasHistoryOpen,
      leftSidebarCollapsed: bootPrefs.leftSidebarCollapsed,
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
          _sessionLog.initAndLoadLatest(baseDir: sessionDir),
          _usageLedger.init(baseDir: sessionDir),
          _notificationLog.init(baseDir: sessionDir),
        ]);
        if (_disposed) return;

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
      if (_disposed) return;

      canvas.selectInitialHistoryImageIfEmpty();

      unawaited(
        _repository.loadHistoryThumbnails(
          saveDir: saveDir,
          onUpdated: canvas.notifyHistoryThumbnails,
        ),
      );

      // 恢复大画布布局 (节点位置尺寸/便利贴/连线/视口)
      final restoredBoard = await _repository.loadBoardLayout(saveDir: saveDir);
      if (!_disposed &&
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
    if (_disposed) return;

    notifyListeners();

    // 阶段 3：首屏内容全部到位后再启动后台预热、网络查询与历史会话列表扫描。
    unawaited(workbench.precachePromptTokenizers());
    unawaited(_mcpManager.syncConfigs(_config.mcpServers));
    unawaited(_promptAndroidStoragePermissionOnce());

    // 后台应用已安装的在线词库并按开关静默检查更新 (24 小时节流，不阻塞启动)
    unawaited(() async {
      await TagDictionaryUpdateService.instance.applyInstalledAtStartup();
      await TagDictionaryUpdateService.instance.maybeAutoUpdate(
        enabled: _config.enableTagDictionaryAutoUpdate,
      );
    }());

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

  /// Android 首次启动时引导申请图片/存储运行时权限（非阻塞：拒绝仍可正常进入）。
  Future<void> _promptAndroidStoragePermissionOnce() async {
    final mediaStore = MediaStoreService.instance;
    if (!mediaStore.isSupported) return;
    try {
      if (await mediaStore.hasStoragePermission()) return;
      if (await _configService.hasPromptedAndroidStoragePermission()) return;
      await _configService.markAndroidStoragePermissionPrompted();
      await mediaStore.requestStoragePermission();
    } catch (_) {
      // 权限通道异常不阻塞工作台运行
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

  /// 安全广播：宿主已 dispose 时静默忽略，防止异步尾回调触发异常。
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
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

  static bool _harnessConfigChanged(AppConfig old, AppConfig next) {
    if (old.activeLlmProviderId != next.activeLlmProviderId ||
        old.activePresetId != next.activePresetId ||
        old.agentMaxTurns != next.agentMaxTurns ||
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
          (e) => e.toJson(),
        ) ||
        _jsonListChanged(old.presets, next.presets, (e) => e.toJson()) ||
        _jsonListChanged(
          old.customSkills,
          next.customSkills,
          (e) => e.toJson(),
        ) ||
        _jsonListChanged(old.customTools, next.customTools, (e) => e.toJson());
  }

  static bool _mcpServersChanged(AppConfig old, AppConfig next) =>
      _jsonListChanged(old.mcpServers, next.mcpServers, (e) => e.toJson());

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
      if (_disposed) return;
    }
    _config = newConfig;
    canvas.syncWatermarkFromConfig(newConfig.watermarkConfig);
    _syncGalleryExportHook();
    AppThemeModeController.instance.syncFromConfig(newConfig);
    AppAccentController.instance.syncFromConfig(newConfig);
    if (oldConfig.accentMode != newConfig.accentMode ||
        oldConfig.accentVariant != newConfig.accentVariant) {
      canvas.resetAdaptiveAccentCache();
    }
    AppLocaleController.instance.syncFromConfig(newConfig);
    _syncVmLocale();
    AppUiZoomController.instance.syncFromConfig(newConfig);
    AppFrameRateController.instance.syncFromConfig(newConfig);
    if (newConfig.comfyUiEnabled != oldConfig.comfyUiEnabled ||
        newConfig.comfyUiBaseUrl != oldConfig.comfyUiBaseUrl) {
      if (newConfig.comfyUiEnabled) {
        unawaited(comfyUi.refreshStatus());
      } else {
        comfyUi.resetDisconnectedState();
      }
    }
    if (newConfig.semanticSearch != oldConfig.semanticSearch) {
      DanbooruSearchService.instance.applyConfig(newConfig.semanticSearch);
      if (newConfig.semanticSearch.isEmbeddingReady) {
        library.scheduleVectorSync();
      }
    }
    _applyChangedGenerationDefaults(oldConfig, newConfig);
    notifyListeners();
    _configSaveDebounceTimer?.cancel();
    _configSaveDebounceTimer = null;
    _configDirty = false;
    _lastConfigSave = _configService.saveConfig(newConfig);
    await _lastConfigSave;
    if (_disposed) return;

    var needsPostSaveNotify = false;

    final oldActive = oldConfig.activeLlmProvider;
    final newActive = newConfig.activeLlmProvider;
    final llmChanged =
        oldActive.id != newActive.id ||
        oldActive.activeModelId != newActive.activeModelId;
    if (llmChanged) {
      _currentThinkingEffort = newActive.activeModel.defaultThinkingEffort;
      needsPostSaveNotify = true;
    }
    if (_harnessConfigChanged(oldConfig, newConfig)) {
      _setupHarnessAndTools();
      needsPostSaveNotify = true;
    }
    if (_mcpServersChanged(oldConfig, newConfig)) {
      unawaited(_mcpManager.syncConfigs(_config.mcpServers));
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
          if (_disposed) return;
          canvas.selectInitialHistoryImageIfEmpty();
        } else {
          await _repository.savePersistedHistory(
            saveDir: newConfig.saveDirectory,
            maxImages: newConfig.maxPersistentImages,
            enabled: true,
          );
          if (_disposed) return;
        }
      } else if (!newConfig.enableImagePersistence &&
          newConfig.saveDirectory.isNotEmpty) {
        board.discardLayout();
      }
    }

    final keyChanged =
        oldConfig.novelAiKey.trim() != newConfig.novelAiKey.trim();
    if (keyChanged) {
      _accountInfo = null;
      needsPostSaveNotify = true;
    }

    if (needsPostSaveNotify) {
      notifyListeners();
    }

    if (keyChanged && _config.novelAiKey.trim().isNotEmpty) {
      await refreshAccountInfo(showError: true);
      if (_disposed) return;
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
    ];

    final configTimer = _configSaveDebounceTimer;
    if (_configDirty || (configTimer != null && configTimer.isActive)) {
      configTimer?.cancel();
      _configSaveDebounceTimer = null;
      _configDirty = false;
      final save = _lastConfigSave
          .catchError((Object _) {})
          .then((_) => _configService.saveConfig(_config));
      _lastConfigSave = save.catchError((Object _) {
        _configDirty = true;
      });
      tasks.add(save);
    } else {
      tasks.add(_lastConfigSave);
    }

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
    await _mcpManager.dispose();
  }

  /// 防抖保存全局配置 (避免滑块/高频拖拽频繁写盘)
  void _debounceSaveConfig() {
    _configDirty = true;
    _configSaveDebounceTimer?.cancel();
    _configSaveDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _configDirty = false;
      final save = _configService.saveConfig(_config);
      _lastConfigSave = save.catchError((Object _) {
        _configDirty = true;
      });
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

  void clearStatus() {
    _statusMessage = null;
    notifyListeners();
  }

  /// 领域控制器宿主回调专用：借用全局广播刷新 UI。
  void _notifyFromBoard() {
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rtxDisposed = true;
    // 取消定时与订阅
    _generationSubscription?.cancel();
    _configSaveDebounceTimer?.cancel();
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
    mcpStateNotifier.dispose();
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
