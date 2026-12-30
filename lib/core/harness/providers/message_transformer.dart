import 'package:novelai_harness/core/harness/types.dart';

/// 纯文本模型降级图像附件时使用的固定占位符。
const String kUnsupportedVisionImagePlaceholder = '[当前模型不支持图像输入，图片内容已略]';

/// 报错工具结果图片剥离后的固定占位说明（Anthropic `/v1/messages` 兼容）。
const String kErrorToolImageMovedPlaceholder = '[出错工具结果附带的图片已移至后续用户消息查看]';

/// 统一跨模型/跨协议消息净化管线（移植自 `pi` 的 `transform-messages.ts`）：
///
/// 1. 剥离异源模型的 `thoughts`、`thoughtSignature`、`reasoningRecords` 及工具签名；
/// 2. 在 `!supportsVision` 时把 `user` / `tool` 图片降级为固定文本占位符；
/// 3. 修复中断/异常导致的孤儿 `tool_call` 与夹在调用和结果之间的 `system` 消息；
/// 4. 在 `!allowImagesInErrorToolResult`（Anthropic `/v1/messages`）时，把报错工具结果
///    中的图片拆出并附加到本组工具结果结束后的 `user` 消息中。
List<AgentMessage> transformMessagesForTarget(
  List<AgentMessage> messages, {
  required String targetProvider,
  required String targetModel,
  required bool supportsVision,
  required bool allowImagesInErrorToolResult,
}) {
  final normalizedTargetProvider = targetProvider.trim();
  final normalizedTargetModel = targetModel.trim();

  // Pass 1：模型/能力边界过滤（异源推理剥离 + 纯文本视觉降级）
  final pass1 = <AgentMessage>[];
  for (final m in messages) {
    var current = m;
    if (current.role == AgentRole.assistant) {
      final msgModel = current.model?.trim() ?? '';
      final msgProvider = current.provider?.trim() ?? '';
      final sameModel =
          msgModel.isEmpty ||
          normalizedTargetModel.isEmpty ||
          msgModel == normalizedTargetModel;
      final sameProvider =
          msgProvider.isEmpty ||
          normalizedTargetProvider.isEmpty ||
          msgProvider == normalizedTargetProvider;
      if (!sameModel || !sameProvider) {
        final hasReasoningMeta =
            current.thoughts.isNotEmpty ||
            (current.thoughtSignature != null &&
                current.thoughtSignature!.isNotEmpty) ||
            current.reasoningRecords.isNotEmpty ||
            (current.toolCalls?.any(
                  (tc) =>
                      tc.thoughtSignature != null &&
                      tc.thoughtSignature!.isNotEmpty,
                ) ??
                false);
        if (hasReasoningMeta) {
          current = current.withoutReasoningMetadata();
        }
      }
    } else if (!supportsVision &&
        (current.role == AgentRole.user || current.role == AgentRole.tool) &&
        current.hasVisionImages) {
      current = current.withVisionImagesCollapsed(
        kUnsupportedVisionImagePlaceholder,
      );
    }
    pass1.add(current);
  }

  // Pass 2：工具调用闭环修复（补齐孤儿 tool_call + 延后夹在工具组中的 system 消息）
  final pass2 = <AgentMessage>[];
  final pendingToolCalls = <ToolCall>[];
  final heldSystemMessages = <AgentMessage>[];

  void flushOrphanToolCalls() {
    if (pendingToolCalls.isEmpty) return;
    for (final orphan in pendingToolCalls) {
      pass2.add(
        AgentMessage(
          id: 'synthetic_tool_${orphan.id}',
          role: AgentRole.tool,
          toolCallId: orphan.id,
          toolName: orphan.name,
          isError: true,
          content: 'No result provided',
        ),
      );
    }
    pendingToolCalls.clear();
  }

  void flushHeldSystemMessages() {
    if (heldSystemMessages.isEmpty) return;
    pass2.addAll(heldSystemMessages);
    heldSystemMessages.clear();
  }

  for (final m in pass1) {
    switch (m.role) {
      case AgentRole.assistant:
        flushOrphanToolCalls();
        flushHeldSystemMessages();
        pass2.add(m);
        final calls = m.toolCalls;
        if (calls != null && calls.isNotEmpty) {
          pendingToolCalls.addAll(calls);
        }
      case AgentRole.tool:
        pass2.add(m);
        if (pendingToolCalls.isNotEmpty) {
          final callId = m.toolCallId;
          if (callId != null && callId.isNotEmpty) {
            pendingToolCalls.removeWhere((c) => c.id == callId);
          } else {
            pendingToolCalls.removeAt(0);
          }
        }
        if (pendingToolCalls.isEmpty) {
          flushHeldSystemMessages();
        }
      case AgentRole.system:
        if (pendingToolCalls.isNotEmpty) {
          heldSystemMessages.add(m);
        } else {
          pass2.add(m);
        }
      case AgentRole.user:
        flushOrphanToolCalls();
        flushHeldSystemMessages();
        pass2.add(m);
    }
  }
  flushHeldSystemMessages();

  if (allowImagesInErrorToolResult || !supportsVision) {
    return pass2;
  }

  // Pass 3（仅 Anthropic /v1/messages）：剥离 isError tool_result 内嵌图片并后移到 user 消息
  final result = <AgentMessage>[];
  final pendingErrorToolImages = <AgentMessageImage>[];
  var imageBatchSeq = 0;

  void flushErrorToolImages() {
    if (pendingErrorToolImages.isEmpty) return;
    result.add(
      AgentMessage(
        id: 'error_tool_images_${imageBatchSeq++}',
        role: AgentRole.user,
        content: '以下为前面失败的工具调用附带的图片，请直接查看：',
        images: List<AgentMessageImage>.from(pendingErrorToolImages),
      ),
    );
    pendingErrorToolImages.clear();
  }

  for (final m in pass2) {
    if (m.role != AgentRole.tool) {
      flushErrorToolImages();
      result.add(m);
      continue;
    }
    if (m.isError && m.hasVisionImages) {
      if (m.hasPrimaryToolImage) {
        final hasPath = m.imageFilePath != null && m.imageFilePath!.isNotEmpty;
        final b64 = m.hasInlineImageBase64
            ? (m.imageBase64 ?? '')
            : (hasPath ? '' : (m.imageBase64 ?? ''));
        if (b64.isNotEmpty || hasPath) {
          pendingErrorToolImages.add(
            AgentMessageImage(
              base64: b64,
              mimeType: m.imageMimeType,
              filePath: m.imageFilePath,
            ),
          );
        }
      }
      for (final img in m.images) {
        if (img.hasImage) {
          pendingErrorToolImages.add(img);
        }
      }
      result.add(m.withVisionImagesCollapsed(kErrorToolImageMovedPlaceholder));
    } else {
      result.add(m);
    }
  }
  flushErrorToolImages();
  return result;
}
