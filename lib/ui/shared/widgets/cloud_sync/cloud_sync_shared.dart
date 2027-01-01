import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloudflare_worker_manager_dialog.dart';

/// 云同步作用域显示名称（单一事实源，供快捷弹窗、Diff 弹窗、历史弹窗与设置页共用）
String cloudSyncScopeLabel(AppLocalizations l10n, CloudSyncScope scope) =>
    switch (scope) {
      CloudSyncScope.promptLibrary => l10n.cloudSyncScopePromptLibrary,
      CloudSyncScope.promptInbox => l10n.cloudSyncScopePromptInbox,
      CloudSyncScope.agentBundle => l10n.cloudSyncScopeAgentBundle,
      CloudSyncScope.preferences => l10n.cloudSyncScopePreferences,
      CloudSyncScope.usageLedger => l10n.cloudSyncScopeUsageLedger,
      CloudSyncScope.providerProfiles => l10n.cloudSyncScopeProviderProfiles,
      CloudSyncScope.sessions => l10n.cloudSyncScopeSessions,
      CloudSyncScope.libraryVectors => l10n.cloudSyncScopeLibraryVectors,
    };

/// 云同步作用域语义图标（单一事实源）
IconData cloudSyncScopeIcon(CloudSyncScope scope) => switch (scope) {
  CloudSyncScope.promptLibrary => Icons.collections_bookmark_outlined,
  CloudSyncScope.promptInbox => Icons.inbox_outlined,
  CloudSyncScope.agentBundle => Icons.extension_outlined,
  CloudSyncScope.preferences => Icons.tune_rounded,
  CloudSyncScope.usageLedger => Icons.receipt_long_outlined,
  CloudSyncScope.providerProfiles => Icons.hub_outlined,
  CloudSyncScope.sessions => Icons.forum_outlined,
  CloudSyncScope.libraryVectors => Icons.grain_rounded,
};

/// 提取 Worker 显示主机名 (`host[:port]`)
String? cloudSyncDisplayHost(CloudSyncConfig config) {
  final uri = config.resolveApiUri('/api/health');
  if (uri == null || uri.host.isEmpty) return null;
  return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
}

/// 格式化自动同步定时间隔文案
String cloudSyncIntervalLabel(AppLocalizations l10n, int minutes) =>
    minutes <= 0
    ? l10n.librarySyncIntervalChangeOnly
    : l10n.librarySyncIntervalMinutes(minutes);

/// 格式化一次全域云同步的结果摘要文案（供设置页与快捷浮窗共用）
String formatCloudSyncSummary(AppLocalizations l10n, CloudSyncResult result) {
  if (result.skippedByBudget) {
    return l10n.cloudSyncBudgetSkipped(
      result.dailyRequestsUsed,
      result.dailyRequestBudget,
    );
  }
  if (!result.hasChanges) {
    return l10n.cloudSyncSummaryUpToDate(result.httpRequests);
  }
  return l10n.cloudSyncSummaryDone(
    result.totalPushed,
    result.totalPulled,
    result.httpRequests,
  );
}

/// 格式化云同步历史记录的触发模式文案（供历史弹窗与快捷浮窗共用）
String cloudSyncModeLabel(AppLocalizations l10n, CloudSyncHistoryRecord rec) {
  if (rec.isAuto) return l10n.commonAuto;
  return switch (rec.mode) {
    PromptLibrarySyncMode.forcePush => l10n.cloudSyncHistoryModeForcePush,
    PromptLibrarySyncMode.forcePull => l10n.cloudSyncHistoryModeForcePull,
    PromptLibrarySyncMode.merge => l10n.cloudSyncHistoryModeManual,
  };
}

/// 统一语义计数胶囊（用于 Diff 底栏、历史记录卡片与状态概览）
class CloudSyncDeltaMetric extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const CloudSyncDeltaMetric({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppIconLabel(
      leading: Icon(icon, size: 13, color: color),
      label: label,
      gap: 3,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }
}

/// 统一云同步变更计数摘要组（推送 / 拉取 / 删除三联胶囊，支持 Row 与 Wrap 布局）
class CloudSyncDeltaSummary extends StatelessWidget {
  final int pushed;
  final int pulled;
  final int deleted;
  final IconData pushedIcon;
  final IconData pulledIcon;
  final IconData deletedIcon;
  final String? pushedLabel;
  final String? pulledLabel;
  final String? deletedLabel;
  final double spacing;
  final double? runSpacing;
  final List<Widget> trailing;

  const CloudSyncDeltaSummary({
    super.key,
    required this.pushed,
    required this.pulled,
    required this.deleted,
    this.pushedIcon = Icons.arrow_upward_rounded,
    this.pulledIcon = Icons.arrow_downward_rounded,
    this.deletedIcon = Icons.delete_outline_rounded,
    this.pushedLabel,
    this.pulledLabel,
    this.deletedLabel,
    this.spacing = 6,
    this.runSpacing,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final items = <Widget>[
      if (pushed > 0)
        CloudSyncDeltaMetric(
          icon: pushedIcon,
          label: pushedLabel ?? '$pushed',
          color: colors.primary,
        ),
      if (pulled > 0)
        CloudSyncDeltaMetric(
          icon: pulledIcon,
          label: pulledLabel ?? '$pulled',
          color: colors.success,
        ),
      if (deleted > 0)
        CloudSyncDeltaMetric(
          icon: deletedIcon,
          label: deletedLabel ?? '$deleted',
          color: colors.error,
        ),
      ...trailing,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    if (runSpacing != null) {
      return Wrap(
        spacing: spacing,
        runSpacing: runSpacing!,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: items,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          items[i],
        ],
      ],
    );
  }
}

/// 统一云同步状态概览卡片（快捷浮窗与设置页共用，Notion 极简圆角无重框风格）
class CloudSyncStatusCard extends StatelessWidget {
  final bool isReady;
  final bool isSyncing;
  final bool isTesting;
  final bool isCleaningUp;
  final bool legacyWorkerDetected;
  final String? syncStage;
  final String? hostLabel;
  final DateTime? lastSyncAt;
  final CloudSyncResult? lastResult;
  final int dailyRequestsUsed;
  final int dailyRequestBudget;
  final int pendingConflictCount;
  final bool isAutoPausedByFailures;
  final bool e2eeActive;
  final String? statusMessage;
  final bool statusIsSuccess;
  final String? lastSyncError;
  final VoidCallback? onResolveConflicts;
  final CloudSyncWorkerVersionCheck? workerVersionCheck;
  final VoidCallback? onManageWorker;
  final bool showLastResultSummary;
  final bool embedded;

  const CloudSyncStatusCard({
    super.key,
    required this.isReady,
    required this.isSyncing,
    this.isTesting = false,
    this.isCleaningUp = false,
    this.legacyWorkerDetected = false,
    this.syncStage,
    this.hostLabel,
    this.lastSyncAt,
    this.lastResult,
    required this.dailyRequestsUsed,
    required this.dailyRequestBudget,
    this.pendingConflictCount = 0,
    this.isAutoPausedByFailures = false,
    this.e2eeActive = false,
    this.statusMessage,
    this.statusIsSuccess = true,
    this.lastSyncError,
    this.onResolveConflicts,
    this.workerVersionCheck,
    this.onManageWorker,
    this.showLastResultSummary = true,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final busy = isSyncing || isTesting || isCleaningUp;
    final hasError = lastSyncError != null && lastSyncError!.isNotEmpty;
    final hasConflicts = pendingConflictCount > 0;
    final budgetRatio = dailyRequestBudget > 0
        ? (dailyRequestsUsed / dailyRequestBudget).clamp(0.0, 1.0)
        : 0.0;
    final budgetExhausted =
        dailyRequestBudget > 0 && dailyRequestsUsed >= dailyRequestBudget;

    final (
      IconData emblemIcon,
      Color emblemColor,
      String badgeLabel,
      AppBadgeVariant badgeVariant,
    ) = isSyncing
        ? (
            Icons.sync_rounded,
            colors.primary,
            syncStage ?? l10n.librarySyncingLabel,
            AppBadgeVariant.primary,
          )
        : !isReady
        ? (
            Icons.cloud_off_outlined,
            colors.warning,
            l10n.commonNotConfigured,
            AppBadgeVariant.warning,
          )
        : hasError
        ? (
            Icons.cloud_off_rounded,
            colors.error,
            l10n.librarySyncStatusError,
            AppBadgeVariant.error,
          )
        : legacyWorkerDetected
        ? (
            Icons.warning_amber_rounded,
            colors.warning,
            'Worker v1',
            AppBadgeVariant.warning,
          )
        : hasConflicts
        ? (
            Icons.warning_amber_rounded,
            colors.warning,
            l10n.cloudSyncDiffFilterConflict(pendingConflictCount),
            AppBadgeVariant.warning,
          )
        : (
            Icons.cloud_done_outlined,
            colors.success,
            l10n.librarySyncStatusConfigured,
            AppBadgeVariant.success,
          );

    final lastSyncText = lastSyncAt != null
        ? l10n.librarySyncLastSynced(
            DateFormat('MM-dd HH:mm').format(lastSyncAt!.toLocal()),
          )
        : l10n.librarySyncNeverSynced;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 顶部连接状态主行（限宽保护右侧长状态文案，防止窄屏挤爆左侧主机名与 E2EE 徽章）
        LayoutBuilder(
          builder: (context, constraints) {
            final maxBadgeWidth = (constraints.maxWidth * 0.38).clamp(
              72.0,
              148.0,
            );
            return Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: emblemColor.withValues(alpha: AppOpacity.tintMedium),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  alignment: Alignment.center,
                  child: Icon(emblemIcon, size: 19, color: emblemColor),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            hostLabel ?? l10n.cloudSyncConnectionSection,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (e2eeActive)
                            const AppBadge(
                              label: 'E2EE',
                              icon: Icons.lock_outline_rounded,
                              variant: AppBadgeVariant.neutral,
                              shape: AppBadgeShape.pill,
                              animate: false,
                              fontSize: 9.5,
                              iconSize: 10,
                            ),
                          if (workerVersionCheck case final check?
                              when check.status !=
                                  CloudSyncWorkerVersionStatus.unknown)
                            AppBadge(
                              label: switch (check.status) {
                                CloudSyncWorkerVersionStatus.upToDate =>
                                  l10n.cloudSyncWorkerVersionUpToDate(
                                    check.remoteVersion,
                                  ),
                                CloudSyncWorkerVersionStatus.updateAvailable =>
                                  l10n.cloudSyncWorkerVersionUpdateAvailable,
                                CloudSyncWorkerVersionStatus.remoteNewer =>
                                  l10n.cloudSyncWorkerVersionRemoteNewer,
                                CloudSyncWorkerVersionStatus.unknown =>
                                  l10n.cloudSyncWorkerVersionUnknown,
                              },
                              variant: switch (check.status) {
                                CloudSyncWorkerVersionStatus.upToDate =>
                                  AppBadgeVariant.success,
                                CloudSyncWorkerVersionStatus.updateAvailable =>
                                  AppBadgeVariant.warning,
                                CloudSyncWorkerVersionStatus.remoteNewer =>
                                  AppBadgeVariant.primary,
                                CloudSyncWorkerVersionStatus.unknown =>
                                  AppBadgeVariant.neutral,
                              },
                              shape: AppBadgeShape.pill,
                              animate: false,
                              fontSize: 9.5,
                              iconSize: 10,
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        lastSyncText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxBadgeWidth),
                  child: AppBadge(
                    label: badgeLabel,
                    variant: badgeVariant,
                    shape: AppBadgeShape.pill,
                    animate: false,
                  ),
                ),
              ],
            );
          },
        ),

        // 2. 同步/测试中流光进度条
        AppPanelReveal(
          visible: busy,
          enableBlur: false,
          child: const Padding(
            padding: EdgeInsets.only(top: AppSpacing.smMd),
            child: AppProgressBar(value: null, height: 3),
          ),
        ),

        // 3. 配额进度与最近同步变更摘要
        if (isReady) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.cloudSyncDailyBudgetUsage(
                        dailyRequestsUsed,
                        dailyRequestBudget,
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: budgetExhausted
                            ? colors.error
                            : colors.textSecondary,
                      ),
                    ),
                    if (showLastResultSummary && lastResult != null)
                      _LastResultCompactStrip(result: lastResult!),
                  ],
                ),
                const SizedBox(height: AppSpacing.xsSm),
                AppProgressBar(
                  value: budgetRatio,
                  height: 4,
                  useThresholdColors: true,
                  invertThresholds: true,
                ),
              ],
            ),
          ),
        ],

        // 4. 冲突提醒横幅
        AppPanelReveal(
          visible: hasConflicts,
          enableBlur: false,
          child: !hasConflicts
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.smMd),
                  child: _SemanticAlertBox(
                    icon: Icons.warning_amber_rounded,
                    accent: colors.warning,
                    background: colors.warning.withValues(
                      alpha: AppOpacity.tintSubtle,
                    ),
                    borderColor: colors.warning.withValues(
                      alpha: AppOpacity.borderActive,
                    ),
                    message: l10n.cloudSyncPendingConflictsBanner(
                      pendingConflictCount,
                    ),
                    trailing: onResolveConflicts != null
                        ? AppActionButton(
                            label: l10n.cloudSyncResolveConflictsButton,
                            variant: AppActionButtonVariant.outlined,
                            height: 28,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.smMd,
                            ),
                            onPressed: busy ? null : onResolveConflicts,
                          )
                        : null,
                  ),
                ),
        ),

        // 4.5 Worker 版本更新/兼容提醒横幅
        AppPanelReveal(
          visible:
              workerVersionCheck != null &&
              (workerVersionCheck!.needsUpgrade ||
                  workerVersionCheck!.isRemoteNewer),
          enableBlur: false,
          child: switch (workerVersionCheck) {
            final check? when check.needsUpgrade || check.isRemoteNewer =>
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.smMd),
                child: _SemanticAlertBox(
                  icon: check.needsUpgrade
                      ? Icons.system_update_alt_rounded
                      : Icons.info_outline_rounded,
                  accent: check.needsUpgrade ? colors.warning : colors.primary,
                  background:
                      (check.needsUpgrade ? colors.warning : colors.primary)
                          .withValues(alpha: AppOpacity.tintSubtle),
                  borderColor:
                      (check.needsUpgrade ? colors.warning : colors.primary)
                          .withValues(alpha: AppOpacity.disabled),
                  message: check.needsUpgrade
                      ? l10n.cloudSyncWorkerUpdateBanner(
                          formatCloudSyncWorkerVersionLabel(
                            check.remoteVersion,
                            check.remoteBuildHash,
                          ),
                          formatCloudSyncWorkerVersionLabel(
                            check.bundledVersion,
                            check.bundledBuildHash,
                          ),
                        )
                      : l10n.cloudSyncWorkerRemoteNewerBanner(
                          formatCloudSyncWorkerVersionLabel(
                            check.remoteVersion,
                            check.remoteBuildHash,
                          ),
                          formatCloudSyncWorkerVersionLabel(
                            check.bundledVersion,
                            check.bundledBuildHash,
                          ),
                        ),
                  trailing: check.needsUpgrade && onManageWorker != null
                      ? AppActionButton(
                          label: l10n.cloudSyncWorkerUpgradeAction,
                          variant: AppActionButtonVariant.outlined,
                          height: 28,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.smMd,
                          ),
                          onPressed: busy ? null : onManageWorker,
                        )
                      : null,
                ),
              ),
            _ => null,
          },
        ),

        // 5. 自动同步熔断暂停提醒
        AppPanelReveal(
          visible: isAutoPausedByFailures && !hasError,
          enableBlur: false,
          child: !(isAutoPausedByFailures && !hasError)
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.smMd),
                  child: _SemanticAlertBox(
                    icon: Icons.pause_circle_outline_rounded,
                    accent: colors.warning,
                    background: colors.warning.withValues(
                      alpha: AppOpacity.tintSubtle,
                    ),
                    borderColor: colors.warning.withValues(
                      alpha: AppOpacity.borderActive,
                    ),
                    message: l10n.cloudSyncAutoPausedBanner,
                  ),
                ),
        ),

        // 6. 状态反馈 / 错误横幅（支持一键复制错误）
        AppPanelReveal(
          visible:
              (statusMessage != null && statusMessage!.isNotEmpty) || hasError,
          enableBlur: false,
          child: (statusMessage != null && statusMessage!.isNotEmpty)
              ? Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.smMd),
                  child: _buildStatusOrErrorRow(
                    context,
                    isSuccess: statusIsSuccess,
                    message: statusMessage!,
                  ),
                )
              : (hasError
                    ? Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.smMd),
                        child: _buildStatusOrErrorRow(
                          context,
                          isSuccess: false,
                          message: l10n.librarySyncFailed(lastSyncError!),
                          copyText: lastSyncError,
                        ),
                      )
                    : null),
        ),
      ],
    );

    if (embedded) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: content,
      );
    }

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.mdLg),
      child: content,
    );
  }

  Widget _buildStatusOrErrorRow(
    BuildContext context, {
    required bool isSuccess,
    required String message,
    String? copyText,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    if (isSuccess) {
      return AppStatusBanner(isSuccess: true, message: message);
    }
    return _SemanticAlertBox(
      icon: Icons.error_outline_rounded,
      accent: colors.error,
      background: colors.errorSurface,
      borderColor: colors.error.withValues(alpha: AppOpacity.borderActive),
      message: message,
      trailing: AppIconButton(
        icon: Icons.copy_rounded,
        size: 24,
        iconSize: 13,
        variant: AppIconButtonVariant.ghost,
        tooltip: l10n.chatCopyMessageTooltip,
        onPressed: () {
          unawaited(
            Clipboard.setData(ClipboardData(text: copyText ?? message)),
          );
          showAppToast(
            context,
            message: l10n.cloudSyncErrorCopied,
            tone: AppToastTone.success,
            duration: AppToastDurations.short,
          );
        },
      ),
    );
  }
}

class _LastResultCompactStrip extends StatelessWidget {
  final CloudSyncResult result;

  const _LastResultCompactStrip({required this.result});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    if (result.skippedByBudget) {
      return Text(
        l10n.cloudSyncDiffSkip,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: colors.warning,
        ),
      );
    }
    if (!result.hasChanges) {
      return AppIconLabel(
        leading: Icon(
          Icons.check_circle_outline_rounded,
          size: 12.5,
          color: colors.success,
        ),
        label: l10n.cloudSyncHistoryRequestsLabel(result.httpRequests),
        gap: 3,
        style: TextStyle(fontSize: 11, color: colors.textMuted),
      );
    }
    final deleted = result.totalDeletedLocal + result.totalDeletedRemote;
    return CloudSyncDeltaSummary(
      pushed: result.totalPushed,
      pulled: result.totalPulled,
      deleted: deleted,
      trailing: [
        Text(
          '${result.httpRequests} req',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        ),
      ],
    );
  }
}

class _SemanticAlertBox extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final Color background;
  final Color borderColor;
  final String message;
  final Widget? trailing;

  const _SemanticAlertBox({
    required this.icon,
    required this.accent,
    required this.background,
    required this.borderColor,
    required this.message,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackTrailing = trailing != null && constraints.maxWidth < 360;
          final messageRow = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (trailing != null && !stackTrailing) ...[
                const SizedBox(width: AppSpacing.sm),
                trailing!,
              ],
            ],
          );
          if (!stackTrailing) return messageRow;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              messageRow,
              const SizedBox(height: AppSpacing.xsSm),
              Align(alignment: Alignment.centerRight, child: trailing!),
            ],
          );
        },
      ),
    );
  }
}

/// 云同步差异 / 历史弹窗共用的警告提示横幅
class CloudSyncWarningBanner extends StatelessWidget {
  final List<String> warnings;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double iconSize;
  final double gap;
  final double fontSize;

  const CloudSyncWarningBanner({
    super.key,
    required this.warnings,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.sm,
    ),
    this.margin,
    this.borderRadius = AppRadius.md,
    this.iconSize = 15,
    this.gap = 8,
    this.fontSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    if (warnings.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    return Container(
      padding: padding,
      margin: margin,
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: AppOpacity.tintSubtle),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: colors.warning.withValues(alpha: AppOpacity.borderActive),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.warning_amber_rounded,
              size: iconSize,
              color: colors.warning,
            ),
          ),
          SizedBox(width: gap),
          Expanded(
            child: Text(
              warnings.join('\n'),
              style: TextStyle(
                fontSize: fontSize,
                height: 1.35,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 云同步差异 / 历史弹窗共用的动作类型筛选胶囊栏
class CloudSyncDiffFilterBar<T> extends StatelessWidget {
  final T selectedValue;
  final ValueChanged<T> onValueChanged;
  final T allValue;
  final int totalCount;
  final T? conflictValue;
  final int conflictCount;
  final T uploadValue;
  final int uploadCount;
  final T downloadValue;
  final int downloadCount;
  final T deleteValue;
  final int deleteCount;
  final T skippedValue;
  final int skippedCount;

  const CloudSyncDiffFilterBar({
    super.key,
    required this.selectedValue,
    required this.onValueChanged,
    required this.allValue,
    required this.totalCount,
    this.conflictValue,
    this.conflictCount = 0,
    required this.uploadValue,
    required this.uploadCount,
    required this.downloadValue,
    required this.downloadCount,
    required this.deleteValue,
    required this.deleteCount,
    required this.skippedValue,
    required this.skippedCount,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final items = <AppSegmentedItem<T>>[
      AppSegmentedItem<T>(
        value: allValue,
        label: l10n.cloudSyncDiffFilterAll(totalCount),
      ),
      if (conflictValue != null &&
          (conflictCount > 0 || selectedValue == conflictValue))
        AppSegmentedItem<T>(
          value: conflictValue as T,
          label: l10n.cloudSyncDiffFilterConflict(conflictCount),
          icon: Icons.warning_amber_rounded,
          activeColor: colors.warning,
        ),
      if (uploadCount > 0 || selectedValue == uploadValue)
        AppSegmentedItem<T>(
          value: uploadValue,
          label: l10n.cloudSyncDiffFilterUpload(uploadCount),
          icon: Icons.cloud_upload_outlined,
        ),
      if (downloadCount > 0 || selectedValue == downloadValue)
        AppSegmentedItem<T>(
          value: downloadValue,
          label: l10n.cloudSyncDiffFilterDownload(downloadCount),
          icon: Icons.cloud_download_outlined,
          activeColor: colors.success,
        ),
      if (deleteCount > 0 || selectedValue == deleteValue)
        AppSegmentedItem<T>(
          value: deleteValue,
          label: l10n.cloudSyncDiffFilterDelete(deleteCount),
          icon: Icons.delete_outline_rounded,
          activeColor: colors.error,
        ),
      if (skippedCount > 0 || selectedValue == skippedValue)
        AppSegmentedItem<T>(
          value: skippedValue,
          label: l10n.cloudSyncDiffFilterSkipped(skippedCount),
          icon: Icons.block_rounded,
        ),
    ];

    return AppSegmentedPillBar<T>(
      scrollable: true,
      variant: AppPillVariant.soft,
      selectedValue: selectedValue,
      onValueChanged: onValueChanged,
      items: items,
    );
  }
}
