import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:path/path.dart' as p;

/// 工作区通用文件操作服务（纯读写改查搜，全部路径经 [WorkspacePathGuard] 锁死在工作区内）
class WorkspaceFileService {
  const WorkspaceFileService();

  static const int maxReadBytes = 256 * 1024;
  static const int maxWriteBytes = 4 * 1024 * 1024;
  static const int defaultMaxListEntries = 200;
  static const int defaultMaxSearchMatches = 100;

  Future<String> listEntries({
    required String workspaceRoot,
    String relativePath = '.',
    bool recursive = false,
    int maxEntries = defaultMaxListEntries,
  }) async {
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
      allowRoot: true,
    );
    final dir = Directory(targetPath);
    if (!await dir.exists()) {
      throw FileSystemException('目录不存在', relativePath);
    }

    final limit = maxEntries.clamp(1, 500);
    final entries = <String>[];
    var truncated = false;

    final stream = dir.list(recursive: recursive, followLinks: false);
    final items = <FileSystemEntity>[];
    await for (final entity in stream) {
      items.add(entity);
    }
    items.sort((a, b) => a.path.compareTo(b.path));

    for (final entity in items) {
      if (entries.length >= limit) {
        truncated = true;
        break;
      }
      final rel = WorkspacePathGuard.toRelativeDisplayPath(
        workspaceRoot,
        entity.path,
      );
      if (entity is Directory) {
        entries.add('$rel/');
      } else if (entity is File) {
        final stat = await entity.stat();
        entries.add('$rel (${_formatSize(stat.size)})');
      } else if (entity is Link) {
        entries.add('$rel -> [symlink]');
      }
    }

    if (entries.isEmpty) {
      return '目录为空: ${relativePath.isEmpty ? '.' : relativePath}';
    }
    final buffer = StringBuffer()
      ..writeln(
        '工作区目录 (${relativePath.isEmpty ? '.' : relativePath})，共 ${entries.length} 项${truncated ? '（已达上限截断）' : ''}:',
      );
    for (final entry in entries) {
      buffer.writeln('- $entry');
    }
    return buffer.toString().trimRight();
  }

  Future<String> readTextFile({
    required String workspaceRoot,
    required String relativePath,
    int? startLine,
    int? endLine,
  }) async {
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
    );
    final file = File(targetPath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', relativePath);
    }
    final stat = await file.stat();
    if (stat.size > maxReadBytes) {
      throw FileSystemException(
        '文件过大 (${_formatSize(stat.size)})，超过文本读取上限 ${_formatSize(maxReadBytes)}；如需查看请使用终端命令分片读取',
        relativePath,
      );
    }
    final bytes = await file.readAsBytes();
    if (_looksBinary(bytes)) {
      final lower = relativePath.toLowerCase();
      final isMedia = [
        '.png',
        '.jpg',
        '.jpeg',
        '.webp',
        '.bmp',
        '.gif',
        '.mp4',
        '.mov',
        '.webm',
        '.mkv',
        '.avi',
        '.m4v',
      ].any(lower.endsWith);
      if (isMedia) {
        return '媒体文件: $relativePath (${_formatSize(bytes.lengthInBytes)})。'
            '请调用 workspace_media_bridge(action: "inspect_workspace", path: "$relativePath") 查看图像/动图/视频分帧，'
            '或调用 send_chat_image(path: "$relativePath") 直接发送到聊天区给用户。';
      }
      return '二进制文件: $relativePath (${_formatSize(bytes.lengthInBytes)})，请使用脚本或终端工具处理。';
    }
    final content = utf8.decode(bytes, allowMalformed: true);
    final lines = const LineSplitter().convert(content);
    if (lines.isEmpty) {
      return '文件为空: $relativePath';
    }
    final from = (startLine ?? 1).clamp(1, lines.length);
    final to = (endLine ?? math.min(lines.length, from + 399)).clamp(
      from,
      lines.length,
    );

    final buffer = StringBuffer()
      ..writeln('$relativePath (第 $from-$to 行 / 共 ${lines.length} 行):');
    for (var i = from; i <= to; i++) {
      buffer.writeln('$i: ${lines[i - 1]}');
    }
    return buffer.toString().trimRight();
  }

  Future<String> writeTextFile({
    required String workspaceRoot,
    required String relativePath,
    required String content,
    bool append = false,
  }) async {
    final encoded = utf8.encode(content);
    if (encoded.length > maxWriteBytes) {
      throw FormatException('写入内容超过单次上限 (${_formatSize(maxWriteBytes)})');
    }
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
    );
    final file = File(targetPath);
    await file.parent.create(recursive: true);
    if (append) {
      await file.writeAsBytes(encoded, mode: FileMode.append, flush: true);
    } else {
      await file.writeAsBytes(encoded, flush: true);
    }
    final rel = WorkspacePathGuard.toRelativeDisplayPath(
      workspaceRoot,
      targetPath,
    );
    return '${append ? '已追加' : '已写入'}: $rel (${_formatSize(encoded.length)})';
  }

  Future<String> editTextFile({
    required String workspaceRoot,
    required String relativePath,
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    if (oldText.isEmpty) {
      throw const FormatException('old_text 不能为空');
    }
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
    );
    final file = File(targetPath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', relativePath);
    }
    final raw = await file.readAsString();
    final occurrences = _countOccurrences(raw, oldText);
    if (occurrences == 0) {
      throw FormatException('在 $relativePath 中未找到匹配的 old_text，请先读取文件确认精确文本。');
    }
    if (!replaceAll && occurrences > 1) {
      throw FormatException(
        '在 $relativePath 中匹配到 $occurrences 处 old_text；请提供更长的上下文使匹配唯一，或设 replace_all=true。',
      );
    }
    final updated = replaceAll
        ? raw.replaceAll(oldText, newText)
        : raw.replaceFirst(oldText, newText);
    await file.writeAsString(updated, flush: true);
    final rel = WorkspacePathGuard.toRelativeDisplayPath(
      workspaceRoot,
      targetPath,
    );
    return '已更新 $rel（替换 ${replaceAll ? occurrences : 1} 处）';
  }

  Future<String> deleteEntry({
    required String workspaceRoot,
    required String relativePath,
    bool recursive = false,
  }) async {
    final targetPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
      followLeafSymlink: false,
    );
    final entityType = FileSystemEntity.typeSync(
      targetPath,
      followLinks: false,
    );
    if (entityType == FileSystemEntityType.notFound) {
      throw FileSystemException('路径不存在', relativePath);
    }
    if (entityType == FileSystemEntityType.directory) {
      await Directory(targetPath).delete(recursive: recursive);
    } else if (entityType == FileSystemEntityType.link) {
      await Link(targetPath).delete();
    } else {
      await File(targetPath).delete();
    }
    return '已删除: $relativePath';
  }

  Future<String> searchText({
    required String workspaceRoot,
    required String query,
    String relativePath = '.',
    bool isRegex = false,
    int maxMatches = defaultMaxSearchMatches,
  }) async {
    if (query.isEmpty) {
      throw const FormatException('query 不能为空');
    }
    final rootPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relativePath,
      allowRoot: true,
    );
    final matcher = isRegex ? RegExp(query) : null;
    final limit = maxMatches.clamp(1, 200);
    final hits = <String>[];

    final files = <File>[];
    if (FileSystemEntity.isFileSync(rootPath)) {
      files.add(File(rootPath));
    } else if (FileSystemEntity.isDirectorySync(rootPath)) {
      await for (final entity in Directory(
        rootPath,
      ).list(recursive: true, followLinks: false)) {
        if (entity is File) files.add(entity);
      }
      files.sort((a, b) => a.path.compareTo(b.path));
    } else {
      throw FileSystemException('搜索路径不存在', relativePath);
    }

    for (final file in files) {
      if (hits.length >= limit) break;
      final stat = await file.stat();
      if (stat.size > maxReadBytes) continue;
      final bytes = await file.readAsBytes();
      if (_looksBinary(bytes)) continue;
      final rel = p.relative(
        file.path,
        from: Directory(workspaceRoot).resolveSymbolicLinksSync(),
      );
      final lines = const LineSplitter().convert(
        utf8.decode(bytes, allowMalformed: true),
      );
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final matched = matcher != null
            ? matcher.hasMatch(line)
            : line.contains(query);
        if (matched) {
          final clipped = line.length > 200
              ? '${line.substring(0, 200)}...'
              : line;
          hits.add('${rel.replaceAll('\\', '/')}:${i + 1}: $clipped');
          if (hits.length >= limit) break;
        }
      }
    }

    if (hits.isEmpty) {
      return '未找到匹配 "$query" 的内容。';
    }
    return '找到 ${hits.length} 处匹配${hits.length >= limit ? '（已达上限）' : ''}:\n${hits.join('\n')}';
  }

  static int _countOccurrences(String source, String target) {
    var count = 0;
    var index = 0;
    while (true) {
      final found = source.indexOf(target, index);
      if (found < 0) break;
      count++;
      index = found + target.length;
    }
    return count;
  }

  static bool _looksBinary(List<int> bytes) {
    final sample = math.min(bytes.length, 4096);
    for (var i = 0; i < sample; i++) {
      if (bytes[i] == 0) return true;
    }
    return false;
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }
}
