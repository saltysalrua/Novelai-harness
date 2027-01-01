part of '../types.dart';

/// 对话单条消息
class AgentMessage {
  final String id;
  final AgentRole role;
  final String content;
  final int? replyNumber;
  final String thoughts; // 思考过程 (Reasoning / Thinking)
  final String? thoughtSignature; // 思考加密签名 (Gemini 3/4 多轮工具与推理连续性必需)

  /// 按模型输出顺序保存的推理项，供下一轮原样回放。
  final List<ReasoningRecord> reasoningRecords;
  final List<ToolCall>? toolCalls;
  final String? toolCallId;
  final String? toolName; // 工具结果消息对应的工具名 (仅 role == tool)
  final bool isError; // 工具结果是否出错 (仅 role == tool)
  final TokenUsage? usage; // 本条 assistant 消息的 Token 用量
  final String? provider; // 产生本条消息的供应商标识 (仅 assistant)
  final String? model; // 产生本条消息的模型 ID (仅 assistant)

  /// 中段系统指令动态新增/更新的函数工具列表 (仅 role == system，Interactions API)
  final List<MidConversationToolSpec> addedTools;

  /// 中段系统指令动态移除的函数工具名列表 (仅 role == system，Interactions API)
  final List<String> removedToolNames;

  /// 工具结果附带的图片 (base64，仅 role == tool)
  final String? _imageBase64;

  /// 工具结果附带的外置图片文件路径（从历史恢复时避免 Base64 常驻内存）
  final String? imageFilePath;

  /// 工具结果附带图片的 MIME 类型 (默认 image/png)
  final String imageMimeType;

  /// 是否在聊天消息区直接向用户展示工具结果媒体（默认 false，仅在工具详情中查看）
  final bool displayInChat;

  /// 是否将工具结果媒体作为多模态视觉输入发送给 LLM（默认 true）
  final bool sendImageToLlm;

  /// 消息附带的图片列表（用户消息图片附件，或工具结果的多图/带元信息媒体列表）
  final List<AgentMessageImage> images;

  /// 用户消息附带的文本/代码/配置文件附件（仅 role == user）
  final List<AgentMessageFile> files;

  /// 仅注入到 LLM 请求上下文的附加说明（如自动关联的词库角色设定），
  /// 不直接显示在用户可见消息气泡中。
  final String? llmContext;

  /// 图片所属的发送轮次 (AgentHarness 每次自增)。
  /// 只有与当前轮次相等时图片数据才会真正发给模型 (一次性展示)，
  /// 更早轮次的图片在构建请求时折叠为固定占位文本，控制视觉 Token
  /// 并保持提示缓存前缀稳定。不落盘会话记录，恢复的历史消息恒为 0。
  final int imageEpoch;

  final bool isStreaming;
  final DateTime createdAt;

  Future<Uint8List?>? _inflightImageBytes;
  Future<String?>? _inflightImageBase64;
  final Object _inlineImageCacheToken;

  Object get _imageCacheKey {
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) return 'tool_file:$path';
    return _inlineImageCacheToken;
  }

  /// 是否已在内存持有内联工具图片 base64
  bool get hasInlineImageBase64 =>
      _imageBase64 != null && _imageBase64.isNotEmpty;

  /// 已缓存的工具图片字节（不触发磁盘读）
  Uint8List? get cachedImageBytes =>
      _decodedImageByteCache.peek(_imageCacheKey);

  /// 从共享 LRU 缓存中移除本消息的工具图片条目（外置替换时立即释放内存）
  void evictCachedImageBytes() {
    _decodedImageByteCache.remove(_inlineImageCacheToken);
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      _decodedImageByteCache.remove('tool_file:$path');
    }
  }

  /// 异步加载并缓存工具结果附带图片字节，合并并发请求
  Future<Uint8List?> loadImageBytes() {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) return Future<Uint8List?>.value(cached);
    final inflight = _inflightImageBytes;
    if (inflight != null) return inflight;

    final future = _loadImageBytesInternal().whenComplete(() {
      _inflightImageBytes = null;
    });
    _inflightImageBytes = future;
    return future;
  }

  Future<Uint8List?> _loadImageBytesInternal() async {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      final decoded = await runIsolated(_decodeBase64Isolate, _imageBase64);
      _decodedImageByteCache.put(_imageCacheKey, decoded);
      return decoded;
    }
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) {
          final raw = await file.readAsBytes();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_imageCacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessage',
          operation: 'loadImageBytes',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }

  /// 异步加载工具结果附带图片 Base64（外置附件后台编码且不常驻内存，合并并发请求）
  Future<String?> loadImageBase64() {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      return Future<String?>.value(_imageBase64);
    }
    final inflight = _inflightImageBase64;
    if (inflight != null) return inflight;

    final future = _loadImageBase64Internal().whenComplete(() {
      _inflightImageBase64 = null;
    });
    _inflightImageBase64 = future;
    return future;
  }

  Future<String?> _loadImageBase64Internal() async {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) {
      return cached.isEmpty ? null : base64EncodeIsolated(cached);
    }
    final path = imageFilePath;
    if (path == null || path.isEmpty) return _imageBase64;
    try {
      final file = File(path);
      if (await file.exists()) {
        final raw = await file.readAsBytes();
        if (raw.isNotEmpty) {
          return await base64EncodeIsolated(raw);
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AgentMessage',
        operation: 'loadImageBase64',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  /// 工具结果附带的图片 base64（外置附件按需临时编码，平时零 RAM 驻留）
  String? get imageBase64 {
    if (_imageBase64 != null && _imageBase64.isNotEmpty) return _imageBase64;
    final path = imageFilePath;
    if (path == null || path.isEmpty) return _imageBase64;
    final raw = imageBytes;
    return (raw == null || raw.isEmpty) ? null : base64Encode(raw);
  }

  /// 是否携带主单图工具附件（内存 base64 或外置文件路径）
  bool get hasPrimaryToolImage =>
      (_imageBase64 != null && _imageBase64.isNotEmpty) ||
      (imageFilePath != null && imageFilePath!.isNotEmpty);

  /// 是否携带工具结果附带图片（兼容主单图与多图列表）
  bool get hasToolImage =>
      hasPrimaryToolImage ||
      (role == AgentRole.tool && images.any((i) => i.hasImage));

  /// 工具结果是否需要在聊天区正文直接向用户展示图片/动图
  bool get hasChatDisplayImages => chatDisplayImages.isNotEmpty;

  /// 提取工具结果携带的全部媒体附件（兼容主单图与多图列表，保持顺序）
  List<AgentMessageImage> get resolvedToolImages {
    if (role != AgentRole.tool) return const [];
    final list = <AgentMessageImage>[];
    if (hasPrimaryToolImage) {
      list.add(
        AgentMessageImage(
          base64: _imageBase64 ?? '',
          mimeType: imageMimeType,
          filePath: imageFilePath,
          displayInChat: displayInChat,
          sendImageToLlm: sendImageToLlm,
        ),
      );
    }
    for (final img in images) {
      if (img.hasImage) list.add(img);
    }
    return list;
  }

  /// 工具结果中路由到聊天正文区直接展示的图片列表（单图覆盖优先，否则回退消息级 displayInChat）
  List<AgentMessageImage> get chatDisplayImages {
    if (role != AgentRole.tool) return const [];
    return [
      for (final img in resolvedToolImages)
        if (img.displayInChat ?? displayInChat) img,
    ];
  }

  /// 工具结果中保留在工具展开详情面板展示的图片列表（不直出到聊天正文区）
  List<AgentMessageImage> get toolDetailImages {
    if (role != AgentRole.tool) return const [];
    return [
      for (final img in resolvedToolImages)
        if (!(img.displayInChat ?? displayInChat)) img,
    ];
  }

  /// 工具结果中应发给多模态 LLM 视觉通道的图片列表（单图覆盖优先，否则回退消息级 sendImageToLlm）
  List<AgentMessageImage> get visionToolImages {
    if (role != AgentRole.tool) return const [];
    return [
      for (final img in resolvedToolImages)
        if (img.sendImageToLlm ?? sendImageToLlm) img,
    ];
  }

  /// 提取用户消息中可发给多模态 LLM 的 `(base64, mimeType)` 列表，跳过空载荷附件。
  List<({String base64, String mimeType})> userImagePayloads({
    Map<Object, String>? preloadedBase64,
  }) {
    if (role != AgentRole.user || images.isEmpty) return const [];
    final payloads = <({String base64, String mimeType})>[];
    for (final img in images) {
      final b64 = preloadedBase64?[img] ?? img.base64;
      if (b64.isEmpty) continue;
      payloads.add((base64: b64, mimeType: img.mimeType));
    }
    return payloads;
  }

  /// 提取工具结果中应发给多模态 LLM 的 `(base64, mimeType)` 列表；
  /// 按单图 [AgentMessageImage.sendImageToLlm]（回退消息级 [sendImageToLlm]）过滤。
  List<({String base64, String mimeType})> visionToolImagePayloads({
    Map<Object, String>? preloadedBase64,
  }) {
    if (role != AgentRole.tool || !hasVisionImages) return const [];
    final payloads = <({String base64, String mimeType})>[];
    if (hasPrimaryToolImage && sendImageToLlm) {
      final b64 = preloadedBase64?[this] ?? imageBase64;
      if (b64 != null && b64.isNotEmpty) {
        payloads.add((base64: b64, mimeType: imageMimeType));
      }
    }
    for (final img in images) {
      if (!img.hasImage || !(img.sendImageToLlm ?? sendImageToLlm)) continue;
      final b64 = preloadedBase64?[img] ?? img.base64;
      if (b64.isNotEmpty) {
        payloads.add((base64: b64, mimeType: img.mimeType));
      }
    }
    return payloads;
  }

  /// 工具结果附带图片的解码二进制字节（共享字节预算 LRU 缓存；外置附件按需读取）
  Uint8List? get imageBytes {
    final cached = _decodedImageByteCache.get(_imageCacheKey);
    if (cached != null) return cached;
    if (_imageBase64 != null && _imageBase64.isNotEmpty) {
      final decoded = Uint8List.fromList(base64Decode(_imageBase64));
      _decodedImageByteCache.put(_imageCacheKey, decoded);
      return decoded;
    }
    final path = imageFilePath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          final raw = file.readAsBytesSync();
          if (raw.isNotEmpty) {
            _decodedImageByteCache.put(_imageCacheKey, raw);
            return raw;
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'AgentMessage',
          operation: 'readImageBytesSync',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }

  /// "provider/model" 聚合键 (用量统计用)
  String? get providerModelKey =>
      (provider == null || provider!.isEmpty || model == null || model!.isEmpty)
      ? null
      : '$provider/$model';

  /// 是否携带中段动态工具变更 (added_tools / removed_tools)
  bool get hasMidConversationTools =>
      addedTools.isNotEmpty || removedToolNames.isNotEmpty;

  /// 是否为用户通过 `/sys` 主动注入的中段系统指令
  bool get isUserSystemInstruction =>
      role == AgentRole.system && id.startsWith('sys_user_');

  /// 是否为本地斜杠命令生成的提示信息（仅在 UI 与会话历史展示，不发送给模型）
  bool get isLocalInfoMessage =>
      role == AgentRole.assistant && id.startsWith('info_');

  AgentMessage({
    required this.id,
    required this.role,
    this.content = '',
    this.thoughts = '',
    this.thoughtSignature,
    this.reasoningRecords = const [],
    this.replyNumber,
    this.toolCalls,
    this.toolCallId,
    this.toolName,
    this.isError = false,
    this.usage,
    this.provider,
    this.model,
    this.addedTools = const [],
    this.removedToolNames = const [],
    this._imageBase64,
    this.imageFilePath,
    this.imageMimeType = 'image/png',
    this.displayInChat = false,
    this.sendImageToLlm = true,
    this.images = const [],
    this.files = const [],
    this.llmContext,
    this.imageEpoch = 0,
    this.isStreaming = false,
    DateTime? createdAt,
    Object? inlineImageCacheToken,
  }) : createdAt = createdAt ?? DateTime.now(),
       _inlineImageCacheToken = inlineImageCacheToken ?? Object();

  AgentMessage copyWith({
    String? id,
    AgentRole? role,
    String? content,
    String? thoughts,
    String? thoughtSignature,
    List<ReasoningRecord>? reasoningRecords,
    int? replyNumber,
    List<ToolCall>? toolCalls,
    String? toolCallId,
    String? toolName,
    bool? isError,
    TokenUsage? usage,
    String? provider,
    String? model,
    List<MidConversationToolSpec>? addedTools,
    List<String>? removedToolNames,
    bool? isStreaming,
    DateTime? createdAt,
    String? imageBase64,
    bool clearImageBase64 = false,
    String? imageFilePath,
    String? imageMimeType,
    bool? displayInChat,
    bool? sendImageToLlm,
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    String? llmContext,
    int? imageEpoch,
  }) {
    final nextImageBase64 = clearImageBase64
        ? null
        : (imageBase64 ?? _imageBase64);
    final nextImageFilePath = imageFilePath ?? this.imageFilePath;
    final reuseInlineToken =
        !clearImageBase64 && imageBase64 == null && imageFilePath == null;
    return AgentMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      thoughts: thoughts ?? this.thoughts,
      thoughtSignature: thoughtSignature ?? this.thoughtSignature,
      reasoningRecords: reasoningRecords ?? this.reasoningRecords,
      replyNumber: replyNumber ?? this.replyNumber,
      toolCalls: toolCalls ?? this.toolCalls,
      toolCallId: toolCallId ?? this.toolCallId,
      toolName: toolName ?? this.toolName,
      isError: isError ?? this.isError,
      usage: usage ?? this.usage,
      provider: provider ?? this.provider,
      model: model ?? this.model,
      addedTools: addedTools ?? this.addedTools,
      removedToolNames: removedToolNames ?? this.removedToolNames,
      imageBase64: nextImageBase64,
      imageFilePath: nextImageFilePath,
      imageMimeType: imageMimeType ?? this.imageMimeType,
      displayInChat: displayInChat ?? this.displayInChat,
      sendImageToLlm: sendImageToLlm ?? this.sendImageToLlm,
      images: images ?? this.images,
      files: files ?? this.files,
      llmContext: llmContext ?? this.llmContext,
      imageEpoch: imageEpoch ?? this.imageEpoch,
      isStreaming: isStreaming ?? this.isStreaming,
      createdAt: createdAt ?? this.createdAt,
      inlineImageCacheToken: reuseInlineToken ? _inlineImageCacheToken : null,
    );
  }

  /// 是否携带供视觉模型查看的图片数据 (用户附件或允许发给 LLM 的工具结果附件)
  bool get hasVisionImages =>
      (role == AgentRole.user && images.any((i) => i.hasImage)) ||
      (role == AgentRole.tool && visionToolImages.isNotEmpty);

  /// 生成"图片已折叠"的请求替身：清除全部图片数据，正文末尾附加固定占位符。
  /// 仅用于构建 LLM 请求 (UI 展示与会话落盘仍保留原消息)，占位文本必须
  /// 恒定不变，否则会击穿提示缓存前缀。
  AgentMessage withVisionImagesCollapsed(String placeholder) {
    return AgentMessage(
      id: id,
      role: role,
      content: content.isEmpty ? placeholder : '$content\n\n$placeholder',
      thoughts: thoughts,
      thoughtSignature: thoughtSignature,
      reasoningRecords: reasoningRecords,
      replyNumber: replyNumber,
      toolCalls: toolCalls,
      toolCallId: toolCallId,
      toolName: toolName,
      isError: isError,
      usage: usage,
      provider: provider,
      model: model,
      addedTools: addedTools,
      removedToolNames: removedToolNames,
      imageMimeType: imageMimeType,
      displayInChat: displayInChat,
      sendImageToLlm: false,
      images: const [],
      files: files,
      llmContext: llmContext,
      imageEpoch: imageEpoch,
      isStreaming: isStreaming,
      createdAt: createdAt,
    );
  }

  /// 生成仅保留最近 [keepCount] 张可发送工具视觉图的请求替身：
  /// - [keepCount] <= 0 时等价于 [withVisionImagesCollapsed]；
  /// - [keepCount] >= [visionToolImages].length 时原样返回 `this`；
  /// - 仅用于构建 LLM 请求替身，不改变原消息的 UI 展示与会话持久化原图。
  AgentMessage withRecentVisionToolImages(
    int keepCount, {
    required String collapsedPlaceholder,
  }) {
    if (role != AgentRole.tool) return this;
    final visionImages = visionToolImages;
    if (visionImages.isEmpty || keepCount >= visionImages.length) {
      return this;
    }
    if (keepCount <= 0) {
      return withVisionImagesCollapsed(collapsedPlaceholder);
    }
    final kept = visionImages.sublist(visionImages.length - keepCount);
    return AgentMessage(
      id: id,
      role: role,
      content: content.isEmpty
          ? collapsedPlaceholder
          : '$content\n\n$collapsedPlaceholder',
      thoughts: thoughts,
      thoughtSignature: thoughtSignature,
      reasoningRecords: reasoningRecords,
      replyNumber: replyNumber,
      toolCalls: toolCalls,
      toolCallId: toolCallId,
      toolName: toolName,
      isError: isError,
      usage: usage,
      provider: provider,
      model: model,
      addedTools: addedTools,
      removedToolNames: removedToolNames,
      imageMimeType: imageMimeType,
      displayInChat: displayInChat,
      sendImageToLlm: true,
      images: kept,
      files: files,
      llmContext: llmContext,
      imageEpoch: imageEpoch,
      isStreaming: isStreaming,
      createdAt: createdAt,
    );
  }

  /// 剥离跨模型/跨供应商的思维链推理与加密签名元数据，保留其余全部消息字段与图片状态。
  AgentMessage withoutReasoningMetadata() {
    final cleanedCalls = toolCalls
        ?.map(
          (tc) => ToolCall(id: tc.id, name: tc.name, arguments: tc.arguments),
        )
        .toList();
    return AgentMessage(
      id: id,
      role: role,
      content: content,
      thoughts: '',
      thoughtSignature: null,
      reasoningRecords: const [],
      replyNumber: replyNumber,
      toolCalls: cleanedCalls,
      toolCallId: toolCallId,
      toolName: toolName,
      isError: isError,
      usage: usage,
      provider: provider,
      model: model,
      addedTools: addedTools,
      removedToolNames: removedToolNames,
      imageBase64: _imageBase64,
      imageFilePath: imageFilePath,
      imageMimeType: imageMimeType,
      displayInChat: displayInChat,
      sendImageToLlm: sendImageToLlm,
      images: images,
      files: files,
      llmContext: llmContext,
      imageEpoch: imageEpoch,
      isStreaming: isStreaming,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toOpenAiJson({Map<Object, String>? preloadedBase64}) {
    final map = <String, dynamic>{'role': role.value, 'content': content};
    if (toolCalls != null && toolCalls!.isNotEmpty) {
      map['tool_calls'] = toolCalls!.map((t) => t.toOpenAiJson()).toList();
    }
    if (toolCallId != null) {
      map['tool_call_id'] = toolCallId;
    }
    // 工具结果携带视觉图片时，content 升级为 OpenAI 多模态内容块数组
    // (text + image_url data URL)，供视觉模型直接查看。
    if (role == AgentRole.tool && hasVisionImages) {
      final toolPayloads = visionToolImagePayloads(
        preloadedBase64: preloadedBase64,
      );
      if (toolPayloads.isNotEmpty) {
        map['content'] = [
          {'type': 'text', 'text': content},
          for (final img in toolPayloads)
            {
              'type': 'image_url',
              'image_url': {'url': 'data:${img.mimeType};base64,${img.base64}'},
            },
        ];
      }
    }
    // 用户消息携带有效图片时，content 同样升级为多模态内容块数组
    if (role == AgentRole.user && images.isNotEmpty) {
      final userPayloads = userImagePayloads(preloadedBase64: preloadedBase64);
      if (userPayloads.isNotEmpty) {
        map['content'] = [
          if (content.isNotEmpty) {'type': 'text', 'text': content},
          for (final img in userPayloads)
            {
              'type': 'image_url',
              'image_url': {'url': 'data:${img.mimeType};base64,${img.base64}'},
            },
        ];
      }
    }
    return map;
  }
}

/// 异步预加载消息列表中所有外置图片的 Base64 编码，返回的 Map 仅在当次请求序列化期间存活，不常驻 RAM。
Future<Map<Object, String>> preloadMessageImagesBase64(
  List<AgentMessage> messages,
) async {
  final result = <Object, String>{};
  final tasks = <Future<void>>[];
  for (final msg in messages) {
    if (msg.role == AgentRole.user && msg.images.isNotEmpty) {
      for (final img in msg.images) {
        if (img.hasInlineBase64 || !img.hasImage) continue;
        tasks.add(
          img.loadBase64().then((b64) {
            if (b64.isNotEmpty) result[img] = b64;
          }),
        );
      }
    } else if (msg.role == AgentRole.tool && msg.hasVisionImages) {
      if (msg.hasPrimaryToolImage &&
          msg.sendImageToLlm &&
          !msg.hasInlineImageBase64) {
        tasks.add(
          msg.loadImageBase64().then((b64) {
            if (b64 != null && b64.isNotEmpty) result[msg] = b64;
          }),
        );
      }
      for (final img in msg.images) {
        if (img.hasInlineBase64 ||
            !img.hasImage ||
            !(img.sendImageToLlm ?? msg.sendImageToLlm)) {
          continue;
        }
        tasks.add(
          img.loadBase64().then((b64) {
            if (b64.isNotEmpty) result[img] = b64;
          }),
        );
      }
    }
  }
  if (tasks.isNotEmpty) {
    await Future.wait(tasks);
  }
  return result;
}
