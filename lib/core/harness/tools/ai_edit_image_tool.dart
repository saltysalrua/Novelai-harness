import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/local_image_path_guard.dart';
import 'package:novelai_harness/core/harness/tools/novelai_tools.dart';

/// AI 整图编辑工具：把整张图片发给外部绘图模型 (如 nano banana) 按指令重绘
///
/// 走绘图模型供应商计费 (不消耗 Anlas 点数)；供应商与模型在
/// 设置 → Models 页「AI 整图编辑」中单独配置，独立于对话 LLM。
class AiEditImageTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;
  final OnImageGeneratedCallback? _onGenerated;
  final OnBeforeGenerateCallback? _onBeforeGenerate;

  AiEditImageTool({
    required this._repository,
    required this._configService,
    this._onGenerated,
    this._onBeforeGenerate,
  }) : super(
         name: 'ai_edit_image',
         label: 'AI 整图编辑',
         executionMode: ToolExecutionMode.sequential,
         description:
             '把整张图片发给外部绘图模型 (如 Nano Banana 3 / Seedream 5.0 / gpt-image)，'
             '按自然语言指令重绘整张图片，或执行直接超分 (2K/4K/8K)、透明背景抠图/编辑、'
             '图层拆分 (全画幅透明 PNG 图层) 与分层可编辑 SVG 导出。\n'
             '适用场景：全局风格转换、整体构图调整、精准对象编辑/HEX 改色、透明立绘抠图、'
             '拆层与矢量海报导出 (NovelAI 局部修复只擅长小区域细节重绘，整图级改动请用本工具)。\n'
             '不消耗 Anlas 点数，计费走绘图模型供应商 (需在设置 Models 页配置)。\n'
             'prompt 必须是清晰的自然语言修改指令 (如 "把背景换成夕阳下的海滩，保持人物不变")，'
             '不要堆 Danbooru 标签；upscale/decompose/svg_layering 任务可省略 prompt。',
         parameters: {
           'type': 'object',
           'properties': {
             'prompt': {
               'type': 'string',
               'description':
                   '自然语言修改指令，描述想把整张图片改成什么样 (标准编辑留空则复用工作台当前提示词；upscale 忽略文本指令)',
             },
             'task': {
               'type': 'string',
               'enum': ['edit', 'upscale', 'decompose', 'svg_layering'],
               'description':
                   '任务模式：edit=标准整图编辑 (默认)，upscale=直接高清放大 (2K/4K/8K 不重画构图)，'
                   'decompose=图层拆分 (返回补全背景 + 透明前景多层 PNG)，svg_layering=分层可编辑 SVG 导出',
             },
             'aspect_ratio': {
               'type': 'string',
               'enum': [
                 'auto',
                 '1:1',
                 '2:3',
                 '3:2',
                 '3:4',
                 '4:3',
                 '4:5',
                 '5:4',
                 '9:16',
                 '16:9',
                 '21:9',
                 '1:4',
                 '4:1',
                 '1:8',
                 '8:1',
               ],
               'description': '生图比例，auto 或留空 = 跟随原图；不同绘图模型支持的子集不同，不被支持的值会被忽略',
             },
             'resolution': {
               'type': 'string',
               'enum': ['1K', '1.5K', '2K', '4K', '8K'],
               'description':
                   '生图分辨率档位，留空 = 默认；Nano Banana 3 支持 1K/2K/4K/8K，Seedream 5.0 支持 1K/1.5K/2K',
             },
             'transparent_background': {
               'type': 'boolean',
               'description':
                   '是否输出原生透明背景 RGBA PNG (适合立绘抠图/贴纸/免抠元素；图层拆分与直接超分时忽略)',
             },
             'thinking_level': {
               'type': 'string',
               'enum': ['minimal', 'medium', 'high'],
               'description':
                   '思考强度 (Nano Banana 3)：minimal=快速，medium=均衡，high=适合复杂拆层与密集构图',
             },
             'previous_interaction_id': {
               'type': 'string',
               'description':
                   '上一轮 Google Interactions API 返回的 interaction_id；传入后可在标准编辑中多轮连续微调而无需重传底图',
             },
             'image_index': {
               'type': 'integer',
               'description': '历史图片索引 (0 表示最新图，1 表示次新图，默认 0)',
             },
             'image_path': {
               'type': 'string',
               'description': '本地图片绝对路径 (若指定则优先使用该图片)',
             },
           },
           'required': <String>[],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      final provider = config.imageEditProvider;
      if (provider == null) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '错误：未配置 AI 整图编辑的绘图模型。请先在设置 → Models 页「AI 整图编辑」'
              '选择具备图像输出能力的供应商与模型 (如 nano banana / gpt-image)。',
          isError: true,
        );
      }
      if (provider.apiKey.trim().isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '错误：绘图模型供应商「${provider.name}」未配置 API Key。',
          isError: true,
        );
      }

      // 1. 解析目标底图
      NaiGeneratedImage? targetImage;
      final imagePath = args['image_path'] as String?;
      if (imagePath != null && imagePath.trim().isNotEmpty) {
        final loaded = await LocalImagePathGuard.loadValidatedImage(
          rawPath: imagePath,
          allowedRoots: [config.saveDirectory],
        );
        if (!loaded.isValid) {
          return ToolResult(
            toolCallId: toolCallId,
            content: loaded.errorMessage!,
            isError: true,
          );
        }
        targetImage = NaiGeneratedImage(
          id: 'file_${DateTime.now().millisecondsSinceEpoch}',
          bytes: loaded.bytes!,
          localFilePath: loaded.canonicalPath!,
          params: NaiGenerationParams(
            prompt: '',
            width: loaded.width!,
            height: loaded.height!,
          ),
          createdAt: DateTime.now(),
          seed: 0,
          isOpusFree: false,
        );
      }

      if (targetImage == null) {
        final imageIndex = (args['image_index'] as num?)?.toInt() ?? 0;
        if (_repository.history.isNotEmpty) {
          final validIndex = imageIndex.clamp(
            0,
            _repository.history.length - 1,
          );
          targetImage = _repository.history[validIndex];
        }
      }

      if (targetImage == null) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '错误：未找到可供编辑的底图，请先生成图片或提供本地图片路径。',
          isError: true,
        );
      }

      final task = AiImageEditTask.fromId(args['task'] as String?);
      final promptArg = args['prompt'] as String?;
      final prompt = (promptArg != null && promptArg.trim().isNotEmpty)
          ? promptArg
          : (task == AiImageEditTask.edit ? targetImage.params.prompt : '');

      if (task == AiImageEditTask.edit && prompt.trim().isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '错误：缺少修改指令。请在 prompt 参数中描述要把整张图片改成什么样。',
          isError: true,
        );
      }

      // 生图比例、分辨率与 Nano Banana 3 高级参数 (auto = 跟随原图)
      final aspectArg = args['aspect_ratio'] as String?;
      final aspectRatio = (aspectArg == null || aspectArg == 'auto')
          ? ''
          : aspectArg;
      final resolution = args['resolution'] as String? ?? '';
      final transparentBackground = args['transparent_background'] == true;
      final thinkingLevel = args['thinking_level'] as String? ?? '';
      final previousInteractionId = args['previous_interaction_id'] as String?;

      final sourceBytes = await _repository.loadHistoryImageBytes(targetImage);
      if (sourceBytes == null || sourceBytes.isEmpty) {
        throw StateError('待编辑原图缺失或为空');
      }
      _onBeforeGenerate?.call();

      final outcome = await _repository.editImageAiBatch(
        provider: provider,
        modelId: config.imageEditModelId,
        prompt: prompt,
        sourceImageBytes: sourceBytes,
        generationParams: targetImage.params,
        aspectRatio: aspectRatio,
        imageResolution: resolution,
        task: task,
        transparentBackground: transparentBackground,
        thinkingLevel: thinkingLevel,
        previousInteractionId: previousInteractionId,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
      );

      final primary = outcome.primaryImage;
      if (primary != null) {
        _onGenerated?.call(primary);
      }

      final buffer = StringBuffer();
      buffer.writeln('AI 整图编辑完成：');
      buffer.writeln('• 绘图模型: ${provider.name} / ${config.imageEditModelId}');
      buffer.writeln('• 任务模式: ${task.id}');
      if (task != AiImageEditTask.upscale) {
        final shownPrompt = (promptArg == null || promptArg.trim().isEmpty)
            ? (prompt.isEmpty
                  ? '(默认)'
                  : targetImage.params.textForAgent(prompt))
            : prompt;
        final shown = shownPrompt.isEmpty ? '(默认)' : shownPrompt;
        buffer.writeln(
          '• 修改指令: ${shown.length > 60 ? '${shown.substring(0, 60)}...' : shown}',
        );
      }
      if (aspectRatio.isNotEmpty) {
        buffer.writeln('• 生图比例: $aspectRatio');
      }
      if (resolution.isNotEmpty) {
        buffer.writeln('• 生图分辨率: $resolution');
      }
      if (transparentBackground &&
          task != AiImageEditTask.decompose &&
          task != AiImageEditTask.upscale) {
        buffer.writeln('• 透明背景: 已开启 (RGBA PNG)');
      }
      if (thinkingLevel.isNotEmpty && task != AiImageEditTask.upscale) {
        buffer.writeln('• 思考强度: $thinkingLevel');
      }
      if (outcome.images.length == 1) {
        final img = outcome.images.first;
        buffer.writeln('• 结果分辨率: ${img.params.width}x${img.params.height}');
        if (img.localFilePath != null) {
          buffer.writeln('• 本地文件: ${img.localFilePath}');
        }
      } else if (outcome.images.length > 1) {
        buffer.writeln('• 生成图层数: ${outcome.images.length}');
        for (var i = 0; i < outcome.images.length; i++) {
          final img = outcome.images[i];
          final pathPart = img.localFilePath != null
              ? ' -> ${img.localFilePath}'
              : '';
          buffer.writeln(
            '  - Layer $i: ${img.params.width}x${img.params.height}$pathPart',
          );
        }
      }
      if (outcome.svgFilePaths.isNotEmpty) {
        for (final svgPath in outcome.svgFilePaths) {
          buffer.writeln('• SVG 文件: $svgPath');
        }
      }
      if (outcome.interactionId != null && outcome.interactionId!.isNotEmpty) {
        buffer.writeln('• 会话 ID (interaction_id): ${outcome.interactionId}');
      }
      if (outcome.textReply != null && outcome.textReply!.isNotEmpty) {
        buffer.writeln('• 模型附言: ${outcome.textReply}');
      }
      buffer.writeln('• 点数状态: 不消耗 Anlas (计费走绘图模型供应商)');

      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: 'AI 整图编辑失败: $e',
        isError: true,
      );
    }
  }
}
