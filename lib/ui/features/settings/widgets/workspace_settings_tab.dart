import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 编程工作区独立设置页草稿状态（父级 SettingsDialog 持有，保存时统一聚合）
class WorkspaceSettingsDraft implements NotifiableSettingsDraft {
  WorkspaceSettingsDraft(AppConfig config, {this.onChanged})
    : workspaceDirController = TextEditingController(
        text: config.workspaceDirectory,
      ),
      approvalMode = config.workspaceApprovalMode,
      approvedCommands = List<String>.from(config.workspaceApprovedCommands),
      androidLinuxDistro = config.androidLinuxDistro {
    workspaceDirController.addListener(notifyChanged);
  }

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  /// 自定义工作区目录（留空则使用默认 `<appSupportDir>/agent_workspace`）
  final TextEditingController workspaceDirController;
  WorkspaceApprovalMode approvalMode;
  List<String> approvedCommands;
  AndroidLinuxDistro androidLinuxDistro;

  void dispose() {
    workspaceDirController.removeListener(notifyChanged);
    workspaceDirController.dispose();
  }
}

/// 独立「编程工作区」设置页：
/// - 工作区文件夹选择（桌面端可自选目录或恢复默认，安卓端展示容器挂载路径）
/// - 终端命令三档安全审批策略（每次询问 / 允许过的不再询问 / 始终允许）与已记住命令管理
/// - 安卓无 Root 微型 Linux 环境（Ubuntu Base 24.04 / Alpine Linux 3.21 切换、初始化与重置）
class WorkspaceSettingsTab extends StatefulWidget {
  final WorkspaceSettingsDraft draft;
  final SettingsController controller;

  const WorkspaceSettingsTab({
    super.key,
    required this.draft,
    required this.controller,
  });

  @override
  State<WorkspaceSettingsTab> createState() => _WorkspaceSettingsTabState();
}

class _WorkspaceSettingsTabState extends State<WorkspaceSettingsTab>
    with SettingsDraftMutateMixin<WorkspaceSettingsTab> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  WorkspaceSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String _defaultWorkspacePath = '';
  AndroidLinuxStatus? _androidStatus;
  bool _busy = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDefaultDirectory());
    if (_isAndroid) {
      unawaited(_refreshAndroidStatus());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadDefaultDirectory() async {
    final resolved = await widget.controller.resolveDefaultWorkspaceDirectory();
    if (!mounted) return;
    setState(() => _defaultWorkspacePath = resolved);
  }

  Future<void> _pickDirectory() async {
    final selected = await widget.controller.pickLocalDirectory(
      dialogTitle: context.l10n.settingsWorkspaceDirTitle,
    );
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() => _draft.workspaceDirController.text = selected);
    }
  }

  Future<void> _refreshAndroidStatus() async {
    final distro = _draft.androidLinuxDistro;
    final status = await widget.controller.getAndroidLinuxStatus(distro);
    if (!mounted || distro != _draft.androidLinuxDistro) return;
    setState(() {
      _androidStatus = status;
      _statusError = null;
    });
  }

  Future<void> _runSetup() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusError = null;
    });
    try {
      final status = await widget.controller.setupAndroidLinuxRootfs(
        _draft.androidLinuxDistro,
      );
      if (!mounted) return;
      setState(() {
        _androidStatus = status;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusError = '$e';
      });
    }
  }

  Future<void> _runReset() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusError = null;
    });
    try {
      final status = await widget.controller.resetAndroidLinuxRootfs(
        _draft.androidLinuxDistro,
      );
      if (!mounted) return;
      setState(() {
        _androidStatus = status;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusError = '$e';
      });
    }
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final status = _androidStatus;

    final statusLabel = switch (status) {
      null => l10n.settingsWorkspaceWorking,
      final s when !s.supported => l10n.settingsWorkspaceStatusUnsupported,
      final s when s.installed => l10n.settingsWorkspaceStatusReady(
        _formatSize(s.rootfsSizeBytes),
      ),
      _ => l10n.settingsWorkspaceStatusNotInstalled,
    };

    final androidDirSubtitle = status != null && status.workspaceDir.isNotEmpty
        ? status.workspaceDir
        : _defaultWorkspacePath;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
        );
        final topPad = SettingsPageMetrics.topPadding(showSegmentBar: false);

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
              AppSettingGroup(
                title: l10n.settingsWorkspaceGroupDirectory,
                children: [
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _draft.workspaceDirController,
                    builder: (context, textValue, _) {
                      final hasCustomDir = textValue.text.trim().isNotEmpty;
                      return AppSettingTile(
                        title: l10n.settingsWorkspaceDirTitle,
                        subtitle: _isAndroid
                            ? (androidDirSubtitle.isNotEmpty
                                  ? androidDirSubtitle
                                  : null)
                            : (!hasCustomDir && _defaultWorkspacePath.isNotEmpty
                                  ? _defaultWorkspacePath
                                  : null),
                        control: !_isAndroid && hasCustomDir
                            ? AppActionButton(
                                label: l10n.settingsWorkspaceDirResetDefault,
                                icon: Icons.restart_alt_rounded,
                                height: AppFormMetrics.controlHeight,
                                onPressed: () =>
                                    _draft.workspaceDirController.clear(),
                              )
                            : const SizedBox.shrink(),
                        bottomChild: _isAndroid
                            ? null
                            : AppInputActionRow(
                                controller: _draft.workspaceDirController,
                                hintText: l10n.settingsWorkspaceDirHint,
                                fillColor: colors.cardBackground,
                                actionIcon: Icons.folder_open_rounded,
                                actionLabel: l10n.settingsChooseButton,
                                onActionPressed: _pickDirectory,
                              ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              AppSettingGroup(
                title: l10n.settingsWorkspaceGroupSecurity,
                children: [
                  AppDropdownRowTile<WorkspaceApprovalMode>.simple(
                    title: l10n.settingsWorkspaceApprovalModeTitle,
                    value: _draft.approvalMode,
                    valueMonospace: false,
                    items: WorkspaceApprovalMode.values,
                    labelOf: (mode) => switch (mode) {
                      WorkspaceApprovalMode.askAlways =>
                        l10n.settingsWorkspaceApprovalAskAlways,
                      WorkspaceApprovalMode.allowApproved =>
                        l10n.settingsWorkspaceApprovalAllowApproved,
                      WorkspaceApprovalMode.allowAll =>
                        l10n.settingsWorkspaceApprovalAllowAll,
                    },
                    onChanged: (mode) =>
                        mutateDraft(() => _draft.approvalMode = mode),
                  ),
                  AppPanelReveal(
                    visible:
                        _draft.approvalMode ==
                            WorkspaceApprovalMode.allowApproved &&
                        _draft.approvedCommands.isNotEmpty,
                    enableBlur: false,
                    child: AppNestedGroup(
                      child: AppSettingTile(
                        title: l10n.settingsWorkspaceApprovedCountTitle(
                          _draft.approvedCommands.length,
                        ),
                        subtitle: _draft.approvedCommands.join(', '),
                        control: AppActionButton(
                          label: l10n.settingsWorkspaceClearApproved,
                          icon: Icons.delete_sweep_outlined,
                          onPressed: () => mutateDraft(
                            () => _draft.approvedCommands = <String>[],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              AppSettingGroup(
                title: l10n.settingsWorkspaceAndroidStatusTitle,
                children: [
                  AppDropdownRowTile<AndroidLinuxDistro>.simple(
                    title: l10n.settingsWorkspaceAndroidDistroTitle,
                    value: _draft.androidLinuxDistro,
                    valueMonospace: false,
                    items: AndroidLinuxDistro.values,
                    labelOf: (distro) => switch (distro) {
                      AndroidLinuxDistro.ubuntu =>
                        l10n.settingsWorkspaceDistroUbuntu,
                      AndroidLinuxDistro.alpine =>
                        l10n.settingsWorkspaceDistroAlpine,
                    },
                    onChanged: (distro) {
                      mutateDraft(() => _draft.androidLinuxDistro = distro);
                      if (_isAndroid) {
                        unawaited(_refreshAndroidStatus());
                      }
                    },
                  ),
                  if (_isAndroid)
                    AppSettingTile(
                      title: l10n.settingsWorkspaceAndroidRuntimeTitle,
                      subtitle: statusLabel,
                      control: status != null && status.supported
                          ? AppActionButton(
                              label: _busy
                                  ? l10n.settingsWorkspaceWorking
                                  : (status.installed
                                        ? l10n.settingsWorkspaceResetAction
                                        : l10n.settingsWorkspaceInitAction),
                              icon: status.installed
                                  ? Icons.restart_alt_rounded
                                  : Icons.download_rounded,
                              variant: status.installed
                                  ? AppActionButtonVariant.outlined
                                  : AppActionButtonVariant.primary,
                              isLoading: _busy,
                              onPressed: _busy
                                  ? null
                                  : (status.installed ? _runReset : _runSetup),
                            )
                          : const SizedBox.shrink(),
                      bottomChild: _statusError != null
                          ? Text(
                              _statusError!,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.error,
                              ),
                            )
                          : null,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
