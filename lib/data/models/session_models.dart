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

  /// 消息正文摘要（最多 60 个字符），供分支切换提示展示其他版本内容
  final String preview;

  const SessionEntryMeta({
    required this.id,
    required this.parentId,
    required this.type,
    this.seq = 0,
    this.role,
    this.messageId,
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
}

/// `.context.json` 中保留的叶子指针键：记录当前活跃分支的末端条目 ID，
/// 使分支切换在重启后仍然生效（由 `SessionLogService` 独占维护，不暴露给 Harness）。
const String kSessionLeafEntryIdKey = r'harness$leafEntryId';
