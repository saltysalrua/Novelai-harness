part of '../novelai_inpaint_tool.dart';

/// 计算焦点重绘几何信息工具 (只读检查工具)
class NovelAiInpaintGeometryTool extends AgentTool {
  final NovelAiRepository _repository;

  NovelAiInpaintGeometryTool({required this._repository})
    : super(
        name: 'get_inpaint_geometry',
        label: '计算焦点修复几何信息',
        description:
            '计算指定选区在焦点特写修复下的外延上下文区域 (Context Crop)、请求放大尺寸 (Request Size) 与点数免扣状态，'
            '供 Agent 在发起正式修复前核验几何参数。rect 与 annotation_id 二选一。',
        parameters: {
          'type': 'object',
          'properties': {
            'rect': {
              'description':
                  '待修复选区坐标，自动识别三种坐标系：归一化数组 [ymin, xmin, ymax, xmax] (0.0~1.0，推荐)、百分比数组 (0~100)、像素坐标；对象写法支持 left/top/width/height 或 left/top/right/bottom',
            },
            'annotation_id': {
              'type': 'string',
              'description': '画板上既有批注的 ID (矩形批注直用其选区；图钉锚点自动转为以锚点为中心的小选区)',
            },
            'context_padding': {
              'type': 'number',
              'description': '焦点外延上下文内边距像素 (默认 64，范围 16~192)',
            },
            'image_index': {
              'type': 'integer',
              'description': '历史图片索引 (0 表示最新图，默认 0)',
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
      final target = await _resolveTargetDimensions(args);
      final selection = _resolveGeometrySelection(
        toolCallId: toolCallId,
        args: args,
        targetImage: target.image,
        srcW: target.width,
        srcH: target.height,
      );
      if (selection.error != null) return selection.error!;

      final selectionRect = selection.rect!;
      final contextPadding = parseDoubleArg(args['context_padding'], 64.0);
      final pixelRect = rectFromLTWH(
        selectionRect.left * target.width,
        selectionRect.top * target.height,
        selectionRect.width * target.width,
        selectionRect.height * target.height,
      );

      final geometry = InpaintService.resolveGeometry(
        sourceWidth: target.width,
        sourceHeight: target.height,
        selectionRect: pixelRect,
        contextPadding: contextPadding,
      );

      return ToolResult(
        toolCallId: toolCallId,
        content: _formatGeometryResult(
          srcW: target.width,
          srcH: target.height,
          geometry: geometry,
          formatNote: selection.formatNote,
        ),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '计算几何失败: $e');
    }
  }

  Future<({NaiGeneratedImage? image, int width, int height})>
  _resolveTargetDimensions(Map<String, dynamic> args) async {
    NaiGeneratedImage? targetImage;
    final imageIndex = parseIntArg(args['image_index'], 0);
    if (_repository.history.isNotEmpty) {
      final validIndex = imageIndex.clamp(0, _repository.history.length - 1);
      targetImage = _repository.history[validIndex];
    }

    // 按实际图片字节解码尺寸 (导入图 params 可能是假宽高，不能直接信)
    var srcW = targetImage?.params.width ?? 1024;
    var srcH = targetImage?.params.height ?? 1024;
    if (targetImage != null) {
      final bytes =
          await _repository.loadHistoryImageBytes(targetImage) ??
          targetImage.bytes;
      final dims = await AnlasCalculator.decodeImageDimensions(bytes);
      srcW = dims?.width ?? srcW;
      srcH = dims?.height ?? srcH;
    }
    return (image: targetImage, width: srcW, height: srcH);
  }

  ({NormalizedRect? rect, String? formatNote, ToolResult? error})
  _resolveGeometrySelection({
    required String toolCallId,
    required Map<String, dynamic> args,
    required NaiGeneratedImage? targetImage,
    required int srcW,
    required int srcH,
  }) {
    final annotationId = parseOptionalStringArg(args['annotation_id']);
    if (annotationId != null && annotationId.isNotEmpty) {
      if (targetImage == null) {
        return (
          rect: null,
          formatNote: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：画板没有历史图片，无法解析批注 $annotationId。',
          ),
        );
      }
      final resolved = resolveAnnotationSelection(
        targetImage.annotations,
        annotationId,
      );
      if (resolved.error != null) {
        return (
          rect: null,
          formatNote: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：${resolved.error}',
          ),
        );
      }
      return (rect: resolved.rect, formatNote: null, error: null);
    }

    if (args['rect'] != null) {
      final parsed = parseToolRectArg(
        args['rect'],
        imageWidth: srcW,
        imageHeight: srcH,
      );
      if (parsed.error != null) {
        return (
          rect: null,
          formatNote: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：${parsed.error}',
          ),
        );
      }
      if (parsed.rect == null) {
        return (
          rect: null,
          formatNote: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content:
                '错误：rect 参数格式无法解析。支持 [ymin, xmin, ymax, xmax] 归一化数组 (0~1)、百分比数组 (0~100)、像素坐标，或包含 left/top/width/height (或 left/top/right/bottom) 的对象。',
          ),
        );
      }
      return (
        rect: parsed.rect,
        formatNote: parsed.detectedFormat,
        error: null,
      );
    }

    return (
      rect: null,
      formatNote: null,
      error: ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：缺少 rect 或 annotation_id 参数，无法计算几何。',
      ),
    );
  }

  String _formatGeometryResult({
    required int srcW,
    required int srcH,
    required InpaintGeometry geometry,
    required String? formatNote,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('焦点修复几何计算结果：');
    buffer.writeln('• 原图尺寸: ${srcW}x$srcH');
    if (formatNote != null) {
      buffer.writeln('• rect 坐标体系: $formatNote (已自动换算为归一化坐标)');
    }
    buffer.writeln(
      '• 目标选区: (${geometry.focusBounds.left.round()}, ${geometry.focusBounds.top.round()}) ${geometry.focusBounds.width.round()}x${geometry.focusBounds.height.round()} px',
    );
    buffer.writeln(
      '• 外延上下文: (${geometry.contextCrop.left.round()}, ${geometry.contextCrop.top.round()}) ${geometry.contextCrop.width.round()}x${geometry.contextCrop.height.round()} px',
    );
    buffer.writeln(
      '• API 请求尺寸: ${geometry.requestWidth}x${geometry.requestHeight} (放大倍率: ${geometry.scale.toStringAsFixed(2)}x)',
    );
    buffer.writeln(
      '• 免点保护: ${geometry.isOpusFree ? 'Opus 免费 (<= 1MP)' : '需消耗 Anlas 点数'}',
    );
    return buffer.toString().trim();
  }
}
