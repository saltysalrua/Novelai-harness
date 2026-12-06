import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/prompt_library_sync_models.dart';
import '../../../../data/services/config_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_collapsible_section.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/app_setting_tile.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_transitions.dart';
import '../../../core/widgets/smooth_scroll_controller.dart';
import '../../studio/view_models/studio_view_model.dart';
import '../../studio/widgets/cloud_sync_diff_dialog.dart';
import 'settings_shared.dart';

/// 格式化一次全域云同步的结果摘要文案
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

/// 云同步独立页草稿状态
class CloudSyncSettingsDraft {
  CloudSyncSettingsDraft(AppConfig config, {required this.onChanged})
    : endpointController = TextEditingController(
        text: config.promptSyncEndpoint,
      ),
      tokenController = TextEditingController(text: config.promptSyncToken),
      namespaceController = TextEditingController(
        text: config.promptSyncNamespace,
      ),
      e2eePassphraseController = TextEditingController(
        text: config.cloudSyncE2eePassphrase,
      ),
      autoEnabled = config.promptSyncAutoEnabled,
      autoIntervalMinutes = CloudSyncConfig(
        autoSyncIntervalMinutes: config.promptSyncAutoIntervalMinutes,
      ).normalizedAutoSyncIntervalMinutes,
      enabledScopes = CloudSyncScope.parseIdList(
        config.cloudSyncEnabledScopes,
        fallbackToDefault: false,
      ),
      secretsE2ee = config.cloudSyncSecretsE2ee,
      includeSessionImages = config.cloudSyncIncludeSessionImages,
      dailyRequestBudget = config.cloudSyncDailyRequestBudget.clamp(
        CloudSyncConfig.minDailyRequestBudget,
        CloudSyncConfig.maxDailyRequestBudget,
      ) {
    for (final c in _controllers) {
      c.addListener(notifyChanged);
    }
  }

  final VoidCallback onChanged;
  final TextEditingController endpointController;
  final TextEditingController tokenController;
  final TextEditingController namespaceController;
  final TextEditingController e2eePassphraseController;

  bool autoEnabled;
  int autoIntervalMinutes;
  Set<CloudSyncScope> enabledScopes;
  bool secretsE2ee;
  bool includeSessionImages;
  int dailyRequestBudget;

  List<TextEditingController> get _controllers => [
    endpointController,
    tokenController,
    namespaceController,
    e2eePassphraseController,
  ];

  void notifyChanged() => onChanged();

  CloudSyncConfig toConfig() {
    final ns = namespaceController.text.trim();
    return CloudSyncConfig(
      endpoint: endpointController.text.trim(),
      token: tokenController.text.trim(),
      namespace: ns.isEmpty ? 'default' : ns,
      autoSyncEnabled: autoEnabled,
      autoSyncIntervalMinutes: autoIntervalMinutes,
      enabledScopes: Set.of(enabledScopes),
      syncSecretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphraseController.text.trim(),
      includeSessionImages: includeSessionImages,
      dailyRequestBudget: dailyRequestBudget,
    );
  }

  bool isDirtyAgainst(AppConfig base) {
    final draftNs = namespaceController.text.trim().isEmpty
        ? 'default'
        : namespaceController.text.trim();
    final baseNs = base.promptSyncNamespace.trim().isEmpty
        ? 'default'
        : base.promptSyncNamespace.trim();
    final baseInterval = CloudSyncConfig(
      autoSyncIntervalMinutes: base.promptSyncAutoIntervalMinutes,
    ).normalizedAutoSyncIntervalMinutes;
    final baseScopes = CloudSyncScope.parseIdList(
      base.cloudSyncEnabledScopes,
      fallbackToDefault: false,
    );
    return endpointController.text.trim() != base.promptSyncEndpoint.trim() ||
        tokenController.text.trim() != base.promptSyncToken.trim() ||
        draftNs != baseNs ||
        autoEnabled != base.promptSyncAutoEnabled ||
        autoIntervalMinutes != baseInterval ||
        !setEquals(enabledScopes, baseScopes) ||
        secretsE2ee != base.cloudSyncSecretsE2ee ||
        e2eePassphraseController.text.trim() !=
            base.cloudSyncE2eePassphrase.trim() ||
        includeSessionImages != base.cloudSyncIncludeSessionImages ||
        dailyRequestBudget !=
            base.cloudSyncDailyRequestBudget.clamp(
              CloudSyncConfig.minDailyRequestBudget,
              CloudSyncConfig.maxDailyRequestBudget,
            );
  }

  void dispose() {
    for (final c in _controllers) {
      c.removeListener(notifyChanged);
      c.dispose();
    }
  }
}

/// 设置 → 云同步 独立页面 (Cloudflare Workers + D1 全域批量同步中心)
class CloudSyncSettingsTab extends StatefulWidget {
  final StudioViewModel viewModel;
  final CloudSyncSettingsDraft draft;

  const CloudSyncSettingsTab({
    super.key,
    required this.viewModel,
    required this.draft,
  });

  @override
  State<CloudSyncSettingsTab> createState() => _CloudSyncSettingsTabState();
}

class _CloudSyncSettingsTabState extends State<CloudSyncSettingsTab> {
  static const List<int> _budgetPresets = [100, 250, 500, 1000, 2000, 5000];

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  bool _maintenanceExpanded = false;
  PromptLibrarySyncMode? _pendingOverwriteMode;
  String _statusMessage = '';
  bool _statusIsSuccess = true;
  bool _legacyWorkerDetected = false;

  CloudSyncSettingsDraft get _draft => widget.draft;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  Future<void> _handleTestConnection() async {
    final l10n = context.l10n;
    final cfg = _draft.toConfig();
    if (!cfg.isConfigured) {
      setState(() {
        _statusIsSuccess = false;
        _statusMessage = l10n.librarySyncStatusUnconfigured;
      });
      return;
    }
    try {
      final health = await widget.viewModel.cloudSync.testConnection(cfg);
      if (!mounted) return;
      final sizeMb = (health.blobBytes / (1024 * 1024)).toStringAsFixed(2);
      setState(() {
        _legacyWorkerDetected = !health.supportsV2Batch;
        _statusIsSuccess = true;
        _statusMessage = health.supportsV2Batch
            ? l10n.cloudSyncWorkerV2Ready(
                health.workerVersion,
                health.activeEntries,
                health.blobCount,
                sizeMb,
              )
            : '${l10n.librarySyncTestSuccess(health.activeEntries, health.blobCount, health.revision)} · ${l10n.cloudSyncWorkerLegacyWarning}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsSuccess = false;
        _statusMessage = l10n.librarySyncTestFailed(e.toString());
      });
    }
  }

  Future<void> _handleSync(PromptLibrarySyncMode mode) async {
    final l10n = context.l10n;
    final cfg = _draft.toConfig();
    setState(() {
      _pendingOverwriteMode = null;
      _statusMessage = '';
    });
    await widget.viewModel.cloudSync.saveConfig(cfg);
    if (!mounted) return;

    try {
      final result = await runInteractiveCloudSync(
        context,
        viewModel: widget.viewModel,
        mode: mode,
        overrideConfig: cfg,
      );
      if (!mounted || result == null) return;
      final summary = formatCloudSyncSummary(l10n, result);
      final warningSuffix = result.warnings.isNotEmpty
          ? '\n${result.warnings.join('\n')}'
          : '';
      setState(() {
        _legacyWorkerDetected = result.workerProtocolVersion == 1;
        _statusIsSuccess = !result.skippedByBudget;
        _statusMessage = '$summary$warningSuffix';
      });
      showAppToast(
        context,
        message: summary,
        tone: result.skippedByBudget
            ? AppToastTone.warning
            : AppToastTone.success,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = l10n.librarySyncFailed(e.toString());
      setState(() {
        _statusIsSuccess = false;
        _statusMessage = msg;
      });
      showAppToast(
        context,
        message: msg,
        tone: AppToastTone.error,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> _handleOpenHistory() async {
    final history = await widget.viewModel.cloudSync.loadHistory();
    if (!mounted) return;
    await CloudSyncHistoryDialog.show(context, history: history);
  }

  Future<void> _handleRunGc() async {
    final l10n = context.l10n;
    final cfg = _draft.toConfig();
    try {
      final deleted = await widget.viewModel.cloudSync.runGarbageCollection(cfg);
      if (!mounted) return;
      final msg = l10n.cloudSyncGcDone(deleted);
      setState(() {
        _statusIsSuccess = true;
        _statusMessage = msg;
      });
      showAppToast(
        context,
        message: msg,
        tone: AppToastTone.success,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusIsSuccess = false;
        _statusMessage = l10n.librarySyncFailed(e.toString());
      });
    }
  }

  String _scopeTitle(AppLocalizations l10n, CloudSyncScope scope) =>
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: widget.viewModel.cloudSyncNotifier,
      builder: (context, _) {
        final ctrl = widget.viewModel.cloudSync;
        final syncing = ctrl.isSyncing;
        final testing = ctrl.isTesting;
        final cleaning = ctrl.isCleaningUp;
        final busy = syncing || testing || cleaning;
        final draftCfg = _draft.toConfig();
        final isReady =
            draftCfg.isConfigured && draftCfg.resolveApiUri('/api/health') != null;
        final lastSync = ctrl.lastSyncAt;
        final lastSyncText = lastSync != null
            ? l10n.librarySyncLastSynced(
                DateFormat('yyyy-MM-dd HH:mm').format(lastSync.toLocal()),
              )
            : l10n.librarySyncNeverSynced;
        final budgetOptions = <int>{
          ..._budgetPresets,
          _draft.dailyRequestBudget,
        }.toList()..sort();

        return LayoutBuilder(
          builder: (context, constraints) {
            final hPad = constraints.maxWidth > 984
                ? (constraints.maxWidth - 920) / 2
                : (constraints.maxWidth < 560 ? 16.0 : 32.0);
            return SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 84),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 状态与操作概览
                  AppSectionHeader(
                    title: l10n.cloudSyncStatusSection,
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        AppActionButton(
                          key: const Key('cloud_sync_history_button'),
                          icon: Icons.history_rounded,
                          label: l10n.cloudSyncHistoryButton,
                          variant: AppActionButtonVariant.ghost,
                          height: SettingsMetrics.toolbarHeight,
                          onPressed: busy ? null : _handleOpenHistory,
                        ),
                        AppActionButton(
                          key: const Key('cloud_sync_test_button'),
                          icon: Icons.network_check_rounded,
                          label: testing
                              ? l10n.librarySyncTesting
                              : l10n.librarySyncTestConnection,
                          height: SettingsMetrics.toolbarHeight,
                          isLoading: testing,
                          onPressed: (!isReady || busy)
                              ? null
                              : _handleTestConnection,
                        ),
                        AppActionButton(
                          key: const Key('cloud_sync_now_button'),
                          icon: Icons.cloud_sync_outlined,
                          label: syncing
                              ? (ctrl.syncStage ?? l10n.librarySyncingLabel)
                              : l10n.cloudSyncQuickSyncNow,
                          variant: AppActionButtonVariant.primary,
                          height: SettingsMetrics.toolbarHeight,
                          isLoading: syncing,
                          onPressed:
                              (!isReady || busy || !draftCfg.hasAnyEnabledScope)
                              ? null
                              : () => _handleSync(PromptLibrarySyncMode.merge),
                        ),
                      ],
                    ),
                  ),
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
                                  : _legacyWorkerDetected
                                  ? 'Worker v1'
                                  : l10n.librarySyncStatusConfigured,
                              variant: syncing
                                  ? AppBadgeVariant.primary
                                  : !isReady || _legacyWorkerDetected
                                  ? AppBadgeVariant.warning
                                  : AppBadgeVariant.success,
                            ),
                            AppBadge.pill(
                              label: l10n.cloudSyncDailyBudgetUsage(
                                ctrl.dailyRequestsUsed,
                                _draft.dailyRequestBudget,
                              ),
                              variant:
                                  ctrl.dailyRequestsUsed >=
                                      _draft.dailyRequestBudget
                                  ? AppBadgeVariant.error
                                  : AppBadgeVariant.neutral,
                            ),
                            Text(
                              lastSyncText,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        if (ctrl.hasPendingConflicts) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: colors.warning.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(
                                color: colors.warning.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: colors.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.cloudSyncPendingConflictsBanner(
                                      ctrl.pendingConflictCount,
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AppActionButton(
                                  label: l10n.cloudSyncResolveConflictsButton,
                                  variant: AppActionButtonVariant.outlined,
                                  height: 28,
                                  onPressed: (!isReady || busy)
                                      ? null
                                      : () => _handleSync(
                                          PromptLibrarySyncMode.merge,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_statusMessage.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SettingsStatusBanner(
                            isSuccess: _statusIsSuccess,
                            message: _statusMessage,
                          ),
                        ] else if (ctrl.lastSyncError != null &&
                            ctrl.lastSyncError!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SettingsStatusBanner(
                            isSuccess: false,
                            message: l10n.librarySyncFailed(ctrl.lastSyncError!),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // 2. Cloudflare Worker 连接配置
                  AppSectionHeader(title: l10n.cloudSyncConnectionSection),
                  AppSettingTile(
                    title: l10n.settingsLibrarySyncEndpointTitle,
                    control: SettingsTextField(
                      controller: _draft.endpointController,
                      hintText: l10n.settingsLibrarySyncEndpointHint,
                      maxWidth: SettingsMetrics.fieldWidth,
                      fillColor: colors.cardBackground,
                    ),
                  ),
                  AppSettingTile(
                    title: l10n.settingsLibrarySyncTokenTitle,
                    control: SettingsKeyField(
                      controller: _draft.tokenController,
                      hintText: l10n.settingsLibrarySyncTokenHint,
                      width: SettingsMetrics.fieldWidth,
                      fillColor: colors.cardBackground,
                    ),
                  ),
                  AppSettingTile(
                    title: l10n.settingsLibrarySyncNamespaceTitle,
                    control: SettingsTextField(
                      controller: _draft.namespaceController,
                      hintText: l10n.settingsLibrarySyncNamespaceHint,
                      width: SettingsMetrics.fieldWidthCompact,
                      fillColor: colors.cardBackground,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // 3. 同步内容自由勾选 (8 个独立模块 + 加密/图片细项)
                  AppSectionHeader(
                    title: l10n.cloudSyncScopesSection,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppActionButton(
                          label: l10n.cloudSyncSelectDefaultScopes,
                          variant: AppActionButtonVariant.ghost,
                          height: SettingsMetrics.toolbarHeight,
                          onPressed: () => _mutate(
                            () => _draft.enabledScopes = Set.of(
                              CloudSyncScope.defaultEnabled,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        AppActionButton(
                          label: l10n.cloudSyncSelectAllScopes,
                          variant: AppActionButtonVariant.ghost,
                          height: SettingsMetrics.toolbarHeight,
                          onPressed: () => _mutate(
                            () => _draft.enabledScopes = Set.of(
                              CloudSyncScope.orderedAll,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final scope in CloudSyncScope.orderedAll) ...[
                    AppSettingTile.switchTile(
                      key: Key('cloud_sync_scope_${scope.id}'),
                      title: _scopeTitle(l10n, scope),
                      value: _draft.enabledScopes.contains(scope),
                      onChanged: (enabled) => _mutate(() {
                        final next = Set<CloudSyncScope>.from(
                          _draft.enabledScopes,
                        );
                        if (enabled) {
                          next.add(scope);
                        } else {
                          next.remove(scope);
                        }
                        _draft.enabledScopes = next;
                      }),
                    ),
                    if (scope == CloudSyncScope.providerProfiles)
                      AppPanelReveal(
                        visible: _draft.enabledScopes.contains(
                          CloudSyncScope.providerProfiles,
                        ),
                        enableBlur: false,
                        child: SettingsNestedGroup(
                          child: Column(
                            children: [
                              AppSettingTile.switchTile(
                                key: const Key('cloud_sync_e2ee_switch'),
                                title: l10n.cloudSyncSecretsE2eeTitle,
                                subtitle: l10n.cloudSyncSecretsE2eeSubtitle,
                                value: _draft.secretsE2ee,
                                onChanged: (val) =>
                                    _mutate(() => _draft.secretsE2ee = val),
                              ),
                              AppPanelReveal(
                                visible: _draft.secretsE2ee,
                                enableBlur: false,
                                child: AppSettingTile(
                                  title: l10n.cloudSyncE2eePassphraseTitle,
                                  control: SettingsKeyField(
                                    controller: _draft.e2eePassphraseController,
                                    hintText: l10n.cloudSyncE2eePassphraseHint,
                                    width: SettingsMetrics.fieldWidth,
                                    fillColor: colors.cardBackground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (scope == CloudSyncScope.sessions)
                      AppPanelReveal(
                        visible: _draft.enabledScopes.contains(
                          CloudSyncScope.sessions,
                        ),
                        enableBlur: false,
                        child: SettingsNestedGroup(
                          child: AppSettingTile.switchTile(
                            key: const Key('cloud_sync_session_images_switch'),
                            title: l10n.cloudSyncIncludeSessionImagesTitle,
                            value: _draft.includeSessionImages,
                            onChanged: (val) => _mutate(
                              () => _draft.includeSessionImages = val,
                            ),
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: AppSpacing.lg),

                  // 4. 自动同步与免费额度保护
                  AppSectionHeader(title: l10n.cloudSyncAutoAndQuotaSection),
                  AppSettingTile.switchTile(
                    key: const Key('cloud_sync_auto_switch'),
                    title: l10n.settingsLibrarySyncAutoTitle,
                    subtitle: l10n.settingsLibrarySyncAutoSubtitle,
                    value: _draft.autoEnabled,
                    onChanged: (val) => _mutate(() => _draft.autoEnabled = val),
                  ),
                  AppPanelReveal(
                    visible: _draft.autoEnabled,
                    enableBlur: false,
                    child: SettingsNestedGroup(
                      child: Column(
                        children: [
                          AppSettingTile(
                            title: l10n.settingsLibrarySyncAutoIntervalTitle,
                            control: AppDropdown<int>.simple(
                              value: _draft.autoIntervalMinutes,
                              items: CloudSyncConfig.allowedAutoSyncIntervals,
                              labelOf: (minutes) => minutes <= 0
                                  ? l10n.librarySyncIntervalChangeOnly
                                  : l10n.librarySyncIntervalMinutes(minutes),
                              width: SettingsMetrics.dropdownWidth,
                              height: SettingsMetrics.controlHeight,
                              onChanged: (val) => _mutate(
                                () => _draft.autoIntervalMinutes = val,
                              ),
                            ),
                          ),
                          AppSettingTile(
                            title: l10n.cloudSyncDailyBudgetTitle,
                            control: AppDropdown<int>.simple(
                              value: _draft.dailyRequestBudget,
                              items: budgetOptions,
                              labelOf: (v) => '$v',
                              width: SettingsMetrics.fieldWidthCompact,
                              height: SettingsMetrics.controlHeight,
                              onChanged: (val) => _mutate(
                                () => _draft.dailyRequestBudget = val,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // 5. 覆盖与存储维护（默认折叠防误操作）
                  AppCollapsibleSection(
                    title: l10n.cloudSyncMaintenanceSection,
                    isExpanded: _maintenanceExpanded,
                    onExpansionChanged: (v) => setState(() {
                      _maintenanceExpanded = v;
                      if (!v) _pendingOverwriteMode = null;
                    }),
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
                              onPressed: (!isReady || busy) ? null : _handleRunGc,
                            ),
                            AppActionButton(
                              icon: Icons.cloud_upload_outlined,
                              label: l10n.librarySyncForcePushMenu,
                              variant: AppActionButtonVariant.outlined,
                              onPressed:
                                  (!isReady || busy || !draftCfg.hasAnyEnabledScope)
                                  ? null
                                  : () => setState(
                                      () => _pendingOverwriteMode =
                                          PromptLibrarySyncMode.forcePush,
                                    ),
                            ),
                            AppActionButton(
                              icon: Icons.cloud_download_outlined,
                              label: l10n.librarySyncForcePullMenu,
                              variant: AppActionButtonVariant.outlined,
                              onPressed:
                                  (!isReady || busy || !draftCfg.hasAnyEnabledScope)
                                  ? null
                                  : () => setState(
                                      () => _pendingOverwriteMode =
                                          PromptLibrarySyncMode.forcePull,
                                    ),
                            ),
                          ],
                        ),
                        AppPanelReveal(
                          visible: _pendingOverwriteMode != null,
                          enableBlur: false,
                          child: _pendingOverwriteMode == null
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: colors.errorSurface,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      border: Border.all(
                                        color: colors.error.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _pendingOverwriteMode ==
                                                    PromptLibrarySyncMode
                                                        .forcePush
                                                ? l10n
                                                      .librarySyncForcePushConfirmMessage
                                                : l10n
                                                      .librarySyncForcePullConfirmMessage,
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
                                          onPressed: () => setState(
                                            () => _pendingOverwriteMode = null,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        AppActionButton(
                                          label: l10n
                                              .librarySyncOverwriteConfirmButton,
                                          variant:
                                              AppActionButtonVariant.danger,
                                          onPressed: () =>
                                              _handleSync(_pendingOverwriteMode!),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
