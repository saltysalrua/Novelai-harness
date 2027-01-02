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
mixin _StudioCore on SafeChangeNotifierMixin {
  late final ConfigService _configService;
  late final NovelAiRepository _repository;
  late final bool _ownsRepository;
  late final SkillPackageService _skillPackageService;
  late final LocalFilePickerService _filePickerService;
  late final MediaStoreService _mediaStoreService;
  late final DanbooruSearchService _danbooruSearchService;
  late final TagDictionaryUpdateService _tagDictionaryUpdateService;
  late final DanbooruVectorIndexService _danbooruVectorIndexService;
  late final WindowStateService _windowStateService;
  late final PromptTokenCounterService _promptTokenCounterService;
  late final PromptLibraryVectorService _promptLibraryVectorService;
  late final ModelsDevCatalog _modelsDevCatalog;
  late final PendingUndoRegistry _pendingUndoRegistry;
  late final McpManager _mcpManager;
  late final LocalMcpServer _localMcpServer;
  List<AgentTool> _localMcpTools = const [];
  late final WorkspaceShellExecutor _workspaceShellExecutor;
  static final Object _exclusiveStudioActionZoneKey = Object();
  Future<void> _studioActionQueue = Future<void>.value();

  /// 串行化共享画板/工作台生成类动作（手动生图、内部 Agent 工具、本机 MCP 工具），
  /// 并对同一调用链内的嵌套进入保持 Zone 可重入，避免死锁。
  Future<T> _runExclusiveStudioAction<T>(Future<T> Function() action) {
    if (identical(Zone.current[_exclusiveStudioActionZoneKey], this)) {
      return action();
    }
    final task = _studioActionQueue.then((_) {
      if (!isAlive) throw StateError('StudioViewModel disposed');
      return runZoned(
        action,
        zoneValues: <Object?, Object?>{_exclusiveStudioActionZoneKey: this},
      );
    });
    _studioActionQueue = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'StudioViewModel',
          operation: 'exclusiveStudioAction',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    return task;
  }

  /// 领域控制器与斜杠宿主回调专用：触发工作台壳层广播刷新 UI。
  void _notifyShell() {
    notifyListeners();
  }

  Future<PickedFilePayload?> pickLocalFile({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool loadBytes = true,
  }) => _filePickerService.pickFile(
    type: type,
    allowedExtensions: allowedExtensions,
    loadBytes: loadBytes,
  );

  Future<List<PickedFilePayload>> pickLocalFiles({
    PickedFileKind type = PickedFileKind.custom,
    List<String>? allowedExtensions,
    bool allowMultiple = true,
    bool loadBytes = true,
  }) => _filePickerService.pickFiles(
    type: type,
    allowedExtensions: allowedExtensions,
    allowMultiple: allowMultiple,
    loadBytes: loadBytes,
  );

  Future<String?> pickLocalDirectory({String? dialogTitle}) =>
      _filePickerService.pickDirectory(dialogTitle: dialogTitle);

  Future<String?> saveLocalFileBytes({
    required String fileName,
    required Uint8List bytes,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) => _filePickerService.saveFileBytes(
    fileName: fileName,
    bytes: bytes,
    allowedExtensions: allowedExtensions,
    dialogTitle: dialogTitle,
  );

  Future<Uint8List?> readLocalFileBytes(String path) =>
      _filePickerService.readFileBytes(path);

  /// 将用户在对话输入栏选择的本地文件（静态图 / GIF 动图 / MP4 等视频 / 文本与代码文件）
  /// 统一归一化为视觉附件或文本文件附件。
  Future<({AgentMessageImage? image, AgentMessageFile? file, String? error})>
  processPickedChatAttachment(PickedFilePayload picked) async {
    final name = picked.name.trim().isNotEmpty
        ? picked.name.trim()
        : (picked.path != null ? p.basename(picked.path!) : 'attachment');
    final path = picked.path;

    if (WorkspaceMediaService.isVideoPath(name)) {
      try {
        final stagedSourcePath = await _filePickerService
            .stageChatAttachmentSource(
              sourcePath: path,
              bytes: picked.bytes,
              fileName: name,
            );
        const mediaService = WorkspaceMediaService();
        final workspaceRoot = await WorkspaceProjectService.instance
            .resolveActiveProjectRoot(
              workspaceDirectory: _config.workspaceDirectory,
              activeProject: _config.workspaceActiveProject,
            );
        final WorkspaceMediaInspectionResult inspected;
        final inspectPath =
            (stagedSourcePath != null && stagedSourcePath.isNotEmpty)
            ? stagedSourcePath
            : path;
        if (inspectPath != null && inspectPath.isNotEmpty) {
          inspected = await mediaService.inspectMediaFile(
            filePath: inspectPath,
            workspaceRoot: workspaceRoot,
            maxFrames: 6,
            shellExecutor: _workspaceShellExecutor,
            androidDistro: _config.androidLinuxDistro,
          );
        } else {
          final bytes = picked.bytes;
          if (bytes == null || bytes.isEmpty) {
            return (
              image: null,
              file: null,
              error: vmL10n.chatAttachmentParseFailedNotice,
            );
          }
          inspected = await mediaService.inspectVideoBytes(
            bytes: bytes,
            fileName: name,
            workspaceRoot: workspaceRoot,
            maxFrames: 6,
            shellExecutor: _workspaceShellExecutor,
            androidDistro: _config.androidLinuxDistro,
          );
        }
        final board = inspected.storyboard;
        if (board == null || board.bytes.isEmpty) {
          return (
            image: null,
            file: null,
            error: vmL10n.chatAttachmentParseFailedNotice,
          );
        }
        final dur = inspected.durationSec > 0
            ? ' · ${inspected.durationSec.toStringAsFixed(1)}s'
            : '';
        final dim = inspected.width > 0 && inspected.height > 0
            ? '${inspected.width}x${inspected.height}'
            : '';
        final metaParts = <String>[
          if (dim.isNotEmpty) dim,
          '${inspected.frames.length} 帧$dur',
        ];
        final image = await AgentMessageImage.fromBytesAsync(
          bytes: board.bytes,
          mimeType: board.mimeType,
          fileName: name,
          mediaKind: 'video_storyboard',
          sourceFilePath: stagedSourcePath ?? path,
          caption: '$name (${metaParts.join(', ')})',
        );
        return (image: image, file: null, error: null);
      } catch (e) {
        return (image: null, file: null, error: '$e');
      }
    }

    final Uint8List? rawBytes;
    if (picked.bytes != null && picked.bytes!.isNotEmpty) {
      rawBytes = picked.bytes;
    } else if (path != null && path.isNotEmpty) {
      rawBytes = await _filePickerService.readFileBytes(path);
    } else {
      rawBytes = null;
    }
    if (rawBytes == null || rawBytes.isEmpty) {
      return (
        image: null,
        file: null,
        error: vmL10n.chatAttachmentParseFailedNotice,
      );
    }

    final looksLikeImage =
        WorkspaceMediaService.isImagePath(name) ||
        detectSupportedImageMimeType(rawBytes, allowBmp: true) != null;
    if (looksLikeImage) {
      final stagedSourcePath = await _filePickerService
          .stageChatAttachmentSource(
            sourcePath: path,
            bytes: rawBytes,
            fileName: name,
          );
      final image = await processImageAttachment(
        rawBytes,
        fileName: name,
        sourceFilePath: stagedSourcePath ?? path,
      );
      if (image == null) {
        return (
          image: null,
          file: null,
          error: vmL10n.chatImageParseFailedNotice,
        );
      }
      return (image: image, file: null, error: null);
    }

    final textFile = processTextFileAttachment(
      fileName: name,
      rawBytes: rawBytes,
    );
    if (textFile == null) {
      return (
        image: null,
        file: null,
        error: vmL10n.chatAttachmentUnsupportedNotice,
      );
    }
    return (image: null, file: textFile, error: null);
  }

  /// 处理剪贴板粘贴的图片：既压缩视觉预览图，又暂存无损原图以供工作区 `import_from_chat` 读取。
  Future<AgentMessageImage?> processPastedChatImage(Uint8List rawBytes) async {
    if (rawBytes.isEmpty) return null;
    final detected = detectSupportedImageMimeType(rawBytes, allowBmp: true);
    final ext = detected != null ? imageExtensionFromMimeType(detected) : 'png';
    final fileName = 'pasted_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final stagedSourcePath = await _filePickerService.stageChatAttachmentSource(
      bytes: rawBytes,
      fileName: fileName,
    );
    return processImageAttachment(
      rawBytes,
      fileName: fileName,
      sourceFilePath: stagedSourcePath,
    );
  }

  /// 下载/保存聊天区媒体附件（静态图、GIF 或 MP4 等真实视频），严格保留真实文件后缀。
  Future<String?> saveChatMediaAttachment(AgentMessageImage image) =>
      saveChatMediaPayload(
        mimeType: image.mimeType,
        fileName: image.fileName,
        mediaKind: image.mediaKind,
        sourceFilePath: image.sourceFilePath,
        loadBytes: image.loadBytes,
      );

  /// 通用聊天媒体保存入口（解耦 UI 载荷与 `core/harness` 模型）。
  Future<String?> saveChatMediaPayload({
    required String mimeType,
    String? fileName,
    String? mediaKind,
    String? sourceFilePath,
    required Future<Uint8List> Function() loadBytes,
  }) async {
    final sourcePath = sourceFilePath?.trim();
    final hasSourceFile =
        sourcePath != null &&
        sourcePath.isNotEmpty &&
        await _filePickerService.fileExists(sourcePath);

    Uint8List? bytes;
    String? diskSourcePath;
    if (hasSourceFile) {
      diskSourcePath = sourcePath;
    } else {
      final loaded = await loadBytes();
      if (loaded.isEmpty) return null;
      bytes = loaded;
    }

    final resolvedName = _resolveChatMediaDownloadName(
      mimeType: mimeType,
      fileName: fileName,
      mediaKind: mediaKind,
      diskSourcePath: diskSourcePath,
      bytes: bytes,
    );

    if (_mediaStoreService.isSupported) {
      final treeUri = _config.androidExportTreeUri;
      if (treeUri.isNotEmpty) {
        try {
          return await _mediaStoreService.saveFileToDirectory(
            bytes: diskSourcePath == null ? bytes : null,
            sourcePath: diskSourcePath,
            treeUri: treeUri,
            relativePath: resolvedName,
          );
        } on MediaStoreException catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'StudioViewModel',
            operation: 'saveChatMediaToTree',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      try {
        return await _mediaStoreService.saveMediaFile(
          bytes: diskSourcePath == null ? bytes : null,
          sourcePath: diskSourcePath,
          fileName: resolvedName,
          subDir: 'NovelAI',
        );
      } on MediaStoreException catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'StudioViewModel',
          operation: 'saveChatMediaToMediaStore',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    final fileBytes =
        bytes ??
        (diskSourcePath != null
            ? await _filePickerService.readFileBytes(diskSourcePath)
            : null);
    if (fileBytes == null || fileBytes.isEmpty) return null;
    final ext = p.extension(resolvedName).replaceFirst('.', '');
    return _filePickerService.saveFileBytes(
      fileName: resolvedName,
      bytes: fileBytes,
      allowedExtensions: ext.isNotEmpty ? [ext] : null,
    );
  }

  /// 打开聊天区视频附件：Android 调起内置原生全屏播放器，桌面端调起系统默认视频播放器。
  Future<bool> openChatMediaVideoPath(
    String? rawSourcePath, {
    String? title,
  }) async {
    final sourcePath = rawSourcePath?.trim();
    if (sourcePath == null ||
        sourcePath.isEmpty ||
        !await _filePickerService.fileExists(sourcePath)) {
      return false;
    }
    if (_mediaStoreService.isSupported) {
      return _mediaStoreService.openVideoPlayer(
        sourcePath,
        title: (title != null && title.trim().isNotEmpty)
            ? title.trim()
            : p.basename(sourcePath),
      );
    }
    return _filePickerService.openLocalFileInSystemApp(sourcePath);
  }

  /// 使用外部系统应用打开聊天区视频/媒体原文件（Android 经 FileProvider 唤起系统选择器）。
  Future<bool> openChatMediaExternalPath(String? rawSourcePath) async {
    final sourcePath = rawSourcePath?.trim();
    if (sourcePath == null ||
        sourcePath.isEmpty ||
        !await _filePickerService.fileExists(sourcePath)) {
      return false;
    }
    if (_mediaStoreService.isSupported) {
      return _mediaStoreService.openFileExternal(sourcePath);
    }
    return _filePickerService.openLocalFileInSystemApp(sourcePath);
  }

  static String _resolveChatMediaDownloadName({
    required String mimeType,
    String? fileName,
    String? mediaKind,
    String? diskSourcePath,
    Uint8List? bytes,
  }) {
    final rawName = fileName?.trim() ?? '';
    final sourceBase = (diskSourcePath != null && diskSourcePath.isNotEmpty)
        ? p.basename(diskSourcePath)
        : '';
    final candidate = rawName.isNotEmpty ? rawName : sourceBase;
    final sanitized = candidate
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .trim();

    String ext = '';
    if (diskSourcePath != null && diskSourcePath.isNotEmpty) {
      ext = p.extension(diskSourcePath).toLowerCase();
    }
    if (ext.isEmpty && sanitized.isNotEmpty) {
      ext = p.extension(sanitized).toLowerCase();
    }
    if (ext.isEmpty && bytes != null && bytes.isNotEmpty) {
      final detected = detectSupportedImageMimeType(bytes, allowBmp: true);
      if (detected != null) {
        ext = '.${imageExtensionFromMimeType(detected)}';
      }
    }
    if (ext.isEmpty) {
      ext = mediaKind == 'video'
          ? '.mp4'
          : '.${imageExtensionFromMimeType(mimeType)}';
    }

    if (sanitized.isEmpty) {
      return 'chat_media_${DateTime.now().millisecondsSinceEpoch}$ext';
    }
    final existingExt = p.extension(sanitized).toLowerCase();
    if (existingExt.isEmpty) {
      return '$sanitized$ext';
    }
    // 防止出现原文件实际为视频/GIF 却被旧字段套上 .png 的情况
    if (diskSourcePath != null &&
        existingExt != ext &&
        WorkspaceMediaService.isVideoPath(diskSourcePath)) {
      return '${p.basenameWithoutExtension(sanitized)}$ext';
    }
    return sanitized;
  }

  Future<String> stageClipboardTempPng(Uint8List bytes, {required bool raw}) =>
      _filePickerService.stageClipboardTempPng(bytes, raw: raw);
  final ValueNotifier<int> mcpStateNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> localMcpServerStateNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> notificationNotifier = ValueNotifier<int>(0);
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

  /// 待整理区后台整理粗粒度状态通知器（运行态、状态文案、模型名、有无日志）
  Listenable get inboxOrganizerStatusNotifier =>
      inboxOrganizer.statusListenable;

  /// 待整理区后台整理已提交日志列表通知器
  Listenable get inboxOrganizerLogsNotifier => inboxOrganizer.logsListenable;

  /// 待整理区后台整理实时流式增量通知器（60ms 节流）
  Listenable get inboxOrganizerLiveStreamNotifier =>
      inboxOrganizer.liveStreamListenable;

  AppConfig _config = const AppConfig();

  /// 工作台参数、多角色与参考引导独立领域控制器
  late final WorkbenchController workbench;

  NaiGenerationParams get _params => workbench.params;

  /// VM 侧本地化取词入口
  Locale _vmLocale = const Locale('zh');
  AppLocalizations get vmL10n => lookupAppLocalizations(_vmLocale);

  NaiAccountInfo? _accountInfo;
  bool _isLoadingAccount = false;
  final AsyncRequestGuard _accountRefreshGuard = AsyncRequestGuard();
  final Map<String, NaiAccountInfo> _accountInfoByKeyId = {};
  final Map<String, String> _accountErrorByKeyId = {};
  bool _isRefreshingAllAccounts = false;
  final AsyncRequestGuard _refreshAllAccountsGuard = AsyncRequestGuard();
  bool _isGenerating = false;
  bool _isRtxUpscaling = false;
  bool _rtxDisposed = false;
  Future<void>? _rtxOperation;
  bool get supportsRtxUpscale => _repository.supportsRtxUpscale;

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

  /// 中止当前预览流，并等待该次订阅完成清理，之后才允许下一次生成。
  Future<void> Function()? _cancelGenerationStream;

  ThinkingEffort _currentThinkingEffort = ThinkingEffort.high;

  /// 全局配置防抖保存计时器
  late final DebouncedAction _configSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
  );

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
  NaiAccountInfo? accountInfoForKey(String keyId) => _accountInfoByKeyId[keyId];
  String? accountErrorForKey(String keyId) => _accountErrorByKeyId[keyId];
  bool get isRefreshingAllAccounts => _isRefreshingAllAccounts;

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

  /// 导览演示用临时 ComfyUI 模式覆盖（仅内存生效，不落盘、不发网络请求）
  bool? _tourComfyUiModeOverride;

  /// ComfyUI 模式开关
  bool get isComfyUiMode => _tourComfyUiModeOverride ?? _config.comfyUiEnabled;

  /// 导览期间临时切换 NovelAI / ComfyUI 视觉预览；传 null 立即恢复真实配置。
  void setTourComfyUiPreview(bool? enabled) {
    if (_tourComfyUiModeOverride == enabled) return;
    _tourComfyUiModeOverride = enabled;
    comfyUi.notifyConfigChanged();
    notifyListeners();
  }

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

  void _setGeneratingState(bool value, {bool? followPreview}) {
    _isGenerating = value;
    canvas.setViewingGeneratingPreview(
      value ? (followPreview ?? canvas.isViewingLatest) : false,
      notify: false,
    );
  }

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

  /// 查找模型计费单价：优先匹配当前供应商配置，其次全局配置同 id 模型，最后回退 models.dev 本地缓存。
  LlmModelPricing? _resolvePricingForBillRow(String provider, String modelId) {
    final trimmedModel = modelId.trim();
    if (trimmedModel.isEmpty) return null;
    final lowerModel = trimmedModel.toLowerCase();

    LlmModelPricing? matchInProvider(LlmProviderConfig p) {
      for (final m in p.models) {
        if ((m.id == trimmedModel || m.id.toLowerCase() == lowerModel) &&
            m.pricing != null &&
            m.pricing!.hasAnyPrice) {
          return m.pricing;
        }
      }
      return null;
    }

    // 1. 精确匹配同供应商下的模型单价
    for (final p in _config.llmProviders) {
      if (p.name == provider || p.id == provider) {
        final hit = matchInProvider(p);
        if (hit != null) return hit;
      }
    }
    // 2. 跨供应商回退 (历史账单供应商改名或已删除时仍能复用本地模型单价)
    for (final p in _config.llmProviders) {
      final hit = matchInProvider(p);
      if (hit != null) return hit;
    }
    // 3. 回退 models.dev 官方参考单价缓存
    return _modelsDevCatalog.lookupCached(trimmedModel)?.pricing;
  }

  /// 按周期聚合账单 (供应商 id 自动映射为名称，同名行合并，并按定价计算美元费用)
  BillSummary buildBillSummary(BillPeriod period) {
    final summary = _usageLedger.aggregate(period);
    if (summary.models.isEmpty) return summary;

    final merged = <String, ({int requests, TokenUsage usage})>{};
    for (final row in summary.models) {
      final displayName = displayNameForModelKey(row.name);
      final existing = merged[displayName];
      merged[displayName] = (
        requests: (existing?.requests ?? 0) + row.requests,
        usage: (existing?.usage ?? const TokenUsage()).add(row.usage),
      );
    }

    var totalCostUsd = 0.0;
    var pricedCount = 0;
    var unpricedCount = 0;
    final models = <BillModelUsage>[];
    for (final entry in merged.entries) {
      final slash = entry.key.indexOf('/');
      final provider = slash > 0 ? entry.key.substring(0, slash) : '';
      final modelId = slash > 0 && slash < entry.key.length - 1
          ? entry.key.substring(slash + 1)
          : entry.key;
      final pricing = _resolvePricingForBillRow(provider, modelId);
      final costUsd = pricing?.estimateCostUsd(entry.value.usage);
      if (costUsd != null) {
        totalCostUsd += costUsd;
        pricedCount++;
      } else {
        unpricedCount++;
      }
      models.add(
        BillModelUsage(
          name: entry.key,
          requests: entry.value.requests,
          usage: entry.value.usage,
          pricing: pricing,
          costUsd: costUsd,
        ),
      );
    }

    models.sort((a, b) => b.usage.total.compareTo(a.usage.total));
    return BillSummary(
      period: period,
      requests: summary.requests,
      usage: summary.usage,
      models: models,
      totalCostUsd: totalCostUsd,
      pricedModelCount: pricedCount,
      unpricedModelCount: unpricedCount,
    );
  }

  /// 按周期聚合生图次数统计 (与 LLM 账单独立展示)
  BillImageSummary buildImageBillSummary(BillPeriod period) =>
      _usageLedger.aggregateImages(period);

  /// 记录一张已生成图片到生图统计账本 (外部导入参考图自动忽略，按图片 id 幂等去重)
  void recordGeneratedImageStat(NaiGeneratedImage image, {String? source}) {
    if (image.isImportedReference) return;
    final resolvedSource = (source != null && source.isNotEmpty)
        ? source
        : image.isAiEdited
        ? ImageGenSource.aiEdit
        : image.isInpainted
        ? ImageGenSource.inpaint
        : image.isUpscaled
        ? ImageGenSource.upscale
        : ((image.outputModel?.toLowerCase().contains('comfy') ?? false) ||
              image.id.startsWith('comfy_'))
        ? ImageGenSource.comfyui
        : ImageGenSource.novelai;

    final outputModel = image.outputModel?.trim();
    final resolvedModel = (outputModel != null && outputModel.isNotEmpty)
        ? outputModel
        : image.params.model.label;

    final isNovelAiFamily =
        resolvedSource == ImageGenSource.novelai ||
        resolvedSource == ImageGenSource.inpaint ||
        resolvedSource == ImageGenSource.upscale ||
        resolvedSource == ImageGenSource.preview;

    _usageLedger.recordImageGeneration(
      key: 'img_${image.id}',
      source: resolvedSource,
      model: resolvedModel,
      opusFree: isNovelAiFamily && image.isOpusFree,
      timestamp: image.createdAt,
    );
  }

  // ------------------------- 核心参数快捷入口 (转发至 workbench) -------------------------

  void updateParams(NaiGenerationParams newParams) =>
      workbench.updateParams(newParams);

  void _scheduleParameterSave() => workbench.scheduleParameterSave();

  /// 冲刷挂起的防抖配置写盘；无待写变更时按需等待前序写盘完成。
  Future<void> _flushPendingConfigSave({bool waitForLastSave = false}) {
    if (_configDirty || _configSaveDebounce.isActive) {
      _configSaveDebounce.cancel();
      _configDirty = false;
      final save = _lastConfigSave
          .catchError((Object error, StackTrace stack) {
            DiagnosticLogger.logError(
              scope: 'StudioViewModel',
              operation: 'flushDebouncedConfigPrev',
              error: error,
              stackTrace: stack,
            );
          })
          .then((_) => _configService.saveConfig(_config));
      _lastConfigSave = save.catchError((Object error, StackTrace stack) {
        _configDirty = true;
        DiagnosticLogger.logError(
          scope: 'StudioViewModel',
          operation: 'flushDebouncedConfig',
          error: error,
          stackTrace: stack,
        );
      });
      return save;
    }
    return waitForLastSave ? _lastConfigSave : Future<void>.value();
  }

  Future<void> flushPendingParameterSave() async {
    await workbench.flushPendingParameterSave();
    await _flushPendingConfigSave();
  }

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
  Future<void> refreshAllAccountInfos();

  String _noticeSourceTitle(AppNoticeSource source) => switch (source) {
    AppNoticeSource.generation => vmL10n.notificationSourceGeneration,
    AppNoticeSource.inpaint => vmL10n.billImageSourceInpaint,
    AppNoticeSource.agent => vmL10n.notificationSourceAgent,
    AppNoticeSource.account => vmL10n.notificationSourceAccount,
    AppNoticeSource.comfyUi => vmL10n.comfyBackendComfyUI,
    AppNoticeSource.storage => vmL10n.notificationSourceStorage,
    AppNoticeSource.system => vmL10n.notificationSourceSystem,
  };

  void _notifyNotificationChanged() {
    if (isAlive) {
      notificationNotifier.value++;
    }
  }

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
    _notifyNotificationChanged();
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
  }

  void markAllNotificationsRead() {
    if (_notificationLog.markAllRead()) {
      _notifyNotificationChanged();
    }
  }

  void removeNotification(String id) {
    if (_notificationLog.remove(id)) {
      bannerController.dismiss(id);
      _notifyNotificationChanged();
    }
  }

  void clearNotificationHistory() {
    final hadBanner = bannerController.items.isNotEmpty;
    final clearedLog = _notificationLog.clear();
    if (clearedLog) {
      _notifyNotificationChanged();
    }
    if (hadBanner) bannerController.clear();
    if (_errorMessage != null) _errorMessage = null;
  }

  void clearError() {
    _errorMessage = null;
    bannerController.clear();
    notifyListeners();
  }
}
