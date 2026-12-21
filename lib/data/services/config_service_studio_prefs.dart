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

    final lastPrompt = prefs.getString(_ConfigServiceCore._keyLastPrompt) ?? '';
    final applyFixed =
        prefs.getBool(_ConfigServiceCore._keyApplyFixedPrompts) ?? false;
    final rawSnapshot = prefs.get(_ConfigServiceCore._keyStudioParameters);
    final needsLegacyCharacters =
        rawSnapshot is! String ||
        rawSnapshot.isEmpty ||
        !rawSnapshot.contains('"characterPrompts"');

    List<NaiCharacterPrompt> legacyCharacters = const [];
    if (needsLegacyCharacters) {
      final rawChars = prefs.getString(_ConfigServiceCore._keyCharacterPrompts);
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
          prefs.getBool(_ConfigServiceCore._keyCharacterAiPosition) ?? true,
      seedMode: NaiSeedMode.fromId(
        prefs.getString(_ConfigServiceCore._keySeedMode),
      ),
      seedTiming: NaiSeedTiming.fromId(
        prefs.getString(_ConfigServiceCore._keySeedTiming),
      ),
    );

    final restored = _decodeStudioParameters(rawSnapshot, legacyFallback);

    return (
      splitLeftWidth:
          prefs.getDouble(_ConfigServiceCore._keySplitLeftWidth) ?? 320.0,
      splitRightWidth:
          prefs.getDouble(_ConfigServiceCore._keySplitRightWidth) ?? 400.0,
      sidebarActiveTab:
          prefs.getString(_ConfigServiceCore._keySidebarActiveTab) ??
          'parameters',
      promptTabbedMode:
          prefs.getBool(_ConfigServiceCore._keyPromptTabbedMode) ?? false,
      promptActiveTab:
          prefs.getInt(_ConfigServiceCore._keyPromptActiveTab) ?? 0,
      deckActiveTab: prefs.getInt(_ConfigServiceCore._keyDeckActiveTab) ?? 0,
      canvasHistoryOpen:
          prefs.getBool(_ConfigServiceCore._keyCanvasHistoryOpen) ?? false,
      leftSidebarCollapsed:
          prefs.getBool(_ConfigServiceCore._keyLeftSidebarCollapsed) ?? false,
      promptStacked:
          prefs.getDouble(_ConfigServiceCore._keyPromptHeightStacked) ?? 116.0,
      negativeStacked:
          prefs.getDouble(_ConfigServiceCore._keyNegativeHeightStacked) ?? 92.0,
      promptTabbed:
          prefs.getDouble(_ConfigServiceCore._keyPromptHeightTabbed) ?? 212.0,
      negativeTabbed:
          prefs.getDouble(_ConfigServiceCore._keyNegativeHeightTabbed) ?? 212.0,
      prefixHeight:
          prefs.getDouble(_ConfigServiceCore._keyPrefixHeight) ?? 88.0,
      suffixHeight:
          prefs.getDouble(_ConfigServiceCore._keySuffixHeight) ?? 64.0,
      characterPromptHeight:
          prefs.getDouble(_ConfigServiceCore._keyCharacterPromptHeight) ?? 72.0,
      characterNegativeHeight:
          prefs.getDouble(_ConfigServiceCore._keyCharacterNegativeHeight) ??
          56.0,
      chatDraft: prefs.getString(_ConfigServiceCore._keyChatDraft) ?? '',
      activeSessionId: prefs.getString(_ConfigServiceCore._keyActiveSessionId),
      generation: restored.generation,
      inpaint: restored.inpaint,
    );
  }

  /// 恢复完整工作台参数。旧版本散项由调用方组成 fallback；缺失字段也沿用它。
  /// 修复只恢复可复用设置，不恢复绑定旧图片的选区、笔迹和蒙版包围盒。
  Future<({NaiGenerationParams generation, InpaintParams inpaint})>
  loadStudioParameters(NaiGenerationParams fallback) async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeStudioParameters(
      prefs.get(_ConfigServiceCore._keyStudioParameters),
      fallback,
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
      _ConfigServiceCore._keyStudioParameters,
      encoded,
    );
  });

  /// 加载上次保存的草稿提示词
  Future<String> loadLastPrompt() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_ConfigServiceCore._keyLastPrompt) ?? '';
  }

  /// 保存当前草稿提示词
  Future<void> saveLastPrompt(String prompt) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ConfigServiceCore._keyLastPrompt, prompt);
  });

  /// 加载固定词缀开关状态
  Future<bool> loadApplyFixedPrompts() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_ConfigServiceCore._keyApplyFixedPrompts) ?? false;
  }

  /// 保存固定词缀开关状态
  Future<void> saveApplyFixedPrompts(bool apply) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_ConfigServiceCore._keyApplyFixedPrompts, apply);
  });

  /// 加载多角色提示词列表
  Future<List<NaiCharacterPrompt>> loadCharacterPrompts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ConfigServiceCore._keyCharacterPrompts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(NaiCharacterPrompt.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// 保存多角色提示词列表
  Future<void> saveCharacterPrompts(List<NaiCharacterPrompt> characters) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _ConfigServiceCore._keyCharacterPrompts,
          jsonEncode(characters.map((c) => c.toJson()).toList()),
        );
      });

  /// 加载全局角色位置模式 (true = AI 自动布局，false = 自定义定位)
  Future<bool> loadCharacterAiPosition() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_ConfigServiceCore._keyCharacterAiPosition) ?? true;
  }

  /// 保存全局角色位置模式
  Future<void> saveCharacterAiPosition(bool aiPosition) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(
          _ConfigServiceCore._keyCharacterAiPosition,
          aiPosition,
        );
      });

  /// 加载种子模式 (random, increase, fixed)
  Future<NaiSeedMode> loadSeedMode() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_ConfigServiceCore._keySeedMode);
    return NaiSeedMode.fromId(str);
  }

  /// 保存种子模式
  Future<void> saveSeedMode(NaiSeedMode mode) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ConfigServiceCore._keySeedMode, mode.id);
  });

  /// 加载种子生成控制时机 (before, after)
  Future<NaiSeedTiming> loadSeedTiming() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_ConfigServiceCore._keySeedTiming);
    return NaiSeedTiming.fromId(str);
  }

  /// 保存种子生成控制时机
  Future<void> saveSeedTiming(NaiSeedTiming timing) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ConfigServiceCore._keySeedTiming, timing.id);
  });

  // --- 页面布局状态持久化 ---

  /// 加载分栏左右宽度
  Future<(double left, double right)> loadSplitWidths({
    double defaultLeft = 320.0,
    double defaultRight = 400.0,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final left =
        prefs.getDouble(_ConfigServiceCore._keySplitLeftWidth) ?? defaultLeft;
    final right =
        prefs.getDouble(_ConfigServiceCore._keySplitRightWidth) ?? defaultRight;
    return (left, right);
  }

  /// 保存分栏左右宽度

  /// 快捷键即时调整 UI 缩放时的单字段落盘 (不整包重写 config)
  Future<void> saveUiZoom(double zoom) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyUiZoom,
      ConfigService.clampUiZoom(zoom),
    );
  });

  /// 保存分栏左右宽度
  Future<void> saveSplitWidths(double left, double right) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keySplitLeftWidth,
          left,
        );
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keySplitRightWidth,
          right,
        );
      });

  /// 加载侧边栏激活标签
  Future<String> loadSidebarActiveTab({
    String defaultTab = 'parameters',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_ConfigServiceCore._keySidebarActiveTab) ??
        defaultTab;
  }

  /// 保存侧边栏激活标签
  Future<void> saveSidebarActiveTab(String tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keySidebarActiveTab,
      tab,
    );
  });

  /// 加载提示词管理模式 (true: 标签页, false: 垂直堆叠)
  Future<bool> loadPromptTabbedMode({bool defaultMode = false}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_ConfigServiceCore._keyPromptTabbedMode) ??
        defaultMode;
  }

  /// 保存提示词管理模式
  Future<void> savePromptTabbedMode(bool isTabbed) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyPromptTabbedMode,
      isTabbed,
    );
  });

  /// 加载提示词标签页激活项 (0: Prompt, 1: Undesired Content)
  Future<int> loadPromptActiveTab({int defaultTab = 0}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_ConfigServiceCore._keyPromptActiveTab) ?? defaultTab;
  }

  /// 保存提示词标签页激活项
  Future<void> savePromptActiveTab(int tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyPromptActiveTab,
      tab,
    );
  });

  /// 加载提示词扩展甲板激活项 (0: Character Prompts, 1: Fixed Affixes)
  Future<int> loadDeckActiveTab({int defaultTab = 0}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_ConfigServiceCore._keyDeckActiveTab) ?? defaultTab;
  }

  /// 保存提示词扩展甲板激活项
  Future<void> saveDeckActiveTab(int tab) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyDeckActiveTab,
      tab,
    );
  });

  /// 加载画板历史侧栏展开状态
  Future<bool> loadCanvasHistoryOpen({bool defaultOpen = false}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_ConfigServiceCore._keyCanvasHistoryOpen) ??
        defaultOpen;
  }

  /// 保存画板历史侧栏展开状态
  Future<void> saveCanvasHistoryOpen(bool isOpen) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyCanvasHistoryOpen,
      isOpen,
    );
  });

  /// 加载左侧边栏收起状态
  Future<bool> loadLeftSidebarCollapsed({bool defaultCollapsed = false}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_ConfigServiceCore._keyLeftSidebarCollapsed) ??
        defaultCollapsed;
  }

  /// 保存左侧边栏收起状态
  Future<void> saveLeftSidebarCollapsed(bool isCollapsed) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keyLeftSidebarCollapsed,
          isCollapsed,
        );
      });

  /// 加载词库排序模式
  Future<String> loadPromptLibrarySortMode({
    String defaultMode = 'newest',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_ConfigServiceCore._keyPromptLibrarySortMode) ??
        defaultMode;
  }

  /// 保存词库排序模式
  Future<void> savePromptLibrarySortMode(String modeId) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keyPromptLibrarySortMode,
          modeId,
        );
      });

  /// 加载提示词输入框高度
  Future<
    ({
      double promptStacked,
      double negativeStacked,
      double promptTabbed,
      double negativeTabbed,
      double prefix,
      double suffix,
      double characterPrompt,
      double characterNegative,
    })
  >
  loadPromptFieldHeights({
    double defaultPromptStacked = 116.0,
    double defaultNegativeStacked = 92.0,
    double defaultPromptTabbed = 212.0,
    double defaultNegativeTabbed = 212.0,
    double defaultPrefix = 88.0,
    double defaultSuffix = 64.0,
    double defaultCharacterPrompt = 72.0,
    double defaultCharacterNegative = 56.0,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return (
      promptStacked:
          prefs.getDouble(_ConfigServiceCore._keyPromptHeightStacked) ??
          defaultPromptStacked,
      negativeStacked:
          prefs.getDouble(_ConfigServiceCore._keyNegativeHeightStacked) ??
          defaultNegativeStacked,
      promptTabbed:
          prefs.getDouble(_ConfigServiceCore._keyPromptHeightTabbed) ??
          defaultPromptTabbed,
      negativeTabbed:
          prefs.getDouble(_ConfigServiceCore._keyNegativeHeightTabbed) ??
          defaultNegativeTabbed,
      prefix:
          prefs.getDouble(_ConfigServiceCore._keyPrefixHeight) ?? defaultPrefix,
      suffix:
          prefs.getDouble(_ConfigServiceCore._keySuffixHeight) ?? defaultSuffix,
      characterPrompt:
          prefs.getDouble(_ConfigServiceCore._keyCharacterPromptHeight) ??
          defaultCharacterPrompt,
      characterNegative:
          prefs.getDouble(_ConfigServiceCore._keyCharacterNegativeHeight) ??
          defaultCharacterNegative,
    );
  }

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
        _ConfigServiceCore._keyPromptHeightStacked,
        promptStacked,
      );
    }
    if (negativeStacked != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyNegativeHeightStacked,
        negativeStacked,
      );
    }
    if (promptTabbed != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyPromptHeightTabbed,
        promptTabbed,
      );
    }
    if (negativeTabbed != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyNegativeHeightTabbed,
        negativeTabbed,
      );
    }
    if (prefix != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyPrefixHeight,
        prefix,
      );
    }
    if (suffix != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keySuffixHeight,
        suffix,
      );
    }
    if (characterPrompt != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyCharacterPromptHeight,
        characterPrompt,
      );
    }
    if (characterNegative != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyCharacterNegativeHeight,
        characterNegative,
      );
    }
  });

  /// 加载 Agent 对话草稿输入文本
  Future<String> loadChatDraft() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_ConfigServiceCore._keyChatDraft) ?? '';
  }

  /// 保存 Agent 对话草稿输入文本
  Future<void> saveChatDraft(String draft) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyChatDraft,
      draft,
    );
  });

  /// 保存上次选中的 Agent 会话 ID（重启后恢复，避免默认跳回最新会话）
  Future<void> saveActiveSessionId(String? sessionId) =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        final trimmed = sessionId?.trim() ?? '';
        if (trimmed.isEmpty) {
          if (prefs.containsKey(_ConfigServiceCore._keyActiveSessionId)) {
            await prefs.remove(_ConfigServiceCore._keyActiveSessionId);
          }
          return;
        }
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keyActiveSessionId,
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
    final w =
        prefs.getDouble(_ConfigServiceCore._keyWindowWidth) ?? defaultWidth;
    final h =
        prefs.getDouble(_ConfigServiceCore._keyWindowHeight) ?? defaultHeight;
    final posX = prefs.getDouble(_ConfigServiceCore._keyWindowPosX);
    final posY = prefs.getDouble(_ConfigServiceCore._keyWindowPosY);
    final isMaximized =
        prefs.getBool(_ConfigServiceCore._keyWindowMaximized) ?? false;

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
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyWindowWidth,
      width,
    );
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyWindowHeight,
      height,
    );
    if (posX != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyWindowPosX,
        posX,
      );
    }
    if (posY != null) {
      await _saveChangedPreference(
        prefs,
        _ConfigServiceCore._keyWindowPosY,
        posY,
      );
    }
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyWindowMaximized,
      isMaximized,
    );
  });

  /// 保存窗口最大化状态
  Future<void> saveWindowMaximized(bool isMaximized) => _enqueueWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    await _saveChangedPreference(
      prefs,
      _ConfigServiceCore._keyWindowMaximized,
      isMaximized,
    );
  });

  /// 是否已在 Android 端引导请求过存储/图片权限（避免用户拒绝后每次重启重复弹窗）
  Future<bool> hasPromptedAndroidStoragePermission() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(
          _ConfigServiceCore._keyAndroidStoragePermissionPrompted,
        ) ??
        false;
  }

  /// 记录已触发过 Android 存储/图片权限引导弹窗
  Future<void> markAndroidStoragePermissionPrompted() =>
      _enqueueWrite(() async {
        final prefs = await SharedPreferences.getInstance();
        await _saveChangedPreference(
          prefs,
          _ConfigServiceCore._keyAndroidStoragePermissionPrompted,
          true,
        );
      });
}
