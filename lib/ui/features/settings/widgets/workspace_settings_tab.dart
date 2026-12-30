import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/workspace_projects_coordinator.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/workspace_file_browser_dialog.dart';

/// 编程工作区独立设置页草稿状态（父级 SettingsDialog 持有，保存时统一聚合）
class WorkspaceSettingsDraft implements NotifiableSettingsDraft {
  WorkspaceSettingsDraft(AppConfig config, {this.onChanged})
    : workspaceDirController = TextEditingController(
        text: config.workspaceDirectory,
      ),
      activeProject = config.workspaceActiveProject,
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
  String activeProject;
  WorkspaceApprovalMode approvalMode;
  List<String> approvedCommands;
  AndroidLinuxDistro androidLinuxDistro;

  void dispose() {
    workspaceDirController.removeListener(notifyChanged);
    workspaceDirController.dispose();
  }
}

/// 独立「编程工作区」设置页：
/// - 工作区文件夹选择（桌面端可自选目录、恢复默认、打开文件夹；安卓端展示容器挂载路径）
/// - 多项目隔离与垃圾清理（新建/切换/删除项目、文件浏览单删、一键清理临时文件、清空项目）
/// - 终端命令三档安全审批策略（每次询问 / 允许过的不再询问 / 始终允许）与已记住命令管理
/// - 安卓无 Root 微型 Linux 环境（Ubuntu Base 24.04 / Alpine Linux 3.21 切换、初始化与重置）
class WorkspaceSettingsTab extends StatefulWidget {
  final WorkspaceSettingsDraft draft;
  final SettingsController controller;
  final PersistedWorkspacePair Function()? getPersistedWorkspaceConfig;
  final WorkspaceActiveProjectPersister? onPersistActiveProject;

  const WorkspaceSettingsTab({
    super.key,
    required this.draft,
    required this.controller,
    this.getPersistedWorkspaceConfig,
    this.onPersistActiveProject,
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
  late WorkspaceProjectsCoordinator _coordinator;
  AndroidLinuxStatus? _androidStatus;
  bool _busy = false;
  String? _statusError;
  Timer? _dirDebounceTimer;

  @override
  void initState() {
    super.initState();
    _coordinator = _createCoordinator();
    _coordinator.addListener(_onCoordinatorChanged);
    _draft.workspaceDirController.addListener(_onWorkspaceDirChanged);
    unawaited(_loadDefaultDirectory());
    unawaited(_coordinator.refresh());
    if (_isAndroid) {
      unawaited(_refreshAndroidStatus());
    }
  }

  @override
  void didUpdateWidget(covariant WorkspaceSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft ||
        oldWidget.controller != widget.controller) {
      _dirDebounceTimer?.cancel();
      oldWidget.draft.workspaceDirController.removeListener(
        _onWorkspaceDirChanged,
      );
      _coordinator.removeListener(_onCoordinatorChanged);
      _coordinator.dispose();
      _coordinator = _createCoordinator();
      _coordinator.addListener(_onCoordinatorChanged);
      _draft.workspaceDirController.addListener(_onWorkspaceDirChanged);
      unawaited(_coordinator.refresh());
    }
  }

  WorkspaceProjectsCoordinator _createCoordinator() =>
      WorkspaceProjectsCoordinator.fromSettingsController(
        controller: widget.controller,
        initialDirectory: _configuredDir,
        initialDraftActiveProject: _draft.activeProject,
        onDraftActiveProjectChanged: (activeProject) {
          if (!mounted) return;
          mutateDraft(() => _draft.activeProject = activeProject);
        },
        getPersistedWorkspaceConfig: widget.getPersistedWorkspaceConfig,
        onPersistActiveProject: widget.onPersistActiveProject,
      );

  void _onCoordinatorChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _dirDebounceTimer?.cancel();
    _draft.workspaceDirController.removeListener(_onWorkspaceDirChanged);
    _coordinator.removeListener(_onCoordinatorChanged);
    _coordinator.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onWorkspaceDirChanged() {
    if (!_coordinator.handleDirectoryChanged(_configuredDir)) return;
    _dirDebounceTimer?.cancel();
    _dirDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      unawaited(_coordinator.refresh());
    });
  }

  String get _configuredDir => _draft.workspaceDirController.text.trim();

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
      _draft.workspaceDirController.text = selected;
      _dirDebounceTimer?.cancel();
      _coordinator.handleDirectoryChanged(selected);
      await _coordinator.refresh();
    }
  }

  Future<void> _openWorkspaceFolder() async {
    final baseDir = await widget.controller.resolveWorkspaceBaseDirectory(
      _configuredDir,
    );
    await widget.controller.openDirectoryInExplorer(baseDir);
  }

  Future<void> _createProject() async {
    final boundDir = _coordinator.loadedDirectory;
    if (boundDir == null || !_coordinator.canOperateOn(boundDir)) return;
    final l10n = context.l10n;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AppPromptDialog(
        title: l10n.settingsWorkspaceNewProject,
        hintText: l10n.settingsWorkspaceNewProjectHint,
        icon: Icons.create_new_folder_outlined,
        validator: (value) {
          final text = value?.trim() ?? '';
          if (!widget.controller.isValidWorkspaceProjectName(text)) {
            return l10n.settingsWorkspaceProjectNameInvalid;
          }
          return null;
        },
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    if (!_coordinator.canOperateOn(boundDir)) return;
    try {
      await _coordinator.createProject(name.trim());
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceSettingsTab',
        operation: 'createProject',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        showAppToast(context, message: '$error', tone: AppToastTone.error);
      }
    }
  }

  Future<void> _browseProject(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    final changed = await WorkspaceFileBrowserDialog.show(
      context,
      workspaceDirectory: boundDirectory,
      projectName: project.name,
      controller: widget.controller,
    );
    if (changed && mounted && boundDirectory == _configuredDir) {
      await _coordinator.refresh();
    }
  }

  Future<void> _cleanProjectTemp(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    final l10n = context.l10n;
    try {
      final result = await _coordinator.cleanProjectTemp(
        boundDirectory,
        project.name,
      );
      if (result == null || !mounted) return;
      if (result.removedCount > 0) {
        showAppToast(
          context,
          message: l10n.settingsWorkspaceCleanedToast(
            result.removedCount,
            _formatSize(result.freedBytes),
          ),
          tone: AppToastTone.success,
        );
      } else {
        showAppToast(
          context,
          message: l10n.settingsWorkspaceCleanedNothingToast,
          tone: AppToastTone.info,
        );
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceSettingsTab',
        operation: 'cleanProjectTemp',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        showAppToast(context, message: '$error', tone: AppToastTone.error);
      }
    }
  }

  Future<void> _clearProject(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: l10n.settingsWorkspaceClearConfirmTitle(project.name),
        message: l10n.settingsWorkspaceClearConfirmMessage,
        confirmLabel: l10n.settingsWorkspaceProjectClear,
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    try {
      final result = await _coordinator.clearProject(
        boundDirectory,
        project.name,
      );
      if (result == null || !mounted) return;
      showAppToast(
        context,
        message: l10n.settingsWorkspaceCleanedToast(
          result.removedCount,
          _formatSize(result.freedBytes),
        ),
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceSettingsTab',
        operation: 'clearProject',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        showAppToast(context, message: '$error', tone: AppToastTone.error);
      }
    }
  }

  Future<void> _deleteProject(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: l10n.settingsWorkspaceDeleteConfirmTitle(project.name),
        message: l10n.settingsWorkspaceDeleteConfirmMessage,
        confirmLabel: l10n.settingsWorkspaceProjectDelete,
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!_coordinator.canOperateOn(boundDirectory)) return;
    try {
      await _coordinator.deleteProject(boundDirectory, project.name);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceSettingsTab',
        operation: 'deleteProject',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        showAppToast(context, message: '$error', tone: AppToastTone.error);
      }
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
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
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
                trailing: !_isAndroid
                    ? AppActionButton(
                        label: l10n.settingsWorkspaceOpenFolder,
                        icon: Icons.launch_rounded,
                        variant: AppActionButtonVariant.ghost,
                        onPressed: () => unawaited(_openWorkspaceFolder()),
                      )
                    : null,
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
                                onPressed: () {
                                  _draft.workspaceDirController.clear();
                                  _dirDebounceTimer?.cancel();
                                  _coordinator.handleDirectoryChanged('');
                                  unawaited(_coordinator.refresh());
                                },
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
                title: l10n.settingsWorkspaceGroupProjects,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      icon: Icons.refresh_rounded,
                      size: 28,
                      iconSize: 16,
                      tooltip: l10n.settingsWorkspaceRefresh,
                      onPressed: _coordinator.isLoading
                          ? null
                          : () => unawaited(_coordinator.refresh()),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    AppActionButton(
                      label: l10n.settingsWorkspaceNewProject,
                      icon: Icons.create_new_folder_outlined,
                      variant: AppActionButtonVariant.tonal,
                      onPressed: _coordinator.isSynced
                          ? () => unawaited(_createProject())
                          : null,
                    ),
                  ],
                ),
                children: [
                  if (_coordinator.isLoading)
                    const Padding(
                      padding: EdgeInsets.all(AppSpacing.md),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_coordinator.hasLoadError)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        '${_coordinator.loadError}',
                        style: TextStyle(fontSize: 12, color: colors.error),
                      ),
                    )
                  else if (_coordinator.isSynced)
                    for (final project in _coordinator.projects)
                      _buildProjectTile(
                        context,
                        _coordinator.loadedDirectory!,
                        project,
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

  Widget _buildProjectTile(
    BuildContext context,
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) {
    final l10n = context.l10n;
    final isActive = project.name == _draft.activeProject;
    final statsSubtitle = project.tempBytes > 0
        ? l10n.settingsWorkspaceProjectStatsWithTemp(
            project.fileCount,
            _formatSize(project.totalBytes),
            _formatSize(project.tempBytes),
          )
        : l10n.settingsWorkspaceProjectStats(
            project.fileCount,
            _formatSize(project.totalBytes),
          );

    return AppSettingTile(
      title: project.name,
      subtitle: statsSubtitle,
      control: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (isActive)
            AppBadge(
              label: l10n.settingsWorkspaceProjectActiveBadge,
              variant: AppBadgeVariant.primary,
              shape: AppBadgeShape.pill,
            ),
          if (!isActive)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectSwitch,
              icon: Icons.check_circle_outline_rounded,
              variant: AppActionButtonVariant.primary,
              onPressed: () => unawaited(
                _coordinator.switchDraftActiveProject(
                  boundDirectory,
                  project.name,
                ),
              ),
            ),
          AppActionButton(
            label: l10n.settingsWorkspaceProjectBrowse,
            icon: Icons.folder_outlined,
            onPressed: () => unawaited(_browseProject(boundDirectory, project)),
          ),
          if (project.tempBytes > 0)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectCleanTemp,
              icon: Icons.cleaning_services_outlined,
              onPressed: () =>
                  unawaited(_cleanProjectTemp(boundDirectory, project)),
            ),
          if (project.fileCount > 0)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectClear,
              icon: Icons.delete_sweep_outlined,
              onPressed: () =>
                  unawaited(_clearProject(boundDirectory, project)),
            ),
          if (_coordinator.projects.length > 1)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectDelete,
              icon: Icons.delete_outline_rounded,
              variant: AppActionButtonVariant.danger,
              onPressed: () =>
                  unawaited(_deleteProject(boundDirectory, project)),
            ),
        ],
      ),
    );
  }
}
