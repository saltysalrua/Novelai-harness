part of 'studio_view.dart';

/// 移动端 Stage A 顶部无背景毛玻璃悬浮控制栏 (3-Shape Layer 1 Pills)：
/// 左：状态胶囊 (模型 · 免费/点数 · V5 体力)；
/// 右：词库胶囊 + 通知/云同步/设置组合胶囊。
class _MobileStageATopBar extends StatelessWidget {
  final StudioViewModel viewModel;
  final int unreadNotificationCount;
  final VoidCallback onOpenLibrary;
  final ValueChanged<BuildContext> onOpenNotifications;
  final VoidCallback onOpenCloudSync;
  final VoidCallback onOpenSettings;

  const _MobileStageATopBar({
    required this.viewModel,
    required this.unreadNotificationCount,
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // 左侧：L1 毛玻璃状态胶囊 (左贴齐，超窄屏自动收缩省略)
          Flexible(
            child: _MobileStatusPill(viewModel: viewModel),
          ),
          const SizedBox(width: 8),

          // 右侧：词库胶囊 + 通知/云同步/设置组合胶囊 (右贴齐)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppFloatingDock(
                surface: AppFloatingDockSurface.glassPill,
                radius: AppRadius.pill,
                padding: EdgeInsets.zero,
                child: InkWell(
                  key: const Key('mobile_nav_library'),
                  onTap: onOpenLibrary,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: SizedBox(
                    height: 36,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        child: AppIconLabel(
                          leading: Icon(
                            Icons.collections_bookmark_outlined,
                            size: 15,
                            color: colors.primary,
                          ),
                          label: l10n.tabLibrary,
                          gap: 5,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AppFloatingDock(
                surface: AppFloatingDockSurface.glassPill,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 通知铃铛
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Builder(
                          builder: (buttonContext) => AppIconButton(
                            key: const Key('mobile_nav_notifications'),
                            icon: Icons.notifications_none_rounded,
                            variant: AppIconButtonVariant.ghost,
                            size: 32,
                            iconSize: 17,
                            radius: AppRadius.pill,
                            tooltip: l10n.notificationsTooltip,
                            onPressed: () => onOpenNotifications(buttonContext),
                          ),
                        ),
                        if (unreadNotificationCount > 0)
                          Positioned(
                            top: 5,
                            right: 5,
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

                    // 云同步快捷入口
                    ListenableBuilder(
                      listenable: viewModel.cloudSyncNotifier,
                      builder: (context, _) {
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
                              size: 32,
                              iconSize: 17,
                              radius: AppRadius.pill,
                              tooltip: l10n.cloudSyncSidebarTooltip,
                              onPressed: onOpenCloudSync,
                            ),
                            if (syncing || hasError || hasConflicts)
                              Positioned(
                                top: 5,
                                right: 5,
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

                    // 全局设置入口
                    AppIconButton(
                      key: const Key('mobile_nav_settings'),
                      icon: Icons.settings_outlined,
                      variant: AppIconButtonVariant.ghost,
                      size: 32,
                      iconSize: 17,
                      radius: AppRadius.pill,
                      tooltip: l10n.settings,
                      onPressed: onOpenSettings,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 移动端 Stage A 顶部左侧状态胶囊 (实时监听模型、预估费用与账号体力 / ComfyUI 状态)
class _MobileStatusPill extends StatelessWidget {
  final StudioViewModel viewModel;

  const _MobileStatusPill({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        viewModel,
        viewModel.workbench,
        viewModel.comfyUi,
      ]),
      builder: (context, _) {
        final colors = context.colors;
        final l10n = context.l10n;
        final isComfy = viewModel.isComfyUiMode;
        final info = viewModel.accountInfo;
        final cost = viewModel.estimatedGenerationCost;
        final model = viewModel.params.model;

        final Color dotColor;
        final List<InlineSpan> spans;

        if (isComfy) {
          final status = viewModel.comfyUi.connectionStatus;
          dotColor = switch (status) {
            ComfyUiConnectionStatus.connected => colors.success,
            ComfyUiConnectionStatus.connecting => colors.warning,
            ComfyUiConnectionStatus.disconnected => colors.error,
          };
          spans = [
            TextSpan(
              text: 'ComfyUI',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ];
        } else {
          final isFree = cost == 0;
          dotColor = info == null
              ? colors.textMuted
              : (isFree ? colors.success : colors.warning);
          final costText = isFree ? 'Free' : (cost > 0 ? '$cost' : 'Anlas');
          final showStamina = info != null && model.isV5;

          spans = [
            TextSpan(
              text: shortNaiModelLabel(model),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            TextSpan(
              text: ' · ',
              style: TextStyle(color: colors.textMuted),
            ),
            TextSpan(
              text: costText,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isFree ? colors.success : colors.warning,
              ),
            ),
            if (showStamina) ...[
              TextSpan(
                text: ' · ',
                style: TextStyle(color: colors.textMuted),
              ),
              TextSpan(
                text: '${info.staminaPercent.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ];
        }

        return Tooltip(
          message: isComfy ? 'ComfyUI' : l10n.dockRefreshTooltip,
          child: AppFloatingDock(
            key: const Key('mobile_status_pill'),
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: EdgeInsets.zero,
            child: InkWell(
              onTap: isComfy
                  ? viewModel.comfyUi.refreshStatus
                  : () => viewModel.refreshAccountInfo(),
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: SizedBox(
                height: 36,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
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
                        child: Text.rich(
                          TextSpan(children: spans),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 移动端双舞台底部极简页码圆点指示器 (Stage A 画布 ↔ Stage B 助手)
/// 移动端底部双圆点舞台指示器：直接监听 [PageController] 做平滑圆点宽度插值，
/// 彻底消除切页触发的根级重建。
class _MobileStageIndicator extends StatelessWidget {
  final PageController controller;
  final ValueListenable<int> pageIndexListenable;
  final bool isGenerating;
  final bool isChatStreaming;
  final ValueChanged<int> onSelectStage;

  const _MobileStageIndicator({
    required this.controller,
    required this.pageIndexListenable,
    required this.isGenerating,
    required this.isChatStreaming,
    required this.onSelectStage,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return AnimatedBuilder(
      animation: Listenable.merge([controller, pageIndexListenable]),
      builder: (context, _) {
        final page = (controller.hasClients && controller.positions.length == 1)
            ? (controller.page ?? pageIndexListenable.value.toDouble())
            : pageIndexListenable.value.toDouble();
        final t = page.clamp(0.0, 1.0);

        Widget buildDot({
          required int index,
          required Key key,
          required double progress,
          required bool hasActivity,
          required String tooltip,
        }) {
          final width = 6.5 + (20.0 - 6.5) * progress;
          final inactiveColor = hasActivity
              ? colors.primary.withValues(alpha: 0.55)
              : colors.textMuted.withValues(alpha: 0.35);
          final color = Color.lerp(inactiveColor, colors.primary, progress)!;

          return Tooltip(
            message: tooltip,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelectStage(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Container(
                  width: width,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildDot(
              index: 0,
              key: const Key('mobile_stage_dot_0'),
              progress: 1.0 - t,
              hasActivity: isGenerating,
              tooltip: l10n.mobileTabCanvas,
            ),
            buildDot(
              index: 1,
              key: const Key('mobile_stage_dot_1'),
              progress: t,
              hasActivity: isChatStreaming,
              tooltip: l10n.mobileTabChat,
            ),
          ],
        );
      },
    );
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: EdgeInsets.zero,
            child: AppIconButton(
              key: const Key('mobile_composer_back_button'),
              icon: Icons.arrow_back_rounded,
              size: 36,
              iconSize: 18,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              tooltip: l10n.close,
              onPressed: onBack,
            ),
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
                horizontal: 8,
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: EdgeInsets.zero,
            child: AppIconButton(
              key: const Key('mobile_library_back_button'),
              icon: Icons.arrow_back_rounded,
              size: 36,
              iconSize: 18,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              tooltip: l10n.close,
              onPressed: onBack,
            ),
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
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: EdgeInsets.zero,
            child: AppIconButton(
              key: const Key('mobile_library_settings_button'),
              icon: Icons.settings_outlined,
              size: 36,
              iconSize: 17,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              tooltip: l10n.settings,
              onPressed: onOpenSettings,
            ),
          ),
        ],
      ),
    );
  }
}
