import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 编程工作区路径沙箱守卫：
/// - 统一解析默认工作区根目录（`<appSupportDir>/agent_workspace`）
/// - 严格校验所有相对路径，禁止路径穿越（`..`）、越界绝对路径与符号链接逃逸
abstract final class WorkspacePathGuard {
  static const String workspaceDirName = 'agent_workspace';

  /// 获取或创建默认编程工作区根目录（优先复用 Android/桌面应用支持目录）。
  static Future<Directory> resolveDefaultWorkspaceRoot({
    bool createIfMissing = true,
  }) async {
    final baseDir = await getApplicationSupportDirectory();
    final workspace = Directory(p.join(baseDir.path, workspaceDirName));
    if (createIfMissing && !await workspace.exists()) {
      await workspace.create(recursive: true);
    }
    return workspace;
  }

  /// 按用户配置解析有效工作区根目录：
  /// - 桌面端若配置了非空目录，则使用该自定义目录（仅当 [createIfMissing] 为 `true` 时自动创建）；
  /// - 安卓端或留空时回退至应用私有默认目录 `<appSupportDir>/agent_workspace`。
  static Future<String> resolveWorkspaceRoot({
    String configuredDirectory = '',
    bool createIfMissing = true,
  }) async {
    final trimmed = configuredDirectory.trim();
    if (!Platform.isAndroid && trimmed.isNotEmpty) {
      final customDir = Directory(trimmed);
      if (createIfMissing && !await customDir.exists()) {
        await customDir.create(recursive: true);
      }
      return customDir.path;
    }
    final fallback = await resolveDefaultWorkspaceRoot(
      createIfMissing: createIfMissing,
    );
    return fallback.path;
  }

  /// 只读判断两个配置的工作区目录字符串是否指向同一工作区根目录（不会创建目录）。
  static Future<bool> areSameWorkspaceRoot(String a, String b) async {
    if (Platform.isAndroid) return true;
    final trimA = a.trim();
    final trimB = b.trim();
    if (trimA.isEmpty && trimB.isEmpty) return true;
    final resolvedA = await resolveWorkspaceRoot(
      configuredDirectory: trimA,
      createIfMissing: false,
    );
    final resolvedB = await resolveWorkspaceRoot(
      configuredDirectory: trimB,
      createIfMissing: false,
    );
    return p.equals(
      _canonicalOrNormalizedPath(resolvedA),
      _canonicalOrNormalizedPath(resolvedB),
    );
  }

  static String _canonicalOrNormalizedPath(String rawPath) {
    final normalized = p.normalize(p.absolute(rawPath));
    final dir = Directory(normalized);
    if (dir.existsSync()) {
      try {
        return dir.resolveSymbolicLinksSync();
      } on FileSystemException {
        return normalized;
      }
    }
    return normalized;
  }

  /// 将相对路径安全解析为工作区内的绝对路径，越界或符号链接逃逸时抛出 [FormatException]。
  ///
  /// 当 [followLeafSymlink] 为 `false` 时，仍会严格校验所有父级目录段防止符号链接逃逸，
  /// 但对末端路径本身为符号链接（含断裂或指向外部的软链）时不追踪其目标，以便安全执行删除/解链。
  static String resolveContainedPath({
    required String workspaceRoot,
    required String relativePath,
    bool allowRoot = false,
    bool followLeafSymlink = true,
  }) {
    final rootDir = Directory(workspaceRoot);
    if (!rootDir.existsSync()) {
      rootDir.createSync(recursive: true);
    }
    final canonicalRoot = rootDir.resolveSymbolicLinksSync();

    final normalizedInput = relativePath.trim().replaceAll('\\', '/');
    if (normalizedInput.isEmpty ||
        normalizedInput == '.' ||
        normalizedInput == './') {
      if (allowRoot) return canonicalRoot;
      throw const FormatException('路径不能为空，请指定工作区内的相对文件路径。');
    }

    if (p.windows.isAbsolute(relativePath) ||
        p.posix.isAbsolute(normalizedInput) ||
        normalizedInput.startsWith('/')) {
      throw FormatException('禁止访问工作区外绝对路径: $relativePath');
    }

    final segments = normalizedInput
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .toList();
    if (segments.isEmpty) {
      if (allowRoot) return canonicalRoot;
      throw const FormatException('路径不能为空，请指定工作区内的相对文件路径。');
    }
    if (segments.any((s) => s == '..')) {
      throw FormatException('路径包含非法上级目录引用 (..): $relativePath');
    }

    final candidate = p.normalize(p.joinAll([canonicalRoot, ...segments]));
    if (candidate != canonicalRoot && !p.isWithin(canonicalRoot, candidate)) {
      throw FormatException('路径越出工作区边界: $relativePath');
    }

    // 沿已存在的父目录逐级校验真实符号链接目标，防止通过软链逃逸
    var probe = canonicalRoot;
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final isLeaf = i == segments.length - 1;
      probe = p.join(probe, segment);
      final entityType = FileSystemEntity.typeSync(probe, followLinks: false);
      if (entityType == FileSystemEntityType.notFound) {
        break;
      }
      if (isLeaf &&
          !followLeafSymlink &&
          entityType == FileSystemEntityType.link) {
        break;
      }
      final resolved = switch (entityType) {
        FileSystemEntityType.directory => Directory(
          probe,
        ).resolveSymbolicLinksSync(),
        FileSystemEntityType.file => File(probe).resolveSymbolicLinksSync(),
        FileSystemEntityType.link => Link(probe).resolveSymbolicLinksSync(),
        _ => probe,
      };
      if (resolved != canonicalRoot && !p.isWithin(canonicalRoot, resolved)) {
        throw FormatException('检测到符号链接指向工作区外: $relativePath');
      }
    }

    return candidate;
  }

  /// 将工作区内绝对路径转换为 `/` 分隔的相对路径展示串
  static String toRelativeDisplayPath(
    String workspaceRoot,
    String absolutePath,
  ) {
    final canonicalRoot = Directory(workspaceRoot).resolveSymbolicLinksSync();
    final rel = p.relative(absolutePath, from: canonicalRoot);
    return rel == '.' ? '.' : rel.replaceAll('\\', '/');
  }
}
