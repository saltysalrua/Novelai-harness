import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'atomic_file_writer.dart';
import 'isolated_compute.dart';
import '../../core/harness/session_recorder.dart';
import '../../core/harness/types.dart';

/// 会话元数据信息 (供会话管理列表展示与操作)
class SessionInfo {
  final String id;
  final String filePath;
  final String title;
  final DateTime createdAt;
  final DateTime lastModified;
  final int messageCount;
  final String preview;
  final String? provider;
  final String? modelId;
  final int totalTokens;
  final bool isActive;

  const SessionInfo({
    required this.id,
    required this.filePath,
    required this.title,
    required this.createdAt,
    required this.lastModified,
    required this.messageCount,
    required this.preview,
    this.provider,
    this.modelId,
    this.totalTokens = 0,
    this.isActive = false,
  });

  SessionInfo copyWith({
    String? id,
    String? filePath,
    String? title,
    DateTime? createdAt,
    DateTime? lastModified,
    int? messageCount,
    String? preview,
    String? provider,
    String? modelId,
    int? totalTokens,
    bool? isActive,
  }) {
    return SessionInfo(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      lastModified: lastModified ?? this.lastModified,
      messageCount: messageCount ?? this.messageCount,
      preview: preview ?? this.preview,
      provider: provider ?? this.provider,
      modelId: modelId ?? this.modelId,
      totalTokens: totalTokens ?? this.totalTokens,
      isActive: isActive ?? this.isActive,
    );
  }
}

/// 从会话文件恢复出的会话快照
class SessionSnapshot {
  final String? sessionId;
  final String? sessionTitle;
  final List<AgentMessage> messages;
  final String? provider;
  final String? modelId;
  final String? thinkingLevel;

  /// 本会话内各模型 (provider/model) 累计的 Token 用量
  final Map<String, TokenUsage> sessionUsage;
  final String? lastEntryId;

  const SessionSnapshot({
    this.sessionId,
    this.sessionTitle,
    required this.messages,
    this.provider,
    this.modelId,
    this.thinkingLevel,
    this.sessionUsage = const {},
    this.lastEntryId,
  });
}

/// 按 Pi 官方会话格式 (session-format.md, version 3) 记录对话历史的 JSONL 服务。
///
/// 格式要点：
/// - 首行 session 头：{"type":"session","version":3,"id":uuid,"timestamp":ISO,"cwd":...,"title":...}
/// - 消息条目：{"type":"message","id":"8hex","parentId":"8hex|null","timestamp":ISO,"message":{...}}
/// - assistant 消息 content 为内容块数组：thinking / toolCall / text
/// - tool 消息映射为 role=toolResult，携带 toolCallId / toolName / isError
/// - 另支持 model_change / thinking_level_change / session_info 条目
/// - 条目通过 id/parentId 形成树链 (本应用为线性链与回溯截断)
class SessionLogService implements SessionRecorder {
  static const int _sessionVersion = 3;

  Directory? _baseDir;
  File? _currentFile;
  String? _lastEntryId;
  String? _lastRecordedProvider;
  String? _lastRecordedModelId;
  String? _lastRecordedThinkingLevel;
  static final Random _random = Random();
  int _sessionLoadEpoch = 0;

  /// 串行写队列，保证 JSONL 行序与写入顺序一致
  Future<void> _queue = Future.value();

  /// 将写操作串行排入 [_queue]，隔离单次 I/O 异常避免写队列永久毒化。
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// 列表只缓存轻量元数据；文件大小/修改时间变化时才重新解析。
  final _sessionInfoCache =
      <String, ({int size, DateTime modified, SessionInfo? info})>{};

  bool get isInitialized => _baseDir != null;

  /// 请求上下文检查点与会话同目录存储，不改写原始 JSONL 历史。
  void saveContextState(Map<String, Object?> state) {
    final file = _currentFile;
    if (file == null) return;
    final target = File('${file.path}.context.json');
    final encoded = jsonEncode(state);
    unawaited(
      _enqueue(() async {
        final temp = File('${target.path}.tmp');
        await temp.writeAsString(encoded, flush: true);
        await temp.rename(target.path);
      }).catchError((Object _) {}),
    );
  }

  Map<String, Object?> loadContextState() {
    final file = _currentFile;
    if (file == null) return const {};
    try {
      final value = jsonDecode(
        File('${file.path}.context.json').readAsStringSync(),
      );
      return value is Map<String, Object?> ? value : const {};
    } catch (_) {
      return const {};
    }
  }

  /// 会话根目录 (供账本等其他服务复用同一目录)
  String? get baseDirPath => _baseDir?.path;

  /// 当前活跃会话文件
  File? get currentSessionFile => _currentFile;

  /// 当前活跃会话的 UUID 标识
  String? get currentSessionId {
    final file = _currentFile;
    if (file == null) return null;
    return _extractSessionIdFromFile(file);
  }

  @override
  String? get sessionId => currentSessionId;

  /// 解析会话与账本共享根目录（不扫描会话文件，便于并行初始化账本与通知历史）。
  static Future<String> resolveBaseDir({String? baseDir}) async {
    if (baseDir != null) return baseDir;
    try {
      final docs = await getApplicationDocumentsDirectory();
      return p.join(docs.path, 'NovelAI_Sessions');
    } catch (_) {
      return p.join(Directory.systemTemp.path, 'NovelAI_Sessions');
    }
  }

  /// 初始化：解析会话根目录并接管最新会话文件 (续接模式，类似 pi --continue)。
  /// 测试可通过 [baseDir] 注入临时目录。
  Future<void> init({String? baseDir}) async {
    final dirPath = await resolveBaseDir(baseDir: baseDir);
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    _baseDir = dir;

    // 接管最新会话文件：后续记录追加到该文件末尾
    final resumed = await runIsolated(_resumeLatestFile, dirPath);
    if (resumed != null) {
      _currentFile = File(resumed.path);
      _lastEntryId = resumed.lastEntryId;
      _lastRecordedProvider = resumed.provider;
      _lastRecordedModelId = resumed.modelId;
      _lastRecordedThinkingLevel = resumed.thinkingLevel;
    }
  }

  /// 启动专用合并入口：仅启动一次后台 Isolate，一次性接管最新会话并读取其完整快照与上下文状态，
  /// 避免 `init()` + `loadLatestSessionAsync()` 连续两次扫描目录并全量解析同一个大 JSONL 文件。
  Future<({SessionSnapshot? snapshot, Map<String, Object?> contextState})>
  initAndLoadLatest({String? baseDir}) async {
    final dirPath = await resolveBaseDir(baseDir: baseDir);
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    _baseDir = dir;

    final epoch = ++_sessionLoadEpoch;
    final loaded = await runIsolated(_initAndLoadLatestTask, dirPath);
    if (epoch != _sessionLoadEpoch || loaded == null) {
      return (snapshot: null, contextState: const <String, Object?>{});
    }

    _currentFile = File(loaded.path);
    _lastEntryId = loaded.lastEntryId;
    _lastRecordedProvider = loaded.provider;
    _lastRecordedModelId = loaded.modelId;
    _lastRecordedThinkingLevel = loaded.thinkingLevel;
    return (snapshot: loaded.snapshot, contextState: loaded.contextState);
  }

  static ({
    String path,
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
    SessionSnapshot? snapshot,
    Map<String, Object?> contextState,
  })?
  _initAndLoadLatestTask(String directory) {
    final file = _latestSessionInDirectory(directory);
    if (file == null) return null;

    final snapshot = _loadSnapshotFromFile(file);
    String? lastEntryId = snapshot?.lastEntryId;
    String? provider = snapshot?.provider;
    String? modelId = snapshot?.modelId;
    String? thinkingLevel = snapshot?.thinkingLevel;
    // 空会话（仅含 header / model_change）时 _loadSnapshotFromFile 返回 null，回退读尾部元信息。
    if (snapshot == null) {
      final tail = _tailMetaOfFile(file);
      lastEntryId = tail.lastEntryId;
      provider = tail.provider;
      modelId = tail.modelId;
      thinkingLevel = tail.thinkingLevel;
    }

    var contextState = const <String, Object?>{};
    try {
      final ctxFile = File('${file.path}.context.json');
      if (ctxFile.existsSync()) {
        final decoded = jsonDecode(ctxFile.readAsStringSync());
        if (decoded is Map<String, Object?>) {
          contextState = decoded;
        }
      }
    } catch (_) {}

    return (
      path: file.path,
      lastEntryId: lastEntryId,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
      snapshot: snapshot,
      contextState: contextState,
    );
  }

  // ---------------------------------------------------------------------------
  // SessionRecorder 实现
  // ---------------------------------------------------------------------------

  @override
  void recordMessage(AgentMessage message, {String? provider, String? model}) {
    if (_baseDir == null) return;
    _ensureSession();

    final msg = <String, dynamic>{
      'harnessMessageId': message.id,
      if (message.replyNumber != null) 'replyNumber': message.replyNumber,
    };
    switch (message.role) {
      case AgentRole.user:
        msg['role'] = 'user';
        // 用户消息内容块: text + 可选 image (按 SHA-256 外置至 attachments/ 避免 JSONL 膨胀)
        final userParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
        ];
        for (final img in message.images) {
          userParts.add(_encodeImagePart(img.base64, img.mimeType));
        }
        msg['content'] = userParts;
        if (message.llmContext != null && message.llmContext!.isNotEmpty) {
          msg['llmContext'] = message.llmContext;
        }
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;

      case AgentRole.assistant:
        final parts = <Map<String, dynamic>>[];
        if (message.thoughts.isNotEmpty ||
            (message.thoughtSignature != null &&
                message.thoughtSignature!.isNotEmpty)) {
          parts.add({
            'type': 'thinking',
            'thinking': message.thoughts,
            if (message.thoughtSignature != null &&
                message.thoughtSignature!.isNotEmpty)
              'signature': message.thoughtSignature,
          });
        }
        if (message.toolCalls != null) {
          for (final tc in message.toolCalls!) {
            parts.add({
              'type': 'toolCall',
              'id': tc.id,
              'name': tc.name,
              'arguments': tc.arguments,
              if (tc.thoughtSignature != null &&
                  tc.thoughtSignature!.isNotEmpty)
                'thoughtSignature': tc.thoughtSignature,
            });
          }
        }
        if (message.content.isNotEmpty) {
          parts.add({'type': 'text', 'text': message.content});
        }
        for (final record in message.reasoningRecords) {
          if (record.isEmpty) continue;
          parts.add(record.toSessionJson());
        }
        msg['role'] = 'assistant';
        msg['content'] = parts;
        msg['api'] = 'openai-chat';
        msg['provider'] = provider ?? 'unknown';
        msg['model'] = model ?? 'unknown';
        msg['usage'] = _usageJson(message.usage);
        msg['stopReason'] = (message.toolCalls?.isNotEmpty ?? false)
            ? 'toolUse'
            : 'stop';
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;

      case AgentRole.tool:
        msg['role'] = 'toolResult';
        msg['toolCallId'] = message.toolCallId ?? '';
        msg['toolName'] = message.toolName ?? '';
        // 工具结果附带的图片 (如查看画板图片工具) 外置到 attachments/，恢复时按路径懒加载零常驻内存
        final toolParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
          if (message.hasToolImage)
            _encodeImagePart(
              message.imageBase64 ?? '',
              message.imageMimeType,
            ),
        ];
        msg['content'] = toolParts;
        msg['isError'] = message.isError;
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;

      case AgentRole.system:
        // 仅落盘用户通过 /sys 注入的中段系统指令；顶层动态系统提示与内部缓存差量不落盘
        if (!message.isUserSystemInstruction) return;
        msg['role'] = 'system';
        msg['content'] = [
          {'type': 'text', 'text': message.content},
        ];
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;
    }

    _appendEntry({'type': 'message', 'message': msg});
  }

  @override
  void recordModelChange(String provider, String modelId) {
    if (_baseDir == null) return;
    if (_currentFile != null &&
        _lastRecordedProvider == provider &&
        _lastRecordedModelId == modelId) {
      return;
    }
    _ensureSession();
    _lastRecordedProvider = provider;
    _lastRecordedModelId = modelId;
    _appendEntry({
      'type': 'model_change',
      'provider': provider,
      'modelId': modelId,
    });
  }

  @override
  void recordThinkingLevelChange(String level) {
    if (_baseDir == null) return;
    if (_currentFile != null && _lastRecordedThinkingLevel == level) {
      return;
    }
    _ensureSession();
    _lastRecordedThinkingLevel = level;
    _appendEntry({'type': 'thinking_level_change', 'thinkingLevel': level});
  }

  @override
  void startNewSession() {
    _sessionLoadEpoch++;
    if (_baseDir == null) return;
    _currentFile = null;
    _lastEntryId = null;
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;
    // 立即创建新的空会话文件 (写入头)，保证 /clear 后重启不会误恢复旧会话
    _ensureSession();
  }

  @override
  void rewindToMessageCount(int keepCount) {
    final file = _currentFile;
    if (file == null) return;
    final path = file.path;
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;
    unawaited(
      _enqueue(() async {
        final lastId = await runIsolated(_truncateSessionFile, (
          path: path,
          keepCount: keepCount,
        ));
        _sessionInfoCache.remove(path);
        if (_currentFile?.path == path) _lastEntryId = lastId;
      }).catchError((Object _) {}),
    );
  }

  static String? _truncateSessionFile(({String path, int keepCount}) task) {
    final file = File(task.path);
    final keepCount = task.keepCount;
    List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } catch (_) {
      return null;
    }
    if (lines.isEmpty) return null;

    final keptLines = <String>[];
    keptLines.add(lines.first); // 保留 session 头

    int msgCount = 0;
    String? lastKeptId;

    for (var i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      Map<String, dynamic> entry;
      try {
        entry = jsonDecode(line) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      if (entry['type'] == 'message') {
        if (msgCount >= keepCount) {
          // 已达到保留上限，停止保留后续消息与关联条目
          break;
        }
        msgCount++;
      }
      keptLines.add(line);
      lastKeptId = entry['id'] as String? ?? lastKeptId;
    }

    _atomicWriteStringSync(task.path, '${keptLines.join('\n')}\n');
    return lastKeptId;
  }

  /// 等待所有排队的写入落盘 (测试与退出前调用)
  Future<void> flush() => _queue;

  // ---------------------------------------------------------------------------
  // 会话管理 (List / Load / Create / Delete / Rename)
  // ---------------------------------------------------------------------------

  /// 列出所有已保存的会话信息，按最后修改时间倒序排列
  Future<List<SessionInfo>> listSessions() async {
    final dir = _baseDir;
    if (dir == null || !await dir.exists()) return [];

    await flush();

    final stamps = <String, ({int size, DateTime modified})>{};
    final changed = <String>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
      final stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      stamps[entity.path] = (size: stat.size, modified: stat.modified);
      final cached = _sessionInfoCache[entity.path];
      if (cached == null ||
          cached.size != stat.size ||
          cached.modified != stat.modified) {
        changed.add(entity.path);
      }
    }

    // JSONL 可包含大量 base64 图片；读取和 JSON 解码都不能占用 UI isolate。
    if (changed.isNotEmpty) {
      final parsed = await Isolate.run(() => _readSessionInfos(changed));
      for (final path in changed) {
        final stamp = stamps[path]!;
        _sessionInfoCache[path] = (
          size: stamp.size,
          modified: stamp.modified,
          info: parsed[path],
        );
      }
    }
    _sessionInfoCache.removeWhere((path, _) => !stamps.containsKey(path));
    final sessions = <SessionInfo>[
      for (final path in stamps.keys)
        if (_sessionInfoCache[path]?.info case final info?)
          info.copyWith(isActive: _currentFile?.path == path),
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

  /// 切换并加载指定 sessionId 的会话快照
  SessionSnapshot? loadSession(String sessionId) {
    _sessionLoadEpoch++;
    if (_baseDir == null) return null;
    final file = _findSessionFileById(sessionId);
    if (file == null) return null;

    final snapshot = _loadSnapshotFromFile(file);
    if (snapshot != null) {
      _currentFile = file;
      _lastEntryId = snapshot.lastEntryId;
      _lastRecordedProvider = snapshot.provider;
      _lastRecordedModelId = snapshot.modelId;
      _lastRecordedThinkingLevel = snapshot.thinkingLevel;
    }
    return snapshot;
  }

  /// 加载最新会话文件的快照 (消息列表 + 最终模型/思考强度状态)。
  /// 文件不存在或无可恢复消息时返回 null。
  SessionSnapshot? loadLatestSession() {
    _sessionLoadEpoch++;
    if (_baseDir == null) return null;
    final file = _latestSessionFile();
    if (file == null) return null;

    final snapshot = _loadSnapshotFromFile(file);
    if (snapshot != null) {
      _currentFile = file;
      _lastEntryId = snapshot.lastEntryId;
      _lastRecordedProvider = snapshot.provider;
      _lastRecordedModelId = snapshot.modelId;
      _lastRecordedThinkingLevel = snapshot.thinkingLevel;
    }
    return snapshot;
  }

  Future<SessionSnapshot?> loadSessionAsync(String sessionId) =>
      _loadSessionAsync(sessionId);

  Future<SessionSnapshot?> loadLatestSessionAsync() => _loadSessionAsync(null);

  Future<SessionSnapshot?> _loadSessionAsync(String? sessionId) async {
    final directory = _baseDir?.path;
    if (directory == null) return null;
    final epoch = ++_sessionLoadEpoch;
    await flush();
    final loaded = await runIsolated(_readSessionTask, (
      directory: directory,
      sessionId: sessionId,
    ));
    if (epoch != _sessionLoadEpoch) return null;
    final snapshot = loaded.snapshot;
    if (snapshot != null && loaded.path != null) {
      _currentFile = File(loaded.path!);
      _lastEntryId = snapshot.lastEntryId;
      _lastRecordedProvider = snapshot.provider;
      _lastRecordedModelId = snapshot.modelId;
      _lastRecordedThinkingLevel = snapshot.thinkingLevel;
    }
    return snapshot;
  }

  static ({String? path, SessionSnapshot? snapshot}) _readSessionTask(
    ({String directory, String? sessionId}) task,
  ) {
    final directory = task.directory, sessionId = task.sessionId;
    final file = sessionId == null
        ? _latestSessionInDirectory(directory)
        : _findSessionInDirectory(directory, sessionId);
    return (
      path: file?.path,
      snapshot: file == null ? null : _loadSnapshotFromFile(file),
    );
  }

  /// 创建一个全新的会话文件并设为当前活跃会话
  Future<SessionInfo> createSession({String? title}) async {
    if (_baseDir == null) {
      throw StateError('SessionLogService 未初始化');
    }
    _sessionLoadEpoch++;
    await flush();

    final now = DateTime.now().toUtc();
    final sessionId = _uuidV4();
    final fileName = '${_formatFileTimestamp(now)}_$sessionId.jsonl';
    final file = File(p.join(_baseDir!.path, fileName));
    _currentFile = file;
    _lastEntryId = null;
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;

    final header = <String, dynamic>{
      'type': 'session',
      'version': _sessionVersion,
      'id': sessionId,
      'timestamp': now.toIso8601String(),
      'cwd': Directory.current.path,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
    };

    file.writeAsStringSync('${jsonEncode(header)}\n', flush: true);

    return SessionInfo(
      id: sessionId,
      filePath: file.path,
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : '新会话',
      createdAt: now.toLocal(),
      lastModified: now.toLocal(),
      messageCount: 0,
      preview: '新会话',
      isActive: true,
    );
  }

  /// 删除指定 sessionId 的会话文件
  Future<bool> deleteSession(String sessionId) async {
    if (_baseDir == null) return false;
    _sessionLoadEpoch++;
    await flush();

    final file = _findSessionFileById(sessionId);
    if (file == null || !file.existsSync()) return false;

    if (_currentFile?.path == file.path) {
      _currentFile = null;
      _lastEntryId = null;
      _lastRecordedProvider = null;
      _lastRecordedModelId = null;
      _lastRecordedThinkingLevel = null;
    }

    try {
      file.deleteSync();
      _sessionInfoCache.remove(file.path);
      for (final suffix in ['.context.json', '.context.json.tmp']) {
        final sidecar = File('${file.path}$suffix');
        if (sidecar.existsSync()) sidecar.deleteSync();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 导出指定会话的原始 JSONL 与可选上下文检查点（供云同步使用）
  Future<({String fileName, String jsonl, String? contextJson, DateTime modifiedAt})?>
  exportSessionFiles(String sessionId) async {
    if (_baseDir == null) return null;
    await flush();
    final file = _findSessionFileById(sessionId);
    if (file == null || !file.existsSync()) return null;
    final stat = await file.stat();
    final rawJsonl = await file.readAsString();
    final jsonl = _inlineExternalAttachmentsForExport(
      rawJsonl,
      _baseDir!.path,
    );
    final ctxFile = File('${file.path}.context.json');
    String? ctxJson;
    if (ctxFile.existsSync()) {
      try {
        ctxJson = await ctxFile.readAsString();
      } catch (_) {}
    }
    return (
      fileName: p.basename(file.path),
      jsonl: jsonl,
      contextJson: ctxJson,
      modifiedAt: stat.modified.toUtc(),
    );
  }

  /// 写入从云端同步下来的会话 JSONL 与上下文检查点（安全净化文件名）
  Future<void> importSessionFiles({
    required String sessionId,
    required String fileName,
    required String jsonlContent,
    String? contextJsonContent,
  }) async {
    final dir = _baseDir;
    if (dir == null) return;
    await flush();
    await _enqueue(() async {
      final existing = _findSessionFileById(sessionId);
      final safeBase = p
          .basename(fileName)
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final resolvedName =
          safeBase.endsWith('.jsonl') && safeBase.contains(sessionId)
          ? safeBase
          : '${_formatFileTimestamp(DateTime.now().toUtc())}_$sessionId.jsonl';
      final target = existing ?? File(p.join(dir.path, resolvedName));
      final tmp = File('${target.path}.sync.tmp');
      await tmp.writeAsString(jsonlContent, flush: true);
      await tmp.rename(target.path);
      _sessionInfoCache.remove(target.path);

      final ctxFile = File('${target.path}.context.json');
      if (contextJsonContent != null && contextJsonContent.trim().isNotEmpty) {
        final ctxTmp = File('${ctxFile.path}.tmp');
        await ctxTmp.writeAsString(contextJsonContent, flush: true);
        await ctxTmp.rename(ctxFile.path);
      } else if (ctxFile.existsSync()) {
        try {
          ctxFile.deleteSync();
        } catch (_) {}
      }
    });
  }

  /// 重命名会话 (更新 JSONL 文件头中的 title 并写入 session_info 条目)
  Future<void> renameSession(String sessionId, String newTitle) async {
    final directory = _baseDir?.path;
    final trimmedTitle = newTitle.trim();
    if (directory == null || trimmedTitle.isEmpty) return;
    await flush();
    final path = await runIsolated(_findSessionPath, (
      directory: directory,
      sessionId: sessionId,
    ));
    if (path == null) return;
    // 后台读取/重写与正常追加共用写队列，不覆盖期间的新消息。
    await _enqueue(() async {
      await runIsolated(_renameSessionFile, (path: path, title: trimmedTitle));
      _sessionInfoCache.remove(path);
    });
  }

  static String? _findSessionPath(
    ({String directory, String sessionId}) task,
  ) => _findSessionInDirectory(task.directory, task.sessionId)?.path;

  static void _renameSessionFile(({String path, String title}) task) {
    final file = File(task.path);
    if (!file.existsSync()) return;
    // O(1) 纯追加 Pi 标准 session_info 条目（listSessions/loadSession 均以尾部为准），
    // 避免改名时整份读取与重写数十 MB 含图 JSONL。
    final infoEntry = <String, dynamic>{
      'type': 'session_info',
      'title': task.title,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      file.writeAsStringSync(
        '${jsonEncode(infoEntry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  static void _atomicWriteStringSync(String path, String content) {
    AtomicFileWriter.writeStringSync(File(path), content);
  }

  // ---------------------------------------------------------------------------
  // 内部实现与解析
  // ---------------------------------------------------------------------------

  void _ensureSession() {
    if (_currentFile != null) return;
    final now = DateTime.now().toUtc();
    final sessionId = _uuidV4();
    final fileName = '${_formatFileTimestamp(now)}_$sessionId.jsonl';
    final file = File(p.join(_baseDir!.path, fileName));
    _currentFile = file;
    _lastEntryId = null;
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;
    unawaited(
      _enqueue(() async {
        final header = <String, dynamic>{
          'type': 'session',
          'version': _sessionVersion,
          'id': sessionId,
          'timestamp': now.toIso8601String(),
          'cwd': Directory.current.path,
        };
        final sink = file.openWrite(mode: FileMode.writeOnly);
        try {
          sink.writeln(jsonEncode(header));
          await sink.flush();
        } finally {
          await sink.close();
        }
      }).catchError((Object _) {}),
    );
  }

  void _appendEntry(Map<String, dynamic> entry) {
    final file = _currentFile;
    if (file == null) return;
    final id = _hexId(8);
    entry['id'] = id;
    entry['parentId'] = _lastEntryId;
    entry['timestamp'] = DateTime.now().toUtc().toIso8601String();
    _lastEntryId = id;
    final line = jsonEncode(entry);
    unawaited(
      _enqueue(() async {
        final sink = file.openWrite(mode: FileMode.append);
        try {
          sink.writeln(line);
          await sink.flush();
        } finally {
          await sink.close();
        }
      }).catchError((Object _) {}),
    );
  }

  File? _latestSessionFile() => _latestSessionInDirectory(_baseDir?.path);

  static File? _latestSessionInDirectory(String? path) {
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

  File? _findSessionFileById(String sessionId) =>
      _findSessionInDirectory(_baseDir?.path, sessionId);

  static File? _findSessionInDirectory(String? path, String sessionId) {
    final dir = path == null ? null : Directory(path);
    if (dir == null || !dir.existsSync()) return null;
    final files = dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.jsonl'),
    );
    for (final f in files) {
      if (f.path.contains(sessionId)) return f;
      final id = _extractSessionIdFromFile(f);
      if (id == sessionId) return f;
    }
    return null;
  }

  static String? _extractSessionIdFromFile(File file) {
    final base = p.basenameWithoutExtension(file.path);
    if (base.contains('_')) {
      return base.substring(base.indexOf('_') + 1);
    }
    try {
      final line = file.readAsLinesSync().firstOrNull;
      if (line != null) {
        final header = jsonDecode(line) as Map<String, dynamic>;
        return header['id'] as String?;
      }
    } catch (_) {}
    return null;
  }

  static ({
    String path,
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
  })?
  _resumeLatestFile(String directory) {
    final file = _latestSessionInDirectory(directory);
    if (file == null) return null;
    final tail = _tailMetaOfFile(file);
    return (
      path: file.path,
      lastEntryId: tail.lastEntryId,
      provider: tail.provider,
      modelId: tail.modelId,
      thinkingLevel: tail.thinkingLevel,
    );
  }

  static ({
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
  })
  _tailMetaOfFile(File file) {
    String? lastEntryId;
    String? provider;
    String? modelId;
    String? thinkingLevel;
    try {
      final lines = file.readAsLinesSync();
      for (final line in lines.reversed) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final entry = jsonDecode(trimmed) as Map<String, dynamic>;
          lastEntryId ??= entry['id'] as String?;
          final type = entry['type'] as String?;
          if (type == 'model_change' &&
              provider == null &&
              modelId == null) {
            provider = entry['provider'] as String?;
            modelId = entry['modelId'] as String?;
          } else if (type == 'thinking_level_change' && thinkingLevel == null) {
            thinkingLevel = entry['thinkingLevel'] as String?;
          }
          if (lastEntryId != null &&
              provider != null &&
              thinkingLevel != null) {
            break;
          }
        } catch (_) {
          continue;
        }
      }
    } catch (_) {}
    return (
      lastEntryId: lastEntryId,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
    );
  }

  static SessionSnapshot? _loadSnapshotFromFile(File file) {
    final messages = <AgentMessage>[];
    final sessionUsage = <String, TokenUsage>{};
    String? sessionId = _extractSessionIdFromFile(file);
    String? sessionTitle;
    String? provider;
    String? modelId;
    String? thinkingLevel;
    String? lastEntryId;

    List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } catch (_) {
      return null;
    }

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      Map<String, dynamic> entry;
      try {
        entry = jsonDecode(trimmed) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      final type = entry['type'] as String?;
      if (i == 0 && type == 'session') {
        sessionId = entry['id'] as String? ?? sessionId;
        sessionTitle = entry['title'] as String?;
        continue;
      }

      lastEntryId = entry['id'] as String? ?? lastEntryId;
      switch (type) {
        case 'message':
          final msg = _parseMessageEntry(entry, baseDirPath: file.parent.path);
          if (msg != null) {
            messages.add(msg);
            if (msg.role == AgentRole.assistant &&
                msg.providerModelKey != null &&
                (msg.usage?.total ?? 0) > 0) {
              final key = msg.providerModelKey!;
              sessionUsage[key] = (sessionUsage[key] ?? const TokenUsage()).add(
                msg.usage!,
              );
            }
          }
        case 'model_change':
          provider = entry['provider'] as String?;
          modelId = entry['modelId'] as String?;
        case 'thinking_level_change':
          thinkingLevel = entry['thinkingLevel'] as String?;
        case 'session_info':
          sessionTitle = entry['title'] as String? ?? sessionTitle;
      }
    }

    if (messages.isEmpty && sessionTitle == null) return null;
    return SessionSnapshot(
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      messages: messages,
      provider: provider,
      modelId: modelId,
      thinkingLevel: thinkingLevel,
      sessionUsage: sessionUsage,
      lastEntryId: lastEntryId,
    );
  }

  static Map<String, SessionInfo?> _readSessionInfos(List<String> paths) => {
    for (final path in paths) path: _parseSessionInfoFromFile(File(path)),
  };

  static SessionInfo? _parseSessionInfoFromFile(File file) {
    try {
      final lines = file.readAsLinesSync();
      if (lines.isEmpty) return null;

      final headerLine = lines.first.trim();
      final header = jsonDecode(headerLine) as Map<String, dynamic>;
      final id =
          (header['id'] as String?) ??
          _extractSessionIdFromFile(file) ??
          'unknown';
      var title = header['title'] as String?;
      final createdAt =
          DateTime.tryParse(header['timestamp'] as String? ?? '')?.toLocal() ??
          file.lastModifiedSync();
      var lastModified = file.lastModifiedSync();

      int messageCount = 0;
      int totalTokens = 0;
      String preview = '';
      String? firstUserPrompt;
      String? provider;
      String? modelId;

      for (var i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        Map<String, dynamic> entry;
        try {
          entry = jsonDecode(line) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }

        final entryTsStr = entry['timestamp'] as String?;
        if (entryTsStr != null) {
          final entryTs = DateTime.tryParse(entryTsStr)?.toLocal();
          if (entryTs != null && entryTs.isAfter(lastModified)) {
            lastModified = entryTs;
          }
        }

        final type = entry['type'] as String?;
        if (type == 'session_info') {
          title = entry['title'] as String? ?? title;
        } else if (type == 'model_change') {
          provider = entry['provider'] as String? ?? provider;
          modelId = entry['modelId'] as String? ?? modelId;
        } else if (type == 'message') {
          messageCount++;
          final msg = entry['message'] as Map<String, dynamic>?;
          if (msg != null) {
            final role = msg['role'] as String?;
            final content = _joinContentText(msg['content']);
            if (role == 'user') {
              firstUserPrompt ??= content;
              preview = content;
            } else if (role == 'assistant') {
              provider ??= msg['provider'] as String?;
              modelId ??= msg['modelId'] as String?;
              if (content.isNotEmpty) {
                preview = content;
              }
              final usage = msg['usage'] as Map<String, dynamic>?;
              if (usage != null) {
                totalTokens += (usage['totalTokens'] as num?)?.toInt() ?? 0;
              }
            }
          }
        }
      }

      if (title == null || title.trim().isEmpty) {
        if (firstUserPrompt != null && firstUserPrompt.trim().isNotEmpty) {
          final clean = firstUserPrompt.trim().replaceAll('\n', ' ');
          title = clean.length > 25 ? '${clean.substring(0, 25)}...' : clean;
        } else {
          title = messageCount == 0
              ? '新会话'
              : '会话 ${id.substring(0, min(8, id.length))}';
        }
      }

      if (preview.isEmpty) {
        preview = messageCount == 0 ? '空会话' : title;
      }

      return SessionInfo(
        id: id,
        filePath: file.path,
        title: title,
        createdAt: createdAt,
        lastModified: lastModified,
        messageCount: messageCount,
        preview: preview,
        provider: provider,
        modelId: modelId,
        totalTokens: totalTokens,
      );
    } catch (_) {
      return null;
    }
  }

  static const String kAttachmentsDirName = 'attachments';

  /// 超过此原始字节数的图片自动外置到 `attachments/<sha256>.<ext>`，
  /// 避免真实大图把 `.jsonl` 撑到数十 MB 并常驻内存；极小图片保持内联兼容。
  static const int kExternalAttachmentThresholdBytes = 8 * 1024;

  Map<String, dynamic> _encodeImagePart(String b64, String mimeType) {
    final baseDir = _baseDir;
    // Base64 长度约 4/3 倍原始字节，仅当超过阈值时外置落盘
    if (baseDir != null &&
        b64.length >= (kExternalAttachmentThresholdBytes * 4) ~/ 3) {
      final refName = _saveAttachmentSync(baseDir.path, b64, mimeType);
      if (refName != null) {
        return {
          'type': 'image',
          'mimeType': mimeType,
          'attachment': refName,
        };
      }
    }
    return {
      'type': 'image',
      'mimeType': mimeType,
      'data': b64,
    };
  }

  static String? _saveAttachmentSync(
    String baseDirPath,
    String b64,
    String mimeType,
  ) {
    try {
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      final hash = sha256.convert(bytes).toString();
      final ext = switch (mimeType.toLowerCase()) {
        'image/jpeg' => 'jpg',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'png',
      };
      final fileName = '$hash.$ext';
      final file = File(p.join(baseDirPath, kAttachmentsDirName, fileName));
      if (!file.existsSync()) {
        AtomicFileWriter.writeBytesSync(file, bytes);
      }
      return fileName;
    } catch (_) {
      return null;
    }
  }

  static String? _resolveAttachmentPath(
    String? attachmentName,
    String? baseDirPath,
  ) {
    if (attachmentName == null ||
        attachmentName.isEmpty ||
        baseDirPath == null ||
        baseDirPath.isEmpty) {
      return null;
    }
    // 严格防止路径穿越，只允许单段文件名
    if (p.basename(attachmentName) != attachmentName) return null;
    final fullPath = p.join(baseDirPath, kAttachmentsDirName, attachmentName);
    return File(fullPath).existsSync() ? fullPath : null;
  }

  /// 云同步导出时将外置 attachment 引用透明展开为标准 data Base64，
  /// 使 CloudSyncCodecs.processSessionImages 无缝按用户开关剥离或去重上传。
  static String _inlineExternalAttachmentsForExport(
    String jsonl,
    String baseDirPath,
  ) {
    if (!jsonl.contains('"attachment"')) return jsonl;
    final lines = jsonl.split('\n');
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.contains('"attachment"')) continue;
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('{')) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) continue;
        final msg = decoded['message'];
        if (msg is! Map<String, dynamic>) continue;
        final content = msg['content'];
        if (content is! List) continue;
        var lineChanged = false;
        for (final part in content) {
          if (part is! Map<String, dynamic>) continue;
          if (part['type'] != 'image') continue;
          final att = part['attachment'] as String?;
          final path = _resolveAttachmentPath(att, baseDirPath);
          if (path == null) continue;
          final bytes = File(path).readAsBytesSync();
          if (bytes.isEmpty) continue;
          part.remove('attachment');
          part['data'] = base64Encode(bytes);
          lineChanged = true;
        }
        if (lineChanged) {
          lines[i] = jsonEncode(decoded);
          changed = true;
        }
      } catch (_) {}
    }
    return changed ? lines.join('\n') : jsonl;
  }

  static AgentMessage? _parseMessageEntry(
    Map<String, dynamic> entry, {
    String? baseDirPath,
  }) {
    final msg = entry['message'] as Map<String, dynamic>?;
    if (msg == null) return null;

    final entryId = entry['id'] as String?;
    final fallbackId =
        msg['harnessMessageId'] as String? ??
        'restored_${entryId ?? _hexId(8)}';
    final epochMs = (msg['timestamp'] as num?)?.toInt();
    final createdAt = epochMs != null
        ? DateTime.fromMillisecondsSinceEpoch(epochMs)
        : DateTime.tryParse(entry['timestamp'] as String? ?? '');

    switch (msg['role'] as String?) {
      case 'user':
        // 用户消息: text 块拼接正文，image 块还原图片附件
        var userText = '';
        final restoredImages = <AgentMessageImage>[];
        final parts = msg['content'];
        if (parts is List) {
          for (final part in parts) {
            if (part is! Map<String, dynamic>) continue;
            switch (part['type'] as String?) {
              case 'text':
                userText += part['text'] as String? ?? '';
              case 'image':
                final attPath = _resolveAttachmentPath(
                  part['attachment'] as String?,
                  baseDirPath,
                );
                if (attPath != null) {
                  restoredImages.add(
                    AgentMessageImage(
                      base64: '',
                      mimeType: part['mimeType'] as String? ?? 'image/png',
                      filePath: attPath,
                    ),
                  );
                } else {
                  final restored = AgentMessageImage.fromJson(part);
                  if (restored.hasImage) {
                    restoredImages.add(restored);
                  }
                }
            }
          }
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.user,
          content: msg['content'] is String
              ? msg['content'] as String
              : userText,
          images: restoredImages,
          llmContext: msg['llmContext'] as String?,
          createdAt: createdAt,
        );

      case 'assistant':
        var thoughts = '';
        String? thoughtSignature;
        var content = '';
        TokenUsage? usage;
        final toolCalls = <ToolCall>[];
        final reasoningRecords = <ReasoningRecord>[];
        final parts = msg['content'];
        if (parts is List) {
          for (final part in parts) {
            if (part is! Map<String, dynamic>) continue;
            switch (part['type'] as String?) {
              case 'thinking':
                thoughts += part['thinking'] as String? ?? '';
                final sig = part['signature'] as String?;
                if (sig != null && sig.isNotEmpty) {
                  thoughtSignature = sig;
                }
              case 'text':
                content += part['text'] as String? ?? '';
              case 'reasoning':
                final record = ReasoningRecord.fromSessionJson(part);
                if (!record.isEmpty) reasoningRecords.add(record);
              case 'toolCall':
                final args = part['arguments'];
                final tcSig = part['thoughtSignature'] as String?;
                if (thoughtSignature == null &&
                    tcSig != null &&
                    tcSig.isNotEmpty) {
                  thoughtSignature = tcSig;
                }
                toolCalls.add(
                  ToolCall(
                    id: part['id'] as String? ?? _hexId(8),
                    name: part['name'] as String? ?? '',
                    arguments: args is Map<String, dynamic>
                        ? args
                        : <String, dynamic>{},
                    thoughtSignature: tcSig,
                  ),
                );
            }
          }
        }
        if (msg['usage'] != null) {
          usage = msg['api'] == 'openai-chat'
              ? TokenUsage.fromLegacyAppJson(msg['usage'])
              : TokenUsage.fromJson(msg['usage']);
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.assistant,
          replyNumber: msg['replyNumber'] as int?,
          content: content,
          thoughts: thoughts,
          thoughtSignature: thoughtSignature,
          reasoningRecords: reasoningRecords,
          toolCalls: toolCalls.isNotEmpty ? toolCalls : null,
          usage: usage,
          provider: msg['provider'] as String?,
          model: msg['model'] as String?,
          createdAt: createdAt,
        );

      case 'toolResult':
        // 正文 text 块 + 可选 image 内容块 (优先外置文件路径懒加载，兼容旧版内联 base64)
        String? toolImageBase64;
        String? toolImageFilePath;
        var toolImageMimeType = 'image/png';
        final toolContent = msg['content'];
        if (toolContent is List) {
          for (final part in toolContent) {
            if (part is Map<String, dynamic> && part['type'] == 'image') {
              final attPath = _resolveAttachmentPath(
                part['attachment'] as String?,
                baseDirPath,
              );
              if (attPath != null) {
                toolImageFilePath = attPath;
                toolImageBase64 = null;
                toolImageMimeType = part['mimeType'] as String? ?? 'image/png';
              } else {
                final rawData = part['data'] as String?;
                if (rawData != null &&
                    rawData.isNotEmpty &&
                    !rawData.startsWith('cloud_omitted_image://') &&
                    !rawData.startsWith('cloud_blob://') &&
                    !rawData.startsWith('cloud_blob_raw://')) {
                  toolImageBase64 = rawData;
                  toolImageMimeType = part['mimeType'] as String? ?? 'image/png';
                }
              }
            }
          }
        }
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.tool,
          content: _joinContentText(msg['content']),
          toolCallId: msg['toolCallId'] as String?,
          toolName: msg['toolName'] as String?,
          isError: msg['isError'] as bool? ?? false,
          imageBase64: toolImageBase64,
          imageFilePath: toolImageFilePath,
          imageMimeType: toolImageMimeType,
          createdAt: createdAt,
        );

      case 'system':
        return AgentMessage(
          id: fallbackId,
          role: AgentRole.system,
          content: _joinContentText(msg['content']),
          createdAt: createdAt,
        );

      default:
        return null;
    }
  }

  static String _joinContentText(dynamic content) {
    if (content is String) return content;
    if (content is List) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is Map<String, dynamic> && part['type'] == 'text') {
          buffer.write(part['text'] as String? ?? '');
        }
      }
      return buffer.toString();
    }
    return '';
  }

  Map<String, dynamic> _usageJson(TokenUsage? u) => {
    ...(u ?? const TokenUsage()).toJson(),
    'totalTokens': u?.total ?? 0,
    'cost': {
      'input': 0.0,
      'output': 0.0,
      'cacheRead': 0.0,
      'cacheWrite': 0.0,
      'total': 0.0,
    },
  };

  /// Pi 风格文件名时间戳: 2026-08-29T15-40-19-709Z
  String _formatFileTimestamp(DateTime utc) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${utc.year}-${two(utc.month)}-${two(utc.day)}'
        'T${two(utc.hour)}-${two(utc.minute)}-${two(utc.second)}-${three(utc.millisecond)}Z';
  }

  /// 8 位十六进制短 ID (Pi 条目 ID 风格)
  static String _hexId(int length) {
    const chars = '0123456789abcdef';
    return List.generate(
      length,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }

  /// 随机 UUID v4 形态字符串
  String _uuidV4() {
    final hex = _hexId(32);
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4${hex.substring(13, 16)}'
        '-a${hex.substring(17, 20)}-${hex.substring(20, 32)}';
  }
}
