import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/tools/novelai_tools.dart';
import 'package:novelai_harness/data/tools/tool_image_helpers.dart';

typedef OnConfirmPaidAiEditCallback = Future<bool> Function({
  required String providerName,
  required String modelId,
  required AiImageEditTask task,
});

/// AI 整图编辑工具：把整张图片发给外部绘图模型 (如 nano banana) 按指令重绘
///
/// 走绘图模型供应商计费 (不消耗 Anlas 点数)；供应商与模型在
/// 设置 → Models 页「AI 整图编辑」中单独配置，独立于对话 LLM。
class AiEditImageTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;
  final OnImageGeneratedCallback? _onGenerated;
  final OnBeforeGenerateCallback? _onBeforeGenerate;
  final OnConfirmPaidAiEditCallback? _onConfirmPaidEdit;
  final StudioToolExecutionGate? _executionGate;

  AiEditImageTool({
    required this._repository,
    required this._configService,
    this._onGenerated,
    this._onBeforeGenerate,
    this._onConfirmPaidEdit,
    this._executionGate,
  }) : super(
         name: 'ai_edit_image',
         label: 'AI 整图编辑',
         executionMode: ToolExecutionMode.sequential,
         description: '用外部绘图模型整图编辑（不耗 Anlas）。prompt 写自然语言指令（勿堆 Danbooru 标签）；upscale/decompose/svg_layering 可省 prompt。',
         parameters: {
           'type': 'object',
           'properties': {
             'prompt': {
               'type': 'string',
               'description': '自然语言修改指令（edit 留空复用工作台词）',
             },
             'task': {
               'type': 'string',
               'enum': ['edit', 'upscale', 'decompose', 'svg_layering'],
               'description': 'edit(默认) | upscale(高清放大) | decompose(拆层PNG) | svg_layering(分层SVG)',
             },
             'aspect_ratio': {
               'type': 'string',
               'enum': AiEditOptions.toolAspectRatios,
               'description': '比例（auto/留空跟随原图）',
             },
             'resolution': {
               'type': 'string',
               'enum': AiEditOptions.resolutions,
               'description': '分辨率档位（1K/1.5K/2K/4K/8K）',
             },
             'transparent_background': {
               'type': 'boolean',
               'description': '输出透明背景 RGBA PNG',
             },
             'thinking_level': {
               'type': 'string',
               'enum': AiEditOptions.thinkingLevels,
               'description': '思考强度 (minimal/medium/high)',
             },
             'previous_interaction_id': {
               'type': 'string',
               'description': '上轮 interaction_id（连续微调免重传底图）',
             },
             'image_index': {'type': 'integer', 'description': '历史图索引（默认 0）'},
             'image_path': {'type': 'string', 'description': '本地图路径（优先）'},
           },
           'required': <String>[],
         },
       );

  @override
  Future<ToolResult> execute(String toolCallId, Map<String, dynamic> args) {
    final gate = _executionGate;
    if (gate != null) {
      return gate(() => _executeInternal(toolCallId, args));
    }
    return _executeInternal(toolCallId, args);
  }

  Future<ToolResult> _executeInternal(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      final provider = config.imageEditProvider;
      if (provider == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：未配置 AI 整图编辑的绘图模型。请先在设置 → Models 页「AI 整图编辑」'
              '选择具备图像输出能力的供应商与模型 (如 nano banana / gpt-image)。',
        );
      }
      if (provider.apiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：绘图模型供应商「${provider.name}」未配置 API Key。',
        );
      }

      // 1. 解析目标底图
      final targetResult = await resolveToolTargetImage(
        toolCallId: toolCallId,
        args: args,
        allowedRoots: [config.saveDirectory],
        history: _repository.history,
        missingTargetMessage: '错误：未找到可供编辑的底图，请先生成图片或提供本地图片路径。',
        failOnMissingPath: true,
      );
      if (targetResult.error != null) return targetResult.error!;
      final targetImage = targetResult.image!;

      final task = AiImageEditTask.fromId(parseOptionalStringArg(args['task']));
      final promptArg = parseOptionalStringArg(args['prompt']);
      final prompt = (promptArg != null && promptArg.trim().isNotEmpty)
          ? promptArg
          : (task == AiImageEditTask.edit ? targetImage.params.prompt : '');

      if (task == AiImageEditTask.edit && prompt.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：缺少修改指令。请在 prompt 参数中描述要把整张图片改成什么样。',
        );
      }

      // 生图比例、分辨率与 Nano Banana 3 高级参数 (auto = 跟随原图)
      final aspectArg = parseOptionalStringArg(args['aspect_ratio']);
      final aspectRatio = (aspectArg == null || aspectArg == 'auto')
          ? ''
          : aspectArg;
      final resolution = parseOptionalStringArg(args['resolution']) ?? '';
      final transparentBackground = parseBoolArg(
        args['transparent_background'],
        false,
      );
      final thinkingLevel =
          parseOptionalStringArg(args['thinking_level']) ?? '';
      final previousInteractionId = parseOptionalStringArg(
        args['previous_interaction_id'],
      );

      final sourceBytes = await _repository.loadHistoryImageBytes(targetImage);
      if (sourceBytes == null || sourceBytes.isEmpty) {
        throw StateError('待编辑原图缺失或为空');
      }
      if (_onConfirmPaidEdit != null) {
        final approved = await _onConfirmPaidEdit(
          providerName: provider.name,
          modelId: config.imageEditModelId,
          task: task,
        );
        if (!approved) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: 'AI 整图编辑已取消：当前策略禁止或用户拒绝了外部计费模型调用。',
          );
        }
      }
      _onBeforeGenerate?.call();

      final outcome = await _repository.editImageAiBatch(
        provider: provider,
        modelId: config.imageEditModelId,
        prompt: prompt,
        sourceImageBytes: sourceBytes,
        generationParams: targetImage.params,
        persistence: config.imagePersistenceOptions,
        editOptions: AiImageEditOptions(
          aspectRatio: aspectRatio,
          imageResolution: resolution,
          task: task,
          transparentBackground: transparentBackground,
          thinkingLevel: thinkingLevel,
          previousInteractionId: previousInteractionId,
        ),
      );

      final primary = outcome.primaryImage;
      if (primary != null) {
        _onGenerated?.call(primary);
      }

      final headParts = <String>[
        '${provider.name}/${config.imageEditModelId}',
        task.id,
        if (outcome.images.length == 1)
          '${outcome.images.first.params.width}x${outcome.images.first.params.height}',
        if (outcome.images.length > 1) '${outcome.images.length} 层',
        if (transparentBackground &&
            task != AiImageEditTask.decompose &&
            task != AiImageEditTask.upscale)
          'RGBA',
      ];
      final lines = <String>['AI 整图编辑完成：${headParts.join(' | ')}'];
      if (outcome.images.length == 1) {
        final path = outcome.images.first.localFilePath;
        if (path != null) lines.add('路径: $path');
      } else if (outcome.images.length > 1) {
        for (var i = 0; i < outcome.images.length; i++) {
          final img = outcome.images[i];
          final pathPart = img.localFilePath != null
              ? ' -> ${img.localFilePath}'
              : '';
          lines.add(
            '- Layer $i: ${img.params.width}x${img.params.height}$pathPart',
          );
        }
      }
      for (final svgPath in outcome.svgFilePaths) {
        lines.add('SVG: $svgPath');
      }
      if (outcome.interactionId != null && outcome.interactionId!.isNotEmpty) {
        lines.add('interaction_id: ${outcome.interactionId}');
      }
      if (outcome.textReply != null && outcome.textReply!.isNotEmpty) {
        lines.add('模型附言: ${outcome.textReply}');
      }

      return ToolResult(toolCallId: toolCallId, content: lines.join('\n'));
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: 'AI 整图编辑失败: $e');
    }
  }
}
