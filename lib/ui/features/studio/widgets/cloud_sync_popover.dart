import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/prompt_library_sync_models.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_dialog_scaffold.dart';
import '../../../core/widgets/app_toast.dart';
import '../../settings/views/settings_dialog.dart';
import '../../settings/widgets/cloud_sync_settings_tab.dart';
import '../../settings/widgets/settings_shared.dart';
import '../view_models/studio_view_model.dart';
import 'cloud_sync_diff_dialog.dart';

/// 全局云同步快捷浮窗（从侧边栏 / 移动端顶栏 / 词库顶栏打开）
///
/// 严守零隐式请求原则：打开浮窗不发起任何网络请求，仅在用户主动点击「立即同步」时执行同步。
class CloudSyncQuickDialog extends StatelessWidget {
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

  Future<void> _syncNow(BuildContext context) async {
    final l10n = context.l10n;
    try {
      final result = await runInteractiveCloudSync(
        context,
        viewModel: viewModel,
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

  Future<void> _openHistory(BuildContext context) async {
    final history = await viewModel.cloudSync.loadHistory();
    if (!context.mounted) return;
    await CloudSyncHistoryDialog.show(context, history: history);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: viewModel.cloudSyncNotifier,
      builder: (context, _) {
        final ctrl = viewModel.cloudSync;
        final cfg = ctrl.syncConfig;
        final syncing = ctrl.isSyncing;
        final isReady =
            cfg.isConfigured && cfg.resolveApiUri('/api/health') != null;
        final lastSync = ctrl.lastSyncAt;
        final lastSyncText = lastSync != null
            ? l10n.librarySyncLastSynced(
                DateFormat('yyyy-MM-dd HH:mm').format(lastSync.toLocal()),
              )
            : l10n.librarySyncNeverSynced;
        final lastRes = ctrl.lastSyncResult;

        return AppDialogScaffold(
          title: l10n.settingsTabCloudSync,
          width: 420,
          minimalChrome: true,
          barrierDismissible: !syncing,
          onClose: syncing ? null : () => Navigator.of(context).pop(),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsSoftContainer(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AppBadge.pill(
                            label: syncing
                                ? (ctrl.syncStage ?? l10n.librarySyncingLabel)
                                : !isReady
                                ? l10n.librarySyncStatusUnconfigured
                                : ctrl.lastSyncError != null
                                ? l10n.librarySyncStatusError
                                : l10n.librarySyncStatusConfigured,
                            variant: syncing
                                ? AppBadgeVariant.primary
                                : !isReady
                                ? AppBadgeVariant.warning
                                : ctrl.lastSyncError != null
                                ? AppBadgeVariant.error
                                : AppBadgeVariant.success,
                          ),
                          AppBadge.pill(
                            label: l10n.cloudSyncDailyBudgetUsage(
                              ctrl.dailyRequestsUsed,
                              ctrl.dailyRequestBudget,
                            ),
                            variant: ctrl.isBudgetExhausted
                                ? AppBadgeVariant.error
                                : AppBadgeVariant.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        lastSyncText,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                      if (lastRes != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          formatCloudSyncSummary(l10n, lastRes),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                      if (ctrl.hasPendingConflicts) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(
                              color: colors.warning.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 15,
                                color: colors.warning,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  l10n.cloudSyncPendingConflictsBanner(
                                    ctrl.pendingConflictCount,
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (ctrl.lastSyncError != null &&
                          ctrl.lastSyncError!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          l10n.librarySyncFailed(ctrl.lastSyncError!),
                          style: TextStyle(fontSize: 12, color: colors.error),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          footerLeading: AppActionButton(
            icon: Icons.history_rounded,
            label: l10n.cloudSyncHistoryButton,
            variant: AppActionButtonVariant.ghost,
            onPressed: syncing ? null : () => _openHistory(context),
          ),
          actions: [
            AppActionButton(
              icon: Icons.tune_rounded,
              label: l10n.cloudSyncOpenSettings,
              variant: AppActionButtonVariant.outlined,
              onPressed: syncing
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      SettingsDialog.show(
                        context,
                        viewModel,
                        initialTabIndex: SettingsDialog.cloudSyncTabIndex,
                      );
                    },
            ),
            const SizedBox(width: 8),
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
