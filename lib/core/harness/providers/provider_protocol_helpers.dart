import 'dart:convert';

/// 附带在工具结果后的多模态图片跟随提示文案。
const String kToolImageFollowupPrompt = '以下是前面工具结果附带的图片，请直接查看。';

/// 工具结果仅包含图片、无文本内容时的占位文案。
const String kToolImagePlaceholderText = '图片见随后的附件。';

/// 将暂存的工具附图块刷新为一条附加用户消息/步骤，并清空缓冲。
void flushToolImageAttachments({
  required List<Map<String, dynamic>> imageParts,
  required List<Map<String, dynamic>> target,
  required Map<String, dynamic> Function(List<Map<String, dynamic>> content)
  buildMessage,
}) {
  if (imageParts.isEmpty) return;
  target.add(
    buildMessage([
      {'type': 'text', 'text': kToolImageFollowupPrompt},
      ...imageParts,
    ]),
  );
  imageParts.clear();
}

/// 工具调用参数 JSON 解码状态。
enum ToolCallArgumentsStatus { ok, notJsonObject, invalidJson }

/// 工具调用参数解码结果。
class DecodedToolCallArguments {
  final Map<String, dynamic> arguments;
  final ToolCallArgumentsStatus status;
  final Object? error;
  final StackTrace? stackTrace;

  const DecodedToolCallArguments({
    required this.arguments,
    required this.status,
    this.error,
    this.stackTrace,
  });

  bool get isValid => status == ToolCallArgumentsStatus.ok;
}

/// 统一解码工具调用参数：支持 `Map`、JSON `String`、空串以及非法 JSON 错误分类。
DecodedToolCallArguments decodeToolCallArguments(
  Object? raw, {
  bool trimInput = true,
}) {
  if (raw is Map) {
    return DecodedToolCallArguments(
      arguments: {
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      },
      status: ToolCallArgumentsStatus.ok,
    );
  }
  if (raw is String) {
    final text = trimInput ? raw.trim() : raw;
    if (text.isEmpty) {
      return DecodedToolCallArguments(
        arguments: <String, dynamic>{},
        status: ToolCallArgumentsStatus.ok,
      );
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return DecodedToolCallArguments(
          arguments: {
            for (final entry in decoded.entries)
              entry.key.toString(): entry.value,
          },
          status: ToolCallArgumentsStatus.ok,
        );
      }
      return DecodedToolCallArguments(
        arguments: <String, dynamic>{},
        status: ToolCallArgumentsStatus.notJsonObject,
      );
    } catch (error, stackTrace) {
      return DecodedToolCallArguments(
        arguments: <String, dynamic>{},
        status: ToolCallArgumentsStatus.invalidJson,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
  return DecodedToolCallArguments(
    arguments: <String, dynamic>{},
    status: ToolCallArgumentsStatus.ok,
  );
}
