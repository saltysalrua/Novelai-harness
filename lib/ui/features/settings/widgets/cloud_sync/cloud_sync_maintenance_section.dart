part of '../cloud_sync_settings_tab.dart';

/// Cloudflare Worker 连接配置区
class _CloudSyncConnectionSection extends StatelessWidget {
  final CloudSyncSettingsDraft draft;

  const _CloudSyncConnectionSection({required this.draft});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.cloudSyncConnectionSection),
        AppSettingTile(
          title: l10n.settingsLibrarySyncEndpointTitle,
          control: SettingsTextField(
            controller: draft.endpointController,
            hintText: l10n.settingsLibrarySyncEndpointHint,
            maxWidth: SettingsMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncTokenTitle,
          control: SettingsKeyField(
            controller: draft.tokenController,
            hintText: l10n.settingsLibrarySyncTokenHint,
            width: SettingsMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncNamespaceTitle,
          control: SettingsTextField(
            controller: draft.namespaceController,
            hintText: l10n.settingsLibrarySyncNamespaceHint,
            width: SettingsMetrics.fieldWidthCompact,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.cloudSyncAutoAndQuotaSection),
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
          child: SettingsNestedGroup(
            child: Column(
              children: [
                AppSettingTile(
                  title: l10n.settingsLibrarySyncAutoIntervalTitle,
                  control: AppDropdown<int>.simple(
                    value: draft.autoIntervalMinutes,
                    items: CloudSyncConfig.allowedAutoSyncIntervals,
                    labelOf: (minutes) => minutes <= 0
                        ? l10n.librarySyncIntervalChangeOnly
                        : l10n.librarySyncIntervalMinutes(minutes),
                    width: SettingsMetrics.dropdownWidth,
                    height: SettingsMetrics.controlHeight,
                    onChanged: (val) =>
                        mutateDraft(() => draft.autoIntervalMinutes = val),
                  ),
                ),
                AppSettingTile(
                  title: l10n.cloudSyncDailyBudgetTitle,
                  control: AppDropdown<int>.simple(
                    value: draft.dailyRequestBudget,
                    items: budgetOptions,
                    labelOf: (v) => '$v',
                    width: SettingsMetrics.fieldWidthCompact,
                    height: SettingsMetrics.controlHeight,
                    onChanged: (val) =>
                        mutateDraft(() => draft.dailyRequestBudget = val),
                  ),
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
                variant: AppActionButtonVariant.outlined,
                isLoading: cleaning,
                onPressed: (!isReady || busy) ? null : onRunGc,
              ),
              AppActionButton(
                icon: Icons.cloud_upload_outlined,
                label: l10n.librarySyncForcePushMenu,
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
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.errorSurface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: colors.error.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              pendingOverwriteMode ==
                                      PromptLibrarySyncMode.forcePush
                                  ? l10n.librarySyncForcePushConfirmMessage
                                  : l10n.librarySyncForcePullConfirmMessage,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppActionButton(
                            label: l10n.cancel,
                            variant: AppActionButtonVariant.ghost,
                            onPressed: () => onPendingOverwriteChanged(null),
                          ),
                          const SizedBox(width: 6),
                          AppActionButton(
                            label: l10n.librarySyncOverwriteConfirmButton,
                            variant: AppActionButtonVariant.danger,
                            onPressed: () {
                              final mode = pendingOverwriteMode;
                              if (mode != null) onConfirmOverwrite(mode);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
