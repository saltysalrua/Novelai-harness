import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_project_service.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';

typedef PersistedWorkspacePair = ({
  String workspaceDirectory,
  String activeProject,
});

typedef WorkspaceProjectListLoader =
    Future<List<WorkspaceProjectInfo>> Function({
      required String workspaceDirectory,
      required String activeProject,
    });

typedef WorkspaceProjectCreator =
    Future<String> Function({
      required String workspaceDirectory,
      required String name,
    });

typedef WorkspaceProjectDeleter =
    Future<void> Function({
      required String workspaceDirectory,
      required String name,
    });

typedef WorkspaceProjectCleaner =
    Future<WorkspaceCleanupResult> Function({
      required String workspaceDirectory,
      required String name,
    });

typedef WorkspaceActiveProjectPersister =
    Future<bool> Function({
      required String workspaceDirectory,
      required String activeProject,
    });

/// 管理「编程工作区」设置页的项目列表加载、请求代号防乱序、目录绑定操作与草稿/持久化成对同步。
class WorkspaceProjectsCoordinator extends ChangeNotifier {
  WorkspaceProjectsCoordinator({
    required String initialDirectory,
    required String initialDraftActiveProject,
    required this.listProjects,
    required this.createProjectAction,
    required this.deleteProjectAction,
    required this.clearProjectAction,
    required this.cleanProjectTempAction,
    required this.onDraftActiveProjectChanged,
    this.getPersistedWorkspaceConfig,
    this.onPersistActiveProject,
  }) : _currentDirectory = initialDirectory.trim(),
       _draftActiveProject = initialDraftActiveProject;

  factory WorkspaceProjectsCoordinator.fromSettingsController({
    required SettingsController controller,
    required String initialDirectory,
    required String initialDraftActiveProject,
    required void Function(String activeProject) onDraftActiveProjectChanged,
    PersistedWorkspacePair Function()? getPersistedWorkspaceConfig,
    WorkspaceActiveProjectPersister? onPersistActiveProject,
  }) => WorkspaceProjectsCoordinator(
    initialDirectory: initialDirectory,
    initialDraftActiveProject: initialDraftActiveProject,
    listProjects: ({required workspaceDirectory, required activeProject}) =>
        controller.listWorkspaceProjects(
          workspaceDirectory: workspaceDirectory,
          activeProject: activeProject,
          createIfMissing: false,
        ),
    createProjectAction: ({required workspaceDirectory, required name}) =>
        controller.createWorkspaceProject(
          workspaceDirectory: workspaceDirectory,
          name: name,
        ),
    deleteProjectAction: ({required workspaceDirectory, required name}) =>
        controller.deleteWorkspaceProject(
          workspaceDirectory: workspaceDirectory,
          name: name,
        ),
    clearProjectAction: ({required workspaceDirectory, required name}) =>
        controller.clearWorkspaceProject(
          workspaceDirectory: workspaceDirectory,
          name: name,
        ),
    cleanProjectTempAction: ({required workspaceDirectory, required name}) =>
        controller.cleanWorkspaceProjectTemp(
          workspaceDirectory: workspaceDirectory,
          name: name,
        ),
    onDraftActiveProjectChanged: onDraftActiveProjectChanged,
    getPersistedWorkspaceConfig: getPersistedWorkspaceConfig,
    onPersistActiveProject: onPersistActiveProject,
  );

  final WorkspaceProjectListLoader listProjects;
  final WorkspaceProjectCreator createProjectAction;
  final WorkspaceProjectDeleter deleteProjectAction;
  final WorkspaceProjectCleaner clearProjectAction;
  final WorkspaceProjectCleaner cleanProjectTempAction;
  final void Function(String activeProject) onDraftActiveProjectChanged;
  final PersistedWorkspacePair Function()? getPersistedWorkspaceConfig;
  final WorkspaceActiveProjectPersister? onPersistActiveProject;

  String _currentDirectory;
  String _draftActiveProject;
  String? _loadedDirectory;
  List<WorkspaceProjectInfo> _projects = const [];
  bool _isLoading = true;
  Object? _loadError;
  int _requestId = 0;
  bool _disposed = false;

  String get currentDirectory => _currentDirectory;
  String get draftActiveProject => _draftActiveProject;
  String? get loadedDirectory => _loadedDirectory;
  List<WorkspaceProjectInfo> get projects => _projects;
  bool get isLoading => _isLoading;
  Object? get loadError => _loadError;
  bool get hasLoadError => _loadError != null;

  /// 仅当当前列表已完成加载、无错误且确由当前输入目录加载而来时才允许操作行项。
  bool get isSynced =>
      !_disposed &&
      !_isLoading &&
      _loadError == null &&
      _loadedDirectory == _currentDirectory;

  /// 校验指定目录是否仍与已加载且当前选中的工作区目录严格一致。
  bool canOperateOn(String boundDirectory) =>
      isSynced &&
      boundDirectory == _loadedDirectory &&
      boundDirectory == _currentDirectory;

  /// 目录输入变化时立即使旧列表与在途刷新请求失效，避免防抖和加载窗口内继续操作旧工作区。
  bool handleDirectoryChanged(String rawDirectory) {
    final nextDir = rawDirectory.trim();
    if (nextDir == _currentDirectory) return false;
    _currentDirectory = nextDir;
    _requestId++;
    _projects = const [];
    _loadedDirectory = null;
    _loadError = null;
    _isLoading = true;
    _notifySafe();
    return true;
  }

  /// 只读刷新当前目录的项目列表；过期或乱序返回的异步结果将被丢弃，失败时清空旧列表。
  Future<void> refresh() async {
    if (_disposed) return;
    final targetDir = _currentDirectory;
    final targetActive = _draftActiveProject;
    final requestId = ++_requestId;

    _isLoading = true;
    _loadError = null;
    if (_loadedDirectory != targetDir) {
      _projects = const [];
      _loadedDirectory = null;
    }
    _notifySafe();

    try {
      final list = await listProjects(
        workspaceDirectory: targetDir,
        activeProject: targetActive,
      );
      if (_disposed ||
          requestId != _requestId ||
          targetDir != _currentDirectory) {
        return;
      }
      var reconciledList = list;
      final hasDraftActive = list.any((p) => p.name == _draftActiveProject);
      if (!hasDraftActive) {
        final nextActive = list.isNotEmpty
            ? list.first.name
            : WorkspaceProjectService.defaultProjectName;
        if (nextActive != _draftActiveProject) {
          _draftActiveProject = nextActive;
          onDraftActiveProjectChanged(nextActive);
        }
        if (list.isNotEmpty) {
          reconciledList = list
              .map(
                (p) => WorkspaceProjectInfo(
                  name: p.name,
                  path: p.path,
                  fileCount: p.fileCount,
                  totalBytes: p.totalBytes,
                  tempBytes: p.tempBytes,
                  modifiedAt: p.modifiedAt,
                  isActive: p.name == _draftActiveProject,
                  isIncomplete: p.isIncomplete,
                ),
              )
              .toList(growable: false);
        }
      }
      _projects = List<WorkspaceProjectInfo>.unmodifiable(reconciledList);
      _loadedDirectory = targetDir;
      _isLoading = false;
      _loadError = null;
      _notifySafe();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceProjectsCoordinator',
        operation: 'refresh',
        error: error,
        stackTrace: stackTrace,
      );
      if (_disposed || requestId != _requestId) return;
      _projects = const [];
      _loadedDirectory = null;
      _isLoading = false;
      _loadError = error;
      _notifySafe();
    }
  }

  /// 在已同步目录内切换草稿激活项目（不立即持久化，由保存设置统一提交）。
  Future<bool> switchDraftActiveProject(
    String boundDirectory,
    String projectName,
  ) async {
    if (!canOperateOn(boundDirectory)) return false;
    _draftActiveProject = projectName;
    onDraftActiveProjectChanged(projectName);
    await refresh();
    return true;
  }

  /// 在当前已同步目录中显式创建项目；仅当该目录与已保存工作区目录一致时才同步持久化激活项目。
  Future<bool> createProject(String rawName) async {
    final targetDir = _currentDirectory;
    if (!canOperateOn(targetDir)) return false;
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) return false;

    await createProjectAction(workspaceDirectory: targetDir, name: trimmed);
    if (_disposed || targetDir != _currentDirectory) return false;

    _draftActiveProject = trimmed;
    onDraftActiveProjectChanged(trimmed);

    final persisted = getPersistedWorkspaceConfig?.call();
    if (persisted != null &&
        await WorkspacePathGuard.areSameWorkspaceRoot(
          targetDir,
          persisted.workspaceDirectory,
        )) {
      if (!_disposed && targetDir == _currentDirectory) {
        await onPersistActiveProject?.call(
          workspaceDirectory: targetDir,
          activeProject: trimmed,
        );
      }
    }

    if (!_disposed && targetDir == _currentDirectory) {
      await refresh();
    }
    return true;
  }

  /// 清理绑定目录中指定项目的临时垃圾。
  Future<WorkspaceCleanupResult?> cleanProjectTemp(
    String boundDirectory,
    String projectName,
  ) async {
    if (!canOperateOn(boundDirectory)) return null;
    final result = await cleanProjectTempAction(
      workspaceDirectory: boundDirectory,
      name: projectName,
    );
    if (!_disposed &&
        result.removedCount > 0 &&
        boundDirectory == _currentDirectory) {
      await refresh();
    }
    return result;
  }

  /// 清空绑定目录中指定项目的全部内容。
  Future<WorkspaceCleanupResult?> clearProject(
    String boundDirectory,
    String projectName,
  ) async {
    if (!canOperateOn(boundDirectory)) return null;
    final result = await clearProjectAction(
      workspaceDirectory: boundDirectory,
      name: projectName,
    );
    if (!_disposed && boundDirectory == _currentDirectory) {
      await refresh();
    }
    return result;
  }

  /// 删除绑定目录中指定项目，并分别维护草稿激活项目与已保存 `(directory, activeProject)` 组合：
  /// - 若删除的是草稿激活项目，则回退草稿激活项目；
  /// - 若删除的正是已保存工作区目录下的已保存激活项目（即使草稿已先切到其它项目），
  ///   立即持久化回退项目名，防止取消设置后复活已删除项目；
  /// - 若操作的是草稿目录（不同于已保存目录），绝不改写已保存配置。
  Future<bool> deleteProject(String boundDirectory, String projectName) async {
    if (!canOperateOn(boundDirectory)) return false;
    final remaining = _projects
        .where((p) => p.name != projectName)
        .toList(growable: false);
    final nextActive = remaining.isNotEmpty
        ? remaining.first.name
        : WorkspaceProjectService.defaultProjectName;

    await deleteProjectAction(
      workspaceDirectory: boundDirectory,
      name: projectName,
    );
    if (_disposed) return false;

    if (boundDirectory == _currentDirectory &&
        projectName == _draftActiveProject) {
      _draftActiveProject = nextActive;
      onDraftActiveProjectChanged(nextActive);
    }

    final persisted = getPersistedWorkspaceConfig?.call();
    if (persisted != null) {
      final persistedActive = WorkspaceProjectService.normalizeProjectName(
        persisted.activeProject,
      );
      if (projectName == persistedActive &&
          await WorkspacePathGuard.areSameWorkspaceRoot(
            boundDirectory,
            persisted.workspaceDirectory,
          )) {
        await onPersistActiveProject?.call(
          workspaceDirectory: boundDirectory,
          activeProject: nextActive,
        );
      }
    }

    if (!_disposed && boundDirectory == _currentDirectory) {
      await refresh();
    }
    return true;
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _requestId++;
    super.dispose();
  }
}
