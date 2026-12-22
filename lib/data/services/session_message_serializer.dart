import 'package:novelai_harness/core/harness/types.dart';

/// 待在后台 Isolate 落盘的外置图片附件记录
///
/// [userImageIndex] 非空时表示用户消息 `images[userImageIndex]`；
/// 为 null 时表示工具结果消息的 `imageFilePath`。
typedef PendingSessionAttachment = ({
  Map<String, dynamic> part,
  String? base64,
  String? filePath,
  String mimeType,
  int? userImageIndex,
});

/// 将 [AgentMessage] 编码为 Pi v3 JSONL `message` 条目载荷的纯序列化器
abstract final class SessionMessageSerializer {
  /// 超过此原始字节数的图片自动外置到 `attachments/<sha256>.<ext>`，
  /// 避免真实大图把 `.jsonl` 撑到数十 MB 并常驻内存；极小图片保持内联兼容。
  static const int externalAttachmentThresholdBytes = 8 * 1024;

  /// 将 [message] 编码为 JSONL `message` 字段；若返回 null 表示无需落盘（如内部系统提示）。
  static ({
    Map<String, dynamic> payload,
    List<PendingSessionAttachment> pendingAttachments,
  })?
  encodeMessage(
    AgentMessage message, {
    required bool hasBaseDir,
    String? provider,
    String? model,
  }) {
    final pendingAttachments = <PendingSessionAttachment>[];
    final msg = <String, dynamic>{
      'harnessMessageId': message.id,
      if (message.replyNumber != null) 'replyNumber': message.replyNumber,
    };

    switch (message.role) {
      case AgentRole.user:
        msg['role'] = 'user';
        final userParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
        ];
        for (var i = 0; i < message.images.length; i++) {
          final img = message.images[i];
          userParts.add(
            _prepareImagePart(
              img.hasInlineBase64 ? img.base64 : null,
              img.filePath,
              img.mimeType,
              hasBaseDir: hasBaseDir,
              pendingAttachments: pendingAttachments,
              userImageIndex: i,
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
        msg['usage'] = usageJson(message.usage);
        msg['stopReason'] = (message.toolCalls?.isNotEmpty ?? false)
            ? 'toolUse'
            : 'stop';
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;

      case AgentRole.tool:
        msg['role'] = 'toolResult';
        msg['toolCallId'] = message.toolCallId ?? '';
        msg['toolName'] = message.toolName ?? '';
        final toolParts = <Map<String, dynamic>>[
          {'type': 'text', 'text': message.content},
          if (message.hasToolImage)
            _prepareImagePart(
              message.hasInlineImageBase64 ? message.imageBase64 : null,
              message.imageFilePath,
              message.imageMimeType,
              hasBaseDir: hasBaseDir,
              pendingAttachments: pendingAttachments,
            ),
        ];
        msg['content'] = toolParts;
        msg['isError'] = message.isError;
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;

      case AgentRole.system:
        // 仅落盘用户通过 /sys 注入的中段系统指令；顶层动态系统提示与内部缓存差量不落盘
        if (!message.isUserSystemInstruction) return null;
        msg['role'] = 'system';
        msg['content'] = [
          {'type': 'text', 'text': message.content},
        ];
        msg['timestamp'] = message.createdAt.millisecondsSinceEpoch;
    }

    return (payload: msg, pendingAttachments: pendingAttachments);
  }

  static Map<String, dynamic> _prepareImagePart(
    String? inlineBase64,
    String? filePath,
    String mimeType, {
    required bool hasBaseDir,
    required List<PendingSessionAttachment> pendingAttachments,
    int? userImageIndex,
  }) {
    if (inlineBase64 != null && inlineBase64.isNotEmpty) {
      if (hasBaseDir &&
          inlineBase64.length >= (externalAttachmentThresholdBytes * 4) ~/ 3) {
        final part = <String, dynamic>{'type': 'image', 'mimeType': mimeType};
        pendingAttachments.add((
          part: part,
          base64: inlineBase64,
          filePath: null,
          mimeType: mimeType,
          userImageIndex: userImageIndex,
        ));
        return part;
      }
      return {'type': 'image', 'mimeType': mimeType, 'data': inlineBase64};
    }
    if (filePath != null && filePath.isNotEmpty && hasBaseDir) {
      final part = <String, dynamic>{'type': 'image', 'mimeType': mimeType};
      pendingAttachments.add((
        part: part,
        base64: null,
        filePath: filePath,
        mimeType: mimeType,
        userImageIndex: userImageIndex,
      ));
      return part;
    }
    return {'type': 'image', 'mimeType': mimeType, 'data': ''};
  }

  static Map<String, dynamic> usageJson(TokenUsage? u) => {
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
}
