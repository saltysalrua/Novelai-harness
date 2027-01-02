import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/workspace_models.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:path/path.dart' as p;

/// 编程工作区多项目隔离、空间统计、临时垃圾清理与目录浏览服务。
///
/// 布局约定：`<workspaceRoot>/<projectName>/`
/// - 每个项目相互隔离，Agent 工具与安卓 PRoot 容器 `/workspace` 仅挂载当前激活项目目录；
/// - 临时中间产物按约定放在 `tmp/` 与常见缓存目录，可一键精准清理而不影响代码与 `output/` 成品。
class WorkspaceProjectService {
  const WorkspaceProjectService();

  static const WorkspaceProjectService instance = WorkspaceProjectService();

  static const String defaultProjectName = 'default';
  static const int defaultMaxStatScanEntries = 10000;

  static final RegExp _invalidProjectChars = RegExp(
    r'[<>:"/\\|?*\x00-\x1f\x7f]',
  );
  static final RegExp _windowsReservedDevice = RegExp(
    r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)',
    caseSensitive: false,
  );

  static const Set<String> tempDirectoryNames = {
    'tmp',
    'temp',
    '__pycache__',
    '.cache',
    '.pytest_cache',
    '.mypy_cache',
    '.ruff_cache',
  };

  /// 受保护的版本控制与依赖根目录（清理临时文件与统计 tempBytes 时跳过，避免误删依赖包内的 tmp/temp/.cache）
  static const Set<String> protectedSkipDirectoryNames = {
    '.git',
    '.hg',
    '.svn',
    'node_modules',
    '.venv',
    'venv',
    '.dart_tool',
    'vendor',
    'pods',
    '.gradle',
  };

  static bool _isProtectedSkipDirName(String name) =>
      protectedSkipDirectoryNames.contains(name.toLowerCase());

  static const Set<String> tempFileNames = {'.ds_store', 'thumbs.db'};

  static const List<String> tempFileExtensions = ['.tmp', '.pyc', '.pyo'];

  /// 校验项目名称是否合法（防路径穿越、隐藏目录、非法字符与 Windows 保留设备名）
  static bool isValidProjectName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 48 ||
        trimmed.startsWith('.') ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.endsWith('.') ||
        trimmed.endsWith(' ')) {
      return false;
    }
    if (_invalidProjectChars.hasMatch(trimmed)) return false;
    if (_windowsReservedDevice.hasMatch(trimmed)) return false;
    return true;
  }

  /// 规范化项目名，不合法时安全回退至 `default`
  static String normalizeProjectName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return isValidProjectName(trimmed) ? trimmed : defaultProjectName;
  }

  /// 解析并确保当前激活项目根目录存在（桌面端支持自定义工作区根，安卓端使用应用私有目录）
  Future<String> resolveActiveProjectRoot({
    required String workspaceDirectory,
    required String activeProject,
  }) async {
    final baseRoot = await WorkspacePathGuard.resolveWorkspaceRoot(
      configuredDirectory: workspaceDirectory,
    );
    final safeProject = normalizeProjectName(activeProject);
    final projectPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: baseRoot,
      relativePath: safeProject,
    );
    final dir = Directory(projectPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// 列出工作区根目录下全部项目及各自的文件数、总体积、临时垃圾体积与修改时间。
  ///
  /// 默认只读预览（[createIfMissing] 为 `false`），不会在磁盘创建不存在的工作区根目录或项目目录；
  /// 仅当显式传入 `createIfMissing: true` 时才自动创建根目录与当前激活项目目录。
  Future<List<WorkspaceProjectInfo>> listProjects({
    required String workspaceDirectory,
    required String activeProject,
    bool createIfMissing = false,
    int maxScanEntries = defaultMaxStatScanEntries,
  }) async {
    final baseRoot = await WorkspacePathGuard.resolveWorkspaceRoot(
      configuredDirectory: workspaceDirectory,
      createIfMissing: createIfMissing,
    );
    final safeActive = normalizeProjectName(activeProject);
    if (createIfMissing) {
      await resolveActiveProjectRoot(
        workspaceDirectory: workspaceDirectory,
        activeProject: safeActive,
      );
    }

    final entityType = await FileSystemEntity.type(baseRoot, followLinks: true);
    if (entityType == FileSystemEntityType.notFound) {
      return const [];
    }
    if (entityType != FileSystemEntityType.directory) {
      throw FileSystemException('工作区路径不是有效目录', baseRoot);
    }

    final baseDir = Directory(baseRoot);
    final candidates = <({String name, String path})>[];
    await for (final entity in baseDir.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.') || !isValidProjectName(name)) continue;
      candidates.add((name: name, path: entity.path));
    }
    if (candidates.isEmpty) return const [];

    final cap = maxScanEntries < 1 ? 1 : maxScanEntries;
    final scanResult = await Isolate.run(
      () => _scanProjectsInIsolate(
        candidates: candidates,
        activeProject: safeActive,
        maxEntriesPerProject: cap,
      ),
    );
    for (final warning in scanResult.errors) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceProjectService',
        operation: 'scanDirectoryStats',
        error: warning,
      );
    }
    return scanResult.projects;
  }

  /// 创建新项目目录（若已存在则直接返回路径）
  Future<String> createProject({
    required String workspaceDirectory,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (!isValidProjectName(trimmed)) {
      throw FormatException('项目名称不合法: $name');
    }
    final baseRoot = await WorkspacePathGuard.resolveWorkspaceRoot(
      configuredDirectory: workspaceDirectory,
    );
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: baseRoot,
      relativePath: trimmed,
    );
    final dir = Directory(targetPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// 删除整个项目目录
  Future<void> deleteProject({
    required String workspaceDirectory,
    required String name,
  }) async {
    final targetPath = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: name,
    );
    if (targetPath == null) return;
    final dir = Directory(targetPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<String?> _resolveExistingProjectRoot({
    required String workspaceDirectory,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (!isValidProjectName(trimmed)) {
      throw FormatException('项目名称不合法: $name');
    }
    final baseRoot = await WorkspacePathGuard.resolveWorkspaceRoot(
      configuredDirectory: workspaceDirectory,
      createIfMissing: false,
    );
    if (!await Directory(baseRoot).exists()) {
      return null;
    }
    return WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: baseRoot,
      relativePath: trimmed,
    );
  }

  /// 清空指定项目内全部文件与子目录（保留项目根目录本身）
  Future<WorkspaceCleanupResult> clearProjectContents({
    required String workspaceDirectory,
    required String name,
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: name,
    );
    if (projectRoot == null) {
      return const WorkspaceCleanupResult(removedCount: 0, freedBytes: 0);
    }
    final dir = Directory(projectRoot);
    if (!await dir.exists()) {
      return const WorkspaceCleanupResult(removedCount: 0, freedBytes: 0);
    }
    final outcome = await Isolate.run(
      () => _clearProjectContentsInIsolate(projectRoot),
    );
    for (final warning in outcome.errors) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceProjectService',
        operation: 'clearProjectContents',
        error: warning,
      );
    }
    return outcome.result;
  }

  /// 精准清理项目内的临时文件与缓存目录（`tmp/`、`temp/`、`__pycache__/`、`.cache/`、`*.tmp`/`*.pyc` 等），
  /// 不触碰用户代码、`output/` 成品目录以及受保护的依赖/版本控制目录。
  Future<WorkspaceCleanupResult> cleanTempJunk({
    required String workspaceDirectory,
    required String name,
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: name,
    );
    if (projectRoot == null) {
      return const WorkspaceCleanupResult(removedCount: 0, freedBytes: 0);
    }
    final dir = Directory(projectRoot);
    if (!await dir.exists()) {
      return const WorkspaceCleanupResult(removedCount: 0, freedBytes: 0);
    }
    final outcome = await Isolate.run(
      () => _cleanTempJunkInIsolate(projectRoot),
    );
    for (final warning in outcome.errors) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceProjectService',
        operation: 'cleanTempJunk',
        error: warning,
      );
    }
    return outcome.result;
  }

  /// 检查指定项目内的相对子目录是否存在
  Future<bool> projectDirExists({
    required String workspaceDirectory,
    required String projectName,
    String relativeDir = '.',
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: projectName,
    );
    if (projectRoot == null || !await Directory(projectRoot).exists()) {
      return false;
    }
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: projectRoot,
      relativePath: relativeDir,
      allowRoot: true,
    );
    return Directory(targetPath).exists();
  }

  /// 列出指定项目内某层目录的子项（文件夹排前，同类按大小降序再按名称排序）
  Future<List<WorkspaceEntryInfo>> listProjectEntries({
    required String workspaceDirectory,
    required String projectName,
    String relativeDir = '.',
    int maxScanEntries = defaultMaxStatScanEntries,
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: projectName,
    );
    if (projectRoot == null || !await Directory(projectRoot).exists()) {
      return const [];
    }
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: projectRoot,
      relativePath: relativeDir,
      allowRoot: true,
    );
    final dir = Directory(targetPath);
    if (!await dir.exists()) return const [];

    final cap = maxScanEntries < 1 ? 1 : maxScanEntries;
    return Isolate.run(
      () => _listProjectEntriesInIsolate(
        projectRoot: projectRoot,
        targetPath: targetPath,
        maxEntriesPerDir: cap,
      ),
    );
  }

  /// 安全解析项目内某个已存在普通文件的绝对路径（越界或不存在返回 null）
  Future<String?> resolveProjectFilePath({
    required String workspaceDirectory,
    required String projectName,
    required String relativePath,
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: projectName,
    );
    if (projectRoot == null || !await Directory(projectRoot).exists()) {
      return null;
    }
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: projectRoot,
      relativePath: relativePath,
    );
    final file = File(targetPath);
    if (!await file.exists()) return null;
    return file.path;
  }

  /// 删除项目内的单个文件或子目录
  Future<void> deleteProjectEntry({
    required String workspaceDirectory,
    required String projectName,
    required String relativePath,
  }) async {
    final projectRoot = await _resolveExistingProjectRoot(
      workspaceDirectory: workspaceDirectory,
      name: projectName,
    );
    if (projectRoot == null || !await Directory(projectRoot).exists()) return;
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: projectRoot,
      relativePath: relativePath,
      followLeafSymlink: false,
    );
    final type = FileSystemEntity.typeSync(targetPath, followLinks: false);
    if (type == FileSystemEntityType.notFound) return;
    if (type == FileSystemEntityType.directory) {
      await Directory(targetPath).delete(recursive: true);
    } else if (type == FileSystemEntityType.link) {
      await Link(targetPath).delete();
    } else {
      await File(targetPath).delete();
    }
  }

  /// 在桌面系统文件管理器中打开指定目录（移动端直接返回 false）
  Future<bool> openDirectoryInSystemExplorer(String directoryPath) async {
    if (Platform.isAndroid || Platform.isIOS) return false;
    try {
      final dir = Directory(directoryPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir.path], runInShell: false);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [dir.path], runInShell: false);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [dir.path], runInShell: false);
        return true;
      }
      return false;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'WorkspaceProjectService',
        operation: 'openDirectoryInSystemExplorer',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  static bool _isTempDirName(String name) =>
      tempDirectoryNames.contains(name.toLowerCase());

  static bool _isTempFileName(String name) {
    final lower = name.toLowerCase();
    if (tempFileNames.contains(lower)) return true;
    for (final ext in tempFileExtensions) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  static Future<({List<WorkspaceProjectInfo> projects, List<String> errors})>
  _scanProjectsInIsolate({
    required List<({String name, String path})> candidates,
    required String activeProject,
    required int maxEntriesPerProject,
  }) async {
    final projects = <WorkspaceProjectInfo>[];
    final errors = <String>[];
    for (final candidate in candidates) {
      final stats = await _scanDirectoryStats(
        Directory(candidate.path),
        maxEntries: maxEntriesPerProject,
        errors: errors,
      );
      projects.add(
        WorkspaceProjectInfo(
          name: candidate.name,
          path: candidate.path,
          isActive: candidate.name == activeProject,
          fileCount: stats.fileCount,
          totalBytes: stats.totalBytes,
          tempBytes: stats.tempBytes,
          modifiedAt: stats.latestModified,
          isIncomplete: stats.isIncomplete,
        ),
      );
    }
    projects.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return b.modifiedAt.compareTo(a.modifiedAt);
    });
    return (projects: projects, errors: errors);
  }

  static Future<
    ({
      int fileCount,
      int totalBytes,
      int tempBytes,
      DateTime latestModified,
      bool isIncomplete,
    })
  >
  _scanDirectoryStats(
    Directory root, {
    required int maxEntries,
    required List<String> errors,
  }) async {
    var fileCount = 0;
    var totalBytes = 0;
    var tempBytes = 0;
    var visited = 0;
    var isIncomplete = false;
    var latestModified = (await root.stat()).modified;

    final queue =
        Queue<({Directory dir, bool insideTemp, bool insideProtected})>()
          ..add((dir: root, insideTemp: false, insideProtected: false));

    try {
      while (queue.isNotEmpty) {
        if (visited >= maxEntries) {
          isIncomplete = true;
          break;
        }
        final frame = queue.removeFirst();
        await for (final entity in frame.dir.list(
          recursive: false,
          followLinks: false,
        )) {
          if (visited >= maxEntries) {
            isIncomplete = true;
            break;
          }
          visited++;
          final name = p.basename(entity.path);
          if (entity is Directory) {
            final nextProtected =
                frame.insideProtected || _isProtectedSkipDirName(name);
            final nextTemp =
                !nextProtected && (frame.insideTemp || _isTempDirName(name));
            queue.add((
              dir: entity,
              insideTemp: nextTemp,
              insideProtected: nextProtected,
            ));
          } else if (entity is File) {
            final stat = await entity.stat();
            fileCount++;
            totalBytes += stat.size;
            if (!frame.insideProtected &&
                (frame.insideTemp || _isTempFileName(name))) {
              tempBytes += stat.size;
            }
            if (stat.modified.isAfter(latestModified)) {
              latestModified = stat.modified;
            }
          }
        }
        if (isIncomplete) break;
      }
    } catch (error) {
      errors.add('${root.path}: $error');
      isIncomplete = true;
    }

    return (
      fileCount: fileCount,
      totalBytes: totalBytes,
      tempBytes: tempBytes,
      latestModified: latestModified,
      isIncomplete: isIncomplete,
    );
  }

  static Future<List<WorkspaceEntryInfo>> _listProjectEntriesInIsolate({
    required String projectRoot,
    required String targetPath,
    required int maxEntriesPerDir,
  }) async {
    final dir = Directory(targetPath);
    if (!await dir.exists()) return const [];
    final result = <WorkspaceEntryInfo>[];
    var topLevelTruncated = false;
    // 列表与子目录统计各有一个上限。所有子目录共用统计预算，避免按目录数倍增。
    var remainingStats = maxEntriesPerDir;

    await for (final entity in dir.list(recursive: false, followLinks: false)) {
      if (result.length >= maxEntriesPerDir) {
        topLevelTruncated = true;
        break;
      }
      final isDir = entity is Directory;
      final stat = await entity.stat();
      final sizeInfo = entity is Directory
          ? await _measureDirectory(entity, maxEntries: remainingStats)
          : (
              bytes: entity is File ? stat.size : 0,
              visited: 0,
              isIncomplete: false,
            );
      remainingStats -= sizeInfo.visited;
      final rel = WorkspacePathGuard.toRelativeDisplayPath(
        projectRoot,
        entity.path,
      );
      result.add(
        WorkspaceEntryInfo(
          relativePath: rel,
          name: p.basename(entity.path),
          isDirectory: isDir,
          sizeBytes: sizeInfo.bytes,
          modifiedAt: stat.modified,
          isIncomplete: sizeInfo.isIncomplete,
        ),
      );
    }

    result.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      final sizeCmp = b.sizeBytes.compareTo(a.sizeBytes);
      if (sizeCmp != 0) return sizeCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    if (topLevelTruncated && result.isNotEmpty) {
      return result
          .map(
            (e) => WorkspaceEntryInfo(
              relativePath: e.relativePath,
              name: e.name,
              isDirectory: e.isDirectory,
              sizeBytes: e.sizeBytes,
              modifiedAt: e.modifiedAt,
              isIncomplete: true,
            ),
          )
          .toList(growable: false);
    }
    return result;
  }

  static Future<({int bytes, int visited, bool isIncomplete})>
  _measureDirectory(Directory entity, {required int maxEntries}) async {
    var total = 0;
    var visited = 0;
    var isIncomplete = false;
    final queue = Queue<Directory>()..add(entity);
    while (queue.isNotEmpty) {
      if (visited >= maxEntries) {
        isIncomplete = true;
        break;
      }
      final current = queue.removeFirst();
      await for (final child in current.list(
        recursive: false,
        followLinks: false,
      )) {
        if (visited >= maxEntries) {
          isIncomplete = true;
          break;
        }
        visited++;
        if (child is Directory) {
          queue.add(child);
        } else if (child is File) {
          total += (await child.stat()).size;
        }
      }
      if (isIncomplete) break;
    }
    return (bytes: total, visited: visited, isIncomplete: isIncomplete);
  }

  static Future<({WorkspaceCleanupResult result, List<String> errors})>
  _clearProjectContentsInIsolate(String projectRoot) async {
    final dir = Directory(projectRoot);
    final errors = <String>[];
    if (!await dir.exists()) {
      return (
        result: const WorkspaceCleanupResult(removedCount: 0, freedBytes: 0),
        errors: errors,
      );
    }
    var removedCount = 0;
    var freedBytes = 0;
    final children = <FileSystemEntity>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        children.add(entity);
      }
    } on FileSystemException catch (error) {
      errors.add('${dir.path}: $error');
    }

    for (final entity in children) {
      final size = await _computeEntityBytes(entity, errors);
      final deleted = await _deleteEntitySafe(entity, errors);
      if (deleted) {
        removedCount++;
        freedBytes += size;
      }
    }
    return (
      result: WorkspaceCleanupResult(
        removedCount: removedCount,
        freedBytes: freedBytes,
      ),
      errors: errors,
    );
  }

  static Future<({WorkspaceCleanupResult result, List<String> errors})>
  _cleanTempJunkInIsolate(String projectRoot) async {
    final root = Directory(projectRoot);
    final errors = <String>[];
    var removedCount = 0;
    var freedBytes = 0;

    Future<void> walk(Directory current) async {
      final children = <FileSystemEntity>[];
      try {
        await for (final entity in current.list(followLinks: false)) {
          children.add(entity);
        }
      } on FileSystemException catch (error) {
        errors.add('${current.path}: $error');
        return;
      }
      for (final entity in children) {
        final name = p.basename(entity.path);
        if (entity is Directory) {
          if (_isProtectedSkipDirName(name)) {
            continue;
          }
          if (_isTempDirName(name)) {
            final size = await _computeEntityBytes(entity, errors);
            final deleted = await _deleteEntitySafe(entity, errors);
            if (deleted) {
              removedCount++;
              freedBytes += size;
            }
          } else {
            await walk(entity);
          }
        } else if (entity is File && _isTempFileName(name)) {
          final size = await _computeEntityBytes(entity, errors);
          final deleted = await _deleteEntitySafe(entity, errors);
          if (deleted) {
            removedCount++;
            freedBytes += size;
          }
        }
      }
    }

    await walk(root);
    return (
      result: WorkspaceCleanupResult(
        removedCount: removedCount,
        freedBytes: freedBytes,
      ),
      errors: errors,
    );
  }

  // 清理结果报告实际删除量，不能把预览的扫描上限用于结算。
  static Future<int> _computeEntityBytes(
    FileSystemEntity entity,
    List<String> errors,
  ) async {
    if (entity is File) {
      try {
        return (await entity.stat()).size;
      } on FileSystemException catch (error) {
        errors.add('${entity.path}: $error');
        return 0;
      }
    }
    if (entity is Directory) {
      var total = 0;
      final queue = Queue<Directory>()..add(entity);
      while (queue.isNotEmpty) {
        final current = queue.removeFirst();
        try {
          await for (final child in current.list(
            recursive: false,
            followLinks: false,
          )) {
            if (child is Directory) {
              queue.add(child);
            } else if (child is File) {
              try {
                total += (await child.stat()).size;
              } on FileSystemException catch (error) {
                errors.add('${child.path}: $error');
              }
            }
          }
        } on FileSystemException catch (error) {
          errors.add('${current.path}: $error');
        }
      }
      return total;
    }
    return 0;
  }

  static Future<bool> _deleteEntitySafe(
    FileSystemEntity entity,
    List<String> errors,
  ) async {
    try {
      if (entity is Directory) {
        await entity.delete(recursive: true);
      } else if (entity is Link) {
        await entity.delete();
      } else if (entity is File) {
        await entity.delete();
      }
      return true;
    } on FileSystemException catch (error) {
      errors.add('${entity.path}: $error');
      return false;
    }
  }
}
