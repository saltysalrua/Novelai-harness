import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// ComfyUI 模式连接状态卡：Bridge 连接状态 / 服务地址 / 节点注册概览 / 刷新
///
/// ComfyUI 模式下取代模型选择区：模型与采样器由 ComfyUI 工作流决定，
/// 工作台只负责经 AI Bridge 推送提示词与参数。
class ParametersComfyConnectionCard extends StatelessWidget {
  final StudioViewModel viewModel;

  const ParametersComfyConnectionCard({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final status = viewModel.comfyUi.connectionStatus;
    final state = viewModel.comfyUi.bridgeState;

    final statusColor = switch (status) {
      ComfyUiConnectionStatus.connected => colors.success,
      ComfyUiConnectionStatus.connecting => colors.warning,
      ComfyUiConnectionStatus.disconnected => colors.error,
    };
    final statusText = switch (status) {
      ComfyUiConnectionStatus.connected => l10n.comfyStatusConnected,
      ComfyUiConnectionStatus.connecting => l10n.comfyStatusConnecting,
      ComfyUiConnectionStatus.disconnected => l10n.comfyStatusDisconnected,
    };

    return AppCardResize(
      alignment: Alignment.topLeft,
      child: AppSoftContainer(
        padding: const EdgeInsets.all(AppSpacing.mdLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.quick,
                  ),
                  curve: AppMotionCurves.smoothOut,
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppTextSwap(
                    text: statusText,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppAsyncIconButton(
                  isLoading: status == ComfyUiConnectionStatus.connecting,
                  icon: Icons.refresh_rounded,
                  size: 26,
                  iconSize: 16,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.dockRefreshTooltip,
                  onPressed: viewModel.comfyUi.refreshStatus,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              viewModel.config.comfyUiBaseUrl,
              style: TextStyle(
                fontSize: 12,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (status == ComfyUiConnectionStatus.connected && state != null)
              Text(
                state.canDrive
                    ? l10n.comfyBridgeNodeSummary(
                        state.promptNodeIds.length,
                        state.resolutionNodeIds.length,
                        state.paramsNodeIds.length,
                      )
                    : l10n.comfyBridgeNoPanelHint,
                style: TextStyle(
                  fontSize: 12,
                  color: state.canDrive ? colors.textSecondary : colors.warning,
                ),
              )
            else if (viewModel.comfyUi.lastError != null)
              Text(
                viewModel.comfyUi.lastError!,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
          ],
        ),
      ),
    );
  }
}

/// ComfyUI 模式采样区块：采样器与调度器两栏下拉。
///
/// 可选项实时来自服务器 `/object_info` (连接成功后自动拉取)；
/// 首项「跟随工作流」表示不下发该字段，保留画布节点自身的设置。
class ParametersComfySamplingSection extends StatelessWidget {
  final StudioViewModel viewModel;

  const ParametersComfySamplingSection({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final catalog = viewModel.comfyUi.optionCatalog;
    final hasCatalog = catalog != null && catalog.isNotEmpty;

    return AppCardResize(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPanelReveal(
            visible: !hasCatalog,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            child: AppSoftContainer(
              radius: AppRadius.md,
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 14, color: colors.textMuted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.comfyOptionsPendingHint,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppPanelReveal(
            visible: hasCatalog,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            child: hasCatalog
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppSectionHeader(
                              title: l10n.paramsSectionSampler,
                              padding: EdgeInsets.zero,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppDropdown<String>.simple(
                              value: viewModel.comfyUi.sampler,
                              items: ['', ...catalog.samplers],
                              labelOf: (v) =>
                                  v.isEmpty ? l10n.comfyFollowWorkflow : v,
                              iconOf: (_) => Icons.tune_rounded,
                              onChanged: viewModel.comfyUi.setSampler,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppSectionHeader(
                              title: l10n.comfySchedulerLabel,
                              padding: EdgeInsets.zero,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            AppDropdown<String>.simple(
                              value: viewModel.comfyUi.scheduler,
                              items: ['', ...catalog.schedulers],
                              labelOf: (v) =>
                                  v.isEmpty ? l10n.comfyFollowWorkflow : v,
                              iconOf: (_) => Icons.graphic_eq_rounded,
                              onChanged: viewModel.comfyUi.setScheduler,
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
