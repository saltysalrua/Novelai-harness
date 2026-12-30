part of '../types.dart';

/// Pi 用量口径：input 仅含未缓存输入，缓存读写独立计数。
class TokenUsage {
  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;

  /// 所有有输入的请求是否都报告了缓存读数。混合/缺失统计不伪装成 0%。
  final bool cacheReadReported;

  const TokenUsage({
    this.input = 0,
    this.output = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
    bool? cacheReadReported,
  }) : cacheReadReported = cacheReadReported ?? (cacheRead > 0);

  int get totalInput => input + cacheRead + cacheWrite;
  int get total => totalInput + output;

  double? get cacheHitRate =>
      cacheReadReported && totalInput > 0 ? cacheRead / totalInput : null;

  TokenUsage add(TokenUsage other) => TokenUsage(
    input: input + other.input,
    output: output + other.output,
    cacheRead: cacheRead + other.cacheRead,
    cacheWrite: cacheWrite + other.cacheWrite,
    cacheReadReported:
        (totalInput == 0 || cacheReadReported) &&
        (other.totalInput == 0 || other.cacheReadReported),
  );

  Map<String, dynamic> toJson() => {
    'input': input,
    'output': output,
    'cacheRead': cacheRead,
    'cacheWrite': cacheWrite,
    'cacheReadReported': cacheReadReported,
    'inputAccounting': 'exclusive',
  };

  /// 将外部用量字段安全转为正整数计数（非有限值或 <= 0 归一化为 0）。
  static int parseCount(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toInt() : 0;

  /// 判断外部缓存读取字段是否显式报告了非负有限数值（零也视为已报告）。
  static bool isCacheReadReported(Object? value) =>
      value is num && value.isFinite && value >= 0;

  /// API 边界单独解析，不能与落盘 Pi 字段相加。别名按 pi 优先级短路，零也有效。
  factory TokenUsage.fromOpenAiJson(Map<String, dynamic> json) {
    final details = json['prompt_tokens_details'];
    final rawRead = [
      if (details is Map) details['cached_tokens'],
      json['prompt_cache_hit_tokens'],
      json['cached_tokens'],
    ].whereType<num>().firstOrNull;
    final read = parseCount(rawRead);
    final write = parseCount(
      details is Map ? details['cache_write_tokens'] : null,
    );
    final prompt = parseCount(json['prompt_tokens']);
    return TokenUsage(
      input: (prompt - read - write).clamp(0, prompt),
      output: parseCount(json['completion_tokens']),
      cacheRead: read,
      cacheWrite: write,
      cacheReadReported: isCacheReadReported(rawRead),
    );
  }

  /// 已归一化的 Pi / 本地用量。旧外部 Pi 数据维持互斥口径，不盲目减缓存。
  factory TokenUsage.fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return const TokenUsage();
    if (json is Map<String, dynamic> && json.containsKey('prompt_tokens')) {
      return TokenUsage.fromOpenAiJson(json);
    }
    final read = parseCount(json['cacheRead']);
    return TokenUsage(
      input: parseCount(json['input']),
      output: parseCount(json['output']),
      cacheRead: read,
      cacheWrite: parseCount(json['cacheWrite']),
      cacheReadReported: json['cacheReadReported'] as bool? ?? (read > 0),
    );
  }

  /// 仅本应用旧账本 v1 / api=openai-chat 会话适用：旧 input 包含缓存。
  /// 惰性读取迁移，不覆盖原始会话；新记录自带口径标记，重复读取不再减一次。
  factory TokenUsage.fromLegacyAppJson(Object? json) {
    final usage = TokenUsage.fromJson(json);
    if (json is! Map<Object?, Object?> ||
        json['inputAccounting'] == 'exclusive') {
      return usage;
    }
    return TokenUsage(
      input: (usage.input - usage.cacheRead - usage.cacheWrite).clamp(
        0,
        usage.input,
      ),
      output: usage.output,
      cacheRead: usage.cacheRead,
      cacheWrite: usage.cacheWrite,
      cacheReadReported: usage.cacheReadReported,
    );
  }
}

/// 对话角色
enum AgentRole {
  system('system'),
  user('user'),
  assistant('assistant'),
  tool('tool');

  final String value;
  const AgentRole(this.value);
}

/// 工具调用定义
class ToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final String? thoughtSignature;

  const ToolCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.thoughtSignature,
  });

  Map<String, dynamic> toOpenAiJson() {
    return {
      'id': id,
      'type': 'function',
      'function': {'name': name, 'arguments': jsonEncode(arguments)},
      if (thoughtSignature != null && thoughtSignature!.isNotEmpty)
        'extra_content': {
          'google': {'thought_signature': thoughtSignature},
        },
    };
  }
}

/// 必须跨轮原样回放的一段推理。
///
/// Responses 使用 [id] / [encryptedContent] / [summary] / [content]。
/// 明文网关没有加密载荷时，[content] 为 `reasoning_text`。
/// Anthropic 使用 [signature] 或 [redactedData]。未知 id 保持为空，回放时不补造。
class ReasoningRecord {
  final String? id;
  final String? encryptedContent;
  final List<Map<String, String>> summary;
  final List<Map<String, String>> content;
  final String? signature;
  final String? redactedData;

  const ReasoningRecord({
    this.id,
    this.encryptedContent,
    this.summary = const [],
    this.content = const [],
    this.signature,
    this.redactedData,
  });

  bool get isRedacted => redactedData != null && redactedData!.isNotEmpty;

  bool get isEmpty =>
      (id == null || id!.isEmpty) &&
      (encryptedContent == null || encryptedContent!.isEmpty) &&
      summary.isEmpty &&
      content.isEmpty &&
      (signature == null || signature!.isEmpty) &&
      !isRedacted;

  /// 可见推理文本：优先明文 content，否则用 summary。
  String get plaintext {
    final fromContent = _joinText(content);
    if (fromContent.isNotEmpty) return fromContent;
    return _joinText(summary);
  }

  static String _joinText(List<Map<String, String>> parts) {
    final buffer = StringBuffer();
    for (final part in parts) {
      final text = part['text'];
      if (text != null) buffer.write(text);
    }
    return buffer.toString();
  }

  /// Responses `input` 中的 reasoning 项。没有可发送字段时返回 null。
  Map<String, dynamic>? toResponsesItem() {
    final item = <String, dynamic>{'type': 'reasoning'};
    if (id != null && id!.isNotEmpty) item['id'] = id;
    if (encryptedContent != null && encryptedContent!.isNotEmpty) {
      item['encrypted_content'] = encryptedContent;
    }
    if (summary.isNotEmpty) {
      item['summary'] = [
        for (final part in summary) Map<String, String>.from(part),
      ];
    }
    if (content.isNotEmpty) {
      item['content'] = [
        for (final part in content) Map<String, String>.from(part),
      ];
    }
    // 仅有 Anthropic 签名或 redacted 数据时，不能编造成 Responses 项。
    if (item.length == 1) return null;
    return item;
  }

  /// Anthropic Messages 的 thinking / redacted_thinking 块。
  Map<String, dynamic>? toAnthropicBlock() {
    if (isRedacted) {
      return {'type': 'redacted_thinking', 'data': redactedData};
    }
    final text = plaintext;
    final sig = signature;
    if (text.isEmpty && (sig == null || sig.isEmpty)) return null;
    return {
      'type': 'thinking',
      'thinking': text,
      if (sig != null && sig.isNotEmpty) 'signature': sig,
    };
  }

  factory ReasoningRecord.fromResponsesItem(Map<String, dynamic> item) {
    final rawId = item['id'];
    final encrypted = item['encrypted_content'];
    return ReasoningRecord(
      id: rawId is String && rawId.isNotEmpty ? rawId : null,
      encryptedContent: encrypted is String && encrypted.isNotEmpty
          ? encrypted
          : null,
      summary: textParts(item['summary'], 'summary_text', keepType: true),
      content: textParts(item['content'], 'reasoning_text', keepType: false),
    );
  }

  Map<String, dynamic> toSessionJson() => {
    'type': 'reasoning',
    if (id != null && id!.isNotEmpty) 'id': id,
    if (encryptedContent != null && encryptedContent!.isNotEmpty)
      'encrypted_content': encryptedContent,
    if (summary.isNotEmpty) 'summary': summary,
    if (content.isNotEmpty) 'content': content,
    if (signature != null && signature!.isNotEmpty) 'signature': signature,
    if (isRedacted) 'redacted_data': redactedData,
  };

  factory ReasoningRecord.fromSessionJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final encrypted = json['encrypted_content'];
    final sig = json['signature'];
    final redacted = json['redacted_data'];
    return ReasoningRecord(
      id: rawId is String && rawId.isNotEmpty ? rawId : null,
      encryptedContent: encrypted is String && encrypted.isNotEmpty
          ? encrypted
          : null,
      summary: textParts(json['summary'], 'summary_text', keepType: true),
      content: textParts(json['content'], 'reasoning_text', keepType: false),
      signature: sig is String && sig.isNotEmpty ? sig : null,
      redactedData: redacted is String && redacted.isNotEmpty ? redacted : null,
    );
  }

  /// 把摘要或 reasoning_text 内容收成稳定的字符串 map。
  /// [keepType] 为 false 时统一写成 [defaultType]，避免回放未知 part type。
  static List<Map<String, String>> textParts(
    Object? raw,
    String defaultType, {
    required bool keepType,
  }) {
    if (raw is String) {
      if (raw.isEmpty) return const [];
      return [
        {'type': defaultType, 'text': raw},
      ];
    }
    if (raw is! List) return const [];
    final parts = <Map<String, String>>[];
    for (final part in raw) {
      if (part is String) {
        if (part.isEmpty) continue;
        parts.add({'type': defaultType, 'text': part});
        continue;
      }
      if (part is! Map) continue;
      final text = part['text'];
      if (text is! String || text.isEmpty) continue;
      final rawType = part['type'];
      final type = keepType && rawType is String && rawType.isNotEmpty
          ? rawType
          : defaultType;
      parts.add({'type': type, 'text': text});
    }
    return parts;
  }
}

/// 工具执行结果
///
/// [imageBase64] / [imageMimeType] 与 [images] 为可选的图片/动图/视频分帧附件：
/// - [displayInChat] 为 true 时表示显式向用户聊天区直出该媒体（不随过程时间线折叠）；
///   默认为 false（如 `view_canvas_image` 等视觉自检图仅收纳于工具步骤展开区）。
/// - [sendImageToLlm] 为 true（默认）时把图片回传给多模态模型查看；
///   仅向用户展示的动图或成品可设为 false，节省视觉 Token 并避免不支持 GIF 的模型报错。
class ToolResult {
  final String toolCallId;
  final String toolName;
  final String content;
  final bool isError;

  /// 附带的单张图片 (PNG/JPEG 等的 base64 编码，不含 data: 前缀)
  final String? imageBase64;

  /// 图片 MIME 类型 (默认 image/png)
  final String imageMimeType;

  /// 可选的多图/带元信息媒体附件列表（支持批量发图或视频多帧返回）
  final List<AgentMessageImage> images;

  /// 是否在聊天消息区直接向用户展示本工具返回的媒体（默认 false，仅在工具详情内查看）
  final bool displayInChat;

  /// 是否将本工具返回的媒体作为多模态视觉输入发送给 LLM（默认 true）
  final bool sendImageToLlm;

  const ToolResult({
    required this.toolCallId,
    this.toolName = '',
    required this.content,
    this.isError = false,
    this.imageBase64,
    this.imageMimeType = 'image/png',
    this.images = const [],
    this.displayInChat = false,
    this.sendImageToLlm = true,
  });

  const ToolResult.error({
    required this.toolCallId,
    this.toolName = '',
    required this.content,
  }) : isError = true,
       imageBase64 = null,
       imageMimeType = 'image/png',
       images = const [],
       displayInChat = false,
       sendImageToLlm = true;
}

/// 中段系统指令动态增补的函数工具定义（避免反向依赖 AgentTool）
class MidConversationToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const MidConversationToolSpec({
    required this.name,
    required this.description,
    required this.parameters,
  });

  Map<String, dynamic> toInteractionsJson() => {
    'type': 'function',
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}
