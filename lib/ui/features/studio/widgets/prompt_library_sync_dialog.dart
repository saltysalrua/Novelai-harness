import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_launcher.dart';
import 'package:novelai_harness/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart';

/// 格式化一次词库云同步的结果摘要文案
String formatPromptLibrarySyncSummary(
  AppLocalizations l10n,
  PromptLibrarySyncResult result,
) {
  return switch (result.mode) {
    PromptLibrarySyncMode.forcePush => l10n.librarySyncForcePushDone(
      result.pushedEntries,
      result.uploadedImages,
    ),
    PromptLibrarySyncMode.forcePull => l10n.librarySyncForcePullDone(
      result.pulledEntries,
      result.downloadedImages,
    ),
    PromptLibrarySyncMode.merge =>
      result.hasChanges
          ? l10n.librarySyncDoneSummary(
              result.pushedEntries,
              result.pulledEntries,
              result.deletedLocal,
              result.deletedRemote,
              result.uploadedImages,
              result.downloadedImages,
            )
          : l10n.librarySyncDoneUpToDate(result.revision),
  };
}

/// 强制覆盖模式二次确认弹窗；双向合并无需确认直接放行
Future<bool> confirmPromptLibrarySyncMode(
  BuildContext context,
  PromptLibrarySyncMode mode,
) async {
  if (mode == PromptLibrarySyncMode.merge) return true;
  final l10n = context.l10n;
  final (title, message) = switch (mode) {
    PromptLibrarySyncMode.forcePush => (
      l10n.librarySyncForcePushConfirmTitle,
      l10n.librarySyncForcePushConfirmMessage,
    ),
    PromptLibrarySyncMode.forcePull => (
      l10n.librarySyncForcePullConfirmTitle,
      l10n.librarySyncForcePullConfirmMessage,
    ),
    PromptLibrarySyncMode.merge => ('', ''),
  };
  final ok = await showAppConfirmDialog(
    context,
    title: title,
    message: message,
    isDestructive: true,
  );
  return ok == true;
}

/// 词库云同步配置与操作弹窗 (Cloudflare Workers + D1)
class PromptLibrarySyncDialog extends StatefulWidget {
  final StudioViewModel viewModel;

  const PromptLibrarySyncDialog({super.key, required this.viewModel});

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: !viewModel.library.isSyncing,
      builder: (ctx) => PromptLibrarySyncDialog(viewModel: viewModel),
    );
  }

  @override
  State<PromptLibrarySyncDialog> createState() =>
      _PromptLibrarySyncDialogState();
}

enum _SyncHealthTone { idle, ok, error }

class _PromptLibrarySyncDialogState extends State<PromptLibrarySyncDialog> {
  late final TextEditingController _endpointController;
  late final TextEditingController _tokenController;
  late final TextEditingController _namespaceController;
  late final Listenable _draftListenable;
  late final SmoothWheelScrollController _scrollController;

  bool _configExpanded = true;
  bool _overwriteExpanded = false;
  PromptLibrarySyncMode? _pendingOverwriteMode;
  bool _testing = false;
  _SyncHealthTone _healthTone = _SyncHealthTone.idle;
  String? _statusMessage;
  bool _autoSyncEnabled = false;
  int _autoSyncIntervalMinutes = 0;

  @override
  void initState() {
    super.initState();
    final cfg = widget.viewModel.library.syncConfig;
    _endpointController = TextEditingController(text: cfg.endpoint);
    _tokenController = TextEditingController(text: cfg.token);
    _namespaceController = TextEditingController(text: cfg.namespace);
    _draftListenable = Listenable.merge([
      _endpointController,
      _tokenController,
      _namespaceController,
    ]);
    _scrollController = SmoothWheelScrollController();
    _configExpanded = !cfg.isConfigured;
    _autoSyncEnabled = cfg.autoSyncEnabled;
    _autoSyncIntervalMinutes = cfg.normalizedAutoSyncIntervalMinutes;
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _tokenController.dispose();
    _namespaceController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  PromptLibrarySyncConfig _draftConfig() {
    return PromptLibrarySyncConfig(
      endpoint: _endpointController.text.trim(),
      token: _tokenController.text.trim(),
      namespace: _namespaceController.text.trim().isEmpty
          ? 'default'
          : _namespaceController.text.trim(),
      autoSyncEnabled: _autoSyncEnabled,
      autoSyncIntervalMinutes: _autoSyncIntervalMinutes,
    );
  }

  bool get _hasUnsavedDraft {
    final saved = widget.viewModel.library.syncConfig;
    final draft = _draftConfig();
    return draft.endpoint != saved.endpoint.trim() ||
        draft.token != saved.token.trim() ||
        draft.normalizedNamespace != saved.normalizedNamespace;
  }

  Future<void> _updateAutoSyncSetting({
    bool? enabled,
    int? intervalMinutes,
  }) async {
    setState(() {
      if (enabled != null) _autoSyncEnabled = enabled;
      if (intervalMinutes != null) _autoSyncIntervalMinutes = intervalMinutes;
    });
    final saved = widget.viewModel.library.syncConfig;
    final nextConfig = _hasUnsavedDraft
        ? saved.copyWith(
            autoSyncEnabled: _autoSyncEnabled,
            autoSyncIntervalMinutes: _autoSyncIntervalMinutes,
          )
        : _draftConfig();
    await widget.viewModel.library.saveSyncConfig(nextConfig);
  }

  String? _displayHost(PromptLibrarySyncConfig cfg) {
    final uri = cfg.resolveApiUri('/api/health');
    if (uri == null) return null;
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  Future<void> _saveConfig() async {
    await widget.viewModel.library.saveSyncConfig(_draftConfig());
    if (!mounted) return;
    setState(() {});
    showAppToast(
      context,
      message: context.l10n.librarySyncConfigSaved,
      tone: AppToastTone.success,
      duration: AppToastDurations.short,
    );
  }

  Future<void> _handleTestConnection() async {
    if (_testing || widget.viewModel.library.isSyncing) return;
    final l10n = context.l10n;
    setState(() {
      _testing = true;
      _statusMessage = null;
    });
    try {
      final health = await widget.viewModel.library.testSyncConnection(
        _draftConfig(),
      );
      if (!mounted) return;
      setState(() {
        _healthTone = _SyncHealthTone.ok;
        _statusMessage = l10n.librarySyncTestSuccess(
          health.activeEntries,
          health.imageCount,
          health.revision,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _healthTone = _SyncHealthTone.error;
        _statusMessage = l10n.librarySyncTestFailed(e.toString());
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _runSync(PromptLibrarySyncMode mode) async {
    if (_testing || widget.viewModel.library.isSyncing) return;
    final l10n = context.l10n;
    final cfg = _draftConfig();

    setState(() {
      _pendingOverwriteMode = null;
      _statusMessage = null;
    });

    await widget.viewModel.library.saveSyncConfig(cfg);
    if (!mounted) return;

    try {
      final result = await widget.viewModel.library.sync(
        mode: mode,
        overrideConfig: cfg,
      );
      if (!mounted) return;
      final summary = formatPromptLibrarySyncSummary(l10n, result);
      setState(() {
        _healthTone = _SyncHealthTone.ok;
        _statusMessage = summary;
      });
      showAppToast(
        context,
        message: summary,
        tone: AppToastTone.success,
        duration: AppToastDurations.standard,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = l10n.librarySyncFailed(e.toString());
      setState(() {
        _healthTone = _SyncHealthTone.error;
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: widget.viewModel.promptLibraryNotifier,
      builder: (context, _) {
        final syncing = widget.viewModel.library.isSyncing;
        final stage = widget.viewModel.library.syncStage;
        final lastSync = widget.viewModel.library.lastSyncAt;
        final lastSyncText = lastSync != null
            ? l10n.librarySyncLastSynced(
                DateFormat('yyyy-MM-dd HH:mm').format(lastSync.toLocal()),
              )
            : l10n.librarySyncNeverSynced;

        return AppDialogScaffold(
          title: l10n.librarySyncDialogTitle,
          width: 520,
          minimalChrome: true,
          barrierDismissible: !syncing,
          onClose: syncing ? null : () => Navigator.of(context).pop(),
          body: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl + AppSpacing.xxs,
              AppSpacing.sm,
              AppSpacing.xl + AppSpacing.xxs,
              AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListenableBuilder(
                  listenable: _draftListenable,
                  builder: (context, _) {
                    final draft = _draftConfig();
                    final isReady =
                        draft.isConfigured &&
                        draft.resolveApiUri('/api/health') != null;
                    return _buildStatusCard(
                      context,
                      l10n: l10n,
                      draft: draft,
                      isReady: isReady,
                      syncing: syncing,
                      stage: stage,
                      lastSyncText: lastSyncText,
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),

                _buildAutoSyncCard(context, l10n: l10n, syncing: syncing),
                const SizedBox(height: AppSpacing.md),

                // 连接配置折叠区：未配置时默认展开，已配置好后默认收起
                AppCollapsibleSection(
                  title: l10n.librarySyncConfigSection,
                  outlined: false,
                  backgroundColor: context.colors.elevatedBackground,
                  subtitle: _configExpanded
                      ? null
                      : (_displayHost(_draftConfig()) ??
                            l10n.librarySyncConfigCollapsedHint),
                  isExpanded: _configExpanded,
                  onExpansionChanged: (v) =>
                      setState(() => _configExpanded = v),
                  trailing: ListenableBuilder(
                    listenable: _draftListenable,
                    builder: (context, _) => _hasUnsavedDraft
                        ? AppBadge.pill(
                            label: l10n.librarySyncSaveConfig,
                            variant: AppBadgeVariant.warning,
                            fontSize: 10,
                          )
                        : const SizedBox.shrink(),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppFieldLabel(
                        label: l10n.settingsLibrarySyncEndpointTitle,
                      ),
                      const SizedBox(height: AppSpacing.smMd / 2),
                      AppTextField(
                        controller: _endpointController,
                        enabled: !syncing,
                        hintText: l10n.settingsLibrarySyncEndpointHint,
                      ),
                      const SizedBox(height: AppSpacing.smMd),
                      AppFieldLabel(label: l10n.settingsLibrarySyncTokenTitle),
                      const SizedBox(height: AppSpacing.smMd / 2),
                      AppKeyField(
                        controller: _tokenController,
                        hintText: l10n.settingsLibrarySyncTokenHint,
                        width: null,
                        soft: true,
                      ),
                      const SizedBox(height: AppSpacing.smMd),
                      AppFieldLabel(
                        label: l10n.settingsLibrarySyncNamespaceTitle,
                      ),
                      const SizedBox(height: AppSpacing.smMd / 2),
                      Row(
                        children: [
                          Expanded(
                            child: AppTextField(
                              controller: _namespaceController,
                              enabled: !syncing,
                              hintText: l10n.settingsLibrarySyncNamespaceHint,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          ListenableBuilder(
                            listenable: _draftListenable,
                            builder: (context, _) => AppActionButton(
                              icon: Icons.check_rounded,
                              label: l10n.librarySyncSaveConfig,
                              variant: AppActionButtonVariant.outlined,
                              onPressed: (!syncing && _hasUnsavedDraft)
                                  ? _saveConfig
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.smMd),

                // 强制覆盖与恢复区：折叠收起 + 内联确认（避免弹窗叠弹窗双重黑屏）
                AppCollapsibleSection(
                  title: l10n.librarySyncOverwriteSection,
                  outlined: false,
                  backgroundColor: context.colors.elevatedBackground,
                  isExpanded: _overwriteExpanded,
                  onExpansionChanged: (v) => setState(() {
                    _overwriteExpanded = v;
                    if (!v) _pendingOverwriteMode = null;
                  }),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListenableBuilder(
                        listenable: _draftListenable,
                        builder: (context, _) {
                          final draft = _draftConfig();
                          final isReady =
                              draft.isConfigured &&
                              draft.resolveApiUri('/api/health') != null;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _OverwriteActionRow(
                                icon: Icons.cloud_upload_outlined,
                                title: l10n.librarySyncForcePushMenu,
                                subtitle: l10n.librarySyncForcePushHint,
                                buttonLabel: l10n.librarySyncForcePushMenu,
                                enabled: isReady && !syncing && !_testing,
                                isSelected:
                                    _pendingOverwriteMode ==
                                    PromptLibrarySyncMode.forcePush,
                                onPressed: () => setState(() {
                                  _pendingOverwriteMode =
                                      PromptLibrarySyncMode.forcePush;
                                }),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              _OverwriteActionRow(
                                icon: Icons.cloud_download_outlined,
                                title: l10n.librarySyncForcePullMenu,
                                subtitle: l10n.librarySyncForcePullHint,
                                buttonLabel: l10n.librarySyncForcePullMenu,
                                enabled: isReady && !syncing && !_testing,
                                isSelected:
                                    _pendingOverwriteMode ==
                                    PromptLibrarySyncMode.forcePull,
                                onPressed: () => setState(() {
                                  _pendingOverwriteMode =
                                      PromptLibrarySyncMode.forcePull;
                                }),
                              ),
                            ],
                          );
                        },
                      ),
                      AppPanelReveal(
                        visible: _pendingOverwriteMode != null,
                        enableBlur: false,
                        child: _pendingOverwriteMode == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.smMd,
                                ),
                                child: _InlineOverwriteConfirmBar(
                                  message:
                                      _pendingOverwriteMode ==
                                          PromptLibrarySyncMode.forcePush
                                      ? l10n.librarySyncForcePushConfirmMessage
                                      : l10n.librarySyncForcePullConfirmMessage,
                                  cancelLabel: l10n.cancel,
                                  confirmLabel:
                                      l10n.librarySyncOverwriteConfirmButton,
                                  onCancel: () => setState(
                                    () => _pendingOverwriteMode = null,
                                  ),
                                  onConfirm: () =>
                                      _runSync(_pendingOverwriteMode!),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          footerLeading: AppActionButton(
            icon: Icons.tune_rounded,
            label: l10n.cloudSyncOpenSettings,
            height: AppFormMetrics.controlHeight,
            variant: AppActionButtonVariant.outlined,
            onPressed: syncing
                ? null
                : () {
                    Navigator.of(context).pop();
                    unawaited(
                      SettingsLauncher.instance.show(
                        context,
                        widget.viewModel,
                        initialTabIndex: SettingsTabIndex.cloudSync,
                      ),
                    );
                  },
          ),
          actions: [
            AppActionButton(
              label: l10n.close,
              height: AppFormMetrics.controlHeight,
              variant: AppActionButtonVariant.ghost,
              onPressed: syncing ? null : () => Navigator.of(context).pop(),
            ),
            ListenableBuilder(
              listenable: _draftListenable,
              builder: (context, _) {
                final draft = _draftConfig();
                final isReady =
                    draft.isConfigured &&
                    draft.resolveApiUri('/api/health') != null;
                return AppActionButton(
                  icon: Icons.cloud_sync_outlined,
                  label: syncing
                      ? l10n.librarySyncingLabel
                      : l10n.librarySyncMergeMenu,
                  stableLabels: <String>[
                    l10n.librarySyncMergeMenu,
                    l10n.librarySyncingLabel,
                  ],
                  height: AppFormMetrics.controlHeight,
                  variant: AppActionButtonVariant.primary,
                  isLoading: syncing,
                  onPressed: (!isReady || syncing || _testing)
                      ? null
                      : () => _runSync(PromptLibrarySyncMode.merge),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatusCard(
    BuildContext context, {
    required AppLocalizations l10n,
    required PromptLibrarySyncConfig draft,
    required bool isReady,
    required bool syncing,
    required String? stage,
    required String lastSyncText,
  }) {
    final colors = context.colors;
    final (String badgeLabel, AppBadgeVariant badgeVariant) = syncing
        ? (stage ?? l10n.librarySyncingLabel, AppBadgeVariant.primary)
        : !isReady
        ? (l10n.commonNotConfigured, AppBadgeVariant.warning)
        : switch (_healthTone) {
            _SyncHealthTone.ok => (
              l10n.commonConnected,
              AppBadgeVariant.success,
            ),
            _SyncHealthTone.error => (
              l10n.librarySyncStatusError,
              AppBadgeVariant.error,
            ),
            _SyncHealthTone.idle => (
              l10n.librarySyncStatusConfigured,
              AppBadgeVariant.neutral,
            ),
          };

    final host = _displayHost(draft);

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final testButton = AppActionButton(
                icon: Icons.network_check_rounded,
                label: _testing
                    ? l10n.librarySyncTesting
                    : l10n.librarySyncTestConnection,
                stableLabels: <String>[
                  l10n.librarySyncTestConnection,
                  l10n.librarySyncTesting,
                ],
                variant: AppActionButtonVariant.outlined,
                isLoading: _testing,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.xsSm,
                ),
                onPressed: (!isReady || _testing || syncing)
                    ? null
                    : _handleTestConnection,
              );
              final statusText = Text(
                host != null
                    ? '$host · ${draft.normalizedNamespace}'
                    : lastSyncText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              );
              if (constraints.maxWidth < 340) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        AppBadge.pill(label: badgeLabel, variant: badgeVariant),
                        testButton,
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    statusText,
                  ],
                );
              }
              return Row(
                children: [
                  AppBadge.pill(label: badgeLabel, variant: badgeVariant),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: statusText),
                  const SizedBox(width: AppSpacing.sm),
                  testButton,
                ],
              );
            },
          ),
          if (host != null) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Text(
              lastSyncText,
              style: TextStyle(fontSize: 11.5, color: colors.textMuted),
            ),
          ],
          if (_statusMessage != null && _statusMessage!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: _healthTone == _SyncHealthTone.error
                    ? colors.error
                    : colors.success,
              ),
            ),
          ] else if (widget.viewModel.library.lastSyncError != null &&
              widget.viewModel.library.lastSyncError!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xsSm),
            Text(
              l10n.librarySyncFailed(widget.viewModel.library.lastSyncError!),
              style: TextStyle(fontSize: 12, height: 1.4, color: colors.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAutoSyncCard(
    BuildContext context, {
    required AppLocalizations l10n,
    required bool syncing,
  }) {
    final colors = context.colors;

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsLibrarySyncAutoTitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      l10n.settingsLibrarySyncAutoSubtitle,
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.smMd),
              AppSwitch(
                key: const Key('library_sync_auto_switch'),
                value: _autoSyncEnabled,
                onChanged: syncing
                    ? null
                    : (v) => _updateAutoSyncSetting(enabled: v),
              ),
            ],
          ),
          AppPanelReveal(
            visible: _autoSyncEnabled,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.smMd),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 340;
                  final labelWidget = Text(
                    l10n.settingsLibrarySyncAutoIntervalTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  );
                  final dropdown = AppDropdown<int>.simple(
                    key: const Key('library_sync_auto_interval_dropdown'),
                    value: _autoSyncIntervalMinutes,
                    items: PromptLibrarySyncConfig.allowedAutoSyncIntervals,
                    labelOf: (minutes) => cloudSyncIntervalLabel(l10n, minutes),
                    variant: AppDropdownVariant.compact,
                    width: isNarrow ? null : 170,
                    isExpanded: isNarrow,
                    enabled: !syncing,
                    onChanged: (v) =>
                        _updateAutoSyncSetting(intervalMinutes: v),
                  );
                  if (isNarrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        labelWidget,
                        const SizedBox(height: AppSpacing.xsSm),
                        dropdown,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: labelWidget),
                      const SizedBox(width: AppSpacing.smMd),
                      dropdown,
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverwriteActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final bool enabled;
  final bool isSelected;
  final VoidCallback onPressed;

  const _OverwriteActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.enabled,
    required this.isSelected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppSoftContainer(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.sm + AppSpacing.xxs / 2,
      ),
      radius: AppRadius.md,
      backgroundColor: isSelected
          ? context.adaptiveTintSurface(
              colors.error,
              lightAlpha: AppOpacity.tintSubtle,
              darkAlpha: AppOpacity.selectedHoverTint,
            )
          : colors.cardBackground,
      elevation: AppSurfaceElevation.control,
      border: isSelected
          ? Border.all(
              color: colors.error.withValues(
                alpha: context.showSurfaceBorders ? 0.5 : 0.4,
              ),
            )
          : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 340;
          final header = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs / 2),
                child: Icon(
                  icon,
                  size: 16,
                  color: isSelected ? colors.error : colors.textSecondary,
                ),
              ),
              const SizedBox(width: AppSpacing.smMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          );
          final actionBtn = AppActionButton(
            label: buttonLabel,
            variant: AppActionButtonVariant.outlined,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.xsSm,
            ),
            onPressed: enabled ? onPressed : null,
          );
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: AppSpacing.sm),
                Align(alignment: Alignment.centerRight, child: actionBtn),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: header),
              const SizedBox(width: AppSpacing.smMd),
              actionBtn,
            ],
          );
        },
      ),
    );
  }
}

class _InlineOverwriteConfirmBar extends StatelessWidget {
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _InlineOverwriteConfirmBar({
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.smMd),
      decoration: BoxDecoration(
        color: colors.errorSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: colors.error.withValues(
            alpha: context.showSurfaceBorders ? 0.5 : 0.35,
          ),
        ),
        boxShadow: context.shadowControl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: colors.error),
              const SizedBox(width: AppSpacing.xsSm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AppActionButton(
                label: cancelLabel,
                variant: AppActionButtonVariant.ghost,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.xsSm,
                ),
                onPressed: onCancel,
              ),
              const SizedBox(width: AppSpacing.xsSm),
              AppActionButton(
                label: confirmLabel,
                variant: AppActionButtonVariant.danger,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xsSm,
                ),
                onPressed: onConfirm,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
