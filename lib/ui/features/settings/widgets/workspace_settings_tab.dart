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
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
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
  bool clearedApprovedCommands = false;
  AndroidLinuxDistro androidLinuxDistro;

  void clearApprovedCommands() {
    approvedCommands = <String>[];
    clearedApprovedCommands = true;
  }

  List<String> resolveApprovedCommandsForSave(
    List<String> liveApprovedCommands,
  ) => clearedApprovedCommands
      ? const <String>[]
      : List<String>.unmodifiable(liveApprovedCommands);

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
  final ValueNotifier<int> _projectBusyVersion = ValueNotifier<int>(0);
  bool _creatingProject = false;
  final Set<String> _cleaningProjects = <String>{};
  final Set<String> _clearingProjects = <String>{};
  final Set<String> _deletingProjects = <String>{};
  AndroidLinuxStatus? _androidStatus;
  bool _busy = false;
  String? _statusError;
  Timer? _dirDebounceTimer;
  Timer? _androidStatusRetry;
  int _androidStatusGeneration = 0;

  bool get _isAndroidLinuxBusy =>
      _busy ||
      (_androidStatus?.busy ?? false) ||
      widget.controller.isAndroidLinuxBusy(_draft.androidLinuxDistro);

  @override
  void initState() {
    super.initState();
    _coordinator = _createCoordinator();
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
      _coordinator.dispose();
      _coordinator = _createCoordinator();
      _draft.workspaceDirController.addListener(_onWorkspaceDirChanged);
      unawaited(_coordinator.refresh());
      if (_isAndroid) unawaited(_refreshAndroidStatus());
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

  bool _isProjectBusy(String projectName) =>
      _cleaningProjects.contains(projectName) ||
      _clearingProjects.contains(projectName) ||
      _deletingProjects.contains(projectName);

  void _notifyProjectBusyChanged() {
    if (!mounted) return;
    _projectBusyVersion.value++;
  }

  @override
  void dispose() {
    _dirDebounceTimer?.cancel();
    _androidStatusRetry?.cancel();
    _draft.workspaceDirController.removeListener(_onWorkspaceDirChanged);
    _coordinator.dispose();
    _projectBusyVersion.dispose();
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
    if (_creatingProject) return;
    final boundDir = _coordinator.loadedDirectory;
    if (boundDir == null || !_coordinator.canOperateOn(boundDir)) return;
    final l10n = context.l10n;
    final name = await showAppPromptDialog(
      context,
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
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    if (_creatingProject || !_coordinator.canOperateOn(boundDir)) return;
    _creatingProject = true;
    _notifyProjectBusyChanged();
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
    } finally {
      _creatingProject = false;
      _notifyProjectBusyChanged();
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
    if (_isProjectBusy(project.name) ||
        !_coordinator.canOperateOn(boundDirectory)) {
      return;
    }
    final l10n = context.l10n;
    _cleaningProjects.add(project.name);
    _notifyProjectBusyChanged();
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
    } finally {
      _cleaningProjects.remove(project.name);
      _notifyProjectBusyChanged();
    }
  }

  Future<void> _clearProject(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (_isProjectBusy(project.name) ||
        !_coordinator.canOperateOn(boundDirectory)) {
      return;
    }
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.settingsWorkspaceClearConfirmTitle(project.name),
      message: l10n.settingsWorkspaceClearConfirmMessage,
      confirmLabel: l10n.settingsWorkspaceProjectClear,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    if (_isProjectBusy(project.name) ||
        !_coordinator.canOperateOn(boundDirectory)) {
      return;
    }
    _clearingProjects.add(project.name);
    _notifyProjectBusyChanged();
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
    } finally {
      _clearingProjects.remove(project.name);
      _notifyProjectBusyChanged();
    }
  }

  Future<void> _deleteProject(
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) async {
    if (_isProjectBusy(project.name) ||
        !_coordinator.canOperateOn(boundDirectory)) {
      return;
    }
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.settingsWorkspaceDeleteConfirmTitle(project.name),
      message: l10n.settingsWorkspaceDeleteConfirmMessage,
      confirmLabel: l10n.settingsWorkspaceProjectDelete,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    if (_isProjectBusy(project.name) ||
        !_coordinator.canOperateOn(boundDirectory)) {
      return;
    }
    _deletingProjects.add(project.name);
    _notifyProjectBusyChanged();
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
    } finally {
      _deletingProjects.remove(project.name);
      _notifyProjectBusyChanged();
    }
  }

  Future<void> _refreshAndroidStatus() => _loadAndroidStatus(
    widget.controller.getAndroidLinuxStatus,
    refresh: true,
  );

  Future<void> _runSetup() =>
      _loadAndroidStatus(widget.controller.setupAndroidLinuxRootfs);

  Future<void> _runReset() async {
    if (_isAndroidLinuxBusy) return;
    final distro = _draft.androidLinuxDistro;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.settingsWorkspaceResetConfirmTitle,
      message: l10n.settingsWorkspaceResetConfirmMessage,
      confirmLabel: l10n.settingsWorkspaceResetAction,
      isDestructive: true,
    );
    if (confirmed != true || !mounted || distro != _draft.androidLinuxDistro) {
      return;
    }
    await _loadAndroidStatus(widget.controller.resetAndroidLinuxRootfs);
  }

  Future<void> _loadAndroidStatus(
    Future<AndroidLinuxStatus> Function(AndroidLinuxDistro) load, {
    bool refresh = false,
  }) async {
    if (!refresh && _isAndroidLinuxBusy) return;
    final distro = _draft.androidLinuxDistro;
    final generation = ++_androidStatusGeneration;
    _androidStatusRetry?.cancel();
    setState(() {
      if (_androidStatus?.distro != distro) _androidStatus = null;
      _busy = !refresh || widget.controller.isAndroidLinuxBusy(distro);
      _statusError = null;
    });
    try {
      final status = await load(distro);
      if (!mounted ||
          generation != _androidStatusGeneration ||
          distro != _draft.androidLinuxDistro) {
        return;
      }
      setState(() {
        _androidStatus = status;
        _busy = status.busy || widget.controller.isAndroidLinuxBusy(distro);
      });
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceSettingsTab',
        operation: 'loadAndroidStatus',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted ||
          generation != _androidStatusGeneration ||
          distro != _draft.androidLinuxDistro) {
        return;
      }
      setState(() {
        _busy = widget.controller.isAndroidLinuxBusy(distro);
        _statusError = '$error';
      });
    }
    // 重进页面或切回发行版时，操作可能由已销毁的页面发起，只在忙碌期间复查。
    if (_isAndroidLinuxBusy) {
      _androidStatusRetry = Timer(const Duration(seconds: 1), () {
        if (mounted && generation == _androidStatusGeneration) {
          unawaited(_refreshAndroidStatus());
        }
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
      _ when _isAndroidLinuxBusy => l10n.settingsWorkspaceWorking,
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
              ListenableBuilder(
                listenable: Listenable.merge([
                  _coordinator,
                  _projectBusyVersion,
                ]),
                builder: (context, _) {
                  final l10n = context.l10n;
                  return AppSettingGroup(
                    title: l10n.settingsWorkspaceGroupProjects,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppAsyncIconButton(
                          isLoading: _coordinator.isLoading,
                          icon: Icons.refresh_rounded,
                          size: 28,
                          iconSize: 16,
                          tooltip: l10n.settingsWorkspaceRefresh,
                          onPressed: () => unawaited(_coordinator.refresh()),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        AppActionButton(
                          label: l10n.settingsWorkspaceNewProject,
                          icon: Icons.create_new_folder_outlined,
                          variant: AppActionButtonVariant.tonal,
                          isLoading: _creatingProject,
                          onPressed: _coordinator.isSynced && !_creatingProject
                              ? () => unawaited(_createProject())
                              : null,
                        ),
                      ],
                    ),
                    children: [
                      AppSkeletonReveal(
                        isLoaded: !_coordinator.isLoading,
                        skeleton: _buildProjectsSkeleton(),
                        child: _buildProjectsContent(context),
                      ),
                    ],
                  );
                },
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
                          onPressed: () =>
                              mutateDraft(_draft.clearApprovedCommands),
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
                              label: _isAndroidLinuxBusy
                                  ? l10n.settingsWorkspaceWorking
                                  : (status.installed
                                        ? l10n.settingsWorkspaceResetAction
                                        : l10n.settingsWorkspaceInitAction),
                              stableLabels: <String>[
                                l10n.settingsWorkspaceWorking,
                                l10n.settingsWorkspaceResetAction,
                                l10n.settingsWorkspaceInitAction,
                              ],
                              icon: status.installed
                                  ? Icons.restart_alt_rounded
                                  : Icons.download_rounded,
                              variant: status.installed
                                  ? AppActionButtonVariant.outlined
                                  : AppActionButtonVariant.primary,
                              isLoading: _isAndroidLinuxBusy,
                              onPressed: _isAndroidLinuxBusy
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

  Widget _buildProjectsSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            const Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSkeletonBox(width: 140, height: 14),
                      SizedBox(height: AppSpacing.xs),
                      AppSkeletonBox(width: 210, height: 12),
                    ],
                  ),
                ),
                SizedBox(width: AppSpacing.sm),
                AppSkeletonBox(width: 68, height: 26, radius: AppRadius.pill),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            const Row(
              children: [
                AppSkeletonBox(width: 72, height: 26, radius: AppRadius.md),
                SizedBox(width: AppSpacing.xs),
                AppSkeletonBox(width: 84, height: 26, radius: AppRadius.md),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProjectsContent(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    if (_coordinator.hasLoadError) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 16, color: colors.error),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                '${_coordinator.loadError}',
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppActionButton(
              label: l10n.settingsWorkspaceRetry,
              icon: Icons.refresh_rounded,
              onPressed: () => unawaited(_coordinator.refresh()),
            ),
          ],
        ),
      );
    }

    if (_coordinator.isSynced && _coordinator.projects.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Center(
          child: AppEmptyState(
            icon: Icons.folder_open_rounded,
            title: l10n.settingsWorkspaceProjectsEmpty,
          ),
        ),
      );
    }

    if (!_coordinator.isSynced) {
      return const SizedBox.shrink();
    }

    final boundDirectory = _coordinator.loadedDirectory!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final project in _coordinator.projects)
          _buildProjectTile(context, boundDirectory, project),
      ],
    );
  }

  Widget _buildProjectTile(
    BuildContext context,
    String boundDirectory,
    WorkspaceProjectInfo project,
  ) {
    final l10n = context.l10n;
    final isActive = project.name == _draft.activeProject;
    final isCleaning = _cleaningProjects.contains(project.name);
    final isClearing = _clearingProjects.contains(project.name);
    final isDeleting = _deletingProjects.contains(project.name);
    final isBusy = isCleaning || isClearing || isDeleting;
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
      subtitle: project.isIncomplete
          ? '${l10n.settingsWorkspacePartialStats} · $statsSubtitle'
          : statsSubtitle,
      control: isActive
          ? AppBadge(
              label: l10n.settingsWorkspaceProjectActiveBadge,
              variant: AppBadgeVariant.primary,
              shape: AppBadgeShape.pill,
            )
          : AppActionButton(
              label: l10n.settingsWorkspaceProjectSwitch,
              icon: Icons.check_circle_outline_rounded,
              variant: AppActionButtonVariant.primary,
              onPressed: isBusy
                  ? null
                  : () => unawaited(
                      _coordinator.switchDraftActiveProject(
                        boundDirectory,
                        project.name,
                      ),
                    ),
            ),
      bottomChild: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppActionButton(
            label: l10n.settingsWorkspaceProjectBrowse,
            icon: Icons.folder_outlined,
            onPressed: isBusy
                ? null
                : () => unawaited(_browseProject(boundDirectory, project)),
          ),
          if (project.tempBytes > 0 || project.isIncomplete)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectCleanTemp,
              icon: Icons.cleaning_services_outlined,
              isLoading: isCleaning,
              onPressed: isBusy
                  ? null
                  : () => unawaited(_cleanProjectTemp(boundDirectory, project)),
            ),
          if (project.fileCount > 0 || project.isIncomplete)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectClear,
              icon: Icons.delete_sweep_outlined,
              isLoading: isClearing,
              onPressed: isBusy
                  ? null
                  : () => unawaited(_clearProject(boundDirectory, project)),
            ),
          if (_coordinator.projects.length > 1)
            AppActionButton(
              label: l10n.settingsWorkspaceProjectDelete,
              icon: Icons.delete_outline_rounded,
              variant: AppActionButtonVariant.danger,
              isLoading: isDeleting,
              onPressed: isBusy
                  ? null
                  : () => unawaited(_deleteProject(boundDirectory, project)),
            ),
        ],
      ),
    );
  }
}
