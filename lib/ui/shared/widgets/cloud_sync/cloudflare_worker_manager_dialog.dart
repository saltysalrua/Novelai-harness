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
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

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

  Future<void> _loadInitialProfile() async {
    try {
      final profile = await widget.onLoadProfile();
      if (!mounted) return;
      setState(() {
        if (profile.apiToken.isNotEmpty) {
          _apiTokenController.text = profile.apiToken;
        }
        if (profile.accountId.isNotEmpty) {
          _accountIdController.text = profile.accountId;
        }
        final inferred = widget.inferredScriptName?.trim() ?? '';
        if (inferred.isNotEmpty) {
          _scriptNameController.text = inferred;
        } else if (profile.scriptName.isNotEmpty) {
          _scriptNameController.text = profile.scriptName;
        }
        if (profile.databaseName.isNotEmpty) {
          _databaseNameController.text = profile.databaseName;
        }
        _saveTokenLocally = profile.saveTokenLocally;
        _hasSavedTokenOnDisk = profile.saveTokenLocally;
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'loadInitialProfile',
        error: error,
        stackTrace: stackTrace,
      );
    }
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

  CloudflareDeployProfile _currentProfile() => CloudflareDeployProfile(
    apiToken: _apiTokenController.text.trim(),
    accountId: _accountIdController.text.trim(),
    scriptName: _scriptNameController.text.trim(),
    databaseName: _databaseNameController.text.trim(),
    saveTokenLocally: _saveTokenLocally,
  );

  Future<void> _persistProfileSilently() async {
    try {
      final profile = _currentProfile();
      await widget.onSaveProfile(profile);
      if (mounted) {
        setState(() {
          _hasSavedTokenOnDisk =
              profile.saveTokenLocally && profile.apiToken.isNotEmpty;
        });
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudflareWorkerManagerDialog',
        operation: 'persistProfileSilently',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _handleCheckVersion() async {
    final checker = widget.onCheckVersion;
    if (checker == null || _isBusy) return;
    setState(() {
      _checkingVersion = true;
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final health = await checker();
      if (!mounted) return;
      setState(() {
        _versionCheck = health.versionCheck;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = e.toString();
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _checkingVersion = false);
      }
    }
  }

  Future<void> _handleLoadAccounts() async {
    final token = _apiTokenController.text.trim();
    if (token.isEmpty || _isBusy) return;
    setState(() {
      _loadingAccounts = true;
      _activeStage = CloudflareWorkerDeployStage.loadingAccounts;
      _feedbackMessage = null;
      _feedbackIsError = false;
    });
    try {
      final accounts = await widget.onLoadAccounts(token);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        if (accounts.isNotEmpty) {
          final currentId = _accountIdController.text.trim();
          final exists = accounts.any((a) => a.id == currentId);
          if (!exists) {
            _accountIdController.text = accounts.first.id;
          }
        }
      });
      await _persistProfileSilently();
      if (mounted && _accountIdController.text.trim().isNotEmpty) {
        await _inspectCurrentAccount(silentOnStart: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = e.toString();
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingAccounts = false;
          _activeStage = null;
        });
      }
    }
  }

  Future<void> _inspectCurrentAccount({bool silentOnStart = false}) async {
    final token = _apiTokenController.text.trim();
    final accountId = _accountIdController.text.trim();
    if (token.isEmpty || accountId.isEmpty) return;
    if (!silentOnStart && _isBusy) return;
    setState(() {
      _inspectingAccount = true;
      if (!silentOnStart) {
        _feedbackMessage = null;
        _feedbackIsError = false;
      }
    });
    try {
      final overview = await widget.onInspectAccount(
        apiToken: token,
        accountId: accountId,
      );
      if (!mounted) return;
      setState(() {
        _accountOverview = overview;
        if (overview.scripts.isNotEmpty) {
          final curScript = _scriptNameController.text.trim();
          if (curScript.isEmpty ||
              (_mode == CloudflareWorkerManagerMode.upgrade &&
                  !overview.scripts.any((s) => s.id == curScript))) {
            final matchingDefault = overview.scripts.where(
              (s) => s.id == _defaultScriptName,
            );
            _scriptNameController.text = matchingDefault.isNotEmpty
                ? matchingDefault.first.id
                : overview.scripts.first.id;
          }
        }
        if (overview.databases.isNotEmpty) {
          final curDb = _selectedDatabaseId;
          if (curDb == null ||
              !overview.databases.any((d) => d.uuid == curDb)) {
            final matchingDefault = overview.databases.where(
              (d) => d.name == _defaultDatabaseName,
            );
            _selectedDatabaseId = matchingDefault.isNotEmpty
                ? matchingDefault.first.uuid
                : overview.databases.first.uuid;
          }
        } else {
          _selectedDatabaseId = null;
          _databaseMode = _BootstrapDatabaseMode.createNew;
        }
      });
      await _persistProfileSilently();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = e.toString();
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _inspectingAccount = false);
      }
    }
  }

  Future<void> _handleClearSavedToken() async {
    if (_isBusy) return;
    try {
      await widget.onClearSavedToken();
      if (!mounted) return;
      setState(() {
        _saveTokenLocally = false;
        _hasSavedTokenOnDisk = false;
        _apiTokenController.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = e.toString();
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _handleExecuteAction() async {
    if (!_canExecuteAction) return;
    final l10n = context.l10n;
    final token = _apiTokenController.text.trim();
    final accountId = _accountIdController.text.trim();
    final scriptName = _scriptNameController.text.trim();

    setState(() {
      _deploying = true;
      _feedbackMessage = null;
      _feedbackIsError = false;
      _lastDeployResult = null;
    });

    try {
      await _persistProfileSilently();
      final CloudflareWorkerDeployResult result;
      if (_mode == CloudflareWorkerManagerMode.upgrade) {
        result = await widget.onUpgradeWorker(
          apiToken: token,
          accountId: accountId,
          scriptName: scriptName,
          onStage: (stage) {
            if (mounted) setState(() => _activeStage = stage);
          },
        );
      } else {
        final reuseId = _databaseMode == _BootstrapDatabaseMode.reuseExisting
            ? _selectedDatabaseId
            : null;
        final registerSub =
            (_accountOverview?.workersSubdomain == null ||
                _accountOverview!.workersSubdomain!.isEmpty)
            ? _subdomainController.text.trim()
            : null;
        result = await widget.onBootstrapWorker(
          apiToken: token,
          accountId: accountId,
          scriptName: scriptName,
          syncToken: _syncTokenController.text.trim(),
          databaseName: _databaseNameController.text.trim(),
          existingDatabaseId: reuseId,
          registerSubdomain: registerSub,
          onStage: (stage) {
            if (mounted) setState(() => _activeStage = stage);
          },
        );
      }

      if (widget.onDeploySucceeded != null) {
        await widget.onDeploySucceeded!(result);
      }
      if (!mounted) return;

      final successMsg = _mode == CloudflareWorkerManagerMode.upgrade
          ? l10n.cloudSyncWorkerUpgradeSuccess(
              result.health?.workerVersion ??
                  CloudflareWorkerBundle.workerVersion,
            )
          : l10n.cloudSyncWorkerBootstrapSuccess;
      final fullMsg = result.warnings.isEmpty
          ? successMsg
          : '$successMsg\n${result.warnings.join('\n')}';

      setState(() {
        _lastDeployResult = result;
        if (result.health != null) {
          _versionCheck = result.health!.versionCheck;
        }
        _feedbackMessage = fullMsg;
        _feedbackIsError = false;
      });
      showAppToast(
        context,
        message: successMsg,
        tone: result.warnings.isEmpty
            ? AppToastTone.success
            : AppToastTone.warning,
        duration: AppToastDurations.standard,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = e.toString();
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _deploying = false;
          _activeStage = null;
        });
      }
    }
  }

  Widget _buildVersionSummaryCard(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final check = _versionCheck;

    final (
      String badgeText,
      AppBadgeVariant badgeVariant,
    ) = switch (check.status) {
      CloudSyncWorkerVersionStatus.upToDate => (
        l10n.cloudSyncWorkerVersionUpToDate(check.bundledVersion),
        AppBadgeVariant.success,
      ),
      CloudSyncWorkerVersionStatus.updateAvailable => (
        l10n.cloudSyncWorkerVersionUpdateAvailable,
        AppBadgeVariant.warning,
      ),
      CloudSyncWorkerVersionStatus.remoteNewer => (
        l10n.cloudSyncWorkerVersionRemoteNewer,
        AppBadgeVariant.primary,
      ),
      CloudSyncWorkerVersionStatus.unknown => (
        l10n.cloudSyncWorkerVersionUnknown,
        AppBadgeVariant.neutral,
      ),
    };

    final remoteLabel = check.status == CloudSyncWorkerVersionStatus.unknown
        ? '—'
        : formatCloudSyncWorkerVersionLabel(
            check.remoteVersion,
            check.remoteBuildHash,
          );
    final bundledLabel = formatCloudSyncWorkerVersionLabel(
      check.bundledVersion,
      check.bundledBuildHash,
    );

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xsSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _VersionPairLabel(
                    title: l10n.cloudSyncWorkerRemoteVersionLabel,
                    value: remoteLabel,
                  ),
                  _VersionPairLabel(
                    title: l10n.cloudSyncWorkerBundledVersionLabel,
                    value: bundledLabel,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xsSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppBadge(
                    label: badgeText,
                    variant: badgeVariant,
                    shape: AppBadgeShape.pill,
                    animate: false,
                  ),
                  if (widget.canCheckRemoteVersion &&
                      widget.onCheckVersion != null)
                    AppActionButton(
                      icon: Icons.refresh_rounded,
                      label: l10n.cloudSyncWorkerCheckVersionButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: _checkingVersion,
                      onPressed: _isBusy ? null : _handleCheckVersion,
                    ),
                ],
              ),
            ],
          ),
          if (check.isRemoteNewer) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.cloudSyncWorkerRemoteNewerBanner(remoteLabel, bundledLabel),
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCredentialsSection(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final permissionNote = _mode == CloudflareWorkerManagerMode.upgrade
        ? l10n.cloudSyncWorkerTokenPermissionUpgrade
        : l10n.cloudSyncWorkerTokenPermissionBootstrap;

    final accountItems = <AppDropdownItem<String>>[
      for (final acc in _accounts)
        AppDropdownItem<String>(
          value: acc.id,
          label: acc.name.isNotEmpty ? '${acc.name} (${acc.id})' : acc.id,
        ),
    ];
    final currentAccountId = _accountIdController.text.trim();

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerApiTokenLabel,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerApiTokenLabel,
          subtitle: permissionNote,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppKeyField(
                    controller: _apiTokenController,
                    hintText: l10n.cloudSyncWorkerApiTokenHint,
                    width: fieldWidth,
                    enabled: !_isBusy,
                    fillColor: colors.cardBackground,
                  ),
                  ListenableBuilder(
                    listenable: _formListenable,
                    builder: (context, _) => AppActionButton(
                      icon: Icons.cloud_download_outlined,
                      label: l10n.cloudSyncWorkerLoadAccountsButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: _loadingAccounts,
                      onPressed: (_isBusy || !_hasApiToken)
                          ? null
                          : _handleLoadAccounts,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.cloudSyncWorkerSaveTokenLocally,
          value: _saveTokenLocally,
          onChanged: _isBusy
              ? null
              : (val) {
                  setState(() => _saveTokenLocally = val);
                  unawaited(_persistProfileSilently());
                },
        ),
        if (_hasSavedTokenOnDisk)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            child: Align(
              alignment: Alignment.centerRight,
              child: AppActionButton(
                icon: Icons.delete_outline_rounded,
                label: l10n.cloudSyncWorkerClearTokenButton,
                variant: AppActionButtonVariant.ghost,
                height: AppFormMetrics.controlHeight,
                onPressed: _isBusy ? null : _handleClearSavedToken,
              ),
            ),
          ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerAccountIdLabel,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (accountItems.isNotEmpty)
                    AppDropdown<String>(
                      value:
                          accountItems.any((e) => e.value == currentAccountId)
                          ? currentAccountId
                          : accountItems.first.value,
                      items: accountItems,
                      width: fieldWidth,
                      enabled: !_isBusy,
                      onChanged: (val) {
                        setState(() => _accountIdController.text = val);
                        unawaited(_inspectCurrentAccount());
                      },
                    )
                  else
                    AppTextField(
                      controller: _accountIdController,
                      hintText: l10n.cloudSyncWorkerAccountIdHint,
                      maxWidth: fieldWidth,
                      enabled: !_isBusy,
                      fillColor: colors.cardBackground,
                    ),
                  ListenableBuilder(
                    listenable: _formListenable,
                    builder: (context, _) => AppActionButton(
                      icon: Icons.sync_rounded,
                      label: l10n.cloudSyncWorkerInspectAccountButton,
                      height: AppFormMetrics.controlHeight,
                      isLoading: _inspectingAccount,
                      onPressed: (_isBusy || !_hasApiToken || !_hasAccountId)
                          ? null
                          : _inspectCurrentAccount,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildUpgradeBody(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final scripts =
        _accountOverview?.scripts ?? const <CloudflareWorkerScriptInfo>[];
    final currentScript = _scriptNameController.text.trim();

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerModeUpgrade,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerScriptNameLabel,
          control: scripts.isNotEmpty
              ? Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppDropdown<String>(
                      value: scripts.any((s) => s.id == currentScript)
                          ? currentScript
                          : scripts.first.id,
                      items: [
                        for (final s in scripts)
                          AppDropdownItem<String>(value: s.id, label: s.id),
                      ],
                      width: AppFormMetrics.fieldWidth,
                      enabled: !_isBusy,
                      onChanged: (val) =>
                          setState(() => _scriptNameController.text = val),
                    ),
                  ],
                )
              : AppTextField(
                  controller: _scriptNameController,
                  hintText: l10n.cloudSyncWorkerScriptNameHint,
                  maxWidth: AppFormMetrics.fieldWidth,
                  enabled: !_isBusy,
                  fillColor: colors.cardBackground,
                ),
        ),
      ],
    );
  }

  Widget _buildBootstrapBody(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final overview = _accountOverview;
    final activeSubdomain = overview?.workersSubdomain;
    final existingDbs =
        overview?.databases ?? const <CloudflareD1DatabaseInfo>[];

    return AppSettingGroup(
      title: l10n.cloudSyncWorkerModeBootstrap,
      children: [
        AppSettingTile(
          title: l10n.cloudSyncWorkerScriptNameLabel,
          control: AppTextField(
            controller: _scriptNameController,
            hintText: l10n.cloudSyncWorkerScriptNameHint,
            maxWidth: AppFormMetrics.fieldWidth,
            enabled: !_isBusy,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerSubdomainLabel,
          control: (activeSubdomain != null && activeSubdomain.isNotEmpty)
              ? AppBadge(
                  label: l10n.cloudSyncWorkerSubdomainReady(activeSubdomain),
                  variant: AppBadgeVariant.success,
                  shape: AppBadgeShape.pill,
                  animate: false,
                )
              : AppTextField(
                  controller: _subdomainController,
                  hintText: l10n.cloudSyncWorkerSubdomainHint,
                  maxWidth: AppFormMetrics.fieldWidth,
                  enabled: !_isBusy,
                  fillColor: colors.cardBackground,
                ),
        ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerDatabaseModeLabel,
          control: AppSegmentedCardBar<_BootstrapDatabaseMode>(
            scrollable: true,
            enabled: !_isBusy,
            items: [
              AppSegmentedItem(
                value: _BootstrapDatabaseMode.createNew,
                label: l10n.cloudSyncWorkerDatabaseModeCreate,
              ),
              if (existingDbs.isNotEmpty)
                AppSegmentedItem(
                  value: _BootstrapDatabaseMode.reuseExisting,
                  label: l10n.cloudSyncWorkerDatabaseModeReuse,
                ),
            ],
            selectedValue: existingDbs.isEmpty
                ? _BootstrapDatabaseMode.createNew
                : _databaseMode,
            onValueChanged: (next) {
              if (_isBusy) return;
              setState(() => _databaseMode = next);
            },
          ),
        ),
        if (_databaseMode == _BootstrapDatabaseMode.reuseExisting &&
            existingDbs.isNotEmpty)
          AppSettingTile(
            title: l10n.cloudSyncWorkerDatabaseSelectLabel,
            control: AppDropdown<String>(
              value: existingDbs.any((d) => d.uuid == _selectedDatabaseId)
                  ? _selectedDatabaseId!
                  : existingDbs.first.uuid,
              items: [
                for (final db in existingDbs)
                  AppDropdownItem<String>(value: db.uuid, label: db.name),
              ],
              width: AppFormMetrics.fieldWidth,
              enabled: !_isBusy,
              onChanged: (val) => setState(() => _selectedDatabaseId = val),
            ),
          )
        else
          AppSettingTile(
            title: l10n.cloudSyncWorkerDatabaseNameLabel,
            control: AppTextField(
              controller: _databaseNameController,
              hintText: _defaultDatabaseName,
              maxWidth: AppFormMetrics.fieldWidth,
              enabled: !_isBusy,
              fillColor: colors.cardBackground,
            ),
          ),
        AppSettingTile(
          title: l10n.cloudSyncWorkerSyncTokenLabel,
          bottomChild: LayoutBuilder(
            builder: (context, constraints) {
              final fieldWidth = constraints.maxWidth
                  .clamp(0.0, AppFormMetrics.fieldWidth)
                  .toDouble();
              return Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppKeyField(
                    controller: _syncTokenController,
                    hintText: l10n.settingsLibrarySyncTokenHint,
                    width: fieldWidth,
                    enabled: !_isBusy,
                    fillColor: colors.cardBackground,
                  ),
                  AppActionButton(
                    icon: Icons.casino_outlined,
                    label: l10n.cloudSyncWorkerGenerateTokenButton,
                    height: AppFormMetrics.controlHeight,
                    onPressed: _isBusy
                        ? null
                        : () => setState(() {
                            _syncTokenController.text = widget
                                .onGenerateSyncToken();
                          }),
                  ),
                  AppIconButton(
                    icon: Icons.copy_rounded,
                    tooltip: l10n.copy,
                    onPressed: () {
                      final text = _syncTokenController.text.trim();
                      if (text.isEmpty) return;
                      unawaited(Clipboard.setData(ClipboardData(text: text)));
                      showAppToast(
                        context,
                        message: l10n.commonCopied,
                        tone: AppToastTone.success,
                        duration: AppToastDurations.short,
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFeedbackBanner(BuildContext context) {
    final colors = context.colors;
    final msg = _feedbackMessage;
    final hasMsg = msg != null && msg.isNotEmpty;

    final accent = _feedbackIsError ? colors.error : colors.success;
    final bg = _feedbackIsError
        ? colors.errorSurface
        : colors.success.withValues(alpha: AppOpacity.tintSubtle);
    final endpoint = _lastDeployResult?.endpoint;

    return AppPanelReveal(
      visible: hasMsg,
      enableBlur: false,
      child: !hasMsg
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.smMd),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                    color: accent.withValues(alpha: AppOpacity.disabled),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _feedbackIsError
                              ? Icons.error_outline_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 16,
                          color: accent,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: SelectableText(
                            msg,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!_feedbackIsError &&
                        endpoint != null &&
                        endpoint.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xsSm),
                      SelectableText(
                        endpoint,
                        style: AppTheme.monoStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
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
            _buildVersionSummaryCard(context),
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
            _buildCredentialsSection(context),
            const SizedBox(height: AppSpacing.md),
            AnimatedSize(
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.quick,
              ),
              curve: AppMotion.resolveCurve(context, AppMotionCurves.smoothOut),
              alignment: Alignment.topCenter,
              child: _mode == CloudflareWorkerManagerMode.upgrade
                  ? _buildUpgradeBody(context)
                  : _buildBootstrapBody(context),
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
            _buildFeedbackBanner(context),
          ],
        ),
      ),
    );
  }
}

class _VersionPairLabel extends StatelessWidget {
  final String title;
  final String value;

  const _VersionPairLabel({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: TextStyle(fontSize: 11, color: colors.textMuted)),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          value,
          style: AppTheme.monoStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: colors.textPrimary,
          ),
        ),
      ],
    );
  }
}
