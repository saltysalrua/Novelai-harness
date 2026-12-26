import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/cloud_sync/cloud_sync_diff_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

enum _CloudSyncPopoverTab { overview, history }

/// 全局云同步轻量锚定浮窗（极简高信噪比设计，无黑幕遮罩、零套娃弹窗）。
///
/// - 概览页只保留高频核心：连接状态与一行摘要、自动同步开关、一键「立即同步」；
/// - 切到「同步记录」原地平滑展开历史列表与单条 Diff 明细，顶栏采用柔和渐隐遮罩无硬分割线；
/// - 常规合并无冲突时直接完成，仅在存在真正冲突时收起浮窗并打开冲突裁决窗。
class CloudSyncPopover extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool preferAbove;

  const CloudSyncPopover({
    super.key,
    required this.viewModel,
    this.preferAbove = true,
  });

  /// 锚定在触发按钮附近弹出云同步浮窗（桌面侧栏默认向上，移动端顶栏默认向下）。
  static Future<void> show(
    BuildContext anchorContext, {
    required StudioViewModel viewModel,
    bool preferAbove = true,
  }) {
    return showAnchoredPopover<void>(
      context: anchorContext,
      preferAbove: preferAbove,
      gap: 6,
      minWidth: 324,
      maxWidth: 356,
      maxHeight: 460,
      builder: (_) =>
          CloudSyncPopover(viewModel: viewModel, preferAbove: preferAbove),
    );
  }

  @override
  State<CloudSyncPopover> createState() => _CloudSyncPopoverState();
}

class _CloudSyncPopoverState extends State<CloudSyncPopover> {
  _CloudSyncPopoverTab _tab = _CloudSyncPopoverTab.overview;
  int _historyNavEpoch = 0;

  @override
  void initState() {
    super.initState();
    // 仅从本地持久化文件刷新最近历史记录（零网络请求）
    if (widget.viewModel.cloudSync.history.isEmpty) {
      unawaited(widget.viewModel.cloudSync.loadHistory());
    }
  }

  void _switchTab(_CloudSyncPopoverTab next) {
    if (next == _CloudSyncPopoverTab.history) {
      unawaited(widget.viewModel.cloudSync.loadHistory());
      setState(() {
        _tab = next;
        _historyNavEpoch++;
      });
      return;
    }
    setState(() => _tab = next);
  }

  Future<void> _syncNow(BuildContext context) async {
    final l10n = context.l10n;
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    try {
      final result = await runInteractiveCloudSync(
        rootContext,
        previewSync: widget.viewModel.cloudSync.previewSync,
        applySyncPlan: widget.viewModel.cloudSync.applySyncPlan,
        mode: PromptLibrarySyncMode.merge,
        onBeforeShowDiffDialog: () {
          // 存在真正需要人工裁决的冲突时先收起轻浮窗，避免双层弹窗叠加
          if (mounted) {
            Navigator.of(context).pop();
          }
        },
      );
      if (!rootContext.mounted || result == null) return;
      showAppToast(
        rootContext,
        message: formatCloudSyncSummary(l10n, result),
        tone: result.skippedByBudget
            ? AppToastTone.warning
            : AppToastTone.success,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      if (!rootContext.mounted) return;
      showAppToast(
        rootContext,
        message: l10n.librarySyncFailed(e.toString()),
        tone: AppToastTone.error,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> _toggleAutoSync(bool enabled) async {
    final ctrl = widget.viewModel.cloudSync;
    final next = ctrl.syncConfig.copyWith(autoSyncEnabled: enabled);
    await ctrl.saveConfig(next);
    ctrl.reconfigureAutoSync();
  }

  void _openSettings(BuildContext context) {
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    if (!rootContext.mounted) return;
    unawaited(
      SettingsDialog.show(
        rootContext,
        widget.viewModel,
        initialTabIndex: SettingsDialog.cloudSyncTabIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return KeyedSubtree(
      key: const Key('cloud_sync_popover'),
      child: ListenableBuilder(
        listenable: widget.viewModel.cloudSyncNotifier,
        builder: (context, _) {
          final ctrl = widget.viewModel.cloudSync;
          final cfg = ctrl.syncConfig;
          final syncing = ctrl.isSyncing;
          final isReady =
              cfg.isConfigured && cfg.resolveApiUri('/api/health') != null;
          final showTabs = isReady || ctrl.history.isNotEmpty;
          final effectiveTab = showTabs ? _tab : _CloudSyncPopoverTab.overview;

          const double topHeaderReserve = 48.0;
          final header = Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
            child: Row(
              children: [
                Icon(
                  syncing ? Icons.sync_rounded : Icons.cloud_sync_outlined,
                  size: 16,
                  color: syncing ? colors.primary : colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.settingsTabCloudSync,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (showTabs) ...[
                  AppSegmentedPillBar<_CloudSyncPopoverTab>(
                    variant: AppPillVariant.soft,
                    selectedValue: effectiveTab,
                    onValueChanged: _switchTab,
                    items: [
                      AppSegmentedItem<_CloudSyncPopoverTab>(
                        value: _CloudSyncPopoverTab.overview,
                        label: l10n.cloudSyncOverviewTab,
                      ),
                      AppSegmentedItem<_CloudSyncPopoverTab>(
                        value: _CloudSyncPopoverTab.history,
                        label: l10n.cloudSyncHistoryButton,
                      ),
                    ],
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                AppIconButton(
                  key: const Key('cloud_sync_popover_settings_button'),
                  icon: Icons.tune_rounded,
                  size: 28,
                  iconSize: 15,
                  radius: AppRadius.sm,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.cloudSyncOpenSettings,
                  onPressed: syncing ? null : () => _openSettings(context),
                ),
              ],
            ),
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              final historyHeight = constraints.hasBoundedHeight
                  ? math.min(420.0, constraints.maxHeight)
                  : 420.0;
              return AnimatedSize(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.fast,
                ),
                curve: AppMotionCurves.smoothOut,
                alignment: widget.preferAbove
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: AppPageSideBySide(
                  index: effectiveTab == _CloudSyncPopoverTab.overview ? 0 : 1,
                  enableBlur: false,
                  child: effectiveTab == _CloudSyncPopoverTab.overview
                      ? _buildCompactOverview(
                          context,
                          header: header,
                          isReady: isReady,
                        )
                      : SizedBox(
                          height: historyHeight,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fill(
                                child: CloudSyncHistoryView(
                                  history: ctrl.history,
                                  compact: true,
                                  compactTopInset: topHeaderReserve,
                                  navigationEpoch: _historyNavEpoch,
                                ),
                              ),
                              Positioned.fill(
                                child: AppFloatingHeaderScrim(
                                  scrimHeight: topHeaderReserve + 14,
                                  stops: const [0.0, 0.72, 1.0],
                                  midStopAlpha: 0.92,
                                  useSafeArea: false,
                                  header: header,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// 极简概览页：只留连接状态一行摘要、必要告警/进度、自动同步开关与一键同步按钮。
  Widget _buildCompactOverview(
    BuildContext context, {
    required Widget header,
    required bool isReady,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    final ctrl = widget.viewModel.cloudSync;
    final cfg = ctrl.syncConfig;
    final syncing = ctrl.isSyncing;
    final hasError =
        ctrl.lastSyncError != null && ctrl.lastSyncError!.isNotEmpty;
    final hasConflicts = ctrl.hasPendingConflicts;
    final host = cloudSyncDisplayHost(cfg);
    final hostLabel = host != null
        ? '$host · ${cfg.normalizedNamespace}'
        : l10n.cloudSyncConnectionSection;

    final (
      Color dotColor,
      String badgeLabel,
      AppBadgeVariant badgeVariant,
    ) = syncing
        ? (
            colors.primary,
            ctrl.syncStage ?? l10n.librarySyncingLabel,
            AppBadgeVariant.primary,
          )
        : !isReady
        ? (
            colors.warning,
            l10n.librarySyncStatusUnconfigured,
            AppBadgeVariant.warning,
          )
        : hasError
        ? (colors.error, l10n.librarySyncStatusError, AppBadgeVariant.error)
        : ctrl.lastWorkerProtocolVersion == 1
        ? (colors.warning, 'Worker v1', AppBadgeVariant.warning)
        : hasConflicts
        ? (
            colors.warning,
            l10n.cloudSyncDiffFilterConflict(ctrl.pendingConflictCount),
            AppBadgeVariant.warning,
          )
        : (
            colors.success,
            l10n.librarySyncStatusConfigured,
            AppBadgeVariant.success,
          );

    final lastSyncText = ctrl.lastSyncAt != null
        ? DateFormat('MM-dd HH:mm').format(ctrl.lastSyncAt!.toLocal())
        : l10n.librarySyncNeverSynced;
    final metaLine = isReady
        ? '$lastSyncText · ${ctrl.dailyRequestsUsed}/${ctrl.dailyRequestBudget}'
        : lastSyncText;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: const EdgeInsets.fromLTRB(14, AppSpacing.xs, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 轻盈单卡状态摘要（无嵌套卡片、高信噪比两行）
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            hostLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (cfg.canSyncSecretsE2ee) ...[
                          const SizedBox(width: AppSpacing.xs),
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 12.5,
                            color: colors.textMuted,
                          ),
                        ],
                        const SizedBox(width: AppSpacing.sm),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 112),
                          child: AppBadge(
                            label: badgeLabel,
                            variant: badgeVariant,
                            shape: AppBadgeShape.pill,
                            animate: false,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Padding(
                      padding: const EdgeInsets.only(left: 15),
                      child: Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                    AppPanelReveal(
                      visible: syncing,
                      enableBlur: false,
                      child: const Padding(
                        padding: EdgeInsets.only(top: AppSpacing.sm),
                        child: AppProgressBar(value: null, height: 2.5),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. 仅在存在异常 / 冲突 / 熔断时才出现的精简提示行
              if (hasError) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colors.errorSurface.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: colors.error.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 14,
                        color: colors.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          ctrl.lastSyncError!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.3,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      AppIconButton(
                        icon: Icons.copy_rounded,
                        size: 24,
                        iconSize: 13,
                        variant: AppIconButtonVariant.ghost,
                        tooltip: l10n.chatCopyMessageTooltip,
                        onPressed: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(text: ctrl.lastSyncError!),
                            ),
                          );
                          showAppToast(
                            context,
                            message: l10n.cloudSyncErrorCopied,
                            tone: AppToastTone.success,
                            duration: const Duration(seconds: 2),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ] else if (ctrl.isAutoPausedByFailures) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  l10n.cloudSyncAutoPausedBanner,
                  style: TextStyle(fontSize: 11.5, color: colors.warning),
                ),
              ],

              // 3. 自动同步快捷开关
              if (isReady) ...[
                const SizedBox(height: AppSpacing.sm),
                AppSettingTile.switchTile(
                  key: const Key('cloud_sync_quick_auto_switch'),
                  title: l10n.settingsLibrarySyncAutoTitle,
                  subtitle: cfg.autoSyncEnabled
                      ? cloudSyncIntervalLabel(
                          l10n,
                          cfg.normalizedAutoSyncIntervalMinutes,
                        )
                      : null,
                  value: cfg.autoSyncEnabled,
                  margin: EdgeInsets.zero,
                  onChanged: syncing ? null : _toggleAutoSync,
                ),
              ],

              // 4. 底部主操作按钮（统一全圆角胶囊主 CTA，对齐生成图片按钮形态）
              const SizedBox(height: 10),
              if (!isReady)
                AppActionButton(
                  icon: Icons.tune_rounded,
                  label: l10n.cloudSyncQuickConfigureNow,
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  onPressed: syncing ? null : () => _openSettings(context),
                )
              else
                AppActionButton(
                  icon: Icons.cloud_sync_outlined,
                  label: syncing
                      ? (ctrl.syncStage ?? l10n.librarySyncingLabel)
                      : (hasConflicts
                            ? l10n.cloudSyncResolveConflictsButton
                            : l10n.cloudSyncQuickSyncNow),
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  isLoading: syncing,
                  onPressed: (syncing || !cfg.hasAnyEnabledScope)
                      ? null
                      : () => _syncNow(context),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
