import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync_diff_dialog.dart';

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
class CloudSyncSettingsDraft implements NotifiableSettingsDraft {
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

  @override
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

class _CloudSyncSettingsTabState extends State<CloudSyncSettingsTab>
    with SettingsDraftMutateMixin<CloudSyncSettingsTab> {
  static const List<int> _budgetPresets = [100, 250, 500, 1000, 2000, 5000];

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  bool _maintenanceExpanded = false;
  PromptLibrarySyncMode? _pendingOverwriteMode;
  String _statusMessage = '';
  bool _statusIsSuccess = true;
  bool _legacyWorkerDetected = false;
  int _subTabIndex = 0; // 0 = 配置, 1 = 同步记录（原地切页，零套娃弹窗）
  late Listenable _mergedListenable;

  CloudSyncSettingsDraft get _draft => widget.draft;

  Listenable _buildMergedListenable() => Listenable.merge([
    widget.viewModel.cloudSyncNotifier,
    _draft.endpointController,
    _draft.tokenController,
    _draft.namespaceController,
    _draft.e2eePassphraseController,
  ]);

  @override
  void initState() {
    super.initState();
    _mergedListenable = _buildMergedListenable();
    if (widget.viewModel.cloudSync.history.isEmpty) {
      unawaited(widget.viewModel.cloudSync.loadHistory());
    }
  }

  @override
  void didUpdateWidget(covariant CloudSyncSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft ||
        oldWidget.viewModel != widget.viewModel) {
      _mergedListenable = _buildMergedListenable();
    }
  }

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
        controller: widget.viewModel.cloudSync,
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

  void _switchSubTab(int nextIndex) {
    if (nextIndex == 1) {
      unawaited(widget.viewModel.cloudSync.loadHistory());
    }
    setState(() => _subTabIndex = nextIndex);
  }

  Future<void> _handleRunGc() async {
    final l10n = context.l10n;
    final cfg = _draft.toConfig();
    try {
      final deleted = await widget.viewModel.cloudSync.runGarbageCollection(
        cfg,
      );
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: _mergedListenable,
      builder: (context, _) {
        final ctrl = widget.viewModel.cloudSync;
        final syncing = ctrl.isSyncing;
        final testing = ctrl.isTesting;
        final cleaning = ctrl.isCleaningUp;
        final busy = syncing || testing || cleaning;
        final draftCfg = _draft.toConfig();
        final isReady =
            draftCfg.isConfigured &&
            draftCfg.resolveApiUri('/api/health') != null;
        final host = cloudSyncDisplayHost(draftCfg);
        final hostLabel = host != null
            ? '$host · ${draftCfg.normalizedNamespace}'
            : null;
        final budgetOptions = <int>{
          ..._budgetPresets,
          _draft.dailyRequestBudget,
        }.toList()..sort();

        return LayoutBuilder(
          builder: (context, constraints) {
            final hPad = constraints.maxWidth > 984
                ? (constraints.maxWidth - 920) / 2
                : (constraints.maxWidth < 560 ? 16.0 : 32.0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 顶部原地切页栏（配置 ↔ 同步记录）+ 快捷测试/同步操作
                Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 8),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppSegmentedPillBar<int>(
                        key: const Key('cloud_sync_history_button'),
                        variant: AppPillVariant.soft,
                        selectedValue: _subTabIndex,
                        onValueChanged: _switchSubTab,
                        items: [
                          AppSegmentedItem<int>(
                            value: 0,
                            label: l10n.cloudSyncConfigTab,
                            icon: Icons.tune_rounded,
                          ),
                          AppSegmentedItem<int>(
                            value: 1,
                            label: l10n.cloudSyncHistoryButton,
                            icon: Icons.history_rounded,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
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
                                (!isReady ||
                                    busy ||
                                    !draftCfg.hasAnyEnabledScope)
                                ? null
                                : () =>
                                      _handleSync(PromptLibrarySyncMode.merge),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: AppPageStack(
                    index: _subTabIndex,
                    itemCount: 2,
                    itemBuilder: (context, pageIndex) {
                      if (pageIndex == 1) {
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                            (hPad - 14).clamp(0.0, double.infinity),
                            4,
                            (hPad - 16).clamp(0.0, double.infinity),
                            12,
                          ),
                          child: CloudSyncHistoryView(
                            history: ctrl.history,
                            compact: false,
                          ),
                        );
                      }
                      return SingleChildScrollView(
                        controller: _scrollController,
                        padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 84),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. 状态概览卡
                            CloudSyncStatusCard(
                              isReady: isReady,
                              isSyncing: syncing,
                              isTesting: testing,
                              isCleaningUp: cleaning,
                              legacyWorkerDetected:
                                  _legacyWorkerDetected ||
                                  ctrl.lastWorkerProtocolVersion == 1,
                              syncStage: ctrl.syncStage,
                              hostLabel: hostLabel,
                              lastSyncAt: ctrl.lastSyncAt,
                              lastResult: ctrl.lastSyncResult,
                              dailyRequestsUsed: ctrl.dailyRequestsUsed,
                              dailyRequestBudget: _draft.dailyRequestBudget,
                              pendingConflictCount: ctrl.pendingConflictCount,
                              isAutoPausedByFailures:
                                  ctrl.isAutoPausedByFailures,
                              e2eeActive: draftCfg.canSyncSecretsE2ee,
                              statusMessage: _statusMessage,
                              statusIsSuccess: _statusIsSuccess,
                              lastSyncError: ctrl.lastSyncError,
                              onResolveConflicts: (!isReady || busy)
                                  ? null
                                  : () => _handleSync(
                                      PromptLibrarySyncMode.merge,
                                    ),
                            ),
                            const SizedBox(height: AppSpacing.lg),

                            // 2. Cloudflare Worker 连接配置
                            AppSectionHeader(
                              title: l10n.cloudSyncConnectionSection,
                            ),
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
                                  AppBadge(
                                    label: l10n.cloudSyncScopesEnabledCount(
                                      _draft.enabledScopes.length,
                                      CloudSyncScope.orderedAll.length,
                                    ),
                                    variant: _draft.enabledScopes.isEmpty
                                        ? AppBadgeVariant.warning
                                        : AppBadgeVariant.neutral,
                                    shape: AppBadgeShape.pill,
                                    animate: false,
                                    fontSize: 10.5,
                                  ),
                                  const SizedBox(width: 8),
                                  AppActionButton(
                                    label: l10n.cloudSyncSelectDefaultScopes,
                                    variant: AppActionButtonVariant.ghost,
                                    height: SettingsMetrics.toolbarHeight,
                                    onPressed: () => mutateDraft(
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
                                    onPressed: () => mutateDraft(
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
                                title: cloudSyncScopeLabel(l10n, scope),
                                value: _draft.enabledScopes.contains(scope),
                                onChanged: (enabled) => mutateDraft(() {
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
                                          key: const Key(
                                            'cloud_sync_e2ee_switch',
                                          ),
                                          title: l10n.cloudSyncSecretsE2eeTitle,
                                          subtitle:
                                              l10n.cloudSyncSecretsE2eeSubtitle,
                                          value: _draft.secretsE2ee,
                                          onChanged: (val) => mutateDraft(
                                            () => _draft.secretsE2ee = val,
                                          ),
                                        ),
                                        AppPanelReveal(
                                          visible: _draft.secretsE2ee,
                                          enableBlur: false,
                                          child: AppSettingTile(
                                            title: l10n
                                                .cloudSyncE2eePassphraseTitle,
                                            subtitle:
                                                _draft
                                                    .e2eePassphraseController
                                                    .text
                                                    .trim()
                                                    .isEmpty
                                                ? l10n.cloudSyncE2eePassphraseRequired
                                                : null,
                                            control: SettingsKeyField(
                                              controller: _draft
                                                  .e2eePassphraseController,
                                              hintText: l10n
                                                  .cloudSyncE2eePassphraseHint,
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
                                      key: const Key(
                                        'cloud_sync_session_images_switch',
                                      ),
                                      title: l10n
                                          .cloudSyncIncludeSessionImagesTitle,
                                      value: _draft.includeSessionImages,
                                      onChanged: (val) => mutateDraft(
                                        () => _draft.includeSessionImages = val,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                            const SizedBox(height: AppSpacing.lg),

                            // 4. 自动同步与免费额度保护
                            AppSectionHeader(
                              title: l10n.cloudSyncAutoAndQuotaSection,
                            ),
                            AppSettingTile.switchTile(
                              key: const Key('cloud_sync_auto_switch'),
                              title: l10n.settingsLibrarySyncAutoTitle,
                              subtitle: l10n.settingsLibrarySyncAutoSubtitle,
                              value: _draft.autoEnabled,
                              onChanged: (val) =>
                                  mutateDraft(() => _draft.autoEnabled = val),
                            ),
                            AppPanelReveal(
                              visible: _draft.autoEnabled,
                              enableBlur: false,
                              child: SettingsNestedGroup(
                                child: Column(
                                  children: [
                                    AppSettingTile(
                                      title: l10n
                                          .settingsLibrarySyncAutoIntervalTitle,
                                      control: AppDropdown<int>.simple(
                                        value: _draft.autoIntervalMinutes,
                                        items: CloudSyncConfig
                                            .allowedAutoSyncIntervals,
                                        labelOf: (minutes) => minutes <= 0
                                            ? l10n.librarySyncIntervalChangeOnly
                                            : l10n.librarySyncIntervalMinutes(
                                                minutes,
                                              ),
                                        width: SettingsMetrics.dropdownWidth,
                                        height: SettingsMetrics.controlHeight,
                                        onChanged: (val) => mutateDraft(
                                          () =>
                                              _draft.autoIntervalMinutes = val,
                                        ),
                                      ),
                                    ),
                                    AppSettingTile(
                                      title: l10n.cloudSyncDailyBudgetTitle,
                                      control: AppDropdown<int>.simple(
                                        value: _draft.dailyRequestBudget,
                                        items: budgetOptions,
                                        labelOf: (v) => '$v',
                                        width:
                                            SettingsMetrics.fieldWidthCompact,
                                        height: SettingsMetrics.controlHeight,
                                        onChanged: (val) => mutateDraft(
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
                                        variant:
                                            AppActionButtonVariant.outlined,
                                        isLoading: cleaning,
                                        onPressed: (!isReady || busy)
                                            ? null
                                            : _handleRunGc,
                                      ),
                                      AppActionButton(
                                        icon: Icons.cloud_upload_outlined,
                                        label: l10n.librarySyncForcePushMenu,
                                        variant:
                                            _pendingOverwriteMode ==
                                                PromptLibrarySyncMode.forcePush
                                            ? AppActionButtonVariant.danger
                                            : AppActionButtonVariant.outlined,
                                        onPressed:
                                            (!isReady ||
                                                busy ||
                                                !draftCfg.hasAnyEnabledScope)
                                            ? null
                                            : () => setState(
                                                () => _pendingOverwriteMode =
                                                    _pendingOverwriteMode ==
                                                        PromptLibrarySyncMode
                                                            .forcePush
                                                    ? null
                                                    : PromptLibrarySyncMode
                                                          .forcePush,
                                              ),
                                      ),
                                      AppActionButton(
                                        icon: Icons.cloud_download_outlined,
                                        label: l10n.librarySyncForcePullMenu,
                                        variant:
                                            _pendingOverwriteMode ==
                                                PromptLibrarySyncMode.forcePull
                                            ? AppActionButtonVariant.danger
                                            : AppActionButtonVariant.outlined,
                                        onPressed:
                                            (!isReady ||
                                                busy ||
                                                !draftCfg.hasAnyEnabledScope)
                                            ? null
                                            : () => setState(
                                                () => _pendingOverwriteMode =
                                                    _pendingOverwriteMode ==
                                                        PromptLibrarySyncMode
                                                            .forcePull
                                                    ? null
                                                    : PromptLibrarySyncMode
                                                          .forcePull,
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
                                            padding: const EdgeInsets.only(
                                              top: 10,
                                            ),
                                            child: Container(
                                              padding: const EdgeInsets.all(10),
                                              decoration: BoxDecoration(
                                                color: colors.errorSurface,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      AppRadius.md,
                                                    ),
                                                border: Border.all(
                                                  color: colors.error
                                                      .withValues(alpha: 0.45),
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      _pendingOverwriteMode ==
                                                              PromptLibrarySyncMode
                                                                  .forcePush
                                                          ? l10n.librarySyncForcePushConfirmMessage
                                                          : l10n.librarySyncForcePullConfirmMessage,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color:
                                                            colors.textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  AppActionButton(
                                                    label: l10n.cancel,
                                                    variant:
                                                        AppActionButtonVariant
                                                            .ghost,
                                                    onPressed: () => setState(
                                                      () =>
                                                          _pendingOverwriteMode =
                                                              null,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  AppActionButton(
                                                    label: l10n
                                                        .librarySyncOverwriteConfirmButton,
                                                    variant:
                                                        AppActionButtonVariant
                                                            .danger,
                                                    onPressed: () => _handleSync(
                                                      _pendingOverwriteMode!,
                                                    ),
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
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
