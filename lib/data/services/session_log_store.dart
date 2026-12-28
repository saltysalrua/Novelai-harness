import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/services/session_attachment_gc.dart';
import 'package:novelai_harness/data/services/session_message_serializer.dart';
import 'package:novelai_harness/data/services/session_transfer_helper.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 会话目录元数据缓存与列表扫描协作者
class SessionDirectoryIndex {
  final _cache = <String, ({int size, DateTime modified, SessionInfo? info})>{};

  void remove(String path) => _cache.remove(path);

  void removeAll(Iterable<String> paths) {
    for (final path in paths) {
      _cache.remove(path);
    }
  }

  /// 扫描目录、增量解析变更的 JSONL 头并按最后修改时间倒序返回
  Future<List<SessionInfo>> listSessions({
    required Directory dir,
    required String? activeFilePath,
    required Map<String, SessionInfo?> Function(List<String>) parseSessionInfos,
  }) async {
    final stamps = <String, ({int size, DateTime modified})>{};
    final changed = <String>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
      final stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      stamps[entity.path] = (size: stat.size, modified: stat.modified);
      final cached = _cache[entity.path];
      if (cached == null ||
          cached.size != stat.size ||
          cached.modified != stat.modified) {
        changed.add(entity.path);
      }
    }

    // JSONL 可包含大量 base64 图片；读取和 JSON 解码都不能占用 UI isolate。
    if (changed.isNotEmpty) {
      final parsed = await Isolate.run(() => parseSessionInfos(changed));
      for (final path in changed) {
        final stamp = stamps[path]!;
        _cache[path] = (
          size: stamp.size,
          modified: stamp.modified,
          info: parsed[path],
        );
      }
    }
    _cache.removeWhere((path, _) => !stamps.containsKey(path));
    final sessions = <SessionInfo>[
      for (final path in stamps.keys)
        if (_cache[path]?.info case final info?)
          info.copyWith(isActive: activeFilePath == path),
    ];

    sessions.sort((a, b) {
      final m = b.lastModified.compareTo(a.lastModified);
      if (m != 0) return m;
      final c = b.createdAt.compareTo(a.createdAt);
      if (c != 0) return c;
      return b.id.compareTo(a.id);
    });
    return sessions;
  }
}

/// 会话文件定位、创建与行写入纯工具集合
abstract final class SessionLogStore {
  static final Random _random = Random();

  static Future<String> resolveBaseDir({String? baseDir}) async {
    if (baseDir != null) return baseDir;
    try {
      final docs = await getApplicationDocumentsDirectory();
      return p.join(docs.path, 'NovelAI_Sessions');
    } catch (_) {
      return p.join(Directory.systemTemp.path, 'NovelAI_Sessions');
    }
  }

  static Future<Directory> ensureBaseDir({String? baseDir}) async {
    final dirPath = await resolveBaseDir(baseDir: baseDir);
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    return dir;
  }

  static Future<ExternalizedMessageAttachments> appendEntryWithAttachments({
    required File file,
    required Map<String, dynamic> entry,
    required String? baseDirPath,
    required List<PendingSessionAttachment> pendingAttachments,
    required List<({String? attachment, String? fallbackData})> Function(
      ({
        String baseDirPath,
        List<({String? base64, String? filePath, String mimeType})> items,
      }),
    )
    saveAttachmentsBatch,
  }) async {
    final items = [
      for (final item in pendingAttachments)
        (base64: item.base64, filePath: item.filePath, mimeType: item.mimeType),
    ];
    final userImagePaths = <int, String>{};
    String? toolImagePath;
    if (baseDirPath != null) {
      final saved = await runIsolated(saveAttachmentsBatch, (
        baseDirPath: baseDirPath,
        items: items,
      ));
      for (var i = 0; i < pendingAttachments.length; i++) {
        final res = saved[i];
        final pending = pendingAttachments[i];
        final part = pending.part;
        if (res.attachment != null) {
          part['attachment'] = res.attachment;
          final resolvedPath = p.join(
            baseDirPath,
            SessionAttachmentGc.attachmentsDirName,
            res.attachment!,
          );
          final userIdx = pending.userImageIndex;
          if (userIdx != null) {
            userImagePaths[userIdx] = resolvedPath;
          } else {
            toolImagePath = resolvedPath;
          }
        } else {
          part['data'] = res.fallbackData ?? pending.base64 ?? '';
        }
      }
    } else {
      for (final item in pendingAttachments) {
        item.part['data'] = item.base64 ?? '';
      }
    }
    await writeSingleLine(file, jsonEncode(entry));
    return ExternalizedMessageAttachments(
      userImagePaths: userImagePaths,
      toolImagePath: toolImagePath,
    );
  }

  static File? latestSessionInDirectory(String? path) {
    final dir = path == null ? null : Directory(path);
    if (dir == null || !dir.existsSync()) return null;
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList();
    if (files.isEmpty) return null;
    files.sort((a, b) {
      final mtime = b.lastModifiedSync().compareTo(a.lastModifiedSync());
      if (mtime != 0) return mtime;
      return p.basename(b.path).compareTo(p.basename(a.path));
    });
    return files.first;
  }

  static File? findSessionInDirectory(
    String? path,
    String sessionId, {
    required String? Function(File file) extractSessionId,
    void Function()? onDirectoryScan,
  }) {
    final dir = path == null ? null : Directory(path);
    if (dir == null || !dir.existsSync()) return null;
    onDirectoryScan?.call();
    final files = dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.jsonl'),
    );
    for (final f in files) {
      final id = extractSessionId(f);
      if (id == sessionId) return f;
    }
    return null;
  }

  static Future<void> writeSingleLine(
    File file,
    String line, {
    FileMode mode = FileMode.append,
  }) async {
    final sink = file.openWrite(mode: mode);
    try {
      sink.writeln(line);
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  static Map<String, Object?> readContextStateSync(File? sessionFile) {
    if (sessionFile == null) return const {};
    try {
      final value = jsonDecode(
        File('${sessionFile.path}.context.json').readAsStringSync(),
      );
      return value is Map<String, Object?> ? value : const {};
    } catch (_) {
      return const {};
    }
  }

  static ({File file, String headerJson}) prepareNewSessionHeader({
    required Directory baseDir,
    required int sessionVersion,
  }) {
    final now = DateTime.now().toUtc();
    final sessionId = uuidV4();
    final fileName =
        '${SessionTransferHelper.formatFileTimestamp(now)}_$sessionId.jsonl';
    final file = File(p.join(baseDir.path, fileName));
    final header = <String, dynamic>{
      'type': 'session',
      'version': sessionVersion,
      'id': sessionId,
      'timestamp': now.toIso8601String(),
      'cwd': Directory.current.path,
    };
    return (file: file, headerJson: jsonEncode(header));
  }

  static ({File file, String headerJson, SessionInfo info})
  _prepareSessionFile({
    required Directory baseDir,
    required int sessionVersion,
    String? title,
  }) {
    final now = DateTime.now().toUtc();
    final sessionId = uuidV4();
    final fileName =
        '${SessionTransferHelper.formatFileTimestamp(now)}_$sessionId.jsonl';
    final file = File(p.join(baseDir.path, fileName));
    final trimmedTitle = title?.trim();
    final header = <String, dynamic>{
      'type': 'session',
      'version': sessionVersion,
      'id': sessionId,
      'timestamp': now.toIso8601String(),
      'cwd': Directory.current.path,
      if (trimmedTitle != null && trimmedTitle.isNotEmpty)
        'title': trimmedTitle,
    };
    final displayTitle = (trimmedTitle != null && trimmedTitle.isNotEmpty)
        ? trimmedTitle
        : '新会话';
    return (
      file: file,
      headerJson: '${jsonEncode(header)}\n',
      info: SessionInfo(
        id: sessionId,
        filePath: file.path,
        title: displayTitle,
        createdAt: now.toLocal(),
        lastModified: now.toLocal(),
        messageCount: 0,
        preview: '新会话',
        isActive: true,
      ),
    );
  }

  static Future<({File file, SessionInfo info})> createSessionFile({
    required Directory baseDir,
    required int sessionVersion,
    String? title,
  }) async {
    final prepared = _prepareSessionFile(
      baseDir: baseDir,
      sessionVersion: sessionVersion,
      title: title,
    );
    await prepared.file.writeAsString(prepared.headerJson, flush: true);
    return (file: prepared.file, info: prepared.info);
  }

  static ({File file, SessionInfo info}) createSessionFileSync({
    required Directory baseDir,
    required int sessionVersion,
    String? title,
  }) {
    final prepared = _prepareSessionFile(
      baseDir: baseDir,
      sessionVersion: sessionVersion,
      title: title,
    );
    prepared.file.writeAsStringSync(prepared.headerJson, flush: true);
    return (file: prepared.file, info: prepared.info);
  }

  /// 8 位十六进制短 ID (Pi 条目 ID 风格)
  static String hexId(int length) {
    const chars = '0123456789abcdef';
    return List.generate(
      length,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }

  /// 随机 UUID v4 形态字符串
  static String uuidV4() {
    final hex = hexId(32);
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4${hex.substring(13, 16)}'
        '-a${hex.substring(17, 20)}-${hex.substring(20, 32)}';
  }
}
