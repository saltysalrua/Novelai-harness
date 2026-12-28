part of 'config_service.dart';

/// 工作台参数、布局偏好、提示词输入框高度、桌面窗口状态与权限引导持久化分部
mixin _ConfigServiceStudioPrefsMixin on _ConfigServiceCore {
  /// 一次读取启动所需的全部工作台布局、草稿与生图/修复参数，避免十余次串行 prefs 往返。
  Future<
    ({
      double splitLeftWidth,
      double splitRightWidth,
      String sidebarActiveTab,
      bool promptTabbedMode,
      int promptActiveTab,
      int deckActiveTab,
      bool canvasHistoryOpen,
      bool leftSidebarCollapsed,
      bool resolutionRatioMpMode,
      bool? resolutionOpusFreeLocked,
      double promptStacked,
      double negativeStacked,
      double promptTabbed,
      double negativeTabbed,
      double prefixHeight,
      double suffixHeight,
      double characterPromptHeight,
      double characterNegativeHeight,
      String chatDraft,
      String? activeSessionId,
      NaiGenerationParams generation,
      InpaintParams inpaint,
    })
  >
  loadStudioBootPrefs(AppConfig config) async {
    final prefs = await SharedPreferences.getInstance();

    final lastPrompt = prefs.getString(ConfigStorageKeys.lastPrompt) ?? '';
    final applyFixed =
        prefs.getBool(ConfigStorageKeys.applyFixedPrompts) ?? false;
    final rawSnapshot = prefs.get(ConfigStorageKeys.studioParameters);
    final needsLegacyCharacters =
        rawSnapshot is! String ||
        rawSnapshot.isEmpty ||
        !rawSnapshot.contains('"characterPrompts"');

    List<NaiCharacterPrompt> legacyCharacters = const [];
    if (needsLegacyCharacters) {
      final rawChars = prefs.getString(ConfigStorageKeys.characterPrompts);
      if (rawChars != null && rawChars.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawChars);
          if (decoded is List) {
            legacyCharacters = decoded
                .whereType<Map<String, dynamic>>()
                .map(NaiCharacterPrompt.fromJson)
                .toList();
          }
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'ConfigService',
            operation: 'loadLegacyCharacterPrompts',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }

    final legacyFallback = NaiGenerationParams(
      prompt: lastPrompt,
      negativePrompt: config.negativePrompt,
      model: config.defaultModel,
      width: config.customWidth,
      height: config.customHeight,
      steps: config.defaultSteps,
      scale: config.defaultScale,
      cfgRescale: config.defaultCfgRescale,
      sampler: config.defaultSampler,
      noiseSchedule: config.defaultNoiseSchedule,
      prefixPrompt: config.prefixPrompt,
      suffixPrompt: config.suffixPrompt,
      applyFixedPrompts: applyFixed,
      characterPrompts: legacyCharacters,
      characterAiPosition:
          prefs.getBool(ConfigStorageKeys.characterAiPosition) ?? true,
      seedMode: NaiSeedMode.fromId(prefs.getString(ConfigStorageKeys.seedMode)),
      seedTiming: NaiSeedTiming.fromId(
        prefs.getString(ConfigStorageKeys.seedTiming),
      ),
    );

    final restored = _decodeStudioParameters(rawSnapshot, legacyFallback);

    return (
      splitLeftWidth:
          prefs.getDouble(ConfigStorageKeys.splitLeftWidth) ?? 320.0,
      splitRightWidth:
          prefs.getDouble(ConfigStorageKeys.splitRightWidth) ?? 400.0,
      sidebarActiveTab:
          prefs.getString(ConfigStorageKeys.sidebarActiveTab) ?? 'parameters',
      promptTabbedMode:
          prefs.getBool(ConfigStorageKeys.promptTabbedMode) ?? false,
      promptActiveTab: prefs.getInt(ConfigStorageKeys.promptActiveTab) ?? 0,
      deckActiveTab: prefs.getInt(ConfigStorageKeys.deckActiveTab) ?? 0,
      canvasHistoryOpen:
          prefs.getBool(ConfigStorageKeys.canvasHistoryOpen) ?? false,
      leftSidebarCollapsed:
          prefs.getBool(ConfigStorageKeys.leftSidebarCollapsed) ?? false,
      resolutionRatioMpMode:
          prefs.getBool(ConfigStorageKeys.resolutionRatioMpMode) ?? false,
      resolutionOpusFreeLocked: prefs.getBool(
        ConfigStorageKeys.resolutionOpusFreeLocked,
      ),
      promptStacked:
          prefs.getDouble(ConfigStorageKeys.promptHeightStacked) ?? 116.0,
      negativeStacked:
          prefs.getDouble(ConfigStorageKeys.negativeHeightStacked) ?? 92.0,
      promptTabbed:
          prefs.getDouble(ConfigStorageKeys.promptHeightTabbed) ?? 212.0,
      negativeTabbed:
          prefs.getDouble(ConfigStorageKeys.negativeHeightTabbed) ?? 212.0,
      prefixHeight: prefs.getDouble(ConfigStorageKeys.prefixHeight) ?? 88.0,
      suffixHeight: prefs.getDouble(ConfigStorageKeys.suffixHeight) ?? 64.0,
      characterPromptHeight:
          prefs.getDouble(ConfigStorageKeys.characterPromptHeight) ?? 72.0,
      characterNegativeHeight:
          prefs.getDouble(ConfigStorageKeys.characterNegativeHeight) ?? 56.0,
      chatDraft: prefs.getString(ConfigStorageKeys.chatDraft) ?? '',
      activeSessionId: prefs.getString(ConfigStorageKeys.activeSessionId),
      generation: restored.generation,
      inpaint: restored.inpaint,
    );
  }

  ({NaiGenerationParams generation, InpaintParams inpaint})
  _decodeStudioParameters(Object? raw, NaiGenerationParams fallback) {
    var generation = fallback;
    var inpaint = const InpaintParams();
    if (raw is! String || raw.isEmpty) {
      return (generation: generation, inpaint: inpaint);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final savedGeneration = decoded['generation'];
        if (savedGeneration is Map<String, dynamic>) {
          try {
            generation = NaiGenerationParams.fromJson({
              ...fallback.toJson(),
              ...savedGeneration,
            });
          } catch (error, stackTrace) {
            // 损坏的生图快照不影响修复设置恢复。
            DiagnosticLogger.logError(
              scope: 'ConfigService',
              operation: 'decodeStudioGenerationParams',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        final savedInpaint = decoded['inpaint'];
        if (savedInpaint is Map<String, dynamic>) {
          inpaint = InpaintParams.fromJson({
            ...savedInpaint,
            'selectionRect': null,
            'brushStrokes': const <Map<String, dynamic>>[],
            'maskBounds': null,
          });
        }
      }
    } catch (error, stackTrace) {
      // 旧数据损坏或类型不匹配时回退，不阻塞工作台启动。
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'decodeStudioParameters',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return (generation: generation, inpaint: inpaint);
  }

  /// 一次写入完整快照，避免多项异步保存只落盘一半；内容未变时零写入。
  Future<void> saveStudioParameters(
    NaiGenerationParams generation,
    InpaintParams inpaint,
  ) => _enqueueWrite(() async {
    final encoded = jsonEncode({
      'generation': generation.toJson(),
      'inpaint': inpaint
          .copyWith(
            clearSelectionRect: true,
            clearBrushStrokes: true,
            clearMaskBounds: true,
          )
          .toJson(),
    });
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.studioParameters,
      encoded,
    );
  });

  // --- 页面布局状态持久化 ---

  /// 快捷键即时调整 UI 缩放时的单字段落盘 (不整包重写 config)
  Future<void> saveUiZoom(double zoom) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.uiZoom,
      ConfigService.clampUiZoom(zoom),
    );
  });

  /// 保存分栏左右宽度
  Future<void> saveSplitWidths(double left, double right) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.splitLeftWidth,
          left,
        );
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.splitRightWidth,
          right,
        );
      });

  /// 保存侧边栏激活标签
  Future<void> saveSidebarActiveTab(String tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.sidebarActiveTab,
      tab,
    );
  });

  /// 保存提示词管理模式
  Future<void> savePromptTabbedMode(bool isTabbed) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.promptTabbedMode,
      isTabbed,
    );
  });

  /// 保存提示词标签页激活项
  Future<void> savePromptActiveTab(int tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(prefs, ConfigStorageKeys.promptActiveTab, tab);
  });

  /// 保存提示词扩展甲板激活项
  Future<void> saveDeckActiveTab(int tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(prefs, ConfigStorageKeys.deckActiveTab, tab);
  });

  /// 保存画板历史侧栏展开状态
  Future<void> saveCanvasHistoryOpen(bool isOpen) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.canvasHistoryOpen,
      isOpen,
    );
  });

  /// 保存左侧边栏收起状态
  Future<void> saveLeftSidebarCollapsed(bool isCollapsed) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.leftSidebarCollapsed,
          isCollapsed,
        );
      });

  /// 保存分辨率选择器模式（false = 手写板，true = 比例像素）
  Future<void> saveResolutionRatioMpMode(bool isRatioMp) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.resolutionRatioMpMode,
          isRatioMp,
        );
      });

  /// 保存比例像素面板的 Opus 免费锁定状态
  Future<void> saveResolutionOpusFreeLocked(bool isLocked) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.resolutionOpusFreeLocked,
          isLocked,
        );
      });

  /// 加载词库排序模式
  Future<String> loadPromptLibrarySortMode({
    String defaultMode = 'newest',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(ConfigStorageKeys.promptLibrarySortMode) ??
        defaultMode;
  }

  /// 保存词库排序模式
  Future<void> savePromptLibrarySortMode(String modeId) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.promptLibrarySortMode,
          modeId,
        );
      });

  /// 保存提示词输入框高度
  Future<void> savePromptFieldHeights({
    double? promptStacked,
    double? negativeStacked,
    double? promptTabbed,
    double? negativeTabbed,
    double? prefix,
    double? suffix,
    double? characterPrompt,
    double? characterNegative,
  }) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    if (promptStacked != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.promptHeightStacked,
        promptStacked,
      );
    }
    if (negativeStacked != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.negativeHeightStacked,
        negativeStacked,
      );
    }
    if (promptTabbed != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.promptHeightTabbed,
        promptTabbed,
      );
    }
    if (negativeTabbed != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.negativeHeightTabbed,
        negativeTabbed,
      );
    }
    if (prefix != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.prefixHeight,
        prefix,
      );
    }
    if (suffix != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.suffixHeight,
        suffix,
      );
    }
    if (characterPrompt != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.characterPromptHeight,
        characterPrompt,
      );
    }
    if (characterNegative != null) {
      await _saveChangedPreference(
        prefs,
        ConfigStorageKeys.characterNegativeHeight,
        characterNegative,
      );
    }
  });

  /// 保存 Agent 对话草稿输入文本
  Future<void> saveChatDraft(String draft) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(prefs, ConfigStorageKeys.chatDraft, draft);
  });

  /// 保存上次选中的 Agent 会话 ID（重启后恢复，避免默认跳回最新会话）
  Future<void> saveActiveSessionId(String? sessionId) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        final trimmed = sessionId?.trim() ?? '';
        if (trimmed.isEmpty) {
          if (prefs.containsKey(ConfigStorageKeys.activeSessionId)) {
            await prefs.remove(ConfigStorageKeys.activeSessionId);
          }
          return;
        }
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.activeSessionId,
          trimmed,
        );
      });

  // --- 桌面窗口状态持久化 ---

  /// 加载窗口状态 (尺寸、位置、是否最大化)
  Future<
    ({
      double width,
      double height,
      double? posX,
      double? posY,
      bool isMaximized,
    })
  >
  loadWindowState({
    double defaultWidth = 1380.0,
    double defaultHeight = 860.0,
    double minWidth = ConfigService.minWindowWidth,
    double minHeight = ConfigService.minWindowHeight,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final w = prefs.getDouble(ConfigStorageKeys.windowWidth) ?? defaultWidth;
    final h = prefs.getDouble(ConfigStorageKeys.windowHeight) ?? defaultHeight;
    final posX = prefs.getDouble(ConfigStorageKeys.windowPosX);
    final posY = prefs.getDouble(ConfigStorageKeys.windowPosY);
    final isMaximized =
        prefs.getBool(ConfigStorageKeys.windowMaximized) ?? false;

    final clampedW = w < minWidth ? minWidth : w;
    final clampedH = h < minHeight ? minHeight : h;

    return (
      width: clampedW,
      height: clampedH,
      posX: posX,
      posY: posY,
      isMaximized: isMaximized,
    );
  }

  /// 保存窗口正常尺寸与位置 (非最大化状态下)
  Future<void> saveWindowState({
    required double width,
    required double height,
    double? posX,
    double? posY,
    bool isMaximized = false,
  }) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(prefs, ConfigStorageKeys.windowWidth, width);
    await _saveChangedPreference(prefs, ConfigStorageKeys.windowHeight, height);
    if (posX != null) {
      await _saveChangedPreference(prefs, ConfigStorageKeys.windowPosX, posX);
    }
    if (posY != null) {
      await _saveChangedPreference(prefs, ConfigStorageKeys.windowPosY, posY);
    }
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.windowMaximized,
      isMaximized,
    );
  });

  /// 保存窗口最大化状态
  Future<void> saveWindowMaximized(bool isMaximized) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      ConfigStorageKeys.windowMaximized,
      isMaximized,
    );
  });

  /// 是否已在 Android 端引导请求过存储/图片权限（避免用户拒绝后每次重启重复弹窗）
  Future<bool> hasPromptedAndroidStoragePermission() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(ConfigStorageKeys.androidStoragePermissionPrompted) ??
        false;
  }

  /// 记录已触发过 Android 存储/图片权限引导弹窗
  Future<void> markAndroidStoragePermissionPrompted() =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          ConfigStorageKeys.androidStoragePermissionPrompted,
          true,
        );
      });
}
