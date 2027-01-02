part of 'studio_view.dart';

/// 移动端 Stage A 顶部无背景毛玻璃悬浮控制栏 (3-Shape Layer 1 Pills)：
/// 左：状态胶囊 (ComfyUI 或账号余额、V5 体力与免费状态)；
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
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildBar);

  Widget _buildBar(BuildContext context, BoxConstraints constraints) {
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
          // 左侧：L1 毛玻璃状态胶囊，免费 V5 优先保留体力。
          Flexible(
            child: StudioTourAnchor(
              id: StudioTourAnchorId.accountStatus,
              child: _MobileStatusPill(
                viewModel: viewModel,
                onOpenSettings: onOpenSettings,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),

          // 右侧：统一合并无框色阶悬浮胶囊 (词库 | 通知 · 云同步 · 设置 · 历史，
          // 30px 控件 + 上下 3px = 36px 与左胶囊等高；历史键置最右端且右内边距 3px，
          // 使其中心距胶囊右上角精确 (18, 18)，与展开后历史浮岛关闭键 0px 同心重合)
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xsSm / 2,
              AppSpacing.xsSm / 2,
              AppSpacing.xsSm / 2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListenableBuilder(
                  listenable: viewModel.canvas,
                  builder: (context, _) {
                    // 历史键占 30px，另有 2px 间距。极窄时收起词库文字，给账号状态留出空间。
                    final historyWidth = viewModel.canvas.gallery.length > 1
                        ? 32.0
                        : 0.0;
                    final iconOnly = constraints.maxWidth - historyWidth < 348;
                    return StudioTourAnchor(
                      id: StudioTourAnchorId.libraryNav,
                      child: AppToolChip(
                        key: const Key('mobile_nav_library'),
                        icon: Icons.collections_bookmark_outlined,
                        label: iconOnly ? '' : l10n.tabLibrary,
                        tooltip: l10n.tabLibrary,
                        variant: AppToolChipVariant.tinted,
                        fontSize: 12,
                        iconSize: 14,
                        height: 30,
                        padding: EdgeInsets.symmetric(
                          horizontal: iconOnly
                              ? AppSpacing.sm
                              : AppSpacing.smMd,
                        ),
                        radius: AppRadius.pill,
                        onTap: onOpenLibrary,
                      ),
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd / 2,
                  ),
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
                                  color: context.isDarkMode
                                      ? colors.elevatedBackground
                                      : colors.cardBackground,
                                  width: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xxs),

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
                                    color: context.isDarkMode
                                        ? colors.elevatedBackground
                                        : colors.cardBackground,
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
                const SizedBox(width: AppSpacing.xxs),

                // 全局设置入口
                StudioTourAnchor(
                  id: StudioTourAnchorId.settingsEntry,
                  child: AppIconButton(
                    key: const Key('mobile_nav_settings'),
                    icon: Icons.settings_outlined,
                    variant: AppIconButtonVariant.ghost,
                    size: 30,
                    iconSize: 16.5,
                    radius: AppRadius.pill,
                    tooltip: l10n.settings,
                    onPressed: onOpenSettings,
                  ),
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
                          AppTooltipCoordinator.dismissAll();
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

/// 移动端 Stage A 顶部左侧状态胶囊 (实时监听账号信息、免费状态与 ComfyUI 连接状态)
class _MobileStatusPill extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onOpenSettings;

  const _MobileStatusPill({required this.viewModel, this.onOpenSettings});

  @override
  State<_MobileStatusPill> createState() => _MobileStatusPillState();
}

class _MobileStatusPillState extends State<_MobileStatusPill> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  late final ValueNotifier<({bool isFree, bool isV5})> _workbenchStatusNotifier;
  late Listenable _listenable;

  static ({bool isFree, bool isV5}) _readWorkbenchStatus(
    StudioViewModel viewModel,
  ) => (
    isFree: viewModel.estimatedGenerationCost == 0,
    isV5: viewModel.params.model.isV5,
  );

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel,
    _workbenchStatusNotifier,
    widget.viewModel.comfyUi,
  ]);

  void _syncWorkbenchStatus() {
    final next = _readWorkbenchStatus(widget.viewModel);
    if (_workbenchStatusNotifier.value != next) {
      _workbenchStatusNotifier.value = next;
    }
  }

  @override
  void initState() {
    super.initState();
    _workbenchStatusNotifier = ValueNotifier<({bool isFree, bool isV5})>(
      _readWorkbenchStatus(widget.viewModel),
    );
    _listenable = _buildListenable();
    widget.viewModel.workbench.addListener(_syncWorkbenchStatus);
  }

  @override
  void didUpdateWidget(covariant _MobileStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.workbench.removeListener(_syncWorkbenchStatus);
      _syncWorkbenchStatus();
      _listenable = _buildListenable();
      widget.viewModel.workbench.addListener(_syncWorkbenchStatus);
    }
  }

  @override
  void dispose() {
    widget.viewModel.workbench.removeListener(_syncWorkbenchStatus);
    _workbenchStatusNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return ListenableBuilder(
      listenable: TickerMode.valuesOf(context).enabled
          ? _listenable
          : _emptyListenable,
      builder: (context, _) {
        final colors = context.colors;
        final l10n = context.l10n;
        final isComfy = viewModel.isComfyUiMode;
        final info = viewModel.accountInfo;

        final Color dotColor;
        final List<List<InlineSpan>> spanCandidates;
        TextSpan? staminaSpan;

        final separator = TextSpan(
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
                text: l10n.comfyBackendComfyUI,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ];
        } else if (info == null) {
          dotColor = colors.textMuted;
          spanCandidates = [
            [
              TextSpan(
                text: '—',
                semanticsLabel: l10n.dockNoAccountInfo,
                style: TextStyle(color: colors.textSecondary),
              ),
            ],
          ];
        } else {
          final isFree = viewModel.estimatedGenerationCost == 0;
          dotColor = isFree ? colors.success : colors.warning;
          final numberStyle = TextStyle(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: colors.textPrimary,
          );
          final balance = l10n.dockAnlasAmount(info.totalAnlas);
          final balanceSpan = TextSpan(text: balance, style: numberStyle);
          final digitsSpan = TextSpan(
            text: '${info.totalAnlas}',
            semanticsLabel: balance,
            style: numberStyle,
          );
          if (isFree && viewModel.params.model.isV5) {
            staminaSpan = TextSpan(
              text: '${info.staminaPercent.toStringAsFixed(0)}%',
              style: numberStyle,
            );
          }

          // 免费 V5 的体力固定在最前面。剩余空间优先显示余额，最后才加 Free。
          spanCandidates = [
            if (isFree)
              [
                balanceSpan,
                separator,
                TextSpan(
                  text: l10n.dockFree,
                  style: numberStyle.copyWith(color: colors.success),
                ),
              ],
            [balanceSpan],
            [digitsSpan],
            if (staminaSpan != null) const [],
          ];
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
                  child: AppTooltip(
                    message: isComfy
                        ? l10n.comfyBackendComfyUI
                        : l10n.dockRefreshTooltip,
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
                          AppSpacing.smMd,
                          0,
                          isComfy ? AppSpacing.smMd : AppSpacing.sm,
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
                            const SizedBox(width: AppSpacing.xsSm),
                            Flexible(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final chosen = _pickFittingSpans(
                                    context,
                                    candidates: spanCandidates,
                                    stamina: staminaSpan,
                                    separator: separator,
                                    baseStyle: baseTextStyle,
                                    maxWidth: constraints.maxWidth,
                                  );
                                  return FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text.rich(
                                      chosen,
                                      maxLines: 1,
                                      style: baseTextStyle,
                                    ),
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
                  AppTooltip(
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

  /// 体力按 100% 的宽度参与测量，避免 9% / 10% 或 99% / 100% 变化时切换文案。
  TextSpan _pickFittingSpans(
    BuildContext context, {
    required List<List<InlineSpan>> candidates,
    required TextSpan? stamina,
    required TextSpan separator,
    required TextStyle baseStyle,
    required double maxWidth,
  }) {
    // 按实际富文本测量：数字的无障碍标签比显示文字长，且数字有独立的字重和等宽特性。
    final resolvedStyle = DefaultTextStyle.of(context).style.merge(baseStyle);
    TextSpan label(List<InlineSpan> spans, {bool measure = false}) => TextSpan(
      style: measure ? resolvedStyle : null,
      children: [
        if (stamina != null) ...[
          measure ? TextSpan(text: '100%', style: stamina.style) : stamina,
          if (spans.isNotEmpty) separator,
        ],
        ...spans,
      ],
    );

    if (candidates.length <= 1 || !maxWidth.isFinite) {
      return label(candidates.first);
    }
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);

    for (var i = 0; i < candidates.length - 1; i++) {
      final painter = TextPainter(
        text: label(candidates[i], measure: true),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      final fits = painter.width <= maxWidth + 0.5;
      painter.dispose();
      if (fits) return label(candidates[i]);
    }
    return label(candidates.last);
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
    final inactiveColor = colors.textMuted.withValues(
      alpha: AppOpacity.borderActive,
    );
    final activityColor = colors.primary.withValues(alpha: AppOpacity.half);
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
                child: CustomPaint(
                  size: const Size(_canvasWidth, _hitHeight),
                  painter: _StageIndicatorPainter(
                    repaint: _animationListenable,
                    controller: controller,
                    pageIndexListenable: pageIndexListenable,
                    reduceMotion: reduceMotion,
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
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: AppTooltip(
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
                child: AppTooltip(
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
  final PageController controller;
  final ValueListenable<int> pageIndexListenable;
  final bool reduceMotion;
  final double dotSize;
  final double activeWidth;
  final double trackWidth;
  final Color activeColor;
  final Color leftDotColor;
  final Color rightDotColor;

  const _StageIndicatorPainter({
    required Listenable repaint,
    required this.controller,
    required this.pageIndexListenable,
    required this.reduceMotion,
    required this.dotSize,
    required this.activeWidth,
    required this.trackWidth,
    required this.activeColor,
    required this.leftDotColor,
    required this.rightDotColor,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final rawPage = (controller.hasClients && controller.positions.length == 1)
        ? (controller.page ?? pageIndexListenable.value.toDouble())
        : pageIndexListenable.value.toDouble();
    final page = reduceMotion ? rawPage.round().toDouble() : rawPage;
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
    return !identical(oldDelegate.controller, controller) ||
        !identical(oldDelegate.pageIndexListenable, pageIndexListenable) ||
        oldDelegate.reduceMotion != reduceMotion ||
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
        AppSpacing.xsSm,
      ),
      child: Row(
        children: [
          AppIconButton(
            key: const Key('mobile_composer_back_button'),
            icon: Icons.arrow_back_rounded,
            size: 36,
            iconSize: 18,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.floating,
            tooltip: l10n.close,
            onPressed: onBack,
          ),
          const SizedBox(width: AppSpacing.smMd),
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
              trackPadding: const EdgeInsets.all(AppSpacing.xsSm / 2),
              itemPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xsSm,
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
