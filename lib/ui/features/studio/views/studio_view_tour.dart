part of 'studio_view.dart';

class _StudioTourSnapshot {
  const _StudioTourSnapshot({
    required this.sidebarTab,
    required this.leftSidebarCollapsed,
    required this.resolutionRatioMpMode,
    required this.mobilePageIndex,
    required this.mobileComposerOpen,
    required this.mobileComposerTab,
  });

  final StudioSidebarTab sidebarTab;
  final bool leftSidebarCollapsed;
  final bool resolutionRatioMpMode;
  final int mobilePageIndex;
  final bool mobileComposerOpen;
  final StudioSidebarTab mobileComposerTab;
}

/// 工作台与 AI 助手首次引导编排扩展：
/// - 采用「先标出入口位置（脉冲点按环）→ 自动点开真实生产界面」的两段式演示；
/// - 全程纯内存只读预览（零配置落盘、零会话写入、零网络请求），兼容宽屏三栏与窄屏双舞台；
/// - 随时可切回入口比对、回退、跳步或一键退出并无痕还原用户原有界面状态。
extension _StudioViewTourExt on _StudioViewState {
  static const Duration _kAutoOpenDelay = AppMotionDurations.tourAutoOpenDelay;

  void _maybeScheduleAutoStartStudioTour() {
    if (!widget.autoStartStudioTour || _hasAutoStartedStudioTour) return;
    _hasAutoStartedStudioTour = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tourAutoStartTimer?.cancel();
      _tourAutoStartTimer = Timer(AppMotionDurations.tactileRelease, () {
        if (!mounted || _isStudioTourActive) return;
        _startStudioTour();
      });
    });
  }

  Future<void> _reopenStudioTourFromAnywhere() async {
    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst);
    await Future<void>.delayed(AppMotionDurations.tourSettle);
    if (!mounted) return;
    _startStudioTour();
  }

  void _startStudioTour() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    AppTooltipCoordinator.dismissAll();

    _tourAutoStartTimer?.cancel();
    _tourAutoDemoTimer?.cancel();
    _tourMeasureTimer?.cancel();

    _tourSnapshot ??= _StudioTourSnapshot(
      sidebarTab: _viewModel.layout.activeSidebarTab,
      leftSidebarCollapsed: _viewModel.layout.isLeftSidebarCollapsed,
      resolutionRatioMpMode: _viewModel.layout.resolutionRatioMpMode,
      mobilePageIndex: _mobilePageIndex,
      mobileComposerOpen: _isMobileComposerOpen,
      mobileComposerTab: _mobileComposerTab,
    );

    if (_viewModel.board.isAnnotatingImage) {
      _viewModel.board.setAnnotatingImage(false);
    }
    if (_viewModel.workbench.isEditingCharacterPositions) {
      _viewModel.workbench.setEditingCharacterPositions(false);
    }
    if (_viewModel.canvas.isEditingWatermarkPosition) {
      _viewModel.canvas.setEditingWatermarkPosition(false);
    }
    if (_viewModel.layout.canvasHistoryOpen) {
      _viewModel.layout.setCanvasHistoryOpen(false);
    }

    _updateTourState(() {
      _isStudioTourActive = true;
      _studioTourStep = StudioTourStep.account;
      _studioTourPreviewOpened = false;
      _studioTourTargetRect = null;
    });

    _applyStudioTourStep(StudioTourStep.account);
  }

  void _goToPreviousTourStep() {
    if (!_isStudioTourActive) return;
    final prevIdx = _studioTourStep.index - 1;
    if (prevIdx < 0) return;
    _applyStudioTourStep(StudioTourStep.values[prevIdx]);
  }

  void _goToNextTourStep() {
    if (!_isStudioTourActive) return;
    final nextIdx = _studioTourStep.index + 1;
    if (nextIdx >= StudioTourStep.values.length) {
      _finishStudioTour();
      return;
    }
    _applyStudioTourStep(StudioTourStep.values[nextIdx]);
  }

  void _finishStudioTour() {
    if (!_isStudioTourActive) return;
    _tourAutoStartTimer?.cancel();
    _tourAutoDemoTimer?.cancel();
    _tourMeasureTimer?.cancel();
    _tourMeasureEpoch++;

    final snapshot = _tourSnapshot;
    _tourSnapshot = null;

    _viewModel.chat.endTourDemoSession();
    _chatCardKey.currentState?.dismissOverlayView();
    _viewModel.setTourComfyUiPreview(null);

    if (snapshot != null) {
      _viewModel.layout.setResolutionRatioMpMode(
        snapshot.resolutionRatioMpMode,
        persist: false,
      );
      _viewModel.layout.setActiveSidebarTab(
        snapshot.sidebarTab,
        expandSidebar: false,
        persist: false,
      );
      _viewModel.layout.setLeftSidebarCollapsed(
        snapshot.leftSidebarCollapsed,
        persist: false,
      );
    }

    _updateTourState(() {
      _isStudioTourActive = false;
      _studioTourPreviewOpened = false;
      _studioTourTargetRect = null;
      if (snapshot != null && _isNarrowViewport) {
        _isMobileComposerOpen = snapshot.mobileComposerOpen;
        _mobileComposerTab = snapshot.mobileComposerTab;
      }
    });

    if (snapshot != null && _isNarrowViewport) {
      _setMobilePage(snapshot.mobilePageIndex, animate: false);
    }

    unawaited(_viewModel.markStudioTourCompleted());
  }

  void _setTourPreviewOpened(bool opened) {
    if (!_isStudioTourActive || !_studioTourStep.supportsInteractivePreview) {
      return;
    }
    _tourAutoDemoTimer?.cancel();
    if (_studioTourPreviewOpened == opened) return;
    _applyStudioTourStep(_studioTourStep, openedOverride: opened);
  }

  void _onStudioTourViewportChanged() {
    if (!_isStudioTourActive || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isStudioTourActive) return;
      _applyStudioTourStep(
        _studioTourStep,
        openedOverride: _studioTourPreviewOpened,
        preserveAutoState: true,
      );
    });
  }

  StudioTourAnchorId _effectiveAnchorForCurrentStep() {
    if (_studioTourPreviewOpened) {
      switch (_studioTourStep) {
        case StudioTourStep.library:
          return StudioTourAnchorId.libraryHeader;
        case StudioTourStep.chatSessions:
        case StudioTourStep.chatRewind:
          return StudioTourAnchorId.chatStage;
        default:
          break;
      }
    }
    return _studioTourStep.entryAnchorId;
  }

  void _applyStudioTourStep(
    StudioTourStep step, {
    bool? openedOverride,
    bool preserveAutoState = false,
  }) {
    if (!mounted || !_isStudioTourActive) return;
    _tourAutoDemoTimer?.cancel();
    _tourMeasureTimer?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();

    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final isNarrow = _isNarrowViewport;
    final nextOpened =
        step.supportsInteractivePreview && (openedOverride ?? false);

    _updateTourState(() {
      _studioTourStep = step;
      _studioTourPreviewOpened = nextOpened;
    });

    // 1. 助手阶段统一注入纯内存预设对话，工作台阶段关闭演示会话
    if (step.phase == StudioTourPhase.assistant) {
      if (!_viewModel.chat.isTourDemoActive) {
        _viewModel.chat.startTourDemoSession(context.l10n);
      }
    } else if (_viewModel.chat.isTourDemoActive) {
      _viewModel.chat.endTourDemoSession();
    }

    // 2. 控制聊天卡片内嵌覆盖层（会话管理 / 历史回溯）
    if (step == StudioTourStep.chatSessions && nextOpened) {
      _chatCardKey.currentState?.openSessionsView();
    } else if (step == StudioTourStep.chatRewind && nextOpened) {
      _chatCardKey.currentState?.openRewindView();
    } else {
      _chatCardKey.currentState?.dismissOverlayView();
    }

    // 3. 按步骤与「入口 / 展开」两段态切换工作台/窄屏舞台与非破坏性预览状态
    switch (step) {
      case StudioTourStep.account:
        _viewModel.setTourComfyUiPreview(false);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: false,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.engineSwitch:
        _viewModel.setTourComfyUiPreview(nextOpened);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: true,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.modelSwitch:
        _viewModel.setTourComfyUiPreview(false);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: true,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.resolutionPad:
        _viewModel.setTourComfyUiPreview(false);
        _viewModel.layout.setResolutionRatioMpMode(false, persist: false);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: true,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.resolutionRatio:
        _viewModel.setTourComfyUiPreview(false);
        _viewModel.layout.setResolutionRatioMpMode(true, persist: false);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: true,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.seedMode:
        _viewModel.setTourComfyUiPreview(false);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: true,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.presets:
        _viewModel.setTourComfyUiPreview(null);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: false,
          narrowLibraryOpen: false,
          narrowPage: 0,
        );
      case StudioTourStep.library:
        _viewModel.setTourComfyUiPreview(null);
        // 入口态留在工作台高亮「词库」按钮；展开态点进真实提示词库页
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: nextOpened
              ? StudioSidebarTab.library
              : StudioSidebarTab.parameters,
          narrowComposerOpen: false,
          narrowLibraryOpen: nextOpened,
          narrowPage: 0,
        );
      case StudioTourStep.chatIntro:
      case StudioTourStep.chatSessions:
      case StudioTourStep.chatRewind:
      case StudioTourStep.chatNewSession:
      case StudioTourStep.chatPlusMenu:
      case StudioTourStep.chatAtMention:
      case StudioTourStep.chatModelPicker:
      case StudioTourStep.chatContext:
        _viewModel.setTourComfyUiPreview(null);
        _showTourWorkspaceStage(
          isNarrow: isNarrow,
          wideTab: StudioSidebarTab.parameters,
          narrowComposerOpen: false,
          narrowLibraryOpen: false,
          narrowPage: 1,
        );
    }

    // 4. 自动两段式演示：先标出入口位置与点按脉冲，稍顿后自动点开真实界面
    if (step.supportsInteractivePreview &&
        !nextOpened &&
        openedOverride == null &&
        !preserveAutoState &&
        !reduceMotion) {
      _tourAutoDemoTimer = Timer(_kAutoOpenDelay, () {
        if (!mounted || !_isStudioTourActive || _studioTourStep != step) {
          return;
        }
        _setTourPreviewOpened(true);
      });
    }

    _scheduleTourTargetMeasure(scrollFirst: step.needsScrollIntoView);
  }

  void _showTourWorkspaceStage({
    required bool isNarrow,
    required StudioSidebarTab wideTab,
    required bool narrowComposerOpen,
    required bool narrowLibraryOpen,
    required int narrowPage,
  }) {
    if (!isNarrow) {
      _viewModel.layout.setLeftSidebarCollapsed(false, persist: false);
      _viewModel.layout.setActiveSidebarTab(
        wideTab,
        expandSidebar: true,
        persist: false,
      );
      return;
    }

    if (narrowLibraryOpen) {
      _updateTourState(() {
        _isMobileComposerOpen = false;
      });
      _viewModel.layout.setActiveSidebarTab(
        StudioSidebarTab.library,
        expandSidebar: false,
        persist: false,
      );
      return;
    }

    if (narrowComposerOpen) {
      _viewModel.layout.setActiveSidebarTab(
        StudioSidebarTab.parameters,
        expandSidebar: false,
        persist: false,
      );
      _updateTourState(() {
        _hasMountedMobileComposer = true;
        _mobileComposerTab = StudioSidebarTab.parameters;
        _isMobileComposerOpen = true;
      });
      return;
    }

    _viewModel.layout.setActiveSidebarTab(
      StudioSidebarTab.parameters,
      expandSidebar: false,
      persist: false,
    );
    if (_isMobileComposerOpen) {
      _updateTourState(() => _isMobileComposerOpen = false);
    }
    _setMobilePage(narrowPage, animate: !AppMotion.shouldReduceMotion(context));
  }

  void _scheduleTourTargetMeasure({required bool scrollFirst}) {
    final epoch = ++_tourMeasureEpoch;
    _tourMeasureTimer?.cancel();

    void measureOnce() {
      if (!mounted || !_isStudioTourActive || epoch != _tourMeasureEpoch) {
        return;
      }
      final overlayRender = _tourOverlayKey.currentContext?.findRenderObject();
      if (overlayRender is! RenderBox || !overlayRender.hasSize) return;
      final anchorId = _effectiveAnchorForCurrentStep();
      final resolved = _tourAnchorRegistry.resolve(
        anchorId,
        overlayBox: overlayRender,
      );
      final nextRect = resolved?.rect;
      if (_studioTourTargetRect != nextRect) {
        _updateTourState(() => _studioTourTargetRect = nextRect);
      }
    }

    void measureAfterFrame() {
      WidgetsBinding.instance.addPostFrameCallback((_) => measureOnce());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isStudioTourActive || epoch != _tourMeasureEpoch) {
        return;
      }
      var triggeredScroll = false;
      if (scrollFirst) {
        final targetCtx = _tourAnchorRegistry.resolveScrollableContext(
          _effectiveAnchorForCurrentStep(),
        );
        if (targetCtx != null && targetCtx.mounted) {
          triggeredScroll = true;
          unawaited(
            Scrollable.ensureVisible(
              targetCtx,
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.quick,
              ),
              curve: AppMotionCurves.smoothOut,
              alignment: _studioTourStep.scrollAlignment,
            ).then((_) => measureAfterFrame()),
          );
        }
      }
      if (!triggeredScroll) {
        measureOnce();
      }
      _tourMeasureTimer = Timer(AppMotionDurations.morphVisibility, () {
        if (!mounted || !_isStudioTourActive || epoch != _tourMeasureEpoch) {
          return;
        }
        if (scrollFirst) {
          final targetCtx = _tourAnchorRegistry.resolveScrollableContext(
            _effectiveAnchorForCurrentStep(),
          );
          final overlayRender = _tourOverlayKey.currentContext
              ?.findRenderObject();
          final currentResolved =
              overlayRender is RenderBox && overlayRender.hasSize
              ? _tourAnchorRegistry.resolve(
                  _effectiveAnchorForCurrentStep(),
                  overlayBox: overlayRender,
                )
              : null;
          final needsSecondScroll =
              !triggeredScroll ||
              currentResolved == null ||
              currentResolved.rect.height < 36;
          if (needsSecondScroll && targetCtx != null && targetCtx.mounted) {
            unawaited(
              Scrollable.ensureVisible(
                targetCtx,
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                alignment: _studioTourStep.scrollAlignment,
              ).then((_) => measureAfterFrame()),
            );
            return;
          }
        }
        measureOnce();
      });
    });
  }

  /// 构建展开态的真实生产整页预览（如「设置 → AI 助手 → 预设」）。
  Widget? _buildTourFullStagePreview(BuildContext context) {
    if (!_studioTourPreviewOpened) return null;
    if (_studioTourStep == StudioTourStep.presets) {
      return SettingsLauncher.instance.buildPreview(
        key: const ValueKey('studio_tour_real_settings_presets'),
        host: _viewModel,
        initialTabIndex: SettingsTabIndex.assistant,
        previewMode: true,
      );
    }
    return null;
  }

  /// 构建展开态的真实生产锚定浮层预览（100% 复用真实弹层组件，只读防误触）。
  StudioTourAnchoredPreview? _buildTourAnchoredPreview(BuildContext context) {
    if (!_studioTourPreviewOpened) return null;
    final colors = context.colors;
    final l10n = context.l10n;
    final isNarrow = _isNarrowViewport;

    return switch (_studioTourStep) {
      StudioTourStep.account => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_account'),
        preferredWidth: 288,
        maxHeight: 340,
        preferAbove: false,
        alignRight: !isNarrow,
        child: NovelAiKeySwitcherPreview(
          viewModel: _viewModel,
          isBottomSheet: false,
        ),
      ),
      StudioTourStep.modelSwitch => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_model'),
        preferredWidth: 280,
        maxHeight: 320,
        preferAbove: false,
        alignRight: false,
        child: AppDropdownMenuPreview<NaiModel>(
          selectedValue: _viewModel.params.model,
          items: [
            for (final m in NaiModel.values)
              AppDropdownItem<NaiModel>(
                value: m,
                label: m.label,
                icon: Icons.layers_outlined,
                trailing: m.isV5
                    ? Text(
                        'V5',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      )
                    : null,
              ),
          ],
        ),
      ),
      StudioTourStep.seedMode => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_seed'),
        preferredWidth: 248,
        maxHeight: 320,
        preferAbove: true,
        alignRight: false,
        child: SeedSettingsPopoverPreview(viewModel: _viewModel),
      ),
      StudioTourStep.chatPlusMenu => const StudioTourAnchoredPreview(
        key: ValueKey('studio_tour_preview_chat_plus'),
        preferredWidth: 240,
        maxHeight: 210,
        preferAbove: true,
        alignRight: false,
        child: ExcludeFocus(
          child: IgnorePointer(child: ChatToolsPopoverContent()),
        ),
      ),
      StudioTourStep.chatAtMention => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_chat_mention'),
        preferredWidth: 324,
        maxHeight: 288,
        preferAbove: true,
        alignRight: false,
        hasOwnFrame: true,
        child: _buildRealMentionPreview(context, l10n),
      ),
      StudioTourStep.chatModelPicker => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_chat_model_picker'),
        preferredWidth: 332,
        maxHeight: isNarrow ? 340 : 420,
        preferAbove: !isNarrow,
        alignRight: false,
        child: ChatModelThinkingPickerPreview(
          viewModel: _viewModel,
          showPresets: true,
        ),
      ),
      StudioTourStep.chatContext => StudioTourAnchoredPreview(
        key: const ValueKey('studio_tour_preview_chat_context'),
        preferredWidth: 336,
        maxHeight: 380,
        preferAbove: true,
        alignRight: true,
        child: _buildRealContextPreview(context),
      ),
      _ => null,
    };
  }

  Widget _buildRealMentionPreview(BuildContext context, AppLocalizations l10n) {
    final userEntries = _viewModel.library.entries;
    final now = DateTime.now();
    final entries = userEntries.isNotEmpty
        ? userEntries
        : <PromptComboEntry>[
            PromptComboEntry(
              id: '__tour_mention_char__',
              title: l10n.studioTourMentionDemoCharacterTitle,
              category: PromptComboCategories.character,
              prompt:
                  '1girl, silver hair, golden eyes, cardigan, pleated skirt',
              createdAt: now,
              updatedAt: now,
            ),
            PromptComboEntry(
              id: '__tour_mention_style__',
              title: l10n.studioTourMentionDemoStyleTitle,
              category: PromptComboCategories.style,
              prefixPrompt: 'cinematic lighting, neon rain reflections',
              createdAt: now,
              updatedAt: now,
            ),
            PromptComboEntry(
              id: '__tour_mention_scene__',
              title: l10n.studioTourMentionDemoSceneTitle,
              category: PromptComboCategories.environment,
              prompt: 'rainy cyber alley, glowing signboards, wet asphalt',
              createdAt: now,
              updatedAt: now,
            ),
          ];
    final items = matchMentionSuggestions('', entries, limit: 6);
    final categories = <String>[];
    final seen = <String>{};
    for (final entry in entries) {
      final c = entry.category.trim();
      if (c.isNotEmpty && seen.add(c)) categories.add(c);
    }

    return ExcludeFocus(
      child: IgnorePointer(
        child: CharacterMentionPanel(
          items: items,
          selectedIndex: 0,
          availableCategories: categories,
          onSelected: (_) {},
        ),
      ),
    );
  }

  Widget _buildRealContextPreview(BuildContext context) {
    final activeProvider = _viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final activeModelKey =
        '${activeProvider.name.trim()} / ${activeModel.name.trim()}';
    return ChatContextUsagePopoverPreview(
      usage: _viewModel.chat.contextUsageSnapshot,
      modelName: activeModel.name,
      activeModelKey: activeModelKey,
      sessionModelUsage: _viewModel.chat.sessionModelUsage,
      cacheHealth: _viewModel.chat.analyzeSessionCacheHealth(),
    );
  }

  Widget _buildStudioTourOverlay(BuildContext context) {
    return StudioTourOverlay(
      step: _studioTourStep,
      targetRect: _studioTourTargetRect,
      previewOpened: _studioTourPreviewOpened,
      onPreviewOpenedChanged: _setTourPreviewOpened,
      anchoredPreview: _buildTourAnchoredPreview(context),
      fullStagePreview: _buildTourFullStagePreview(context),
      onPrevious: _goToPreviousTourStep,
      onNext: _goToNextTourStep,
      onSkip: _finishStudioTour,
    );
  }
}
