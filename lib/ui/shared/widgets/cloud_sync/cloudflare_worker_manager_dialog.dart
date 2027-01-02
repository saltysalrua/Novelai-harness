import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

part 'cloudflare_worker_deploy_sections.dart';
part 'cloudflare_worker_manager_actions.dart';
part 'cloudflare_worker_status_and_credentials.dart';

/// Worker 管理弹窗操作模式
enum CloudflareWorkerManagerMode { upgrade, bootstrap }

enum _BootstrapDatabaseMode { createNew, reuseExisting }

/// 格式化 Worker 版本与短构建指纹展示文本（如 `v2.1.0 (0f46626)`）
String formatCloudSyncWorkerVersionLabel(String version, String buildHash) {
  final v = version.trim();
  final h = buildHash.trim();
  final shortHash = h.length > 7 ? h.substring(0, 7) : h;
  if (v.isEmpty) return shortHash.isEmpty ? '—' : shortHash;
  final displayVer = v.startsWith('v') || v.startsWith('V') ? v : 'v$v';
  return shortHash.isEmpty ? displayVer : '$displayVer ($shortHash)';
}

/// 将 Worker 部署阶段枚举映射为本地化文案
String cloudSyncWorkerStageLabel(
  AppLocalizations l10n,
  CloudflareWorkerDeployStage stage,
) => switch (stage) {
  CloudflareWorkerDeployStage.loadingAccounts =>
    l10n.cloudSyncWorkerStageLoadingAccounts,
  CloudflareWorkerDeployStage.inspectingWorker =>
    l10n.cloudSyncWorkerStageInspectingWorker,
  CloudflareWorkerDeployStage.checkingRemoteVersion =>
    l10n.cloudSyncWorkerStageCheckingRemoteVersion,
  CloudflareWorkerDeployStage.ensuringSubdomain =>
    l10n.cloudSyncWorkerStageEnsuringSubdomain,
  CloudflareWorkerDeployStage.preparingDatabase =>
    l10n.cloudSyncWorkerStagePreparingDatabase,
  CloudflareWorkerDeployStage.uploadingScript =>
    l10n.cloudSyncWorkerStageUploadingScript,
  CloudflareWorkerDeployStage.enablingSubdomain =>
    l10n.cloudSyncWorkerStageEnablingSubdomain,
  CloudflareWorkerDeployStage.verifyingHealth =>
    l10n.cloudSyncWorkerStageVerifyingHealth,
};

/// 统一的 Cloudflare Worker 版本检查、在线升级与首次一键部署弹窗。
///
/// 纯参数与回调驱动，不直接耦合 `StudioViewModel` 或 `lib/data/services/`，
/// 供云同步设置页与开发者画板镜像共用。
class CloudflareWorkerManagerDialog extends StatefulWidget {
  final CloudSyncWorkerVersionCheck initialVersionCheck;
  final CloudflareWorkerManagerMode initialMode;
  final bool canCheckRemoteVersion;
  final String initialEndpoint;
  final String initialNamespace;
  final String? inferredScriptName;
  final Future<CloudflareDeployProfile> Function() onLoadProfile;
  final Future<void> Function(CloudflareDeployProfile profile) onSaveProfile;
  final Future<void> Function() onClearSavedToken;
  final Future<CloudSyncHealth> Function()? onCheckVersion;
  final Future<List<CloudflareAccountInfo>> Function(String apiToken)
  onLoadAccounts;
  final Future<CloudflareAccountOverview> Function({
    required String apiToken,
    required String accountId,
  })
  onInspectAccount;
  final Future<CloudflareWorkerDeployResult> Function({
    required String apiToken,
    required String accountId,
    required String scriptName,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  })
  onUpgradeWorker;
  final Future<CloudflareWorkerDeployResult> Function({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    required String databaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  })
  onBootstrapWorker;
  final String Function() onGenerateSyncToken;
  final Future<void> Function(CloudflareWorkerDeployResult result)?
  onDeploySucceeded;

  const CloudflareWorkerManagerDialog({
    super.key,
    required this.initialVersionCheck,
    required this.initialMode,
    required this.canCheckRemoteVersion,
    required this.initialEndpoint,
    required this.initialNamespace,
    this.inferredScriptName,
    required this.onLoadProfile,
    required this.onSaveProfile,
    required this.onClearSavedToken,
    this.onCheckVersion,
    required this.onLoadAccounts,
    required this.onInspectAccount,
    required this.onUpgradeWorker,
    required this.onBootstrapWorker,
    required this.onGenerateSyncToken,
    this.onDeploySucceeded,
  });

  static Future<void> show(
    BuildContext context, {
    required CloudSyncWorkerVersionCheck initialVersionCheck,
    required CloudflareWorkerManagerMode initialMode,
    required bool canCheckRemoteVersion,
    required String initialEndpoint,
    required String initialNamespace,
    String? inferredScriptName,
    required Future<CloudflareDeployProfile> Function() onLoadProfile,
    required Future<void> Function(CloudflareDeployProfile profile)
    onSaveProfile,
    required Future<void> Function() onClearSavedToken,
    Future<CloudSyncHealth> Function()? onCheckVersion,
    required Future<List<CloudflareAccountInfo>> Function(String apiToken)
    onLoadAccounts,
    required Future<CloudflareAccountOverview> Function({
      required String apiToken,
      required String accountId,
    })
    onInspectAccount,
    required Future<CloudflareWorkerDeployResult> Function({
      required String apiToken,
      required String accountId,
      required String scriptName,
      void Function(CloudflareWorkerDeployStage stage)? onStage,
    })
    onUpgradeWorker,
    required Future<CloudflareWorkerDeployResult> Function({
      required String apiToken,
      required String accountId,
      required String scriptName,
      required String syncToken,
      required String databaseName,
      String? existingDatabaseId,
      String? registerSubdomain,
      void Function(CloudflareWorkerDeployStage stage)? onStage,
    })
    onBootstrapWorker,
    required String Function() onGenerateSyncToken,
    Future<void> Function(CloudflareWorkerDeployResult result)?
    onDeploySucceeded,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      // 遮罩通过 maybePop 关闭；由下方 AppDialogScaffold 的 PopScope 在部署期间拦截。
      builder: (_) => CloudflareWorkerManagerDialog(
        initialVersionCheck: initialVersionCheck,
        initialMode: initialMode,
        canCheckRemoteVersion: canCheckRemoteVersion,
        initialEndpoint: initialEndpoint,
        initialNamespace: initialNamespace,
        inferredScriptName: inferredScriptName,
        onLoadProfile: onLoadProfile,
        onSaveProfile: onSaveProfile,
        onClearSavedToken: onClearSavedToken,
        onCheckVersion: onCheckVersion,
        onLoadAccounts: onLoadAccounts,
        onInspectAccount: onInspectAccount,
        onUpgradeWorker: onUpgradeWorker,
        onBootstrapWorker: onBootstrapWorker,
        onGenerateSyncToken: onGenerateSyncToken,
        onDeploySucceeded: onDeploySucceeded,
      ),
    );
  }

  @override
  State<CloudflareWorkerManagerDialog> createState() =>
      _CloudflareWorkerManagerDialogState();
}

class _CloudflareWorkerManagerDialogState
    extends State<CloudflareWorkerManagerDialog> {
  static const String _defaultScriptName = 'novelai-prompt-library-sync';
  static const String _defaultDatabaseName = 'prompt_library_sync';

  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  late final TextEditingController _apiTokenController =
      TextEditingController();
  late final TextEditingController _accountIdController =
      TextEditingController();
  late final TextEditingController _scriptNameController =
      TextEditingController();
  late final TextEditingController _subdomainController =
      TextEditingController();
  late final TextEditingController _databaseNameController =
      TextEditingController(text: _defaultDatabaseName);
  late final TextEditingController _syncTokenController =
      TextEditingController();
  late final Listenable _formListenable = Listenable.merge([
    _apiTokenController,
    _accountIdController,
    _scriptNameController,
    _databaseNameController,
    _syncTokenController,
  ]);

  late CloudflareWorkerManagerMode _mode = widget.initialMode;
  late CloudSyncWorkerVersionCheck _versionCheck = widget.initialVersionCheck;
  _BootstrapDatabaseMode _databaseMode = _BootstrapDatabaseMode.createNew;
  bool _saveTokenLocally = false;
  bool _hasSavedTokenOnDisk = false;

  bool _checkingVersion = false;
  bool _loadingAccounts = false;
  bool _inspectingAccount = false;
  bool _deploying = false;
  CloudflareWorkerDeployStage? _activeStage;

  List<CloudflareAccountInfo> _accounts = const <CloudflareAccountInfo>[];
  CloudflareAccountOverview? _accountOverview;
  String? _selectedDatabaseId;

  String? _feedbackMessage;
  bool _feedbackIsError = false;
  CloudflareWorkerDeployResult? _lastDeployResult;

  bool get _isBusy =>
      _checkingVersion || _loadingAccounts || _inspectingAccount || _deploying;

  bool get _hasApiToken => _apiTokenController.text.trim().isNotEmpty;

  bool get _hasAccountId => _accountIdController.text.trim().isNotEmpty;

  bool get _canExecuteAction {
    if (_isBusy) return false;
    if (!_hasApiToken || !_hasAccountId) return false;
    if (_scriptNameController.text.trim().isEmpty) return false;
    if (_mode == CloudflareWorkerManagerMode.bootstrap) {
      if (_syncTokenController.text.trim().isEmpty) return false;
      final existingDbs =
          _accountOverview?.databases ?? const <CloudflareD1DatabaseInfo>[];
      final reuseExisting =
          _databaseMode == _BootstrapDatabaseMode.reuseExisting &&
          existingDbs.isNotEmpty;
      if (!reuseExisting && _databaseNameController.text.trim().isEmpty) {
        return false;
      }
    }
    return true;
  }

  void _applyState(VoidCallback fn) => setState(fn);

  @override
  void initState() {
    super.initState();
    final inferred = widget.inferredScriptName?.trim() ?? '';
    _scriptNameController.text = inferred.isNotEmpty
        ? inferred
        : _defaultScriptName;
    _syncTokenController.text = widget.onGenerateSyncToken();
    unawaited(_loadInitialProfile());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _apiTokenController.dispose();
    _accountIdController.dispose();
    _scriptNameController.dispose();
    _subdomainController.dispose();
    _databaseNameController.dispose();
    _syncTokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final actionLabel = _mode == CloudflareWorkerManagerMode.upgrade
        ? l10n.cloudSyncWorkerUpgradeStartButton
        : l10n.cloudSyncWorkerBootstrapStartButton;

    return AppDialogScaffold(
      title: l10n.cloudSyncWorkerDialogTitle,
      width: 720,
      maxHeight: 740,
      minimalChrome: true,
      barrierDismissible: !_deploying,
      onClose: _deploying ? null : () => Navigator.of(context).pop(),
      actions: [
        AppActionButton(
          label: l10n.close,
          variant: AppActionButtonVariant.ghost,
          onPressed: _deploying ? null : () => Navigator.of(context).pop(),
        ),
        ListenableBuilder(
          listenable: _formListenable,
          builder: (context, _) => AppActionButton(
            key: const Key('cloudflare_worker_execute_button'),
            icon: _mode == CloudflareWorkerManagerMode.upgrade
                ? Icons.system_update_alt_rounded
                : Icons.rocket_launch_outlined,
            label: actionLabel,
            variant: AppActionButtonVariant.primary,
            isLoading: _deploying,
            onPressed: _canExecuteAction ? _handleExecuteAction : null,
          ),
        ),
      ],
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _WorkerVersionSummaryCard(
              versionCheck: _versionCheck,
              canCheckRemoteVersion: widget.canCheckRemoteVersion,
              isBusy: _isBusy,
              isCheckingVersion: _checkingVersion,
              onCheckVersion: widget.onCheckVersion == null
                  ? null
                  : _handleCheckVersion,
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: AppSegmentedCardBar<CloudflareWorkerManagerMode>(
                key: const Key('cloudflare_worker_mode_bar'),
                highlightSelectedIcon: true,
                scrollable: true,
                enabled: !_isBusy,
                items: [
                  AppSegmentedItem(
                    value: CloudflareWorkerManagerMode.upgrade,
                    icon: Icons.system_update_alt_rounded,
                    label: l10n.cloudSyncWorkerModeUpgrade,
                  ),
                  AppSegmentedItem(
                    value: CloudflareWorkerManagerMode.bootstrap,
                    icon: Icons.rocket_launch_outlined,
                    label: l10n.cloudSyncWorkerModeBootstrap,
                  ),
                ],
                selectedValue: _mode,
                onValueChanged: (next) {
                  if (_isBusy) return;
                  setState(() {
                    _mode = next;
                    _feedbackMessage = null;
                  });
                },
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _WorkerCredentialsSection(
              mode: _mode,
              apiTokenController: _apiTokenController,
              accountIdController: _accountIdController,
              formListenable: _formListenable,
              accounts: _accounts,
              saveTokenLocally: _saveTokenLocally,
              hasSavedTokenOnDisk: _hasSavedTokenOnDisk,
              isBusy: _isBusy,
              isLoadingAccounts: _loadingAccounts,
              isInspectingAccount: _inspectingAccount,
              hasApiToken: () => _hasApiToken,
              hasAccountId: () => _hasAccountId,
              onLoadAccounts: _handleLoadAccounts,
              onSaveTokenLocallyChanged: (val) {
                setState(() => _saveTokenLocally = val);
                unawaited(_persistProfileSilently());
              },
              onClearSavedToken: _handleClearSavedToken,
              onAccountSelected: (val) {
                setState(() => _accountIdController.text = val);
                unawaited(_inspectCurrentAccount());
              },
              onInspectAccount: _inspectCurrentAccount,
            ),
            const SizedBox(height: AppSpacing.md),
            AppCardResize(
              duration: AppMotionDurations.quick,
              curve: AppMotionCurves.smoothOut,
              alignment: Alignment.topCenter,
              child: _mode == CloudflareWorkerManagerMode.upgrade
                  ? _WorkerUpgradeSection(
                      accountOverview: _accountOverview,
                      scriptNameController: _scriptNameController,
                      isBusy: _isBusy,
                      onScriptSelected: (val) =>
                          setState(() => _scriptNameController.text = val),
                    )
                  : _WorkerBootstrapSection(
                      accountOverview: _accountOverview,
                      scriptNameController: _scriptNameController,
                      subdomainController: _subdomainController,
                      databaseNameController: _databaseNameController,
                      syncTokenController: _syncTokenController,
                      databaseMode: _databaseMode,
                      selectedDatabaseId: _selectedDatabaseId,
                      defaultDatabaseName: _defaultDatabaseName,
                      isBusy: _isBusy,
                      onDatabaseModeChanged: (next) =>
                          setState(() => _databaseMode = next),
                      onSelectedDatabaseChanged: (val) =>
                          setState(() => _selectedDatabaseId = val),
                      onGenerateSyncToken: () => setState(() {
                        _syncTokenController.text = widget
                            .onGenerateSyncToken();
                      }),
                    ),
            ),
            AppPanelReveal(
              visible: _activeStage != null,
              enableBlur: false,
              child: _activeStage == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            cloudSyncWorkerStageLabel(l10n, _activeStage!),
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xsSm),
                          const AppProgressBar(value: null, height: 3),
                        ],
                      ),
                    ),
            ),
            _WorkerFeedbackBanner(
              message: _feedbackMessage,
              isError: _feedbackIsError,
              deployedEndpoint: _lastDeployResult?.endpoint,
            ),
          ],
        ),
      ),
    );
  }
}
