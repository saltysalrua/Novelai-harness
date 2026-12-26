part of '../prompt_library_tools.dart';

/// 词库条目预览图设置工具
///
/// 支持三种来源：画板历史图片索引、本地图片文件路径、清除预览图。
class SetPromptLibraryPreviewTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryUpdateEntry updateEntry;
  final PromptLibraryInboxGetter? getInboxItems;

  /// 画板历史图片列表 (从新到旧，索引 0 为最新)
  final PromptLibraryHistoryGetter? getHistory;

  /// 历史图片大图字节按需加载器 (内存缺失时从磁盘缓存回载)
  final PromptLibraryImageBytesLoader? loadImageBytes;

  /// 预览图字节落盘器
  final PromptLibraryPreviewBytesSaver? savePreviewBytes;

  /// 外部图片路径复制器
  final PromptLibraryPreviewPathCopier? copyPreviewFromPath;

  /// 允许通过 image_path 读取图片的根目录列表（未配置时默认拒绝 image_path）
  final FutureOr<List<String>> Function()? getAllowedImageDirs;

  /// 预览图降采样回调（默认使用 `skia_image_codec.dart` 的 `downscalePreviewBytes`）
  final PromptLibraryPreviewDownscaler downscalePreview;

  SetPromptLibraryPreviewTool({
    required this.getEntries,
    required this.updateEntry,
    this.getInboxItems,
    this.getHistory,
    this.loadImageBytes,
    this.savePreviewBytes,
    this.copyPreviewFromPath,
    this.getAllowedImageDirs,
    PromptLibraryPreviewDownscaler? downscalePreview,
  }) : downscalePreview = downscalePreview ?? downscalePreviewBytes,
       super(
         name: 'set_prompt_library_preview',
         label: '设置词库预览图',
         executionMode: ToolExecutionMode.sequential,
         description:
             '为词库条目设置预览图 (词库画廊卡片上展示的缩略图)。'
             '三种来源任选其一：index 指定画板历史图片索引 (从新到旧，0 为最新，'
             '典型用法是先生成图片再取 index 0)；image_path 指定本地图片文件路径；'
             'clear 为 true 时清除该条目的预览图。'
             '超过 1024px 长边的图片会自动等比压缩为 PNG 后存入托管预览目录。',
         parameters: const {
           'type': 'object',
           'required': ['id'],
           'properties': {
             'id': {'type': 'string', 'description': '词库条目 ID'},
             'index': {
               'type': 'integer',
               'description': '画板历史图片索引 (从新到旧，0 为最新一张)',
             },
             'image_path': {
               'type': 'string',
               'description': '本地图片文件绝对路径 (如保存目录中的 PNG)',
             },
             'clear': {'type': 'boolean', 'description': '为 true 时清除该条目的预览图'},
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final id = parseTextArg(args['id']);
    if (id.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: 'id 为必填项。');
    }

    final entries = getEntries();
    final idx = entries.indexWhere((e) => e.id == id);
    if (idx == -1) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '未找到 ID 为 "$id" 的词库条目。可先调用 prompt_library(action: "search") 查询。',
      );
    }

    final current = entries[idx];

    // 1. 清除预览图 (兼容 clear / clear_preview)
    final clearFlag =
        parseBoolArg(args['clear'], false) ||
        parseBoolArg(args['clear_preview'], false);
    if (clearFlag) {
      if (current.previewImagePath == null) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '条目「${current.title}」($id) 本就没有预览图，无需清除。',
        );
      }
      final updated = current.copyWith(
        clearPreviewImage: true,
        updatedAt: DateTime.now(),
      );
      await updateEntry(updated);
      return ToolResult(
        toolCallId: toolCallId,
        content: '已清除条目「${current.title}」($id) 的预览图。',
      );
    }

    // 2. 待整理区图片索引来源
    final inboxId = parseTextArg(args['inbox_id']);
    if (inboxId.isNotEmpty) {
      return _applyFromInbox(toolCallId, current, inboxId);
    }

    // 3. 画板历史图片索引来源 (兼容 index / image_index)
    final rawHistoryIndex = args.containsKey('index')
        ? args['index']
        : args['image_index'];
    if (rawHistoryIndex != null) {
      return _applyFromHistoryIndex(toolCallId, {
        'index': rawHistoryIndex,
      }, current);
    }

    // 4. 本地图片路径来源
    final imagePath = parseTextArg(args['image_path']);
    if (imagePath.isNotEmpty) {
      return _applyFromPath(toolCallId, current, imagePath);
    }

    return ToolResult.error(
      toolCallId: toolCallId,
      content:
          '未指定预览图来源：请传入 index / image_index (画板历史图片索引)、inbox_id (待整理区条目 ID)、'
          'image_path (本地图片路径) 或 clear: true (清除预览图)。',
    );
  }

  Future<ToolResult> _applyFromInbox(
    String toolCallId,
    PromptComboEntry current,
    String inboxId,
  ) async {
    final inboxItems = getInboxItems?.call() ?? const <PromptInboxItem>[];
    final target = inboxItems.where((e) => e.id == inboxId).firstOrNull;
    if (target == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 "$inboxId" 的待整理区条目。',
      );
    }
    final path = target.imagePath?.trim();
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '待整理区条目 "$inboxId" 没有可用的图片文件。',
      );
    }
    final updated = current.copyWith(
      previewImagePath: path,
      updatedAt: DateTime.now(),
    );
    await updateEntry(updated);
    return ToolResult(
      toolCallId: toolCallId,
      content:
          '已为条目「${current.title}」(${current.id}) 设置预览图 (来源: 待整理区 $inboxId)。\n'
          '${formatPromptComboEntry(updated)}',
    );
  }

  Future<ToolResult> _applyFromHistoryIndex(
    String toolCallId,
    Map<String, dynamic> args,
    PromptComboEntry current,
  ) async {
    final history = getHistory?.call() ?? const <NaiGeneratedImage>[];
    if (history.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '画板当前没有任何历史图片，无法按索引取图。可改用 image_path 指定本地图片。',
      );
    }

    final rawIndex = args['index'];
    int index = -1;
    if (rawIndex is int) {
      index = rawIndex;
    } else if (rawIndex is num) {
      index = rawIndex.toInt();
    } else if (rawIndex is String) {
      index = int.tryParse(rawIndex) ?? -1;
    }
    if (index < 0 || index >= history.length) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '指定的图片索引 $index 超出范围。当前共有 ${history.length} 张历史图片，'
            '有效索引范围为 0 到 ${history.length - 1}。',
      );
    }

    final image = history[index];
    final loader = loadImageBytes;
    Uint8List? bytes;
    if (loader != null) {
      try {
        bytes = await loader(image);
      } catch (_) {
        bytes = null;
      }
    }
    if (bytes == null || bytes.isEmpty) {
      bytes = image.bytes.isNotEmpty ? image.bytes : null;
    }
    if (bytes == null || bytes.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未能加载索引 $index 图片「${image.id}」的图像字节 (磁盘缓存可能已失效)。',
      );
    }

    final saver = savePreviewBytes;
    if (saver == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境未接入预览图存储服务。',
      );
    }

    final scaled = await downscalePreview(bytes);
    final savedPath = await saver(scaled);
    if (savedPath == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '预览图保存失败 (写入托管预览目录时出错)。',
      );
    }

    final updated = current.copyWith(
      previewImagePath: savedPath,
      updatedAt: DateTime.now(),
    );
    await updateEntry(updated);

    return ToolResult(
      toolCallId: toolCallId,
      content:
          '已为条目「${current.title}」(${current.id}) 设置预览图 '
          '(来源: 画板历史图片 索引 $index, ${bytes.lengthInBytes ~/ 1024} KB → '
          '${scaled.lengthInBytes ~/ 1024} KB)。\n'
          '${formatPromptComboEntry(updated)}',
    );
  }

  Future<ToolResult> _applyFromPath(
    String toolCallId,
    PromptComboEntry current,
    String imagePath,
  ) async {
    final saver = savePreviewBytes;
    final copier = copyPreviewFromPath;
    if (saver == null && copier == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境未接入预览图存储服务。',
      );
    }

    final allowedDirs = await getAllowedImageDirs?.call() ?? const <String>[];
    final loaded = await LocalImagePathGuard.loadValidatedImage(
      rawPath: imagePath,
      allowedRoots: allowedDirs,
    );
    if (!loaded.isValid) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: loaded.errorMessage!,
      );
    }

    final String? savedPath;
    if (saver != null) {
      final scaled = await downscalePreview(loaded.bytes!);
      savedPath = await saver(scaled);
    } else {
      savedPath = await copier!(loaded.canonicalPath!);
    }
    if (savedPath == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未能从路径读取图片（保存托管预览图失败）。',
      );
    }

    final updated = current.copyWith(
      previewImagePath: savedPath,
      updatedAt: DateTime.now(),
    );
    await updateEntry(updated);

    return ToolResult(
      toolCallId: toolCallId,
      content:
          '已为条目「${current.title}」(${current.id}) 设置预览图。\n'
          '${formatPromptComboEntry(updated)}',
    );
  }
}

/// 独立后台预览图生成回调签名（用于待整理区分离后自动重跑预览图，不污染工作台与画板历史）
typedef GenerateLibraryPreviewCallback =
    Future<({bool ok, String message})> Function({
      required PromptComboEntry entry,
      required String prompt,
      String negativePrompt,
      List<PromptInboxCharacter> characterPrompts,
      int width,
      int height,
    });

/// 词库条目独立预览图重跑工具（仅后台整理 Agent 在开启「分离后自动重跑预览图」时注册）
class GenerateLibraryPreviewTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final GenerateLibraryPreviewCallback generatePreview;

  GenerateLibraryPreviewTool({
    required this.getEntries,
    required this.generatePreview,
  }) : super(
         name: 'generate_library_preview',
         label: '重跑词库预览图',
         executionMode: ToolExecutionMode.sequential,
         description:
             '为指定词库条目独立生成一张专属预览图并自动绑定（不会覆盖工作台参数也不会污染画板历史；'
             '严格限制在 Opus 免费区间尺寸内）。适合把一张图拆出的角色/服装/构图/环境分别重跑独立预览图。',
         parameters: const {
           'type': 'object',
           'required': ['entry_id', 'prompt'],
           'properties': {
             'entry_id': {'type': 'string', 'description': '要更新预览图的词库条目 ID'},
             'prompt': {
               'type': 'string',
               'description':
                   '用于生成该条目专属预览图的正向提示词（英文 Danbooru 标签；服装可结合所属角色，构图可用简洁主体展示）',
             },
             'negative_prompt': {'type': 'string', 'description': '可选：负面提示词'},
             'character_prompts': {
               'type': 'array',
               'description': '可选：多角色提示词数组 [{name, prompt, negative_prompt}]',
               'items': {
                 'type': 'object',
                 'properties': {
                   'name': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                 },
               },
             },
             'width': {
               'type': 'integer',
               'description': '可选宽度 (64 倍数，默认 832；像素总数不超过 1048576)',
             },
             'height': {
               'type': 'integer',
               'description': '可选高度 (64 倍数，默认 1216；像素总数不超过 1048576)',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final entryId = parseTextArg(args['entry_id'] ?? args['id']);
    final prompt = parseTextArg(args['prompt']);
    if (entryId.isEmpty || prompt.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'entry_id 与 prompt 均为必填项。',
      );
    }
    final entry = getEntries().where((e) => e.id == entryId).firstOrNull;
    if (entry == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 "$entryId" 的词库条目。',
      );
    }

    var width = parseIntArg(args['width'], 832).clamp(512, 1216);
    var height = parseIntArg(args['height'], 1216).clamp(512, 1216);
    width = (width ~/ 64) * 64;
    height = (height ~/ 64) * 64;
    if (width * height > 1048576) {
      width = 832;
      height = 1216;
    }

    final negative = parseTextArg(args['negative_prompt']);
    final chars = _parseCharacterPrompts(args['character_prompts']);
    final outcome = await generatePreview(
      entry: entry,
      prompt: prompt,
      negativePrompt: negative,
      characterPrompts: chars,
      width: width,
      height: height,
    );
    return ToolResult(
      toolCallId: toolCallId,
      content: outcome.message,
      isError: !outcome.ok,
    );
  }
}
