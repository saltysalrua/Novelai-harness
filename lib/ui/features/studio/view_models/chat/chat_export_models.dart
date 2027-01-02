/// 面向 UI 层的会话上下文导出与资产打包只读模型，
/// 避免非控制器 UI 组件直接依赖 `core/harness/` 或 `data/services/`。
enum ChatContextExportFormat {
  markdown('md'),
  json('json');

  final String extension;
  const ChatContextExportFormat(this.extension);
}

/// 单轮对话摘要条目（供导出弹窗逐轮勾选）。
class ChatExportTurnItem {
  final int turnIndex;
  final List<int> replyNumbers;
  final int chatImageCount;
  final String userPreview;
  final String assistantPreview;
  final DateTime createdAt;

  const ChatExportTurnItem({
    required this.turnIndex,
    required this.replyNumbers,
    required this.chatImageCount,
    required this.userPreview,
    required this.assistantPreview,
    required this.createdAt,
  });
}

/// 上下文导出操作结果。
class ChatContextExportOutcome {
  final String? savedPath;
  final int messageCount;
  final int byteLength;

  const ChatContextExportOutcome({
    required this.savedPath,
    required this.messageCount,
    required this.byteLength,
  });
}

/// 图文资产 ZIP 打包操作结果。
class ChatAssetBundleOutcome {
  final String? savedPath;
  final int messageCount;
  final int chatImageCount;
  final int canvasImageCount;
  final int byteLength;

  const ChatAssetBundleOutcome({
    required this.savedPath,
    required this.messageCount,
    required this.chatImageCount,
    required this.canvasImageCount,
    required this.byteLength,
  });
}
