part of 'studio_view.dart';

/// 移动端 Stage A 顶部无背景毛玻璃悬浮控制栏 (3-Shape Layer 1 Pills)：
/// 左：状态胶囊 (模型 · 免费/点数 · V5 体力)；
/// 右：合并式工具胶囊 (词库 | 历史(多图时) · 通知 · 云同步 · 设置)，与桌面端顶条同源。
class _MobileStageATopBar extends StatelessWidget {
  final StudioViewModel viewModel;
  final VoidCallback onOpenLibrary;
  final ValueChanged<BuildContext> onOpenNotifications;
  final ValueChanged<BuildContext> onOpenCloudSync;
  final VoidCallback onOpenSettings;

  const _MobileStageATopBar({
    required this.viewModel,
    required this.onOpenLibrary,
    required this.onOpenNotifications,
    required this.onOpenCloudSync,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      key: const ValueKey('mobile_stage_a_top_bar'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // 左侧：L1 毛玻璃状态胶囊 (左贴齐，超窄屏自动收缩省略)
          Flexible(
            child: _MobileStatusPill(
              viewModel: viewModel,
              onOpenSettings: onOpenSettings,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),

          // 右侧：统一合并毛玻璃胶囊 (词库 | 通知 · 云同步 · 设置 · 历史，
          // 30px 控件 + 上下 3px + 1px 边框 = 38px 与左胶囊等高；历史键置最右端且右内边距 3px，
          // 使其中心距胶囊右上角精确 (19, 19)，与展开后历史浮岛关闭键 0px 同心重合)
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: const EdgeInsets.fromLTRB(AppSpacing.xs, 3, 3, 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppToolChip(
                  key: const Key('mobile_nav_library'),
                  icon: Icons.collections_bookmark_outlined,
                  label: l10n.tabLibrary,
                  tooltip: l10n.tabLibrary,
                  variant: AppToolChipVariant.tinted,
                  fontSize: 12,
                  iconSize: 14,
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  radius: AppRadius.pill,
                  onTap: onOpenLibrary,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Container(
                    width: 1,
                    height: 16,
                    color: colors.borderSubtle,
                  ),
                ),

                // 通知铃铛
                ListenableBuilder(
                  listenable: viewModel.notificationNotifier,
                  builder: (buttonContext, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AppIconButton(
                        key: const Key('mobile_nav_notifications'),
                        icon: Icons.notifications_none_rounded,
                        variant: AppIconButtonVariant.ghost,
                        size: 30,
                        iconSize: 16.5,
                        radius: AppRadius.pill,
                        tooltip: l10n.notificationsTooltip,
                        onPressed: () => onOpenNotifications(buttonContext),
                      ),
                      if (viewModel.unreadNotificationCount > 0)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IgnorePointer(
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: colors.error,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.cardBackground,
                                  width: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),

                // 云同步快捷入口
                ListenableBuilder(
                  listenable: viewModel.cloudSyncNotifier,
                  builder: (buttonContext, _) {
                    final ctrl = viewModel.cloudSync;
                    final syncing = ctrl.isSyncing;
                    final hasError =
                        ctrl.lastSyncError != null &&
                        ctrl.lastSyncError!.isNotEmpty;
                    final hasConflicts = ctrl.hasPendingConflicts;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AppIconButton(
                          key: const Key('mobile_nav_cloud_sync'),
                          icon: syncing
                              ? Icons.sync_rounded
                              : Icons.cloud_sync_outlined,
                          variant: AppIconButtonVariant.ghost,
                          size: 30,
                          iconSize: 16.5,
                          radius: AppRadius.pill,
                          tooltip: l10n.cloudSyncSidebarTooltip,
                          onPressed: () => onOpenCloudSync(buttonContext),
                        ),
                        if (syncing || hasError || hasConflicts)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: IgnorePointer(
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: hasError
                                      ? colors.error
                                      : hasConflicts
                                      ? colors.warning
                                      : colors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.cardBackground,
                                    width: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(width: 2),

                // 全局设置入口
                AppIconButton(
                  key: const Key('mobile_nav_settings'),
                  icon: Icons.settings_outlined,
                  variant: AppIconButtonVariant.ghost,
                  size: 30,
                  iconSize: 16.5,
                  radius: AppRadius.pill,
                  tooltip: l10n.settings,
                  onPressed: onOpenSettings,
                ),

                // 历史记录速览入口 (置于最右端，多图时平滑宽缩显现，与展开后的浮岛关闭键完全同心)
                ListenableBuilder(
                  listenable: viewModel.canvas,
                  builder: (context, _) {
                    final hasHistory = viewModel.canvas.gallery.length > 1;
                    return AppMorphVisibility(
                      visible: hasHistory,
                      leadingGap: 2,
                      child: AppIconButton(
                        key: const Key('canvas_open_history_button'),
                        icon: Icons.history_rounded,
                        variant: AppIconButtonVariant.ghost,
                        size: 30,
                        iconSize: 16.5,
                        radius: AppRadius.pill,
                        tooltip: l10n.canvasOpenHistoryTooltip,
                        onPressed: () {
                          Tooltip.dismissAllToolTips();
                          viewModel.layout.setCanvasHistoryOpen(true);
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 移动端 Stage A 顶部左侧状态胶囊 (实时监听模型、预估费用与账号体力 / ComfyUI 状态)
class _MobileStatusPill extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onOpenSettings;

  const _MobileStatusPill({required this.viewModel, this.onOpenSettings});

  @override
  State<_MobileStatusPill> createState() => _MobileStatusPillState();
}

class _MobileStatusPillState extends State<_MobileStatusPill> {
  late Listenable _listenable;

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.comfyUi,
  ]);

  @override
  void initState() {
    super.initState();
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant _MobileStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = _buildListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final colors = context.colors;
        final l10n = context.l10n;
        final isComfy = viewModel.isComfyUiMode;
        final info = viewModel.accountInfo;
        final cost = viewModel.estimatedGenerationCost;
        final model = viewModel.params.model;

        final Color dotColor;
        final List<List<InlineSpan>> spanCandidates;

        TextSpan sepSpan() => TextSpan(
          text: ' · ',
          style: TextStyle(color: colors.textMuted),
        );

        if (isComfy) {
          final status = viewModel.comfyUi.connectionStatus;
          dotColor = switch (status) {
            ComfyUiConnectionStatus.connected => colors.success,
            ComfyUiConnectionStatus.connecting => colors.warning,
            ComfyUiConnectionStatus.disconnected => colors.error,
          };
          spanCandidates = [
            [
              TextSpan(
                text: 'ComfyUI',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ];
        } else {
          final isFree = cost == 0;
          dotColor = info == null
              ? colors.textMuted
              : (isFree ? colors.success : colors.warning);
          final costText = isFree ? 'Free' : (cost > 0 ? '$cost' : 'Anlas');
          final showStamina = info != null && model.isV5;

          final modelSpan = TextSpan(
            text: shortNaiModelLabel(model),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          );
          final costSpan = TextSpan(
            text: costText,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: isFree ? colors.success : colors.warning,
            ),
          );
          final staminaSpan = showStamina
              ? TextSpan(
                  text: '${info.staminaPercent.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textPrimary,
                  ),
                )
              : null;

          // 挤压优先级：额度百分比 > 付费点数 > 模型短名 > Free（绿点本身已表达免费状态）
          if (staminaSpan != null) {
            if (isFree) {
              spanCandidates = [
                [modelSpan, sepSpan(), costSpan, sepSpan(), staminaSpan],
                [modelSpan, sepSpan(), staminaSpan],
                [staminaSpan],
              ];
            } else {
              spanCandidates = [
                [modelSpan, sepSpan(), costSpan, sepSpan(), staminaSpan],
                [costSpan, sepSpan(), staminaSpan],
                [staminaSpan],
              ];
            }
          } else if (isFree) {
            spanCandidates = [
              [modelSpan, sepSpan(), costSpan],
              [modelSpan],
            ];
          } else {
            spanCandidates = [
              [modelSpan, sepSpan(), costSpan],
              [costSpan],
            ];
          }
        }

        const baseTextStyle = TextStyle(fontSize: 11.5);

        return AppFloatingDock(
          key: const Key('mobile_status_pill'),
          surface: AppFloatingDockSurface.glassPill,
          radius: AppRadius.pill,
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: 36,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: Tooltip(
                    message: isComfy ? 'ComfyUI' : l10n.dockRefreshTooltip,
                    child: AppTactilePressable(
                      tier: AppTactileTier.button,
                      hapticTier: AppHapticTier.light,
                      focusBorderRadius: isComfy
                          ? BorderRadius.circular(AppRadius.pill)
                          : const BorderRadius.horizontal(
                              left: Radius.circular(AppRadius.pill),
                            ),
                      onTap: isComfy
                          ? viewModel.comfyUi.refreshStatus
                          : viewModel.refreshAccountInfo,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          11,
                          0,
                          isComfy ? 11 : AppSpacing.sm,
                          0,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final chosen = _pickFittingSpans(
                                    context,
                                    candidates: spanCandidates,
                                    baseStyle: baseTextStyle,
                                    maxWidth: constraints.maxWidth,
                                  );
                                  return Text.rich(
                                    TextSpan(children: chosen),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: baseTextStyle,
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (!isComfy) ...[
                  Center(
                    child: Container(
                      width: 1,
                      height: 15,
                      color: colors.borderSubtle,
                    ),
                  ),
                  Tooltip(
                    message: l10n.dockSwitchApiKeyTooltip,
                    child: AppTactilePressable(
                      tier: AppTactileTier.button,
                      hapticTier: AppHapticTier.light,
                      focusBorderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(AppRadius.pill),
                      ),
                      onTap: () => showNovelAiKeySwitcher(
                        context,
                        viewModel: viewModel,
                        useBottomSheet: true,
                        onManageApiKeys: widget.onOpenSettings,
                      ),
                      child: SizedBox(
                        key: const Key('mobile_nai_key_switch_button'),
                        width: 30,
                        height: 36,
                        child: Center(
                          child: Icon(
                            Icons.swap_horiz_rounded,
                            size: 15,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// 按当前可用宽度从高完整度到高优先级依次筛选首个不溢出的文案段，
  /// 避免挤压时由右向左截断把 V5 额度百分比先吞掉、反倒留下 Free。
  List<InlineSpan> _pickFittingSpans(
    BuildContext context, {
    required List<List<InlineSpan>> candidates,
    required TextStyle baseStyle,
    required double maxWidth,
  }) {
    if (candidates.length <= 1 || !maxWidth.isFinite || maxWidth <= 0) {
      return candidates.first;
    }
    final resolvedStyle = DefaultTextStyle.of(context).style.merge(baseStyle);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);

    for (var i = 0; i < candidates.length - 1; i++) {
      final painter = TextPainter(
        text: TextSpan(style: resolvedStyle, children: candidates[i]),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      final fits = painter.width <= maxWidth + 0.5;
      painter.dispose();
      if (fits) return candidates[i];
    }
    return candidates.last;
  }
}

/// 移动端底部双圆点舞台指示器 (Stage A 画布 ↔ Stage B 助手)：
/// 直接监听 [PageController] 实时驱动液态拉伸滑移主色胶囊 (Worm Glide)，
/// 前导边顺滑动方向抢先伸展、尾随边紧跟收拢，并在页面边界随 BouncingScrollPhysics
/// 同步微幅弹性拉伸，零 Widget 帧重建。
class _MobileStageIndicator extends StatefulWidget {
  final PageController controller;
  final ValueListenable<int> pageIndexListenable;
  final bool isGenerating;
  final bool isChatStreaming;
  final bool hasPendingAgentPrompt;
  final ValueChanged<int> onSelectStage;

  const _MobileStageIndicator({
    required this.controller,
    required this.pageIndexListenable,
    required this.isGenerating,
    required this.isChatStreaming,
    this.hasPendingAgentPrompt = false,
    required this.onSelectStage,
  });

  @override
  State<_MobileStageIndicator> createState() => _MobileStageIndicatorState();
}

class _MobileStageIndicatorState extends State<_MobileStageIndicator> {
  static const double _dotSize = 6.5;
  static const double _activeWidth = 20.0;
  static const double _gap = 8.0;
  static const double _trackWidth = _activeWidth + _gap + _dotSize;
  static const double _canvasWidth = _trackWidth + 10.0; // 左右各预留 5px 越界回弹空间
  static const double _hitHeight = 22.0;

  late Listenable _animationListenable;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _animationListenable = Listenable.merge([
      widget.controller,
      widget.pageIndexListenable,
    ]);
  }

  @override
  void didUpdateWidget(covariant _MobileStageIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.pageIndexListenable != widget.pageIndexListenable) {
      _animationListenable = Listenable.merge([
        widget.controller,
        widget.pageIndexListenable,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final inactiveColor = colors.textMuted.withValues(alpha: 0.34);
    final activityColor = colors.primary.withValues(alpha: 0.52);
    final controller = widget.controller;
    final pageIndexListenable = widget.pageIndexListenable;

    return SizedBox(
      width: _canvasWidth,
      height: _hitHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: AnimatedScale(
              scale: (_isPressed && !reduceMotion) ? 0.94 : 1.0,
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.micro,
              ),
              curve: AppMotionCurves.smoothOut,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _animationListenable,
                  builder: (context, _) {
                    final rawPage =
                        (controller.hasClients &&
                            controller.positions.length == 1)
                        ? (controller.page ??
                              pageIndexListenable.value.toDouble())
                        : pageIndexListenable.value.toDouble();
                    final effectivePage = reduceMotion
                        ? rawPage.round().toDouble()
                        : rawPage;
                    return CustomPaint(
                      size: const Size(_canvasWidth, _hitHeight),
                      painter: _StageIndicatorPainter(
                        page: effectivePage,
                        dotSize: _dotSize,
                        activeWidth: _activeWidth,
                        trackWidth: _trackWidth,
                        activeColor: colors.primary,
                        leftDotColor: widget.isGenerating
                            ? activityColor
                            : inactiveColor,
                        rightDotColor: widget.hasPendingAgentPrompt
                            ? colors.warning
                            : (widget.isChatStreaming
                                  ? activityColor
                                  : inactiveColor),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: l10n.mobileTabCanvas,
                  child: AppTactilePressable(
                    key: const Key('mobile_stage_dot_0'),
                    tier: AppTactileTier.micro,
                    pressScale: 1.0,
                    maxTiltDeg: 0.0,
                    hapticTier: AppHapticTier.selection,
                    onPressedChanged: (pressed) {
                      if (mounted && _isPressed != pressed) {
                        setState(() => _isPressed = pressed);
                      }
                    },
                    onTap: () => widget.onSelectStage(0),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: l10n.mobileTabChat,
                  child: AppTactilePressable(
                    key: const Key('mobile_stage_dot_1'),
                    tier: AppTactileTier.micro,
                    pressScale: 1.0,
                    maxTiltDeg: 0.0,
                    hapticTier: AppHapticTier.selection,
                    onPressedChanged: (pressed) {
                      if (mounted && _isPressed != pressed) {
                        setState(() => _isPressed = pressed);
                      }
                    },
                    onTap: () => widget.onSelectStage(1),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StageIndicatorPainter extends CustomPainter {
  final double page;
  final double dotSize;
  final double activeWidth;
  final double trackWidth;
  final Color activeColor;
  final Color leftDotColor;
  final Color rightDotColor;

  const _StageIndicatorPainter({
    required this.page,
    required this.dotSize,
    required this.activeWidth,
    required this.trackWidth,
    required this.activeColor,
    required this.leftDotColor,
    required this.rightDotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final originX = (size.width - trackWidth) / 2.0;
    final top = (size.height - dotSize) / 2.0;
    final radius = Radius.circular(dotSize / 2.0);
    final paint = Paint()..style = PaintingStyle.fill;

    // 1. 底层左右两个静止锚点圆点 (滑块离开时从尾部自然显露，抵达时无缝覆盖)
    paint.color = leftDotColor;
    canvas.drawRRect(
      RRect.fromLTRBR(originX, top, originX + dotSize, top + dotSize, radius),
      paint,
    );
    paint.color = rightDotColor;
    canvas.drawRRect(
      RRect.fromLTRBR(
        originX + trackWidth - dotSize,
        top,
        originX + trackWidth,
        top + dotSize,
        radius,
      ),
      paint,
    );

    // 2. 顶层液态滑移主色胶囊 (镜像对称 Worm 曲线：前导边抢先伸展，尾随边延迟收拢)
    final t = page.clamp(0.0, 1.0);
    final rightT = AppMotionCurves.inOut.transform((t / 0.72).clamp(0.0, 1.0));
    final leftT = AppMotionCurves.inOut.transform(
      ((t - 0.28) / 0.72).clamp(0.0, 1.0),
    );
    final travel = trackWidth - activeWidth;
    var pillLeft = originX + travel * leftT;
    var pillRight = originX + activeWidth + travel * rightT;

    // 边界橡皮筋弹性跟随 (配合 PageView 的 BouncingScrollPhysics)
    if (page < 0.0) {
      final stretch = (-page).clamp(0.0, 0.35) * 8.0;
      pillLeft -= stretch;
      pillRight -= stretch * 0.25;
    } else if (page > 1.0) {
      final stretch = (page - 1.0).clamp(0.0, 0.35) * 8.0;
      pillRight += stretch;
      pillLeft += stretch * 0.25;
    }

    paint.color = activeColor;
    canvas.drawRRect(
      RRect.fromLTRBR(pillLeft, top, pillRight, top + dotSize, radius),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _StageIndicatorPainter oldDelegate) {
    return oldDelegate.page != page ||
        oldDelegate.dotSize != dotSize ||
        oldDelegate.activeWidth != activeWidth ||
        oldDelegate.trackWidth != trackWidth ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.leftDotColor != leftDotColor ||
        oldDelegate.rightDotColor != rightDotColor;
  }
}

/// 移动端全屏创作页顶部无背景悬浮导航栏：L2 毛玻璃正圆返回键 + L1 三段药丸切换器 [提示词 | 参数 | 参考]
class _MobileComposerHeader extends StatelessWidget {
  final StudioSidebarTab activeTab;
  final bool hasActiveReference;
  final ValueChanged<StudioSidebarTab> onTabChanged;
  final VoidCallback onBack;

  const _MobileComposerHeader({
    required this.activeTab,
    required this.hasActiveReference,
    required this.onTabChanged,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final effectiveTab = switch (activeTab) {
      StudioSidebarTab.prompts ||
      StudioSidebarTab.parameters ||
      StudioSidebarTab.reference => activeTab,
      _ => StudioSidebarTab.prompts,
    };

    return Padding(
      key: const ValueKey('mobile_composer_header'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        6,
      ),
      child: Row(
        children: [
          AppIconButton(
            key: const Key('mobile_composer_back_button'),
            icon: Icons.arrow_back_rounded,
            size: 36,
            iconSize: 18,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.glass,
            tooltip: l10n.close,
            onPressed: onBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AppSegmentedCardBar<StudioSidebarTab>(
              items: [
                AppSegmentedItem(
                  key: const Key('mobile_nav_prompts'),
                  value: StudioSidebarTab.prompts,
                  label: l10n.tabPrompts,
                  tooltip: l10n.tabPrompts,
                ),
                AppSegmentedItem(
                  key: const Key('mobile_nav_parameters'),
                  value: StudioSidebarTab.parameters,
                  label: l10n.sidebarTabParameters,
                  tooltip: l10n.tabParameters,
                ),
                AppSegmentedItem(
                  key: const Key('mobile_nav_reference'),
                  value: StudioSidebarTab.reference,
                  label: l10n.sidebarTabReference,
                  tooltip: l10n.tabReference,
                  badge: hasActiveReference,
                ),
              ],
              selectedValue: effectiveTab,
              expand: true,
              radius: AppRadius.pill,
              spacing: 2,
              trackPadding: const EdgeInsets.all(3),
              itemPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 6,
              ),
              fontSize: 12.5,
              onValueChanged: onTabChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// 移动端词库全屏覆盖层顶部无背景悬浮返回栏：毛玻璃正圆返回键 + 无底标题 + 毛玻璃设置键
class _MobileLibraryOverlayHeader extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onOpenSettings;

  const _MobileLibraryOverlayHeader({
    required this.onBack,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      key: const ValueKey('mobile_library_header'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          AppIconButton(
            key: const Key('mobile_library_back_button'),
            icon: Icons.arrow_back_rounded,
            size: 36,
            iconSize: 18,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.glass,
            tooltip: l10n.close,
            onPressed: onBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AppIconLabel(
              leading: Icon(
                Icons.collections_bookmark_outlined,
                size: 17,
                color: colors.primary,
              ),
              label: l10n.tabLibrary,
              gap: 6,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          AppIconButton(
            key: const Key('mobile_library_settings_button'),
            icon: Icons.settings_outlined,
            size: 36,
            iconSize: 17,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.glass,
            tooltip: l10n.settings,
            onPressed: onOpenSettings,
          ),
        ],
      ),
    );
  }
}
