import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/session_attachment_gc.dart';
import 'package:novelai_harness/data/services/session_log_store.dart';
import 'package:novelai_harness/data/services/session_message_serializer.dart';
import 'package:novelai_harness/data/services/session_transfer_helper.dart';
import 'package:novelai_harness/data/services/session_turn_graph_builder.dart';
import 'package:path/path.dart' as p;

export 'package:novelai_harness/data/models/session_models.dart';

part 'session_checkpoints.dart';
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
class SessionLogService implements SessionRecorder, SessionCheckpointReader {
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
  @visibleForTesting
  static int debugContextWriteCount = 0;

  static const Duration _contextPersistDebounce = Duration(milliseconds: 200);

  Directory? _baseDir;
  File? _currentFile;
  String? _lastEntryId;

  /// 当前会话文件内全部条目的树形元信息（与 [_lastEntryId] 叶子共同描述活跃路径）
  List<SessionEntryMeta> _entries = [];
  final Map<String, SessionEntryMeta> _entriesById = {};
  Map<String, List<SessionEntryMeta>>? _entryChildrenByParent;
  _SessionCheckpoints _checkpoints = _SessionCheckpoints();
  List<SessionEntryMeta>? _activeMessages;
  Map<String, List<SessionEntryMeta>>? _siblings;
  Map<String?, List<SessionEntryMeta>>? _messageChildren;
  Map<String, String?>? _messageParent;
  Map<String, SessionEntryMeta>? _messageById;
  SessionBranchOverview? _branchOverviewCache;
  SessionTurnGraph? _turnGraphCache;
  String? _lastRecordedProvider;
  String? _lastRecordedModelId;
  String? _lastRecordedThinkingLevel;
  int _sessionLoadEpoch = 0;

  Timer? _contextPersistTimer;
  bool _contextDirty = false;
  File? _pendingContextFile;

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

  void _enqueueFireAndForget(Future<void> Function() action) => unawaited(
    _enqueue(action).catchError((Object error, StackTrace stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionLogService',
        operation: 'enqueueFireAndForget',
        error: error,
        stackTrace: stackTrace,
      );
    }),
  );

  Future<int> _runPruneInDir(String basePath) => _enqueuePrune(
    () => runIsolated(
      SessionAttachmentGc.pruneOrphanedAttachmentsInDir,
      basePath,
    ),
  ).catchError((Object _) => 0);

  /// 仅等待 JSONL 写入队列与挂起上下文落盘（不等待后台孤儿附件 GC）
  Future<void> flushWrites() {
    _flushPendingContextPersist();
    return _queue;
  }

  /// 兼容内部别名
  Future<void> _flushWrites() => flushWrites();

  /// 列表只缓存轻量元数据；文件大小/修改时间变化时才重新解析。
  final SessionDirectoryIndex _directoryIndex = SessionDirectoryIndex();

  bool get isInitialized => _baseDir != null;

  /// 检查点与叶子指针同一次原子落盘，并随原有会话附件同步。
  void saveContextState(Map<String, Object?> state) {
    if (_currentFile == null) return;
    _checkpoints.save(
      _lastEntryId,
      state,
      protectedIds: _protectedCheckpointIds(),
    );
    _scheduleContextPersist();
  }

  @override
  Map<String, Object?> loadContextState() =>
      Map.unmodifiable(_checkpoints.current);

  void _scheduleContextPersist() {
    final file = _currentFile;
    if (file == null) return;
    if (_contextDirty &&
        _pendingContextFile != null &&
        _pendingContextFile!.path != file.path) {
      _enqueuePendingContextWrite();
    }
    _contextDirty = true;
    _pendingContextFile = file;
    _contextPersistTimer?.cancel();
    _contextPersistTimer = Timer(
      _contextPersistDebounce,
      _enqueuePendingContextWrite,
    );
  }

  void _persistLeafPointerNow() {
    final file = _currentFile;
    if (file == null) return;
    _contextPersistTimer?.cancel();
    _contextPersistTimer = null;
    _contextDirty = true;
    _pendingContextFile = file;
    _enqueuePendingContextWrite();
  }

  void _flushPendingContextPersist() {
    if (!_contextDirty) return;
    _enqueuePendingContextWrite();
  }

  void _enqueuePendingContextWrite() {
    _contextPersistTimer?.cancel();
    _contextPersistTimer = null;
    if (!_contextDirty) return;
    final file = _pendingContextFile ?? _currentFile;
    _contextDirty = false;
    _pendingContextFile = null;
    if (file == null) return;
    final payload = _checkpoints.snapshotPayload(_persistedLeafValue());
    _enqueueFireAndForget(() async {
      final encoded = await jsonEncodeIsolated(payload);
      assert((debugContextWriteCount++) >= 0);
      await AtomicFileWriter.writeString(
        File('${file.path}.context.json'),
        encoded,
      );
    });
  }

  Set<String> _protectedCheckpointIds() {
    final protected = <String>{};
    final leaf = _lastEntryId;
    if (leaf != null && leaf.isNotEmpty) {
      protected.add(leaf);
    }
    for (final entry in activePathEntries.reversed) {
      if (_checkpoints.hasSaved(entry.id)) {
        protected.add(entry.id);
        break;
      }
    }
    final childrenByParent = _ensureEntryChildrenByParent();
    for (final entry in _entries) {
      if (entry.id.isEmpty) continue;
      final children = childrenByParent[entry.id];
      if (children == null || children.isEmpty) {
        protected.add(entry.id);
      }
    }
    return protected;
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

  /// 当前活跃分支叶子条目 ID（null 表示空会话或位于根之前）
  String? get currentLeafEntryId => _lastEntryId;

  @override
  String? get sessionId => currentSessionId;

  /// 解析会话与账本共享根目录（不扫描会话文件，便于并行初始化账本与通知历史）。
  static Future<String> resolveBaseDir({String? baseDir}) =>
      SessionLogStore.resolveBaseDir(baseDir: baseDir);

  void _setActiveSession(File? file, [_LoadedSession? loaded]) {
    _flushPendingContextPersist();
    _currentFile = file;
    _lastEntryId = loaded?.lastEntryId;
    _lastRecordedProvider = loaded?.provider;
    _lastRecordedModelId = loaded?.modelId;
    _lastRecordedThinkingLevel = loaded?.thinkingLevel;
    _entries = loaded?.metas.toList() ?? [];
    _entriesById
      ..clear()
      ..addEntries([
        for (final e in _entries)
          if (e.id.isNotEmpty) MapEntry(e.id, e),
      ]);
    _checkpoints = loaded?.checkpoints ?? _SessionCheckpoints();
    _invalidateMessageIndex();
  }

  void _invalidateMessageIndex() {
    _activeMessages = null;
    _siblings = null;
    _messageChildren = null;
    _messageParent = null;
    _messageById = null;
    _branchOverviewCache = null;
    _turnGraphCache = null;
    _entryChildrenByParent = null;
  }

  Future<void> init({String? baseDir}) async {
    await initAndLoadLatest(baseDir: baseDir);
  }

  /// 启动时优先恢复上次选中的会话，文件已不存在时回退到最近的会话。
  Future<({SessionSnapshot? snapshot, Map<String, Object?> contextState})>
  initAndLoadLatest({String? baseDir, String? preferredSessionId}) async {
    final epoch = ++_sessionLoadEpoch;
    final dir = await SessionLogStore.ensureBaseDir(baseDir: baseDir);
    if (epoch != _sessionLoadEpoch) {
      return (snapshot: null, contextState: const <String, Object?>{});
    }
    _baseDir = dir;
    final snapshot = await _loadSessionAsync(
      preferredSessionId?.trim(),
      fallbackToLatest: true,
    );
    return (
      snapshot: snapshot,
      contextState: snapshot == null
          ? const <String, Object?>{}
          : loadContextState(),
    );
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

  /// 非破坏性回溯：保留前 [keepCount] 条消息和下一条消息之前的设置记录，
  /// 之后的追加会挂到该叶子下形成兄弟分支（见 [SessionLogService] 类注释）。
  @override
  void rewindToMessageCount(int keepCount) {
    // 保留被编辑消息之前的模型/思考强度记录，避免新分支丢失其生效设置。
    var seen = 0;
    for (final entry in activePathEntries) {
      if (!entry.isMessage) continue;
      if (seen++ >= keepCount) {
        _applyLeaf(entry.parentId);
        return;
      }
    }
  }

  /// 当前活跃路径（根 → 叶子）上的全部条目元信息
  List<SessionEntryMeta> get activePathEntries {
    // 叶子为 null 表示显式位于根之前（或文件尚无条目），活跃路径为空
    final leaf = _lastEntryId;
    final reversed = <SessionEntryMeta>[];
    final seen = <String>{};
    String? cursor = leaf;
    while (cursor != null && seen.add(cursor)) {
      final meta = _entriesById[cursor];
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
    return _entriesById.isNotEmpty ? '' : null;
  }

  void _applyLeaf(String? leafEntryId) {
    _sessionLoadEpoch++;
    final previous = _lastEntryId;
    _lastEntryId = leafEntryId;
    _activeMessages = null;
    _branchOverviewCache = null;
    _turnGraphCache = null;
    _checkpoints.move(
      previous,
      activePathEntries,
      protectedIds: _protectedCheckpointIds(),
    );
    _lastRecordedProvider = null;
    _lastRecordedModelId = null;
    _lastRecordedThinkingLevel = null;
    _persistLeafPointerNow();
  }

  void _ensureMessageTreeIndex() {
    if (_siblings != null &&
        _messageChildren != null &&
        _messageParent != null &&
        _messageById != null) {
      return;
    }
    final siblingsById = <String, List<SessionEntryMeta>>{};
    final childrenByParent = <String?, List<SessionEntryMeta>>{};
    final parentByMessage = <String, String?>{};
    final byId = <String, SessionEntryMeta>{};
    final nearest = <String, String>{};
    for (final entry in _entries) {
      final parent = nearest[entry.parentId];
      if (entry.isMessage) {
        final group = childrenByParent.putIfAbsent(parent, () => []);
        group.add(entry);
        siblingsById[entry.id] = group;
        parentByMessage[entry.id] = parent;
        byId[entry.id] = entry;
        nearest[entry.id] = entry.id;
      } else if (parent != null) {
        nearest[entry.id] = parent;
      }
    }
    _siblings = siblingsById;
    _messageChildren = childrenByParent;
    _messageParent = parentByMessage;
    _messageById = byId;
  }

  List<SessionEntryMeta> _getActiveMessages() => _activeMessages ??=
      activePathEntries.where((e) => e.isMessage).toList(growable: false);

  /// 第 [messageIndex] 条活跃消息（与 Harness 消息列表下标对齐）的分支信息；
  /// 下标越界时返回 null。
  SessionBranchInfo? branchInfoForMessage(int messageIndex) {
    final messages = _getActiveMessages();
    if (messageIndex < 0 || messageIndex >= messages.length) return null;
    final targetEntry = messages[messageIndex];
    // 同一消息的后续版本可能隔着不同的模型/思考强度条目。按最近的消息祖先分组。
    _ensureMessageTreeIndex();
    final siblings = _siblings![targetEntry.id]!;
    return SessionBranchInfo(
      entryId: targetEntry.id,
      siblingEntryIds: [for (final s in siblings) s.id],
      siblingPreviews: [for (final s in siblings) s.preview],
      index: siblings.indexWhere((s) => s.id == targetEntry.id),
    );
  }

  /// 当前活跃叶子下方仍保留的直接后续分支（例如回溯后尚未发新消息时的原后续路径）。
  List<SessionBranchOption> continuationBranches() =>
      branchOverview().continuationBranches;

  /// 当前会话完整的轮次级 Git Graph 拓扑快照（所有分支与历史延续一图铺开）。
  SessionTurnGraph turnGraph() {
    final cached = _turnGraphCache;
    if (cached != null) return cached;
    if (_entries.isEmpty) {
      return _turnGraphCache = const SessionTurnGraph();
    }
    _ensureMessageTreeIndex();
    final childrenMap = _messageChildren!;
    if (_messageById!.isEmpty) {
      return _turnGraphCache = const SessionTurnGraph();
    }
    final activeMessages = _getActiveMessages();
    final activeIds = {for (final m in activeMessages) m.id};
    final activeLastId = activeMessages.isNotEmpty
        ? activeMessages.last.id
        : null;
    return _turnGraphCache = SessionTurnGraphBuilder.fromMessageTree(
      childrenByParent: childrenMap,
      activeMessageIds: activeIds,
      activeLastMessageId: activeLastId,
    );
  }

  /// 当前会话完整的分支树概览（含所有独立分支路径与当前叶子下方的后续历史分支）。
  SessionBranchOverview branchOverview() {
    final cached = _branchOverviewCache;
    if (cached != null) return cached;
    if (_entries.isEmpty) {
      return _branchOverviewCache = const SessionBranchOverview();
    }
    _ensureMessageTreeIndex();
    final childrenMap = _messageChildren!;
    final parentMap = _messageParent!;
    final byId = _messageById!;
    final siblingsMap = _siblings!;
    if (byId.isEmpty) {
      return _branchOverviewCache = const SessionBranchOverview();
    }

    final activeMessages = _getActiveMessages();
    final activeLastMessageId = activeMessages.isNotEmpty
        ? activeMessages.last.id
        : null;

    // 1. 当前活跃末端下方的直接后续分支（未激活历史记录）
    final directChildren = childrenMap[activeLastMessageId] ?? const [];
    final continuations = <SessionBranchOption>[
      for (final child in directChildren)
        _buildContinuationOption(child, childrenMap),
    ];

    // 2. 会话树所有消息叶子节点（每片叶子代表一条完整独立分支）
    final branches = <SessionBranchOption>[];
    var activeBranchIndex = -1;
    for (final entry in _entries) {
      if (!entry.isMessage || entry.id.isEmpty) continue;
      final children = childrenMap[entry.id];
      if (children != null && children.isNotEmpty) continue;

      final isActive = entry.id == activeLastMessageId;
      if (isActive) activeBranchIndex = branches.length;
      branches.add(
        _buildFullBranchOption(
          leafMessage: entry,
          parentMap: parentMap,
          byId: byId,
          siblingsMap: siblingsMap,
          isActive: isActive,
        ),
      );
    }

    return _branchOverviewCache = SessionBranchOverview(
      branches: List.unmodifiable(branches),
      continuationBranches: List.unmodifiable(continuations),
      activeBranchIndex: activeBranchIndex,
    );
  }

  SessionBranchOption _buildContinuationOption(
    SessionEntryMeta start,
    Map<String?, List<SessionEntryMeta>> childrenMap,
  ) {
    var cursor = start;
    final visited = <String>{};
    var messageCount = 0;
    var turnCount = 0;
    var firstPreview = '';
    var latestPreview = '';
    DateTime? latestTime;

    while (visited.add(cursor.id)) {
      messageCount++;
      if (cursor.role == 'user') turnCount++;
      if (firstPreview.isEmpty && cursor.preview.isNotEmpty) {
        firstPreview = cursor.preview;
      }
      if (cursor.preview.isNotEmpty) {
        latestPreview = cursor.preview;
      }
      if (cursor.timestamp != null) {
        latestTime = cursor.timestamp;
      }
      final next = childrenMap[cursor.id];
      if (next == null || next.isEmpty) break;
      cursor = next.last;
    }

    final resolvedLeaf = _leafUnder(start.id) ?? cursor.id;
    return SessionBranchOption(
      entryId: start.id,
      leafEntryId: resolvedLeaf,
      role: start.role,
      preview: firstPreview,
      latestPreview: latestPreview,
      turnCount: turnCount,
      messageCount: messageCount,
      timestamp: latestTime ?? start.timestamp,
    );
  }

  SessionBranchOption _buildFullBranchOption({
    required SessionEntryMeta leafMessage,
    required Map<String, String?> parentMap,
    required Map<String, SessionEntryMeta> byId,
    required Map<String, List<SessionEntryMeta>> siblingsMap,
    required bool isActive,
  }) {
    final reversed = <SessionEntryMeta>[];
    final visited = <String>{};
    String? cursorId = leafMessage.id;
    while (cursorId != null && visited.add(cursorId)) {
      final meta = byId[cursorId];
      if (meta == null) break;
      reversed.add(meta);
      cursorId = parentMap[cursorId];
    }
    final path = reversed.reversed.toList(growable: false);

    var turnCount = 0;
    var branchPointPreview = '';
    var firstUserPreview = '';
    var latestPreview = '';
    DateTime? latestTime;

    for (final msg in path) {
      if (msg.role == 'user') {
        turnCount++;
        if (firstUserPreview.isEmpty && msg.preview.isNotEmpty) {
          firstUserPreview = msg.preview;
        }
      }
      final siblings = siblingsMap[msg.id];
      if (siblings != null && siblings.length > 1 && msg.preview.isNotEmpty) {
        // 取该路径最近一个分叉点的差异文案，最直观区分各分支差异
        branchPointPreview = msg.preview;
      }
      if (msg.preview.isNotEmpty) {
        latestPreview = msg.preview;
      }
      if (msg.timestamp != null) {
        latestTime = msg.timestamp;
      }
    }

    final resolvedLeaf = _leafUnder(leafMessage.id) ?? leafMessage.id;
    return SessionBranchOption(
      entryId: leafMessage.id,
      leafEntryId: resolvedLeaf,
      role: leafMessage.role,
      preview: branchPointPreview.isNotEmpty
          ? branchPointPreview
          : (firstUserPreview.isNotEmpty ? firstUserPreview : latestPreview),
      latestPreview: latestPreview,
      turnCount: turnCount,
      messageCount: path.length,
      timestamp: latestTime ?? leafMessage.timestamp,
      isActive: isActive,
    );
  }

  /// 第 [messageIndex] 条活跃消息对应的 JSONL 条目 ID（供分叉使用）
  String? entryIdForMessage(int messageIndex) =>
      branchInfoForMessage(messageIndex)?.entryId;

  /// 切换到 [entryId] 所在的分支：叶子移动到该条目子树中最靠后的一条路径末端
  /// （每一层取文件中最后出现的子条目，即最近一次使用的那条路径）。
  /// 返回新叶子 ID；条目不存在时返回 null。
  String? switchLeafToEntry(String entryId) {
    final leaf = _leafUnder(entryId);
    if (leaf != null) _applyLeaf(leaf);
    return leaf;
  }

  /// 先在后台解析目标快照，导航仍有效时才同时接管消息和检查点。
  Future<SessionSnapshot?> loadBranchAsync(String entryId) async {
    final sessionId = currentSessionId;
    final leaf = _leafUnder(entryId);
    if (sessionId == null || leaf == null) return null;
    return _loadSessionAsync(sessionId, leaf: leaf);
  }

  /// 精确恢复到指定的叶子条目（不自动向下滑到子树末端，供回溯撤回使用）。
  Future<SessionSnapshot?> loadExactLeafAsync(String leafEntryId) async {
    final sessionId = currentSessionId;
    if (sessionId == null || leafEntryId.isEmpty) return null;
    if (!_entriesById.containsKey(leafEntryId)) return null;
    return _loadSessionAsync(sessionId, leaf: leafEntryId);
  }

  Map<String, List<SessionEntryMeta>> _ensureEntryChildrenByParent() {
    final cached = _entryChildrenByParent;
    if (cached != null) return cached;
    final childrenByParent = <String, List<SessionEntryMeta>>{};
    for (final e in _entries) {
      final parent = e.parentId;
      if (parent != null && e.id.isNotEmpty) {
        childrenByParent.putIfAbsent(parent, () => []).add(e);
      }
    }
    return _entryChildrenByParent = childrenByParent;
  }

  String? _leafUnder(String entryId) {
    if (!_entriesById.containsKey(entryId)) return null;
    final childrenByParent = _ensureEntryChildrenByParent();
    var leaf = entryId;
    final visited = <String>{};
    while (visited.add(leaf)) {
      final children = childrenByParent[leaf];
      if (children == null || children.isEmpty) break;
      leaf = children.last.id;
    }
    return leaf;
  }

  /// 以当前会话活跃路径上第 [messageIndex] 条消息为终点分叉出一个独立新会话
  /// （Pi `/fork` 语义：复制根到该条目的全部条目，新文件头 `parentSession` 指向来源会话），
  /// 默认接管新会话。控制器传入 activate=false 时由常规导航统一切换。
  Future<String?> forkSessionFromMessage(
    int messageIndex, {
    String? title,
    bool activate = true,
  }) async {
    final entryId = entryIdForMessage(messageIndex);
    final source = _currentFile;
    final directory = _baseDir?.path;
    if (entryId == null || source == null || directory == null) return null;
    final epoch = ++_sessionLoadEpoch;
    await _flushWrites();
    if (epoch != _sessionLoadEpoch) return null;
    final created = await runIsolated(_SessionLogCodec._forkSessionTask, (
      directory: directory,
      sourcePath: source.path,
      leafEntryId: entryId,
      title: title,
      activate: activate,
    ));
    if (created == null || epoch != _sessionLoadEpoch) return null;
    if (created.loaded case final loaded?) {
      _setActiveSession(File(loaded.path), loaded);
    }
    return created.sessionId;
  }

  /// 等待所有排队的写入及后台附件清理落盘 (测试与退出前调用)
  Future<void> flush() async {
    await flushWrites();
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

    return _loadSync(file);
  }

  SessionSnapshot? loadLatestSession() {
    _sessionLoadEpoch++;
    final file = _latestSessionFile();
    return file == null ? null : _loadSync(file);
  }

  SessionSnapshot? _loadSync(File file) {
    final loaded = _SessionLogCodec._loadSessionFile(
      file,
      preferredLeafEntryId: file.path == _currentFile?.path
          ? _persistedLeafValue()
          : null,
    );
    _setActiveSession(file, loaded);
    return loaded.snapshot;
  }

  Future<SessionSnapshot?> loadSessionAsync(String sessionId) =>
      _loadSessionAsync(sessionId);

  Future<SessionSnapshot?> loadLatestSessionAsync() =>
      _loadSessionAsync(null, fallbackToLatest: true);

  /// 只读加载指定历史会话的消息快照与笔记（不切换当前活跃会话，不改动叶子指针与内存态）。
  Future<({SessionSnapshot? snapshot, Map<int, String> notes})>
  readSessionSnapshotReadOnly(String sessionId) async {
    final directory = _baseDir?.path;
    if (directory == null || !isValidSessionId(sessionId)) {
      return (snapshot: null, notes: const <int, String>{});
    }
    await _flushWrites();
    final loaded = await runIsolated(_SessionLogCodec._readSessionTask, (
      directory: directory,
      sessionId: sessionId,
      fallbackToLatest: false,
      leaf: null,
    ));
    if (loaded == null) {
      return (snapshot: null, notes: const <int, String>{});
    }
    final notes = <int, String>{};
    final rawNotes = loaded.checkpoints.current['notes'];
    if (rawNotes is Map) {
      for (final entry in rawNotes.entries) {
        final id = int.tryParse('${entry.key}');
        final text = entry.value;
        if (id != null && id > 0 && text is String && text.trim().isNotEmpty) {
          notes[id] = text;
        }
      }
    }
    return (snapshot: loaded.snapshot, notes: notes);
  }

  Future<SessionSnapshot?> _loadSessionAsync(
    String? sessionId, {
    bool fallbackToLatest = false,
    String? leaf,
  }) async {
    final directory = _baseDir?.path;
    if (directory == null) return null;
    final epoch = ++_sessionLoadEpoch;
    await _flushWrites();
    if (epoch != _sessionLoadEpoch) return null;
    final loaded = await runIsolated(_SessionLogCodec._readSessionTask, (
      directory: directory,
      sessionId: sessionId,
      fallbackToLatest: fallbackToLatest,
      leaf: leaf,
    ));
    if (epoch != _sessionLoadEpoch || loaded == null) return null;
    _setActiveSession(File(loaded.path), loaded);
    if (leaf != null) _persistLeafPointerNow();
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

    final created = await SessionLogStore.createSessionFile(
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
    final meta = _SessionLogCodec._entryMetaOf(
      entry,
      entry['type']! as String,
      seq: _entries.length,
    );
    _entries.add(meta);
    if (meta.id.isNotEmpty) {
      _entriesById[meta.id] = meta;
    }
    _invalidateMessageIndex();

    if (pendingAttachments.isEmpty) {
      _enqueueFireAndForget(() async {
        final line = await jsonEncodeIsolated(entry);
        await SessionLogStore.writeSingleLine(file, line);
      });
      _scheduleContextPersist();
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
    _scheduleContextPersist();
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
