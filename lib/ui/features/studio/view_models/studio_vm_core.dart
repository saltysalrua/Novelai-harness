part of 'studio_view_model.dart';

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

  /// 实时生图预览流订阅 (在 StudioViewModel.dispose 与生成分部取消)
  // ignore: cancel_subscriptions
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
