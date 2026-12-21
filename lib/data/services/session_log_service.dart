import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/isolated_compute.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/types.dart';

part 'session_log_codec.dart';

/// 外置附件在云同步导出时的元信息（免 Base64 往返与提前内存缓冲）
typedef SessionExternalAttachmentMeta = ({
  String hash,
  int sizeBytes,
  String filePath,
  String ext,
  String mimeType,
});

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

  /// 孤儿附件回收独立后台队列：与 JSONL 写队列解耦，避免批量删会话后刷新列表被全盘扫描阻塞
  Future<void> _pruneQueue = Future.value();

  /// 将写操作串行排入 [_queue]，隔离单次 I/O 异常避免写队列永久毒化。
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// 将附件垃圾回收排入独立后台队列（互不并发，且不阻塞列表刷新/切会话）
  Future<T> _enqueuePrune<T>(Future<T> Function() action) {
    final next = _pruneQueue.then((_) => action());
    _pruneQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// 仅等待 JSONL 写入队列落盘（不等待后台孤儿附件 GC）
  Future<void> flushWrites() => _queue;

  /// 兼容内部别名
  Future<void> _flushWrites() => _queue;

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
      _enqueue(
        () => AtomicFileWriter.writeString(target, encoded),
      ).catchError((Object _) {}),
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
    return _SessionLogCodec._extractSessionIdFromFile(file);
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
    final resumed = await runIsolated(
      _SessionLogCodec._resumeLatestFile,
      dirPath,
    );
    if (resumed != null) {
      _currentFile = File(resumed.path);
      _lastEntryId = resumed.lastEntryId;
      _lastRecordedProvider = resumed.provider;
      _lastRecordedModelId = resumed.modelId;
      _lastRecordedThinkingLevel = resumed.thinkingLevel;
    }
  }

  /// 启动专用合并入口：仅启动一次后台 Isolate，优先接管上次选中的 [preferredSessionId]
  /// （若已不存在则回退最新会话文件），并一次性读取其完整快照与上下文状态。
  Future<({SessionSnapshot? snapshot, Map<String, Object?> contextState})>
  initAndLoadLatest({String? baseDir, String? preferredSessionId}) async {
    final dirPath = await resolveBaseDir(baseDir: baseDir);
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    _baseDir = dir;

    final epoch = ++_sessionLoadEpoch;
    final loaded = await runIsolated(_initAndLoadLatestTask, (
      directory: dirPath,
      preferredSessionId: preferredSessionId,
    ));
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
  _initAndLoadLatestTask(
    ({String directory, String? preferredSessionId}) task,
  ) {
    final preferred = task.preferredSessionId?.trim();
    final file = (preferred != null && preferred.isNotEmpty)
        ? (_findSessionInDirectory(task.directory, preferred) ??
              _latestSessionInDirectory(task.directory))
        : _latestSessionInDirectory(task.directory);
    if (file == null) return null;

    final snapshot = _SessionLogCodec._loadSnapshotFromFile(file);
    String? lastEntryId = snapshot?.lastEntryId;
    String? provider = snapshot?.provider;
    String? modelId = snapshot?.modelId;
    String? thinkingLevel = snapshot?.thinkingLevel;
    // 空会话（仅含 header / model_change）时 _SessionLogCodec._loadSnapshotFromFile 返回 null，回退读尾部元信息。
    if (snapshot == null) {
      final tail = _SessionLogCodec._tailMetaOfFile(file);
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
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogService',
        operation: 'loadContextState',
        error: error,
        stackTrace: stackTrace,
      );
    }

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

    final pendingAttachments =
        <
          ({
            Map<String, dynamic> part,
            String? base64,
            String? filePath,
            String mimeType,
          })
        >[];
    final msg = <String, dynamic>{
      'harnessMessageId': message.id,
      if (message.replyNumber != null) 'replyNumber': message.replyNumber,
    };
    switch (message.role) {
      case AgentRole.user:
        msg['role'] = 'user';
        // 用户消息内容块: text + 可选 image (按 SHA-256 异步外置至 attachments/ 避免阻塞 UI 与 JSONL 膨胀)
        final userParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
        ];
        for (final img in message.images) {
          userParts.add(
            _prepareImagePart(
              img.hasInlineBase64 ? img.base64 : null,
              img.filePath,
              img.mimeType,
              pendingAttachments,
            ),
          );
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
        // 工具结果附带的图片 (如查看画板图片工具) 异步外置到 attachments/，恢复时按路径懒加载零常驻内存
        final toolParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
          if (message.hasToolImage)
            _prepareImagePart(
              message.hasInlineImageBase64 ? message.imageBase64 : null,
              message.imageFilePath,
              message.imageMimeType,
              pendingAttachments,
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

    _appendEntry({
      'type': 'message',
      'message': msg,
    }, pendingAttachments: pendingAttachments);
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

  /// 等待所有排队的写入及后台附件清理落盘 (测试与退出前调用)
  Future<void> flush() async {
    await _queue;
    await _pruneQueue;
  }

  // ---------------------------------------------------------------------------
  // 会话管理 (List / Load / Create / Delete / Rename)
  // ---------------------------------------------------------------------------

  /// 列出所有已保存的会话信息，按最后修改时间倒序排列
  Future<List<SessionInfo>> listSessions() async {
    final dir = _baseDir;
    if (dir == null || !await dir.exists()) return [];

    await _flushWrites();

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
      final parsed = await Isolate.run(
        () => _SessionLogCodec._readSessionInfos(changed),
      );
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

    final snapshot = _SessionLogCodec._loadSnapshotFromFile(file);
    _adoptLoadedFile(file, snapshot);
    return snapshot;
  }

  /// 加载最新会话文件的快照 (消息列表 + 最终模型/思考强度状态)。
  /// 文件不存在或无可恢复消息时返回 null，但若文件存在仍接管为当前活跃文件以防串写。
  SessionSnapshot? loadLatestSession() {
    _sessionLoadEpoch++;
    if (_baseDir == null) return null;
    final file = _latestSessionFile();
    if (file == null) return null;

    final snapshot = _SessionLogCodec._loadSnapshotFromFile(file);
    _adoptLoadedFile(file, snapshot);
    return snapshot;
  }

  void _adoptLoadedFile(File file, SessionSnapshot? snapshot) {
    _currentFile = file;
    if (snapshot != null) {
      _lastEntryId = snapshot.lastEntryId;
      _lastRecordedProvider = snapshot.provider;
      _lastRecordedModelId = snapshot.modelId;
      _lastRecordedThinkingLevel = snapshot.thinkingLevel;
    } else {
      final tail = _SessionLogCodec._tailMetaOfFile(file);
      _lastEntryId = tail.lastEntryId;
      _lastRecordedProvider = tail.provider;
      _lastRecordedModelId = tail.modelId;
      _lastRecordedThinkingLevel = tail.thinkingLevel;
    }
  }

  Future<SessionSnapshot?> loadSessionAsync(String sessionId) =>
      _loadSessionAsync(sessionId);

  Future<SessionSnapshot?> loadLatestSessionAsync() => _loadSessionAsync(null);

  Future<SessionSnapshot?> _loadSessionAsync(String? sessionId) async {
    final directory = _baseDir?.path;
    if (directory == null) return null;
    final epoch = ++_sessionLoadEpoch;
    await _flushWrites();
    final loaded = await runIsolated(_readSessionTask, (
      directory: directory,
      sessionId: sessionId,
    ));
    if (epoch != _sessionLoadEpoch) return null;
    if (loaded.path != null) {
      _currentFile = File(loaded.path!);
      _lastEntryId = loaded.lastEntryId;
      _lastRecordedProvider = loaded.provider;
      _lastRecordedModelId = loaded.modelId;
      _lastRecordedThinkingLevel = loaded.thinkingLevel;
    }
    return loaded.snapshot;
  }

  static ({
    String? path,
    SessionSnapshot? snapshot,
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
  })
  _readSessionTask(({String directory, String? sessionId}) task) {
    final directory = task.directory, sessionId = task.sessionId;
    final file = sessionId == null
        ? _latestSessionInDirectory(directory)
        : _findSessionInDirectory(directory, sessionId);
    if (file == null) {
      return (
        path: null,
        snapshot: null,
        lastEntryId: null,
        provider: null,
        modelId: null,
        thinkingLevel: null,
      );
    }
    final snapshot = _SessionLogCodec._loadSnapshotFromFile(file);
    if (snapshot != null) {
      return (
        path: file.path,
        snapshot: snapshot,
        lastEntryId: snapshot.lastEntryId,
        provider: snapshot.provider,
        modelId: snapshot.modelId,
        thinkingLevel: snapshot.thinkingLevel,
      );
    }
    final tail = _SessionLogCodec._tailMetaOfFile(file);
    return (
      path: file.path,
      snapshot: null,
      lastEntryId: tail.lastEntryId,
      provider: tail.provider,
      modelId: tail.modelId,
      thinkingLevel: tail.thinkingLevel,
    );
  }

  /// 创建一个全新的会话文件并设为当前活跃会话
  Future<SessionInfo> createSession({String? title}) async {
    if (_baseDir == null) {
      throw StateError('SessionLogService 未初始化');
    }
    _sessionLoadEpoch++;
    await _flushWrites();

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
  Future<bool> deleteSession(String sessionId) async =>
      (await deleteSessions([sessionId])) > 0;

  /// 单次目录扫描批量删除多个会话及其附属文件，并在后台合并执行至多一次孤儿附件回收。
  /// 相比逐条调用 [deleteSession]，彻底消除 `O(N²)` 重复全盘扫描与逐条 Isolate 排队。
  Future<int> deleteSessions(Iterable<String> sessionIds) async {
    final basePath = _baseDir?.path;
    if (basePath == null) return 0;
    final ids = {
      for (final raw in sessionIds)
        if (raw.trim().isNotEmpty) raw.trim(),
    };
    if (ids.isEmpty) return 0;

    _sessionLoadEpoch++;
    await _flushWrites();

    final result = await runIsolated(_deleteSessionsInDir, (
      directory: basePath,
      sessionIds: ids.toList(growable: false),
    ));

    if (result.deletedPaths.isEmpty) return 0;

    final deletedSet = result.deletedPaths.toSet();
    for (final path in deletedSet) {
      _sessionInfoCache.remove(path);
    }
    if (_currentFile != null && deletedSet.contains(_currentFile!.path)) {
      _currentFile = null;
      _lastEntryId = null;
      _lastRecordedProvider = null;
      _lastRecordedModelId = null;
      _lastRecordedThinkingLevel = null;
    }

    if (result.hasAttachments) {
      unawaited(
        _enqueuePrune(
          () => runIsolated(
            _SessionLogCodec._pruneOrphanedAttachmentsInDir,
            basePath,
          ),
        ).catchError((Object _) => 0),
      );
    }
    return result.deletedPaths.length;
  }

  static ({List<String> deletedPaths, bool hasAttachments})
  _deleteSessionsInDir(({String directory, List<String> sessionIds}) task) {
    final dir = Directory(task.directory);
    if (!dir.existsSync()) {
      return (deletedPaths: const [], hasAttachments: false);
    }
    final targetIds = task.sessionIds.toSet();
    final deletedPaths = <String>[];

    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
        final id = _SessionLogCodec._extractSessionIdFromFile(entity);
        if (id == null || !targetIds.contains(id)) continue;
        try {
          entity.deleteSync();
          deletedPaths.add(entity.path);
          for (final suffix in [
            '.context.json',
            '.context.json.tmp',
            '.sync.tmp',
          ]) {
            final sidecar = File('${entity.path}$suffix');
            if (sidecar.existsSync()) {
              try {
                sidecar.deleteSync();
              } catch (_) {}
            }
          }
        } catch (_) {}
      }
    } catch (_) {}

    return (
      deletedPaths: deletedPaths,
      hasAttachments:
          deletedPaths.isNotEmpty && _hasAttachmentFiles(task.directory),
    );
  }

  /// 清理 `attachments/` 中不再被任何现存会话 `.jsonl` 引用的孤儿图片文件
  Future<int> pruneOrphanedAttachments() async {
    final basePath = _baseDir?.path;
    if (basePath == null || !_hasAttachmentFiles(basePath)) return 0;
    await _flushWrites();
    return _enqueuePrune(
      () => runIsolated(
        _SessionLogCodec._pruneOrphanedAttachmentsInDir,
        basePath,
      ),
    ).catchError((Object _) => 0);
  }

  /// 清理会话目录中历史异常中断残留的 `.tmp` 临时文件（含 `.context.json.tmp` / `.sync.tmp` / 原子写入残留）
  Future<int> cleanupStaleTempFiles({
    Duration minAge = const Duration(minutes: 5),
  }) async {
    final dir = _baseDir;
    if (dir == null || !dir.existsSync()) return 0;
    final cutoff = DateTime.now().subtract(minAge);
    var removed = 0;
    try {
      for (final targetDir in [
        dir,
        Directory(p.join(dir.path, kAttachmentsDirName)),
      ]) {
        if (!await targetDir.exists()) continue;
        await for (final entity in targetDir.list(followLinks: false)) {
          if (entity is! File) continue;
          if (!entity.path.endsWith('.tmp')) continue;
          try {
            final stat = await entity.stat();
            if (minAge > Duration.zero && stat.modified.isAfter(cutoff)) {
              continue;
            }
            await entity.delete();
            removed++;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return removed;
  }

  static bool _hasAttachmentFiles(String baseDirPath) {
    final attDir = Directory(p.join(baseDirPath, kAttachmentsDirName));
    if (!attDir.existsSync()) return false;
    try {
      for (final entity in attDir.listSync(followLinks: false)) {
        if (entity is File) return true;
      }
    } catch (_) {}
    return false;
  }

  /// 导出测试可观测计数：仅用于单测验证未变更会话零读盘 / 零目录重扫 / 零附件读取
  /// （仅在启用 assert 的调试/测试环境下递增，Release 构建中零开销）
  @visibleForTesting
  static int debugExportReadCount = 0;
  @visibleForTesting
  static int debugDirectoryScanCount = 0;
  @visibleForTesting
  static int debugAttachmentReadCount = 0;

  /// 导出指定会话的原始 JSONL 与可选上下文检查点（供云同步使用）
  ///
  /// - 传入 [filePath] 时直接打开对应文件，跳过 O(S^2) 目录重扫；
  /// - [includeImages] 为 false 时直接以省略占位符替换外置附件，零附件读盘；
  /// - 传入 [externalAttachmentsOut] 且 [includeImages] 为 true 时直接对原文件字节求 SHA-256，
  ///   写入 `cloud_blob_raw://<hash>/<mime>`，彻底消除 Base64 编码再解码往返。
  Future<
    ({String fileName, String jsonl, String? contextJson, DateTime modifiedAt})?
  >
  exportSessionFiles(
    String sessionId, {
    String? filePath,
    bool includeImages = true,
    List<SessionExternalAttachmentMeta>? externalAttachmentsOut,
  }) async {
    if (_baseDir == null) return null;
    await _flushWrites();
    final File? file = (filePath != null && filePath.isNotEmpty)
        ? File(filePath)
        : _findSessionFileById(sessionId);
    if (file == null || !file.existsSync()) return null;
    final stat = await file.stat();
    final rawJsonl = await file.readAsString();
    assert(() {
      debugExportReadCount++;
      return true;
    }());
    final jsonl = _SessionLogCodec._inlineExternalAttachmentsForExport(
      rawJsonl,
      _baseDir!.path,
      includeImages: includeImages,
      externalAttachmentsOut: externalAttachmentsOut,
    );
    final ctxFile = File('${file.path}.context.json');
    String? ctxJson;
    if (ctxFile.existsSync()) {
      try {
        ctxJson = await ctxFile.readAsString();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionLogService',
          operation: 'readContextJsonForExport',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return (
      fileName: p.basename(file.path),
      jsonl: jsonl,
      contextJson: ctxJson,
      modifiedAt: stat.modified.toUtc(),
    );
  }

  /// 合法会话 ID 仅允许单个安全文件名段（拒绝路径分隔符、`.`、`..` 及空串）。
  static final RegExp validSessionIdPattern = RegExp(r'^[a-zA-Z0-9._-]+$');

  static bool isValidSessionId(String sessionId) {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty ||
        trimmed != sessionId ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      return false;
    }
    return validSessionIdPattern.hasMatch(trimmed);
  }

  /// 写入从云端同步下来的会话 JSONL 与上下文检查点（安全净化文件名并严格约束目录边界）
  Future<void> importSessionFiles({
    required String sessionId,
    required String fileName,
    required String jsonlContent,
    String? contextJsonContent,
  }) async {
    if (!isValidSessionId(sessionId)) {
      throw ArgumentError.value(
        sessionId,
        'sessionId',
        'Invalid session ID: must be a single safe filename segment.',
      );
    }
    final dir = _baseDir;
    if (dir == null) return;
    await _flushWrites();
    await _enqueue(() async {
      final canonicalBase = p.canonicalize(dir.path);
      final existing = _findSessionFileById(sessionId);
      final normalizedFileName = fileName.replaceAll('\\', '/');
      final safeBase = p
          .basename(normalizedFileName)
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final candidateName =
          safeBase.endsWith('.jsonl') &&
              safeBase.contains(sessionId) &&
              !safeBase.contains('..')
          ? safeBase
          : '${_formatFileTimestamp(DateTime.now().toUtc())}_$sessionId.jsonl';
      final resolvedName = p.basename(candidateName);
      final target = existing ?? File(p.join(canonicalBase, resolvedName));
      final canonicalTarget = p.canonicalize(target.path);
      if (!p.isWithin(canonicalBase, canonicalTarget)) {
        throw ArgumentError.value(
          fileName,
          'fileName',
          'Resolved session path escapes base directory.',
        );
      }

      final ctxFile = File('${target.path}.context.json');
      final canonicalCtx = p.canonicalize(ctxFile.path);
      if (!p.isWithin(canonicalBase, canonicalCtx)) {
        throw ArgumentError.value(
          fileName,
          'fileName',
          'Resolved session context path escapes base directory.',
        );
      }

      await AtomicFileWriter.writeString(target, jsonlContent);
      _sessionInfoCache.remove(target.path);

      if (contextJsonContent != null && contextJsonContent.trim().isNotEmpty) {
        await AtomicFileWriter.writeString(ctxFile, contextJsonContent);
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
    await _flushWrites();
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
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogService',
        operation: 'renameSessionFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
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

  void _appendEntry(
    Map<String, dynamic> entry, {
    List<
          ({
            Map<String, dynamic> part,
            String? base64,
            String? filePath,
            String mimeType,
          })
        >
        pendingAttachments =
        const [],
  }) {
    final file = _currentFile;
    if (file == null) return;
    final id = _hexId(8);
    entry['id'] = id;
    entry['parentId'] = _lastEntryId;
    entry['timestamp'] = DateTime.now().toUtc().toIso8601String();
    _lastEntryId = id;

    if (pendingAttachments.isEmpty) {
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
      return;
    }

    final baseDirPath = _baseDir?.path;
    final items = [
      for (final p in pendingAttachments)
        (base64: p.base64, filePath: p.filePath, mimeType: p.mimeType),
    ];
    unawaited(
      _enqueue(() async {
        if (baseDirPath != null) {
          final saved = await runIsolated(
            _SessionLogCodec._saveAttachmentsBatch,
            (baseDirPath: baseDirPath, items: items),
          );
          for (var i = 0; i < pendingAttachments.length; i++) {
            final res = saved[i];
            final part = pendingAttachments[i].part;
            if (res.attachment != null) {
              part['attachment'] = res.attachment;
            } else {
              part['data'] =
                  res.fallbackData ?? pendingAttachments[i].base64 ?? '';
            }
          }
        } else {
          for (final p in pendingAttachments) {
            p.part['data'] = p.base64 ?? '';
          }
        }
        final line = jsonEncode(entry);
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
    assert(() {
      debugDirectoryScanCount++;
      return true;
    }());
    final files = dir.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.jsonl'),
    );
    for (final f in files) {
      final id = _SessionLogCodec._extractSessionIdFromFile(f);
      if (id == sessionId) return f;
    }
    return null;
  }

  static const String kAttachmentsDirName = 'attachments';

  /// 超过此原始字节数的图片自动外置到 `attachments/<sha256>.<ext>`，
  /// 避免真实大图把 `.jsonl` 撑到数十 MB 并常驻内存；极小图片保持内联兼容。
  static const int kExternalAttachmentThresholdBytes = 8 * 1024;

  /// 准备图片内容块：小图 (<8 KiB) 直接内联；大图或外置文件推迟到串行写队列后台 isolate 落盘。
  Map<String, dynamic> _prepareImagePart(
    String? inlineBase64,
    String? filePath,
    String mimeType,
    List<
      ({
        Map<String, dynamic> part,
        String? base64,
        String? filePath,
        String mimeType,
      })
    >
    pendingAttachments,
  ) {
    final baseDir = _baseDir;
    if (inlineBase64 != null && inlineBase64.isNotEmpty) {
      // Base64 长度约 4/3 倍原始字节，仅当超过阈值时异步外置落盘
      if (baseDir != null &&
          inlineBase64.length >= (kExternalAttachmentThresholdBytes * 4) ~/ 3) {
        final part = <String, dynamic>{'type': 'image', 'mimeType': mimeType};
        pendingAttachments.add((
          part: part,
          base64: inlineBase64,
          filePath: null,
          mimeType: mimeType,
        ));
        return part;
      }
      return {'type': 'image', 'mimeType': mimeType, 'data': inlineBase64};
    }
    if (filePath != null && filePath.isNotEmpty && baseDir != null) {
      final part = <String, dynamic>{'type': 'image', 'mimeType': mimeType};
      pendingAttachments.add((
        part: part,
        base64: null,
        filePath: filePath,
        mimeType: mimeType,
      ));
      return part;
    }
    return {'type': 'image', 'mimeType': mimeType, 'data': ''};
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
