import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/cloud_sync_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync_diff_dialog.dart';

/// 全局云同步快捷弹窗（从侧边栏 / 移动端顶栏打开）
///
/// 严守零隐式请求原则：打开弹窗不发起任何网络请求，仅在用户主动点击「立即同步」时执行同步。
class CloudSyncQuickDialog extends StatefulWidget {
  final StudioViewModel viewModel;

  const CloudSyncQuickDialog({super.key, required this.viewModel});

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible:
          !(viewModel.cloudSync.isSyncing || viewModel.library.isSyncing),
      builder: (_) => CloudSyncQuickDialog(viewModel: viewModel),
    );
  }

  @override
  State<CloudSyncQuickDialog> createState() => _CloudSyncQuickDialogState();
}

class _CloudSyncQuickDialogState extends State<CloudSyncQuickDialog> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void initState() {
    super.initState();
    // 仅从本地持久化文件刷新最近历史记录（零网络请求）
    if (widget.viewModel.cloudSync.history.isEmpty) {
      widget.viewModel.cloudSync.loadHistory();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _syncNow(BuildContext context) async {
    final l10n = context.l10n;
    try {
      final result = await runInteractiveCloudSync(
        context,
        viewModel: widget.viewModel,
        mode: PromptLibrarySyncMode.merge,
      );
      if (!context.mounted || result == null) return;
      showAppToast(
        context,
        message: formatCloudSyncSummary(l10n, result),
        tone: result.skippedByBudget
            ? AppToastTone.warning
            : AppToastTone.success,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      if (!context.mounted) return;
      showAppToast(
        context,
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

  Future<void> _openHistory(
    BuildContext context, {
    int initialIndex = 0,
  }) async {
    final history = await widget.viewModel.cloudSync.loadHistory();
    if (!context.mounted) return;
    await CloudSyncHistoryDialog.show(
      context,
      history: history,
      initialIndex: initialIndex,
    );
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).pop();
    SettingsDialog.show(
      context,
      widget.viewModel,
      initialTabIndex: SettingsDialog.cloudSyncTabIndex,
    );
  }

  String _modeLabel(AppLocalizations l10n, CloudSyncHistoryRecord rec) {
    if (rec.isAuto) return l10n.cloudSyncHistoryModeAuto;
    return switch (rec.mode) {
      PromptLibrarySyncMode.forcePush => l10n.cloudSyncHistoryModeForcePush,
      PromptLibrarySyncMode.forcePull => l10n.cloudSyncHistoryModeForcePull,
      PromptLibrarySyncMode.merge => l10n.cloudSyncHistoryModeManual,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: widget.viewModel.cloudSyncNotifier,
      builder: (context, _) {
        final ctrl = widget.viewModel.cloudSync;
        final cfg = ctrl.syncConfig;
        final syncing = ctrl.isSyncing;
        final isReady =
            cfg.isConfigured && cfg.resolveApiUri('/api/health') != null;
        final host = cloudSyncDisplayHost(cfg);
        final hostLabel = host != null
            ? '$host · ${cfg.normalizedNamespace}'
            : null;
        final enabledScopes = [
          for (final scope in CloudSyncScope.orderedAll)
            if (cfg.enabledScopes.contains(scope)) scope,
        ];
        final recentHistory = ctrl.history.take(2).toList(growable: false);

        return AppDialogScaffold(
          title: l10n.settingsTabCloudSync,
          width: 480,
          maxHeight: 620,
          radius: AppRadius.xl,
          minimalChrome: true,
          barrierDismissible: !syncing,
          onClose: syncing ? null : () => Navigator.of(context).pop(),
          body: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 统一连接与配额状态卡
                CloudSyncStatusCard(
                  isReady: isReady,
                  isSyncing: syncing,
                  isTesting: ctrl.isTesting,
                  isCleaningUp: ctrl.isCleaningUp,
                  legacyWorkerDetected: ctrl.lastWorkerProtocolVersion == 1,
                  syncStage: ctrl.syncStage,
                  hostLabel: hostLabel,
                  lastSyncAt: ctrl.lastSyncAt,
                  lastResult: ctrl.lastSyncResult,
                  dailyRequestsUsed: ctrl.dailyRequestsUsed,
                  dailyRequestBudget: ctrl.dailyRequestBudget,
                  pendingConflictCount: ctrl.pendingConflictCount,
                  isAutoPausedByFailures: ctrl.isAutoPausedByFailures,
                  e2eeActive: cfg.canSyncSecretsE2ee,
                  lastSyncError: ctrl.lastSyncError,
                  onResolveConflicts:
                      (!isReady || syncing || !cfg.hasAnyEnabledScope)
                      ? null
                      : () => _syncNow(context),
                ),

                if (isReady) ...[
                  const SizedBox(height: 10),

                  // 2. 自动同步快捷开关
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
                  const SizedBox(height: 10),

                  // 3. 已启用同步范围摘要
                  SettingsSoftContainer(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.cloudSyncScopesSection,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            AppBadge(
                              label: l10n.cloudSyncScopesEnabledCount(
                                enabledScopes.length,
                                CloudSyncScope.orderedAll.length,
                              ),
                              variant: enabledScopes.isEmpty
                                  ? AppBadgeVariant.warning
                                  : AppBadgeVariant.neutral,
                              shape: AppBadgeShape.pill,
                              animate: false,
                              fontSize: 10.5,
                            ),
                          ],
                        ),
                        if (enabledScopes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final scope in enabledScopes)
                                _ScopeSummaryChip(
                                  icon: cloudSyncScopeIcon(scope),
                                  label: cloudSyncScopeLabel(l10n, scope),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // 4. 最近同步记录预览（点击直达对应历史详情）
                if (recentHistory.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SettingsSoftContainer(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.cloudSyncRecentActivity,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            if (!syncing)
                              SettingsInlineLink(
                                label: l10n.cloudSyncHistoryButton,
                                onTap: () => _openHistory(context),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (var i = 0; i < recentHistory.length; i++) ...[
                          if (i > 0) const SizedBox(height: 5),
                          _RecentRecordRow(
                            record: recentHistory[i],
                            modeLabel: _modeLabel(l10n, recentHistory[i]),
                            enabled: !syncing,
                            onTap: () => _openHistory(context, initialIndex: i),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          footerLeading: (!isReady && ctrl.history.isEmpty)
              ? null
              : AppActionButton(
                  icon: Icons.history_rounded,
                  label: l10n.cloudSyncHistoryButton,
                  variant: AppActionButtonVariant.ghost,
                  onPressed: syncing ? null : () => _openHistory(context),
                ),
          actions: !isReady
              ? [
                  AppActionButton(
                    icon: Icons.tune_rounded,
                    label: l10n.cloudSyncQuickConfigureNow,
                    variant: AppActionButtonVariant.primary,
                    onPressed: syncing ? null : () => _openSettings(context),
                  ),
                ]
              : [
                  AppActionButton(
                    icon: Icons.tune_rounded,
                    label: l10n.cloudSyncOpenSettings,
                    variant: AppActionButtonVariant.outlined,
                    onPressed: syncing ? null : () => _openSettings(context),
                  ),
                  AppActionButton(
                    icon: Icons.cloud_sync_outlined,
                    label: syncing
                        ? l10n.librarySyncingLabel
                        : (ctrl.hasPendingConflicts
                              ? l10n.cloudSyncResolveConflictsButton
                              : l10n.cloudSyncQuickSyncNow),
                    variant: AppActionButtonVariant.primary,
                    isLoading: syncing,
                    onPressed: (!isReady || syncing || !cfg.hasAnyEnabledScope)
                        ? null
                        : () => _syncNow(context),
                  ),
                ],
        );
      },
    );
  }
}

class _ScopeSummaryChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ScopeSummaryChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: AppIconLabel(
        leading: Icon(icon, size: 12.5, color: colors.textSecondary),
        label: label,
        gap: 5,
        style: TextStyle(fontSize: 11.5, color: colors.textPrimary),
      ),
    );
  }
}

class _RecentRecordRow extends StatefulWidget {
  final CloudSyncHistoryRecord record;
  final String modeLabel;
  final bool enabled;
  final VoidCallback onTap;

  const _RecentRecordRow({
    required this.record,
    required this.modeLabel,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_RecentRecordRow> createState() => _RecentRecordRowState();
}

class _RecentRecordRowState extends State<_RecentRecordRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final record = widget.record;
    final deleted = record.deletedLocalCount + record.deletedRemoteCount;
    final timeStr = DateFormat('MM-dd HH:mm').format(record.syncedAt.toLocal());

    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: (widget.enabled && _hovered)
                ? colors.mutedBackground.withValues(alpha: 0.7)
                : colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        timeStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppBadge(
                      label: widget.modeLabel,
                      variant: record.isAuto
                          ? AppBadgeVariant.neutral
                          : AppBadgeVariant.primary,
                      shape: AppBadgeShape.pill,
                      animate: false,
                      fontSize: 9.5,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (record.hasChanges) ...[
                if (record.pushedCount > 0) ...[
                  CloudSyncDeltaMetric(
                    icon: Icons.arrow_upward_rounded,
                    label: '${record.pushedCount}',
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                ],
                if (record.pulledCount > 0) ...[
                  CloudSyncDeltaMetric(
                    icon: Icons.arrow_downward_rounded,
                    label: '${record.pulledCount}',
                    color: colors.success,
                  ),
                  const SizedBox(width: 6),
                ],
                if (deleted > 0) ...[
                  CloudSyncDeltaMetric(
                    icon: Icons.delete_outline_rounded,
                    label: '$deleted',
                    color: colors.error,
                  ),
                  const SizedBox(width: 6),
                ],
              ] else ...[
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 13,
                  color: colors.success,
                ),
                const SizedBox(width: 6),
              ],
              if (record.warnings.isNotEmpty) ...[
                Icon(
                  Icons.warning_amber_rounded,
                  size: 13,
                  color: colors.warning,
                ),
                const SizedBox(width: 4),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
