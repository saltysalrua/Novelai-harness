import 'package:novelai_harness/core/harness/types.dart';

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

/// 会话 JSONL 中单条条目的树形元信息（仅 id / parentId / 类型与正文摘要，不含完整消息）。
///
/// Pi 会话格式的条目通过 `id` / `parentId` 构成一棵树，当前叶子到根的路径即活跃对话；
/// 最近消息祖先相同的条目互为可切换的版本分支，模型设置节点不参与分组。
class SessionEntryMeta {
  final String id;
  final String? parentId;
  final String type;
  final String? role;
  final String? messageId;
  final int seq;
  final DateTime? timestamp;

  /// 消息正文摘要（最多 60 个字符），供分支切换提示展示其他版本内容
  final String preview;

  const SessionEntryMeta({
    required this.id,
    required this.parentId,
    required this.type,
    this.seq = 0,
    this.role,
    this.messageId,
    this.timestamp,
    this.preview = '',
  });

  bool get isMessage => type == 'message';
}

/// 活跃路径上某条消息的分支信息（包含自身的全部兄弟版本）。
class SessionBranchInfo {
  final String entryId;

  /// 按文件顺序排列的兄弟消息 ID，当前版本的位置由 [index] 给出。
  final List<String> siblingEntryIds;
  final List<String> siblingPreviews;
  final int index;

  const SessionBranchInfo({
    required this.entryId,
    required this.siblingEntryIds,
    required this.siblingPreviews,
    required this.index,
  });

  int get count => siblingEntryIds.length;
  bool get hasSiblings => count > 1;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SessionBranchInfo) return false;
    if (entryId != other.entryId ||
        index != other.index ||
        siblingEntryIds.length != other.siblingEntryIds.length ||
        siblingPreviews.length != other.siblingPreviews.length) {
      return false;
    }
    for (var i = 0; i < siblingEntryIds.length; i++) {
      if (siblingEntryIds[i] != other.siblingEntryIds[i]) return false;
    }
    for (var i = 0; i < siblingPreviews.length; i++) {
      if (siblingPreviews[i] != other.siblingPreviews[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    entryId,
    index,
    Object.hashAll(siblingEntryIds),
    Object.hashAll(siblingPreviews),
  );
}

/// 会话树中一条可切换分支的轻量摘要（用于下游后续分支提示与回溯管理页分支切换）。
class SessionBranchOption {
  /// 分支入口（下游分支为首个分叉消息 ID；全路径分支为该分支的叶子消息 ID）
  final String entryId;

  /// 该分支沿最新路径走到底的叶子条目 ID
  final String leafEntryId;

  /// 入口消息角色（`user` / `assistant` / `toolResult`）
  final String? role;

  /// 首条或关键消息摘要
  final String preview;

  /// 该分支末端最近一条消息摘要
  final String latestPreview;

  /// 统计的用户轮次数（下游分支为从当前点往后的轮次数；完整分支为整条路径轮次数）
  final int turnCount;

  /// 统计的消息总条数
  final int messageCount;

  /// 该分支最近一条消息时间戳
  final DateTime? timestamp;

  /// 是否为当前活跃路径所在分支
  final bool isActive;

  const SessionBranchOption({
    required this.entryId,
    required this.leafEntryId,
    required this.turnCount,
    required this.messageCount,
    this.role,
    this.preview = '',
    this.latestPreview = '',
    this.timestamp,
    this.isActive = false,
  });
}

/// 当前会话的分支树概览。
class SessionBranchOverview {
  /// 会话树全部独立分支路径（按文件顺序排列，每个叶子对应一条完整对话路径）
  final List<SessionBranchOption> branches;

  /// 当前活跃叶子下方仍保留的历史后续分支（例如刚回溯但尚未发送新消息时）
  final List<SessionBranchOption> continuationBranches;

  /// 当前活跃路径对应的分支下标；若当前停留在中间节点（尚未到达任何叶子）则为 -1
  final int activeBranchIndex;

  const SessionBranchOverview({
    this.branches = const [],
    this.continuationBranches = const [],
    this.activeBranchIndex = -1,
  });

  int get totalBranches => branches.length;
  bool get hasMultipleBranches =>
      branches.length > 1 || continuationBranches.isNotEmpty;
}

/// `.context.json` 中保留的叶子指针键：记录当前活跃分支的末端条目 ID，
/// 使分支切换在重启后仍然生效（由 `SessionLogService` 独占维护，不暴露给 Harness）。
const String kSessionLeafEntryIdKey = r'harness$leafEntryId';
