import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/session_attachment_gc.dart';
import 'package:novelai_harness/data/services/session_log_store.dart';
import 'package:novelai_harness/data/services/session_message_serializer.dart';
import 'package:novelai_harness/data/services/session_transfer_helper.dart';
import 'package:path/path.dart' as p;

export 'package:novelai_harness/data/models/session_models.dart';

part 'session_log_codec.dart';

/// 按 Pi 官方会话格式 (session-format.md, version 3) 记录对话历史的 JSONL 服务。
///
/// 格式要点：
/// - 首行 session 头：{"type":"session","version":3,"id":uuid,"timestamp":ISO,"cwd":...,"title":...}
/// - 消息条目：{"type":"message","id":"8hex","parentId":"8hex|null","timestamp":ISO,"message":{...}}
/// - assistant 消息 content 为内容块数组：thinking / toolCall / text
/// - tool 消息映射为 role=toolResult，携带 toolCallId / toolName / isError
/// - 另支持 model_change / thinking_level_change / session_info 条目
/// - 条目通过 id/parentId 形成树链：回溯/编辑不再截断文件，而是移动「叶子」指针，
///   之后追加的条目挂到新叶子下形成兄弟分支，同一父节点下的多个版本可随时切换；
///   当前叶子持久化在 `<会话>.context.json` 的保留键 [kSessionLeafEntryIdKey] 中
class SessionLogService implements SessionRecorder {
  static const int _sessionVersion = 3;
  static const String kAttachmentsDirName =
      SessionAttachmentGc.attachmentsDirName;
  static const int kExternalAttachmentThresholdBytes =
      SessionMessageSerializer.externalAttachmentThresholdBytes;

  /// 合法会话 ID 仅允许单个安全文件名段（拒绝路径分隔符、`.`、`..` 及空串）。
  static final RegExp validSessionIdPattern =
      SessionTransferHelper.validSessionIdPattern;

  static bool isValidSessionId(String sessionId) =>
      SessionTransferHelper.isValidSessionId(sessionId);

  /// 导出测试可观测计数：仅用于单测验证未变更会话零读盘 / 零目录重扫 / 零附件读取
  /// （仅在启用 assert 的调试/测试环境下递增，Release 构建中零开销）
  @visibleForTesting
  static int debugExportReadCount = 0;
  @visibleForTesting
  static int debugDirectoryScanCount = 0;
  @visibleForTesting
  static int debugAttachmentReadCount = 0;

  Directory? _baseDir;
  File? _currentFile;
  String? _lastEntryId;

  /// 当前会话文件内全部条目的树形元信息（与 [_lastEntryId] 叶子共同描述活跃路径）
  List<SessionEntryMeta> _entries = const [];
  String? _lastRecordedProvider;
  String? _lastRecordedModelId;
  String? _lastRecordedThinkingLevel;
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

  void _enqueueFireAndForget(Future<void> Function() action) =>
      unawaited(_enqueue(action).catchError((Object _) {}));

  Future<int> _runPruneInDir(String basePath) => _enqueuePrune(
    () => runIsolated(
      SessionAttachmentGc.pruneOrphanedAttachmentsInDir,
      basePath,
    ),
  ).catchError((Object _) => 0);

  /// 仅等待 JSONL 写入队列落盘（不等待后台孤儿附件 GC）
  Future<void> flushWrites() => _queue;

  /// 兼容内部别名
  Future<void> _flushWrites() => _queue;

  /// 列表只缓存轻量元数据；文件大小/修改时间变化时才重新解析。
  final SessionDirectoryIndex _directoryIndex = SessionDirectoryIndex();

  bool get isInitialized => _baseDir != null;

  /// 请求上下文检查点与会话同目录存储，不改写原始 JSONL 历史；
  /// 同时合并写入当前叶子指针，使分支位置随检查点一起持久化与云同步。
  void saveContextState(Map<String, Object?> state) {
    final file = _currentFile;
    if (file == null) return;
    final target = File('${file.path}.context.json');
    final merged = Map<String, Object?>.from(
      SessionLogStore.stripLeafEntryId(state),
    );
    final leaf = _persistedLeafValue();
    if (leaf != null) {
      merged[kSessionLeafEntryIdKey] = leaf;
    }
    final encoded = jsonEncode(merged);
    _enqueueFireAndForget(() => AtomicFileWriter.writeString(target, encoded));
  }

  /// 读取上下文检查点本体（剥离 Harness 不可见的叶子指针键）
  Map<String, Object?> loadContextState() => SessionLogStore.stripLeafEntryId(
    SessionLogStore.readContextStateSync(_currentFile),
  );

  /// 仅把当前叶子指针写回检查点文件（保留 Harness 已写入的其他状态）
  void _persistLeafPointer() {
    final file = _currentFile;
    if (file == null) return;
    final leaf = _persistedLeafValue();
    _enqueueFireAndForget(
      () async => SessionLogStore.writeContextStateWithLeaf(
        file,
        SessionLogStore.readContextStateSync(file),
        leaf,
      ),
    );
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
  static Future<String> resolveBaseDir({String? baseDir}) =>
      SessionLogStore.resolveBaseDir(baseDir: baseDir);

  void _setActiveSession(
    File? file, [
    String? lastEntryId,
    String? provider,
    String? modelId,
    String? thinkingLevel,
    List<SessionEntryMeta> entries = const [],
  ]) {
    _currentFile = file;
    _lastEntryId = lastEntryId;
    _lastRecordedProvider = provider;
    _lastRecordedModelId = modelId;
    _lastRecordedThinkingLevel = thinkingLevel;
    _entries = entries;
  }

  /// 初始化：解析会话根目录并接管最新会话文件 (续接模式，类似 pi --continue)。
  /// 测试可通过 [baseDir] 注入临时目录。
  Future<void> init({String? baseDir}) async {
    final dir = await SessionLogStore.ensureBaseDir(baseDir: baseDir);
    _baseDir = dir;

    final r = await runIsolated(_SessionLogCodec._resumeLatestFile, dir.path);
    if (r != null) {
      _setActiveSession(
        File(r.path),
        r.lastEntryId,
        r.provider,
        r.modelId,
        r.thinkingLevel,
      );
    }
  }

  /// 启动专用合并入口：仅启动一次后台 Isolate，优先接管上次选中的 [preferredSessionId]
  /// （若已不存在则回退最新会话文件），并一次性读取其完整快照与上下文状态。
  Future<({SessionSnapshot? snapshot, Map<String, Object?> contextState})>
  initAndLoadLatest({String? baseDir, String? preferredSessionId}) async {
    final dir = await SessionLogStore.ensureBaseDir(baseDir: baseDir);
    _baseDir = dir;

    final epoch = ++_sessionLoadEpoch;
    final loaded = await runIsolated(_SessionLogCodec._initAndLoadLatestTask, (
      directory: dir.path,
      preferredSessionId: preferredSessionId,
    ));
    if (epoch != _sessionLoadEpoch || loaded == null) {
      return (snapshot: null, contextState: const <String, Object?>{});
    }

    _setActiveSession(
      File(loaded.path),
      loaded.lastEntryId,
      loaded.provider,
      loaded.modelId,
      loaded.thinkingLevel,
      loaded.metas,
    );
    return (snapshot: loaded.snapshot, contextState: loaded.contextState);
  }

  // ---------------------------------------------------------------------------
  // SessionRecorder 实现
  // ---------------------------------------------------------------------------

  @override
  void recordMessage(
    AgentMessage message, {
    String? provider,
    String? model,
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  }) {
    if (_baseDir == null) return;
    _ensureSession();

    final encoded = SessionMessageSerializer.encodeMessage(
      message,
      hasBaseDir: _baseDir != null,
      provider: provider,
      model: model,
    );
    if (encoded == null) return;

    _appendEntry(
      {'type': 'message', 'message': encoded.payload},
      pendingAttachments: encoded.pendingAttachments,
      onAttachmentsExternalized: onAttachmentsExternalized,
    );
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
    _setActiveSession(null);
    // 立即创建新的空会话文件 (写入头)，保证 /clear 后重启不会误恢复旧会话
    _ensureSession();
  }

  /// 非破坏性回溯：不删除任何条目，只把叶子指针移到活跃路径上第 [keepCount] 条消息，
  /// 之后的追加会挂到该叶子下形成兄弟分支（见 [SessionLogService] 类注释）。
  @override
  void rewindToMessageCount(int keepCount) {
    final path = activePathEntries;
    if (path.isEmpty) return;
    if (keepCount <= 0) {
      // 保留 0 条消息：叶子显式移到根之前（新条目将成为新的根）
      _applyLeaf(null);
      return;
    }
    final leaf = _leafForMessageCount(keepCount);
    if (leaf == null) return;
    _applyLeaf(leaf);
  }

  /// 活跃路径上第 [count] 条消息（1-based；0 表示首条消息之前）对应的叶子条目 ID。
  String? _leafForMessageCount(int count) {
    final path = activePathEntries;
    if (count <= 0) {
      // 保留 0 条消息：叶子落在根消息的父条目上（通常为 null，即新条目成为新的根）
      return path.isEmpty ? null : path.first.parentId;
    }
    var seen = 0;
    for (final meta in path) {
      if (meta.isMessage) {
        seen++;
        if (seen == count) return meta.id;
      }
    }
    return path.isEmpty ? null : path.last.id;
  }

  /// 当前活跃路径（根 → 叶子）上的全部条目元信息
  List<SessionEntryMeta> get activePathEntries {
    final byId = <String, SessionEntryMeta>{
      for (final e in _entries)
        if (e.id.isNotEmpty) e.id: e,
    };
    // 叶子为 null 表示显式位于根之前（或文件尚无条目），活跃路径为空
    final leaf = _lastEntryId;
    final reversed = <SessionEntryMeta>[];
    final seen = <String>{};
    String? cursor = leaf;
    while (cursor != null && seen.add(cursor)) {
      final meta = byId[cursor];
      if (meta == null) break;
      reversed.add(meta);
      cursor = meta.parentId;
    }
    return reversed.reversed.toList(growable: false);
  }

  /// 叶子的持久化值：null 表示文件内尚无条目（无需记录）；
  /// 空串表示叶子被显式移到根之前（编辑首条消息后尚未发送），重启后不得回退到文件末尾。
  String? _persistedLeafValue() {
    final leaf = _lastEntryId;
    if (leaf != null && leaf.isNotEmpty) return leaf;
    return _entries.any((e) => e.id.isNotEmpty) ? '' : null;
  }

  void _applyLeaf(String? leafEntryId) {
    _lastEntryId = leafEntryId;
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;
    _persistLeafPointer();
  }

  /// 第 [messageIndex] 条活跃消息（与 Harness 消息列表下标对齐）的分支信息；
  /// 下标越界时返回 null。
  SessionBranchInfo? branchInfoForMessage(int messageIndex) {
    final path = activePathEntries;
    SessionEntryMeta? target;
    var seen = -1;
    for (final meta in path) {
      if (!meta.isMessage) continue;
      seen++;
      if (seen == messageIndex) {
        target = meta;
        break;
      }
    }
    final targetEntry = target;
    if (targetEntry == null) return null;
    final parentId = targetEntry.parentId;
    final siblings = _entries
        .where((e) => e.isMessage && e.parentId == parentId)
        .toList(growable: false);
    return SessionBranchInfo(
      entryId: targetEntry.id,
      siblingEntryIds: [for (final s in siblings) s.id],
      siblingPreviews: [for (final s in siblings) s.preview],
      index: siblings.indexWhere((s) => s.id == targetEntry.id),
    );
  }

  /// 第 [messageIndex] 条活跃消息对应的 JSONL 条目 ID（供分叉使用）
  String? entryIdForMessage(int messageIndex) =>
      branchInfoForMessage(messageIndex)?.entryId;

  /// 切换到 [entryId] 所在的分支：叶子移动到该条目子树中最靠后的一条路径末端
  /// （每一层取文件中最后出现的子条目，即最近一次使用的那条路径）。
  /// 返回新叶子 ID；条目不存在时返回 null。
  String? switchLeafToEntry(String entryId) {
    final byId = <String, SessionEntryMeta>{
      for (final e in _entries)
        if (e.id.isNotEmpty) e.id: e,
    };
    if (!byId.containsKey(entryId)) return null;
    final childrenByParent = <String, List<SessionEntryMeta>>{};
    for (final e in _entries) {
      final parent = e.parentId;
      if (parent != null && e.id.isNotEmpty) {
        childrenByParent.putIfAbsent(parent, () => []).add(e);
      }
    }
    var leaf = entryId;
    final visited = <String>{};
    while (visited.add(leaf)) {
      final children = childrenByParent[leaf];
      if (children == null || children.isEmpty) break;
      leaf = children.last.id;
    }
    _applyLeaf(leaf);
    return leaf;
  }

  /// 以当前会话活跃路径上第 [messageIndex] 条消息为终点分叉出一个独立新会话
  /// （Pi `/fork` 语义：复制根到该条目的全部条目，新文件头 `parentSession` 指向来源会话），
  /// 并把新会话设为当前活跃会话。返回新会话 ID；条目不存在时返回 null。
  Future<String?> forkSessionFromMessage(
    int messageIndex, {
    String? title,
  }) async {
    final entryId = entryIdForMessage(messageIndex);
    final source = _currentFile;
    final directory = _baseDir?.path;
    if (entryId == null || source == null || directory == null) return null;
    await _flushWrites();
    final created = await runIsolated(_SessionLogCodec._forkSessionTask, (
      directory: directory,
      sourcePath: source.path,
      leafEntryId: entryId,
      title: title,
    ));
    if (created == null) return null;
    _sessionLoadEpoch++;
    _setActiveSession(
      File(created.path),
      entryId,
      _lastRecordedProvider,
      _lastRecordedModelId,
      _lastRecordedThinkingLevel,
      created.metas,
    );
    _persistLeafPointer();
    return created.sessionId;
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
    return _directoryIndex.listSessions(
      dir: dir,
      activeFilePath: _currentFile?.path,
      parseSessionInfos: _SessionLogCodec._readSessionInfos,
    );
  }

  /// 切换并加载指定 sessionId 的会话快照
  SessionSnapshot? loadSession(String sessionId) {
    _sessionLoadEpoch++;
    if (_baseDir == null) return null;
    final file = _findSessionFileById(sessionId);
    if (file == null) return null;

    final loaded = _SessionLogCodec._loadSessionFile(
      file,
      preferredLeafEntryId: _lastEntryId,
    );
    _adoptLoadedFile(file, loaded.snapshot, loaded.metas);
    return loaded.snapshot;
  }

  /// 加载最新会话文件的快照 (消息列表 + 最终模型/思考强度状态)。
  /// 文件不存在或无可恢复消息时返回 null，但若文件存在仍接管为当前活跃文件以防串写。
  SessionSnapshot? loadLatestSession() {
    _sessionLoadEpoch++;
    if (_baseDir == null) return null;
    final file = _latestSessionFile();
    if (file == null) return null;

    final loaded = _SessionLogCodec._loadSessionFile(
      file,
      preferredLeafEntryId: file.path == _currentFile?.path
          ? _lastEntryId
          : null,
    );
    _adoptLoadedFile(file, loaded.snapshot, loaded.metas);
    return loaded.snapshot;
  }

  void _adoptLoadedFile(
    File file,
    SessionSnapshot? snapshot,
    List<SessionEntryMeta> metas,
  ) {
    if (snapshot != null) {
      _setActiveSession(
        file,
        snapshot.lastEntryId,
        snapshot.provider,
        snapshot.modelId,
        snapshot.thinkingLevel,
        metas,
      );
      return;
    }
    final tail = _SessionLogCodec._tailMetaOfFile(file);
    _setActiveSession(
      file,
      tail.lastEntryId,
      tail.provider,
      tail.modelId,
      tail.thinkingLevel,
      metas,
    );
  }

  Future<SessionSnapshot?> loadSessionAsync(String sessionId) =>
      _loadSessionAsync(sessionId);

  Future<SessionSnapshot?> loadLatestSessionAsync() => _loadSessionAsync(null);

  Future<SessionSnapshot?> _loadSessionAsync(String? sessionId) async {
    final directory = _baseDir?.path;
    if (directory == null) return null;
    final epoch = ++_sessionLoadEpoch;
    await _flushWrites();
    final loaded = await runIsolated(_SessionLogCodec._readSessionTask, (
      directory: directory,
      sessionId: sessionId,
    ));
    if (epoch != _sessionLoadEpoch) return null;
    if (loaded.path != null) {
      _setActiveSession(
        File(loaded.path!),
        loaded.lastEntryId,
        loaded.provider,
        loaded.modelId,
        loaded.thinkingLevel,
        loaded.metas,
      );
    }
    return loaded.snapshot;
  }

  /// 创建一个全新的会话文件并设为当前活跃会话
  Future<SessionInfo> createSession({String? title}) async {
    final baseDir = _baseDir;
    if (baseDir == null) {
      throw StateError('SessionLogService 未初始化');
    }
    _sessionLoadEpoch++;
    await _flushWrites();

    final created = SessionLogStore.createSessionFileSync(
      baseDir: baseDir,
      sessionVersion: _sessionVersion,
      title: title,
    );
    _setActiveSession(created.file);
    return created.info;
  }

  /// 删除指定 sessionId 的会话文件
  Future<bool> deleteSession(String sessionId) async =>
      (await deleteSessions([sessionId])) > 0;

  /// 单次目录扫描批量删除多个会话及其附属文件，并在后台合并执行至多一次孤儿附件回收。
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

    final result = await runIsolated(SessionAttachmentGc.deleteSessionsInDir, (
      directory: basePath,
      sessionIds: ids.toList(growable: false),
    ));

    if (result.deletedPaths.isEmpty) return 0;

    final deletedSet = result.deletedPaths.toSet();
    _directoryIndex.removeAll(deletedSet);
    if (_currentFile != null && deletedSet.contains(_currentFile!.path)) {
      _setActiveSession(null);
    }

    if (result.hasAttachments) {
      unawaited(_runPruneInDir(basePath));
    }
    return result.deletedPaths.length;
  }

  /// 清理 `attachments/` 中不再被任何现存会话 `.jsonl` 引用的孤儿图片文件
  Future<int> pruneOrphanedAttachments() async {
    final basePath = _baseDir?.path;
    if (basePath == null || !SessionAttachmentGc.hasAttachmentFiles(basePath)) {
      return 0;
    }
    await _flushWrites();
    return _runPruneInDir(basePath);
  }

  /// 清理会话目录中历史异常中断残留的 `.tmp` 临时文件（含 `.context.json.tmp` / `.sync.tmp` / 原子写入残留）
  Future<int> cleanupStaleTempFiles({
    Duration minAge = const Duration(minutes: 5),
  }) async {
    final dir = _baseDir;
    if (dir == null) return 0;
    return SessionAttachmentGc.cleanupStaleTempFiles(dir, minAge: minAge);
  }

  /// 导出指定会话的原始 JSONL 与可选上下文检查点（供云同步使用）
  Future<
    ({String fileName, String jsonl, String? contextJson, DateTime modifiedAt})?
  >
  exportSessionFiles(
    String sessionId, {
    String? filePath,
    bool includeImages = true,
    List<SessionExternalAttachmentMeta>? externalAttachmentsOut,
  }) async {
    final baseDir = _baseDir;
    if (baseDir == null) return null;
    await _flushWrites();
    final File? file = (filePath != null && filePath.isNotEmpty)
        ? File(filePath)
        : _findSessionFileById(sessionId);
    if (file == null) return null;
    return SessionTransferHelper.exportSessionFile(
      file: file,
      baseDirPath: baseDir.path,
      includeImages: includeImages,
      externalAttachmentsOut: externalAttachmentsOut,
      onExportRead: () {
        assert((debugExportReadCount++) >= 0);
      },
      onAttachmentRead: () {
        assert((debugAttachmentReadCount++) >= 0);
      },
    );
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
      final writtenPath = await SessionTransferHelper.writeImportedSessionFiles(
        baseDir: dir,
        existingFile: _findSessionFileById(sessionId),
        sessionId: sessionId,
        fileName: fileName,
        jsonlContent: jsonlContent,
        contextJsonContent: contextJsonContent,
      );
      _directoryIndex.remove(writtenPath);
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
      await runIsolated(_SessionLogCodec._renameSessionFile, (
        path: path,
        title: trimmedTitle,
      ));
      _directoryIndex.remove(path);
    });
  }

  static String? _findSessionPath(
    ({String directory, String sessionId}) task,
  ) => _findSessionInDirectory(task.directory, task.sessionId)?.path;

  // ---------------------------------------------------------------------------
  // 内部写入与文件定位
  // ---------------------------------------------------------------------------

  void _ensureSession() {
    if (_currentFile != null) return;
    final prepared = SessionLogStore.prepareNewSessionHeader(
      baseDir: _baseDir!,
      sessionVersion: _sessionVersion,
    );
    _setActiveSession(prepared.file);
    _enqueueFireAndForget(
      () => SessionLogStore.writeSingleLine(
        prepared.file,
        prepared.headerJson,
        mode: FileMode.writeOnly,
      ),
    );
  }

  void _appendEntry(
    Map<String, dynamic> entry, {
    List<PendingSessionAttachment> pendingAttachments = const [],
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  }) {
    final file = _currentFile;
    if (file == null) return;
    final id = _hexId(8);
    entry['id'] = id;
    entry['parentId'] = _lastEntryId;
    entry['timestamp'] = DateTime.now().toUtc().toIso8601String();
    _lastEntryId = id;
    _entries = List<SessionEntryMeta>.unmodifiable([
      ..._entries,
      _entryMetaOf(id, entry),
    ]);
    // 新条目成为叶子：同步刷一次叶子指针，避免回溯后新发的消息在下次上下文检查点之前因重启丢失分支位置
    _persistLeafPointer();

    if (pendingAttachments.isEmpty) {
      final line = jsonEncode(entry);
      _enqueueFireAndForget(() => SessionLogStore.writeSingleLine(file, line));
      return;
    }

    final baseDirPath = _baseDir?.path;
    _enqueueFireAndForget(() async {
      final externalized = await SessionLogStore.appendEntryWithAttachments(
        file: file,
        entry: entry,
        baseDirPath: baseDirPath,
        pendingAttachments: pendingAttachments,
        saveAttachmentsBatch: _SessionLogCodec._saveAttachmentsBatch,
      );
      if (!externalized.isEmpty && onAttachmentsExternalized != null) {
        onAttachmentsExternalized(externalized);
      }
    });
  }

  static SessionEntryMeta _entryMetaOf(String id, Map<String, dynamic> entry) {
    final message = entry['message'];
    final msgMap = message is Map<String, dynamic> ? message : null;
    return SessionEntryMeta(
      id: id,
      parentId: entry['parentId'] as String?,
      type: entry['type'] as String? ?? '',
      role: msgMap?['role'] as String?,
      preview: msgMap == null
          ? ''
          : _SessionLogCodec._previewOf(
              _SessionLogCodec._joinContentText(msgMap['content']),
            ),
    );
  }

  File? _latestSessionFile() => _latestSessionInDirectory(_baseDir?.path);

  static File? _latestSessionInDirectory(String? path) =>
      SessionLogStore.latestSessionInDirectory(path);

  File? _findSessionFileById(String sessionId) =>
      _findSessionInDirectory(_baseDir?.path, sessionId);

  static File? _findSessionInDirectory(String? path, String sessionId) =>
      SessionLogStore.findSessionInDirectory(
        path,
        sessionId,
        extractSessionId: _SessionLogCodec._extractSessionIdFromFile,
        onDirectoryScan: () {
          assert((debugDirectoryScanCount++) >= 0);
        },
      );

  /// 8 位十六进制短 ID (Pi 条目 ID 风格)
  static String _hexId(int length) => SessionLogStore.hexId(length);
}
