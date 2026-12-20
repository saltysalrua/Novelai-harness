import 'dart:io';

import 'package:path/path.dart' as p;

/// 规范路径边界约束工具：解析符号链接并校验常规文件严格位于允许根目录内。
class PathConfinement {
  const PathConfinement._();

  /// 将存在的目录解析为规范绝对路径（展开所有符号链接）；目录为空或不存在时返回 null。
  static String? canonicalizeExistingDir(String? rawDir) {
    final trimmed = rawDir?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    try {
      final dir = Directory(trimmed);
      if (!dir.existsSync()) return null;
      return p.canonicalize(dir.resolveSymbolicLinksSync());
    } catch (_) {
      return null;
    }
  }

  /// 批量解析允许的根目录集合，过滤空路径与不存在目录。
  static List<String> canonicalizeExistingDirs(Iterable<String> rawDirs) {
    final seen = <String>{};
    final roots = <String>[];
    for (final raw in rawDirs) {
      final canonical = canonicalizeExistingDir(raw);
      if (canonical != null && seen.add(canonical)) {
        roots.add(canonical);
      }
    }
    return roots;
  }

  /// 校验 [rawPath] 是否为位于 [canonicalRoots] 内的常规文件（展开符号链接后判定）。
  ///
  /// 拒绝目录、FIFO、设备节点、指向允许目录外的符号链接以及不存在路径。
  static File? resolveConfinedFile(
    String? rawPath,
    Iterable<String> canonicalRoots,
  ) {
    final trimmed = rawPath?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final roots = canonicalRoots.where((r) => r.isNotEmpty).toList();
    if (roots.isEmpty) return null;

    try {
      final entityType = FileSystemEntity.typeSync(trimmed, followLinks: true);
      if (entityType != FileSystemEntityType.file) return null;

      final resolvedPath = p.canonicalize(
        File(trimmed).resolveSymbolicLinksSync(),
      );
      if (!roots.any((root) => p.isWithin(root, resolvedPath))) {
        return null;
      }
      return File(resolvedPath);
    } catch (_) {
      return null;
    }
  }

  /// 判断 [rawPath] 是否为位于 [dirPath] 内的常规文件（展开符号链接后判定）。
  static bool isFileConfinedToDir(String? rawPath, String? dirPath) {
    final canonicalDir = canonicalizeExistingDir(dirPath);
    if (canonicalDir == null) return false;
    return resolveConfinedFile(rawPath, [canonicalDir]) != null;
  }
}
