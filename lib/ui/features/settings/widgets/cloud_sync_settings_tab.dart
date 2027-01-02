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
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_diff_dialog.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloudflare_worker_manager_dialog.dart';

part 'cloud_sync/cloud_sync_maintenance_section.dart';
part 'cloud_sync/cloud_sync_scopes_section.dart';
part 'cloud_sync/cloud_sync_settings_draft.dart';

/// 云同步设置页内子分段
enum CloudSyncSettingsSegment { config, history }

/// 设置 → 云同步 独立页面 (Cloudflare Workers + D1 全域批量同步中心)
class CloudSyncSettingsTab extends StatefulWidget {
  final SettingsStudioHost viewModel;
  final CloudSyncSettingsDraft draft;
  final CloudSyncSettingsSegment initialSegment;
  final ValueNotifier<CloudSyncSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const CloudSyncSettingsTab({
    super.key,
    required this.viewModel,
    required this.draft,
    this.initialSegment = CloudSyncSettingsSegment.config,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<CloudSyncSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
    AppSegmentedItem(
      value: CloudSyncSettingsSegment.config,
      icon: Icons.tune_rounded,
      label: l10n.cloudSyncConfigTab,
    ),
    AppSegmentedItem(
      value: CloudSyncSettingsSegment.history,
      icon: Icons.history_rounded,
      label: l10n.cloudSyncHistoryButton,
    ),
  ];

  @override
  State<CloudSyncSettingsTab> createState() => _CloudSyncSettingsTabState();
}

class _CloudSyncSettingsTabState extends State<CloudSyncSettingsTab>
    with
        SettingsDraftMutateMixin<CloudSyncSettingsTab>,
        SettingsSegmentStateMixin<
          CloudSyncSettingsTab,
          CloudSyncSettingsSegment
        > {
  static const List<int> _budgetPresets = [100, 250, 500, 1000, 2000, 5000];

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  bool _maintenanceExpanded = false;
  PromptLibrarySyncMode? _pendingOverwriteMode;
  String _statusMessage = '';
  bool _statusIsSuccess = true;
  bool _legacyWorkerDetected = false;
  late Listenable _statusListenable;
  late Listenable _maintenanceListenable;

  @override
  CloudSyncSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<CloudSyncSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void onSegmentSelected(CloudSyncSettingsSegment next) {
    if (next == CloudSyncSettingsSegment.history) {
      unawaited(widget.viewModel.settingsCloudSync.loadHistory());
    }
  }

  CloudSyncSettingsDraft get _draft => widget.draft;

  Listenable _buildStatusListenable() => Listenable.merge([
    widget.viewModel.cloudSyncNotifier,
    _draft.endpointController,
    _draft.tokenController,
    _draft.namespaceController,
    _draft.e2eePassphraseController,
  ]);

  Listenable _buildMaintenanceListenable() => Listenable.merge([
    widget.viewModel.cloudSyncNotifier,
    _draft.endpointController,
    _draft.tokenController,
  ]);

  @override
  void initState() {
    super.initState();
    _statusListenable = _buildStatusListenable();
    _maintenanceListenable = _buildMaintenanceListenable();
    if (widget.viewModel.settingsCloudSync.history.isEmpty) {
      unawaited(widget.viewModel.settingsCloudSync.loadHistory());
    }
  }

  @override
  void didUpdateWidget(covariant CloudSyncSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft ||
        oldWidget.viewModel != widget.viewModel) {
      _statusListenable = _buildStatusListenable();
      _maintenanceListenable = _buildMaintenanceListenable();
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
        _statusMessage = l10n.commonNotConfigured;
      });
      return;
    }
    try {
      final health = await widget.viewModel.settingsCloudSync.testConnection(
        cfg,
      );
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
    await widget.viewModel.settingsCloudSync.saveConfig(cfg);
    if (!mounted) return;

    try {
      final result = await runInteractiveCloudSync(
        context,
        previewSync: widget.viewModel.settingsCloudSync.previewSync,
        applySyncPlan: widget.viewModel.settingsCloudSync.applySyncPlan,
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
        duration: AppToastDurations.standard,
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
        duration: AppToastDurations.standard,
      );
    }
  }

  Future<void> _handleOpenWorkerManager({
    CloudflareWorkerManagerMode? initialMode,
  }) async {
    final ctrl = widget.viewModel.settingsCloudSync;
    final draftCfg = _draft.toConfig();
    final isReady =
        draftCfg.isConfigured && draftCfg.resolveApiUri('/api/health') != null;
    final inferred = ctrl.inferWorkerFromEndpoint(draftCfg.endpoint);
    final mode =
        initialMode ??
        (isReady
            ? CloudflareWorkerManagerMode.upgrade
            : CloudflareWorkerManagerMode.bootstrap);

    await CloudflareWorkerManagerDialog.show(
      context,
      initialVersionCheck: ctrl.workerVersionCheck,
      initialMode: mode,
      canCheckRemoteVersion: isReady,
      initialEndpoint: draftCfg.endpoint,
      initialNamespace: draftCfg.normalizedNamespace,
      inferredScriptName: inferred.scriptName,
      onLoadProfile: ctrl.loadDeployProfile,
      onSaveProfile: ctrl.saveDeployProfile,
      onClearSavedToken: ctrl.clearSavedDeployToken,
      onCheckVersion: isReady
          ? () => ctrl.testConnection(_draft.toConfig())
          : null,
      onLoadAccounts: ctrl.fetchCloudflareAccounts,
      onInspectAccount: ctrl.inspectCloudflareAccount,
      onUpgradeWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            onStage,
          }) => ctrl.upgradeCloudflareWorker(
            apiToken: apiToken,
            accountId: accountId,
            scriptName: scriptName,
            currentSyncConfig: _draft.toConfig(),
            onStage: onStage,
          ),
      onBootstrapWorker:
          ({
            required apiToken,
            required accountId,
            required scriptName,
            required syncToken,
            required databaseName,
            existingDatabaseId,
            registerSubdomain,
            onStage,
          }) => ctrl.bootstrapCloudflareWorker(
            apiToken: apiToken,
            accountId: accountId,
            scriptName: scriptName,
            syncToken: syncToken,
            databaseName: databaseName,
            existingDatabaseId: existingDatabaseId,
            registerSubdomain: registerSubdomain,
            namespace: _draft.toConfig().normalizedNamespace,
            onStage: onStage,
          ),
      onGenerateSyncToken: ctrl.generateWorkerSyncToken,
      onDeploySucceeded: (result) async {
        final nextEndpoint = result.endpoint?.trim() ?? '';
        final nextToken = result.syncToken?.trim() ?? '';
        var configUpdated = false;
        if (nextEndpoint.isNotEmpty &&
            nextEndpoint != _draft.endpointController.text.trim()) {
          _draft.endpointController.text = nextEndpoint;
          configUpdated = true;
        }
        if (nextToken.isNotEmpty &&
            nextToken != _draft.tokenController.text.trim()) {
          _draft.tokenController.text = nextToken;
          configUpdated = true;
        }
        if (configUpdated) {
          await ctrl.saveConfig(_draft.toConfig());
        }
        if (!mounted) return;
        final health = result.health;
        if (health != null) {
          final l10n = context.l10n;
          final sizeMb = (health.blobBytes / (1024 * 1024)).toStringAsFixed(2);
          setState(() {
            _legacyWorkerDetected = !health.supportsV2Batch;
            _statusIsSuccess = true;
            _statusMessage = l10n.cloudSyncWorkerV2Ready(
              health.workerVersion,
              health.activeEntries,
              health.blobCount,
              sizeMb,
            );
          });
        }
      },
    );
  }

  Future<void> _handleRunGc() async {
    final l10n = context.l10n;
    final cfg = _draft.toConfig();
    try {
      final deleted = await widget.viewModel.settingsCloudSync
          .runGarbageCollection(cfg);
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
        duration: AppToastDurations.short,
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
    final budgetOptions = <int>{
      ..._budgetPresets,
      _draft.dailyRequestBudget,
    }.toList()..sort();

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
        );
        final topPad = SettingsPageMetrics.topPadding(
          showSegmentBar: widget.showSegmentBar,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpacing.md,
                  hPad,
                  AppSpacing.mdLg,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppSegmentedCardBar<CloudSyncSettingsSegment>(
                    key: const Key('cloud_sync_history_button'),
                    highlightSelectedIcon: true,
                    scrollable: true,
                    items: CloudSyncSettingsTab.buildSegmentItems(l10n),
                    selectedValue: activeSegment,
                    onValueChanged: selectSegment,
                  ),
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
                itemCount: CloudSyncSettingsSegment.values.length,
                itemBuilder: (context, pageIndex) {
                  if (CloudSyncSettingsSegment.values[pageIndex] ==
                      CloudSyncSettingsSegment.history) {
                    return ListenableBuilder(
                      listenable: widget.viewModel.cloudSyncNotifier,
                      builder: (context, _) => Padding(
                        padding: EdgeInsets.fromLTRB(
                          (hPad - 14).clamp(0.0, double.infinity),
                          topPad,
                          (hPad - 16).clamp(0.0, double.infinity),
                          AppSpacing.md,
                        ),
                        child: CloudSyncHistoryView(
                          history: widget.viewModel.settingsCloudSync.history,
                          compact: false,
                        ),
                      ),
                    );
                  }
                  return SingleChildScrollView(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      topPad,
                      hPad,
                      SettingsPageMetrics.bottomScrollPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListenableBuilder(
                          listenable: _statusListenable,
                          builder: (context, _) {
                            final ctrl = widget.viewModel.settingsCloudSync;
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
                            final isCompactActions = constraints.maxWidth < 520;
                            final testButton = AppActionButton(
                              key: const Key('cloud_sync_test_button'),
                              icon: Icons.network_check_rounded,
                              label: testing
                                  ? l10n.librarySyncTesting
                                  : l10n.librarySyncTestConnection,
                              stableLabels: <String>[
                                l10n.librarySyncTestConnection,
                                l10n.librarySyncTesting,
                              ],
                              height: AppFormMetrics.toolbarHeight,
                              isLoading: testing,
                              onPressed: (!isReady || busy)
                                  ? null
                                  : _handleTestConnection,
                            );
                            final syncButton = AppActionButton(
                              key: const Key('cloud_sync_now_button'),
                              icon: Icons.cloud_sync_outlined,
                              label: syncing
                                  ? l10n.librarySyncingLabel
                                  : l10n.cloudSyncQuickSyncNow,
                              stableLabels: <String>[
                                l10n.cloudSyncQuickSyncNow,
                                l10n.librarySyncingLabel,
                              ],
                              variant: AppActionButtonVariant.primary,
                              height: AppFormMetrics.toolbarHeight,
                              isLoading: syncing,
                              onPressed:
                                  (!isReady ||
                                      busy ||
                                      !draftCfg.hasAnyEnabledScope)
                                  ? null
                                  : () => _handleSync(
                                      PromptLibrarySyncMode.merge,
                                    ),
                            );
                            return AppSettingGroup(
                              title: l10n.cloudSyncOverviewTab,
                              trailing: isCompactActions
                                  ? null
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        testButton,
                                        const SizedBox(width: AppSpacing.sm),
                                        syncButton,
                                      ],
                                    ),
                              children: [
                                CloudSyncStatusCard(
                                  embedded: true,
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
                                  pendingConflictCount:
                                      ctrl.pendingConflictCount,
                                  isAutoPausedByFailures:
                                      ctrl.isAutoPausedByFailures,
                                  e2eeActive: draftCfg.canSyncSecretsE2ee,
                                  statusMessage: _statusMessage,
                                  statusIsSuccess: _statusIsSuccess,
                                  lastSyncError: ctrl.lastSyncError,
                                  workerVersionCheck: isReady
                                      ? ctrl.workerVersionCheck
                                      : null,
                                  onManageWorker: () =>
                                      _handleOpenWorkerManager(
                                        initialMode:
                                            CloudflareWorkerManagerMode.upgrade,
                                      ),
                                  onResolveConflicts: (!isReady || busy)
                                      ? null
                                      : () => _handleSync(
                                          PromptLibrarySyncMode.merge,
                                        ),
                                ),
                                if (isCompactActions)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      AppSpacing.sm,
                                      AppSpacing.xs,
                                      AppSpacing.sm,
                                      AppSpacing.xs,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(child: testButton),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(child: syncButton),
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _CloudSyncConnectionSection(
                          draft: _draft,
                          onManageWorker: _handleOpenWorkerManager,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _CloudSyncScopesSection(
                          draft: _draft,
                          mutateDraft: mutateDraft,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _CloudSyncAutoQuotaSection(
                          draft: _draft,
                          budgetOptions: budgetOptions,
                          mutateDraft: mutateDraft,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        ListenableBuilder(
                          listenable: _maintenanceListenable,
                          builder: (context, _) {
                            final ctrl = widget.viewModel.settingsCloudSync;
                            final cleaning = ctrl.isCleaningUp;
                            final busy =
                                ctrl.isSyncing || ctrl.isTesting || cleaning;
                            final draftCfg = _draft.toConfig();
                            final isReady =
                                draftCfg.isConfigured &&
                                draftCfg.resolveApiUri('/api/health') != null;
                            return _CloudSyncMaintenanceSection(
                              isExpanded: _maintenanceExpanded,
                              isReady: isReady,
                              busy: busy,
                              cleaning: cleaning,
                              hasAnyEnabledScope: draftCfg.hasAnyEnabledScope,
                              pendingOverwriteMode: _pendingOverwriteMode,
                              onExpansionChanged: (v) => setState(() {
                                _maintenanceExpanded = v;
                                if (!v) _pendingOverwriteMode = null;
                              }),
                              onRunGc: _handleRunGc,
                              onPendingOverwriteChanged: (mode) =>
                                  setState(() => _pendingOverwriteMode = mode),
                              onConfirmOverwrite: _handleSync,
                            );
                          },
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
  }
}
