part of '../cloud_sync_settings_tab.dart';

/// Cloudflare Worker 连接配置区
class _CloudSyncConnectionSection extends StatelessWidget {
  final CloudSyncSettingsDraft draft;
  final VoidCallback onManageWorker;

  const _CloudSyncConnectionSection({
    required this.draft,
    required this.onManageWorker,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return AppSettingGroup(
      title: l10n.cloudSyncConnectionSection,
      trailing: AppActionButton(
        key: const Key('cloud_sync_manage_worker_button'),
        icon: Icons.rocket_launch_outlined,
        label: l10n.cloudSyncWorkerManageButton,
        height: AppFormMetrics.controlHeight,
        onPressed: onManageWorker,
      ),
      children: [
        AppSettingTile(
          title: l10n.settingsLibrarySyncEndpointTitle,
          control: AppTextField(
            controller: draft.endpointController,
            hintText: l10n.settingsLibrarySyncEndpointHint,
            maxWidth: AppFormMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncTokenTitle,
          control: AppKeyField(
            controller: draft.tokenController,
            hintText: l10n.settingsLibrarySyncTokenHint,
            width: AppFormMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncNamespaceTitle,
          control: AppTextField(
            controller: draft.namespaceController,
            hintText: l10n.settingsLibrarySyncNamespaceHint,
            width: AppFormMetrics.fieldWidthCompact,
            fillColor: colors.cardBackground,
          ),
        ),
      ],
    );
  }
}

/// 自动同步与免费额度保护区
class _CloudSyncAutoQuotaSection extends StatelessWidget {
  final CloudSyncSettingsDraft draft;
  final List<int> budgetOptions;
  final void Function(VoidCallback) mutateDraft;

  const _CloudSyncAutoQuotaSection({
    required this.draft,
    required this.budgetOptions,
    required this.mutateDraft,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.cloudSyncAutoAndQuotaSection,
      children: [
        AppSettingTile.switchTile(
          key: const Key('cloud_sync_auto_switch'),
          title: l10n.settingsLibrarySyncAutoTitle,
          subtitle: l10n.settingsLibrarySyncAutoSubtitle,
          value: draft.autoEnabled,
          onChanged: (val) => mutateDraft(() => draft.autoEnabled = val),
        ),
        AppPanelReveal(
          visible: draft.autoEnabled,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              spacing: AppSpacing.xs,
              children: [
                AppDropdownRowTile<int>.simple(
                  title: l10n.settingsLibrarySyncAutoIntervalTitle,
                  value: draft.autoIntervalMinutes,
                  valueMonospace: false,
                  items: CloudSyncConfig.allowedAutoSyncIntervals,
                  labelOf: (minutes) => cloudSyncIntervalLabel(l10n, minutes),
                  onChanged: (val) =>
                      mutateDraft(() => draft.autoIntervalMinutes = val),
                ),
                AppDropdownRowTile<int>.simple(
                  title: l10n.cloudSyncDailyBudgetTitle,
                  value: draft.dailyRequestBudget,
                  items: budgetOptions,
                  labelOf: (v) => '$v',
                  onChanged: (val) =>
                      mutateDraft(() => draft.dailyRequestBudget = val),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 覆盖与存储维护区（默认折叠防误操作）
class _CloudSyncMaintenanceSection extends StatelessWidget {
  final bool isExpanded;
  final bool isReady;
  final bool busy;
  final bool cleaning;
  final bool hasAnyEnabledScope;
  final PromptLibrarySyncMode? pendingOverwriteMode;
  final ValueChanged<bool> onExpansionChanged;
  final VoidCallback onRunGc;
  final ValueChanged<PromptLibrarySyncMode?> onPendingOverwriteChanged;
  final ValueChanged<PromptLibrarySyncMode> onConfirmOverwrite;

  const _CloudSyncMaintenanceSection({
    required this.isExpanded,
    required this.isReady,
    required this.busy,
    required this.cleaning,
    required this.hasAnyEnabledScope,
    required this.pendingOverwriteMode,
    required this.onExpansionChanged,
    required this.onRunGc,
    required this.onPendingOverwriteChanged,
    required this.onConfirmOverwrite,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return AppCollapsibleSection(
      title: l10n.cloudSyncMaintenanceSection,
      isExpanded: isExpanded,
      outlined: false,
      backgroundColor: colors.elevatedBackground,
      onExpansionChanged: onExpansionChanged,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppActionButton(
                icon: Icons.cleaning_services_outlined,
                label: l10n.cloudSyncRunGc,
                height: AppFormMetrics.controlHeight,
                isLoading: cleaning,
                onPressed: (!isReady || busy) ? null : onRunGc,
              ),
              AppActionButton(
                icon: Icons.cloud_upload_outlined,
                label: l10n.librarySyncForcePushMenu,
                height: AppFormMetrics.controlHeight,
                variant: pendingOverwriteMode == PromptLibrarySyncMode.forcePush
                    ? AppActionButtonVariant.danger
                    : AppActionButtonVariant.outlined,
                onPressed: (!isReady || busy || !hasAnyEnabledScope)
                    ? null
                    : () => onPendingOverwriteChanged(
                        pendingOverwriteMode == PromptLibrarySyncMode.forcePush
                            ? null
                            : PromptLibrarySyncMode.forcePush,
                      ),
              ),
              AppActionButton(
                icon: Icons.cloud_download_outlined,
                label: l10n.librarySyncForcePullMenu,
                height: AppFormMetrics.controlHeight,
                variant: pendingOverwriteMode == PromptLibrarySyncMode.forcePull
                    ? AppActionButtonVariant.danger
                    : AppActionButtonVariant.outlined,
                onPressed: (!isReady || busy || !hasAnyEnabledScope)
                    ? null
                    : () => onPendingOverwriteChanged(
                        pendingOverwriteMode == PromptLibrarySyncMode.forcePull
                            ? null
                            : PromptLibrarySyncMode.forcePull,
                      ),
              ),
            ],
          ),
          AppPanelReveal(
            visible: pendingOverwriteMode != null,
            enableBlur: false,
            child: pendingOverwriteMode == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.smMd),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.smMd),
                      decoration: BoxDecoration(
                        color: colors.errorSurface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: colors.error.withValues(
                            alpha: AppOpacity.disabled,
                          ),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final isNarrow = constraints.maxWidth < 420;
                          final messageWidget = Text(
                            pendingOverwriteMode ==
                                    PromptLibrarySyncMode.forcePush
                                ? l10n.librarySyncForcePushConfirmMessage
                                : l10n.librarySyncForcePullConfirmMessage,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textPrimary,
                            ),
                          );
                          final cancelButton = AppActionButton(
                            label: l10n.cancel,
                            variant: AppActionButtonVariant.ghost,
                            onPressed: () => onPendingOverwriteChanged(null),
                          );
                          final confirmButton = AppActionButton(
                            label: l10n.librarySyncOverwriteConfirmButton,
                            variant: AppActionButtonVariant.danger,
                            onPressed: () {
                              final mode = pendingOverwriteMode;
                              if (mode != null) onConfirmOverwrite(mode);
                            },
                          );
                          if (isNarrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                messageWidget,
                                const SizedBox(height: AppSpacing.sm),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: AppSpacing.xsSm,
                                  runSpacing: AppSpacing.xs,
                                  children: [cancelButton, confirmButton],
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: messageWidget),
                              const SizedBox(width: AppSpacing.sm),
                              cancelButton,
                              const SizedBox(width: AppSpacing.xsSm),
                              confirmButton,
                            ],
                          );
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
