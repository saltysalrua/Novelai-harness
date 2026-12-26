import 'dart:typed_data';

import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/overlay_render_result.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/tools/canvas_view_tool.dart'
    show
        CanvasHistoryGetter,
        CanvasImageBytesLoader,
        ModelVisionChecker,
        resolveCanvasImageBytes,
        unavailableCanvasImageResult;
import 'package:novelai_harness/data/tools/tool_image_helpers.dart';

export 'package:novelai_harness/data/models/overlay_render_result.dart'
    show AnnotationOverlayRenderResult;

part 'annotation_write_tools.dart';

/// 离屏绘制批注覆盖层的回调签名（由数据/渲染层注入，保持 core 层无 Flutter painting 依赖）。
typedef AnnotationOverlayRenderFn =
    Future<AnnotationOverlayRenderResult> Function(
      Uint8List imageBytes,
      List<ImageAnnotation> annotations, {
      int maxDimension,
      bool whiteBackground,
    });

/// 查看画板图片批注工具：获取历史图片及其全部圈选批注、锚点与整图备注
class ViewImageAnnotationsTool extends AgentTool {
  final CanvasHistoryGetter getHistory;
  final ModelVisionChecker isModelMultimodal;
  final CanvasImageBytesLoader? loadImageBytes;
  final AnnotationOverlayRenderFn? renderOverlay;

  ViewImageAnnotationsTool({
    required this.getHistory,
    required this.isModelMultimodal,
    this.loadImageBytes,
    this.renderOverlay,
  }) : super(
         name: 'view_image_annotations',
         label: '查看图片批注',
         description:
             '获取画板历史图片及其关联的全部用户批注（包含圈选矩形选区、图钉锚点、整图修改意见，'
             '以及精确的相对百分比位置与绝对像素坐标）。'
             '通过 index 参数从新到旧指定图片（0 表示最新生成/当前图片，默认 0）。'
             '默认返回已离屏合成批注选框与编号的图像版本，便于具备视觉能力的多模态模型直接核对修改位置。'
             '返回的图片默认压缩到最长边 1024px；看不清批注细节时可传 full_resolution=true 获取原始尺寸图片。',
         parameters: const {
           'type': 'object',
           'properties': {
             'index': {
               'type': 'integer',
               'description': '要查看的图片索引（从新到旧排序，0 表示最新/当前图片，1 表示前一张，以此类推。默认 0）。',
             },
             'with_image': {
               'type': 'boolean',
               'description': '是否随结果附带图片数据（默认 true）。',
             },
             'with_overlay': {
               'type': 'boolean',
               'description': '是否在返回的图片上离屏绘制批注选框与编号图钉（默认 true）。false 时返回原图。',
             },
             'full_resolution': {
               'type': 'boolean',
               'description':
                   '是否返回未压缩的原始尺寸图片 (默认 false，压缩到最长边 1024px)。仅在压缩版看不清批注细节时使用。',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final history = getHistory();
    final selection = resolveHistoryImageSelection(
      toolCallId: toolCallId,
      history: history,
      rawIndex: args['index'],
      emptyHistoryMessage: '画板当前没有已生成的图片历史。请先生成或导入图片。',
      outOfRangeMessage: (index, length) =>
          '指定的图片索引 $index 超出范围。当前共有 $length 张历史图片，有效索引范围为 0 到 ${length - 1}。',
    );
    if (selection.error != null) return selection.error!;

    final index = selection.index!;
    final targetImage = selection.image!;
    final annotations = targetImage.annotations;
    final params = targetImage.params;

    final withImage = parseBoolArg(args['with_image'], true);
    final withOverlay = parseBoolArg(args['with_overlay'], true);
    final fullResolution = parseBoolArg(args['full_resolution'], false);

    final attachImage = withImage && isModelMultimodal();
    final imageBytes = attachImage
        ? await resolveCanvasImageBytes(targetImage, loadImageBytes)
        : targetImage.bytes;
    if (imageBytes == null) {
      return unavailableCanvasImageResult(toolCallId, index);
    }
    final dims = imageBytes.isEmpty
        ? null
        : await AnlasCalculator.decodeImageDimensions(imageBytes);
    final width = dims?.width ?? params.width;
    final height = dims?.height ?? params.height;

    final attachment = await _prepareAttachment(
      imageBytes: imageBytes,
      annotations: annotations,
      attachImage: attachImage,
      withOverlay: withOverlay,
      fullResolution: fullResolution,
    );

    final content = _buildAnnotationsReport(
      index: index,
      historyCount: history.length,
      targetImage: targetImage,
      width: width,
      height: height,
      hasAttachment: attachment.bytes != null,
      overlayApplied: attachment.overlayApplied,
      fullResolution: fullResolution,
    );

    return ToolResult(
      toolCallId: toolCallId,
      toolName: 'view_image_annotations',
      content: content,
      imageBase64: attachment.bytes != null
          ? await base64EncodeIsolated(attachment.bytes!)
          : null,
      imageMimeType: attachment.mimeType,
    );
  }

  Future<({Uint8List? bytes, String mimeType, bool overlayApplied})>
  _prepareAttachment({
    required Uint8List imageBytes,
    required List<ImageAnnotation> annotations,
    required bool attachImage,
    required bool withOverlay,
    required bool fullResolution,
  }) async {
    Uint8List? finalImageBytes;
    var overlayApplied = false;

    if (attachImage) {
      final renderer = renderOverlay;
      if (withOverlay && annotations.isNotEmpty && renderer != null) {
        try {
          final rendered = await renderer(
            imageBytes,
            annotations,
            maxDimension: fullResolution ? 1536 : kVisionImageMaxSide,
            whiteBackground: !fullResolution,
          );
          finalImageBytes = rendered.bytes;
          overlayApplied = true;
        } catch (_) {
          finalImageBytes = imageBytes;
        }
      } else {
        finalImageBytes = imageBytes;
      }
    }

    // 视觉附件压缩：默认压到最长边 1024px 控制视觉 Token；
    // 覆盖层已在非原图模式下一次性直出 ≤1024px 白底 PNG，无需二次编解码
    var resultMime = (finalImageBytes == null || overlayApplied)
        ? 'image/png'
        : sniffImageMimeType(finalImageBytes);
    if (finalImageBytes != null && !fullResolution && !overlayApplied) {
      final compressed = await compressVisionImage(finalImageBytes);
      finalImageBytes = compressed.bytes;
      resultMime = compressed.mimeType;
    }

    return (
      bytes: finalImageBytes,
      mimeType: resultMime,
      overlayApplied: overlayApplied,
    );
  }

  String _buildAnnotationsReport({
    required int index,
    required int historyCount,
    required NaiGeneratedImage targetImage,
    required int width,
    required int height,
    required bool hasAttachment,
    required bool overlayApplied,
    required bool fullResolution,
  }) {
    final annotations = targetImage.annotations;
    final params = targetImage.params;
    final isLatest = index == 0;
    final timeStr = targetImage.createdAt
        .toIso8601String()
        .replaceAll('T', ' ')
        .split('.')
        .first;

    final lines = <String>[
      '已获取画板图片批注 (索引: $index, ${isLatest ? '当前最新图片' : '从新到旧第 ${index + 1} 张'}，共 $historyCount 张)：',
      '• 图片尺寸: ${width}x$height px',
      '• 来源类型: ${targetImage.isImportedReference ? '导入参考图' : 'NovelAI 生成图'}',
      if (!targetImage.isImportedReference) ...[
        '• 绘图模型: ${params.model.label}',
        if (targetImage.seed >= 0) '• 随机种子: ${targetImage.seed}',
      ],
      '• 生成时间: $timeStr',
      '• 批注数量: ${annotations.length} 条',
      '',
    ];

    if (annotations.isEmpty) {
      lines.add('（该图片当前暂无用户批注）');
    } else {
      for (var i = 0; i < annotations.length; i++) {
        _appendAnnotationDetailLines(
          lines,
          annotations[i],
          i + 1,
          width,
          height,
        );
      }
    }

    if (hasAttachment) {
      lines.add(
        overlayApplied
            ? '已随结果附带叠加了选区框与编号图钉的批注图像，请结合视觉图像与上述坐标信息进行分析。'
            : '已随结果附带原始图像。',
      );
      lines.add(
        fullResolution
            ? '本次附件为原始尺寸图片 (未压缩)。'
            : '本次附件已压缩到最长边 1024px。若看不清批注细节，请再次调用本工具并传 full_resolution: true 获取原图。',
      );
    }

    // 批注 ↔ 修复联动提示：矩形/图钉批注可直接作为修复区域
    final hasPositionalAnnotation = annotations.any(
      (a) => a.type == AnnotationType.rect || a.type == AnnotationType.point,
    );
    if (hasPositionalAnnotation) {
      lines.add('');
      lines.add(
        '提示：矩形/图钉批注可通过 novelai_inpaint 的 annotation_id 参数直接作为修复区域 (图钉会自动转为以其为中心的小选区)；批注只提供修复区域，批注文字是用户修改意见、不会自动作为提示词——需按批注意见修复时请把意见翻译成绘制描述后显式传 prompt (prompt 留空则用工作台当前提示词)；也可直接复制上面的归一化相对坐标作为 rect 参数 (百分比与像素坐标同样会被自动识别换算)；可先用 get_inpaint_geometry 预演几何与点数消耗。',
      );
    }

    return lines.join('\n').trim();
  }

  void _appendAnnotationDetailLines(
    List<String> lines,
    ImageAnnotation ann,
    int number,
    int width,
    int height,
  ) {
    final typeLabel = ann.type.label;
    final note = ann.note.trim().isEmpty ? '（未填写文字描述）' : ann.note.trim();

    lines.add('【批注 $number】[$typeLabel]');
    lines.add('• 批注 ID: ${ann.id}');
    lines.add('• 批注内容: "$note"');

    if (ann.type == AnnotationType.rect && ann.rect != null) {
      final r = ann.rect!;
      final bbox = ann.toBBox();
      final pxR = ann.toPixelRect(width, height);
      lines.add(
        '• 相对坐标 (归一化，可直接作为 novelai_inpaint 的 rect 参数): [${bbox?[0]}, ${bbox?[1]}, ${bbox?[2]}, ${bbox?[3]}] (ymin, xmin, ymax, xmax)',
      );
      lines.add(
        '• 百分比坐标: x: ${(r.left * 100).toStringAsFixed(1)}%, y: ${(r.top * 100).toStringAsFixed(1)}%, w: ${(r.width * 100).toStringAsFixed(1)}%, h: ${(r.height * 100).toStringAsFixed(1)}%',
      );
      if (pxR != null) {
        lines.add(
          '• 像素位置: [left: ${pxR.left.round()}px, top: ${pxR.top.round()}px, right: ${pxR.right.round()}px, bottom: ${pxR.bottom.round()}px] (宽: ${pxR.width.round()}px, 高: ${pxR.height.round()}px)',
        );
      }
    } else if (ann.type == AnnotationType.point && ann.point != null) {
      final p = ann.point!;
      final pxP = ann.toPixelPoint(width, height);
      lines.add(
        '• 相对坐标 (归一化): [x: ${p.dx.toStringAsFixed(4)}, y: ${p.dy.toStringAsFixed(4)}]',
      );
      lines.add(
        '• 百分比坐标: x: ${(p.dx * 100).toStringAsFixed(1)}%, y: ${(p.dy * 100).toStringAsFixed(1)}%',
      );
      if (pxP != null) {
        lines.add('• 像素位置: (${pxP.dx.round()}px, ${pxP.dy.round()}px)');
      }
    } else if (ann.type == AnnotationType.global) {
      lines.add('• 作用范围: 全局整图修改意见');
    }
    lines.add('');
  }
}

// ==================== Agent 批注增删改查工具四件套 ====================

/// 批注写入口：全量替换某张历史图片的批注 (由 ViewModel 提供仓库持久化与画布同步)
typedef ImageAnnotationWriter =
    Future<bool> Function(String imageId, List<ImageAnnotation> annotations);

/// 解析工具参数中的图片索引 (从新到旧，0 表示最新)
int _resolveImageIndexArg(Map<String, dynamic> args, int historyLength) {
  final raw = args['index'];
  int index = 0;
  if (raw is int) {
    index = raw;
  } else if (raw is num) {
    index = raw.toInt();
  } else if (raw is String) {
    index = int.tryParse(raw) ?? 0;
  }
  if (index < 0 || index >= historyLength) {
    return -1;
  }
  return index;
}

/// 解析百分比数值参数 (0~100，容错 0~1 归一化输入)
double? _resolvePercent(Map<String, dynamic> args, String key) {
  final raw = args[key];
  double? value;
  if (raw is num) {
    value = raw.toDouble();
  } else if (raw is String) {
    value = double.tryParse(raw);
  }
  if (value == null) return null;
  // 允许 0~1 归一化写法，自动放大为百分比
  if (value >= 0.0 && value <= 1.0) {
    return value * 100.0;
  }
  return value.clamp(0.0, 100.0);
}

/// 按编号 (1 起顺序编号) 或批注 ID 定位复数批注
///
/// 同时汇总 `annotation`/`annotation_id` 单数与数组形态，用于批量增删改。
List<ImageAnnotation> _findAnnotations(
  List<ImageAnnotation> annotations,
  Map<String, dynamic> args,
) {
  final numbers = <int>[];
  final ids = <String>[];

  void addNumber(Object? raw) {
    final value = switch (raw) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v.trim()) ?? -1,
      _ => -1,
    };
    if (value >= 1) numbers.add(value);
  }

  void addId(Object? raw) {
    if (raw is String && raw.isNotEmpty) ids.add(raw);
  }

  addId(args['annotation_id']);
  addNumber(args['annotation']);
  final rawNumbers = args['annotations'];
  if (rawNumbers is List) {
    for (final item in rawNumbers) {
      addNumber(item);
    }
  }
  final rawIds = args['annotation_ids'];
  if (rawIds is List) {
    for (final item in rawIds) {
      addId(item);
    }
  }

  final result = <ImageAnnotation>[];
  void collect(ImageAnnotation? match) {
    if (match != null && !result.any((a) => a.id == match.id)) {
      result.add(match);
    }
  }

  for (final id in ids) {
    collect(annotations.where((a) => a.id == id).firstOrNull);
  }
  for (final number in numbers) {
    if (number < 1 || number > annotations.length) continue;
    collect(annotations[number - 1]);
  }
  return result;
}

/// 解析批注工具的单条 / 批量规格参数
({List<Map<String, dynamic>> specs, String? error}) _resolveAnnotationSpecs(
  Map<String, dynamic> args, {
  String key = 'annotations',
}) => resolveToolBatchSpecs(args, key: key);

/// 由规格构建单条批注；返回 error 时调用方应整体拒绝本次写入
({ImageAnnotation? annotation, String? error}) _buildAnnotationFromSpec(
  Map<String, dynamic> spec,
  int fallbackColorIndex,
) {
  final type = AnnotationType.fromId(spec['type'] as String?);
  final note = (spec['note'] as String?)?.trim() ?? '';
  final rawColor = spec['color_index'];
  final colorIndex = rawColor is int
      ? rawColor
      : (rawColor is num ? rawColor.toInt() : fallbackColorIndex);
  final x = _resolvePercent(spec, 'x');
  final y = _resolvePercent(spec, 'y');
  final w = _resolvePercent(spec, 'w');
  final h = _resolvePercent(spec, 'h');

  switch (type) {
    case AnnotationType.rect:
      if (x == null || y == null || w == null || h == null) {
        return (annotation: null, error: '矩形选区批注需要提供 x/y/w/h 四个百分比坐标 (0~100)。');
      }
      return (
        annotation: ImageAnnotation.rectFromLTWH(
          left: x / 100.0,
          top: y / 100.0,
          width: w / 100.0,
          height: h / 100.0,
          note: note,
          colorIndex: colorIndex,
        ),
        error: null,
      );
    case AnnotationType.point:
      if (x == null || y == null) {
        return (annotation: null, error: '图钉锚点批注需要提供 x/y 两个百分比坐标 (0~100)。');
      }
      return (
        annotation: ImageAnnotation.pointFromXY(
          x: x / 100.0,
          y: y / 100.0,
          note: note,
          colorIndex: colorIndex,
        ),
        error: null,
      );
    case AnnotationType.global:
      return (
        annotation: ImageAnnotation.global(note: note, colorIndex: colorIndex),
        error: null,
      );
  }
}

/// 对单条批注应用规格中的字段修改 (未提供的字段保持不变)
ImageAnnotation _applyAnnotationUpdate(
  ImageAnnotation annotation,
  Map<String, dynamic> spec,
) {
  final x = _resolvePercent(spec, 'x');
  final y = _resolvePercent(spec, 'y');
  final w = _resolvePercent(spec, 'w');
  final h = _resolvePercent(spec, 'h');
  final rawColor = spec['color_index'];
  final colorIndex = rawColor is int
      ? rawColor
      : (rawColor is num ? rawColor.toInt() : null);
  final note = spec['note'] is String ? spec['note'] as String : null;

  var updated = annotation;
  if (note != null) updated = updated.copyWith(note: note);
  if (colorIndex != null) {
    updated = updated.copyWith(colorIndex: colorIndex);
  }

  if (updated.type == AnnotationType.rect && updated.rect != null) {
    final cur = updated.rect!;
    final newL = (x != null ? x / 100.0 : cur.left).clamp(0.0, 1.0);
    final newT = (y != null ? y / 100.0 : cur.top).clamp(0.0, 1.0);
    final newW = (w != null ? w / 100.0 : cur.width).clamp(0.0, 1.0);
    final newH = (h != null ? h / 100.0 : cur.height).clamp(0.0, 1.0);
    updated = updated.copyWithGeometry(
      rectLeft: newL,
      rectTop: newT,
      rectWidth: newW,
      rectHeight: newH,
    );
  } else if (updated.type == AnnotationType.point && updated.point != null) {
    final cur = updated.point!;
    final newX = (x != null ? x / 100.0 : cur.dx).clamp(0.0, 1.0);
    final newY = (y != null ? y / 100.0 : cur.dy).clamp(0.0, 1.0);
    updated = updated.copyWithGeometry(pointX: newX, pointY: newY);
  }
  return updated;
}

String _describeAnnotation(
  ImageAnnotation ann,
  int number,
  int imageWidth,
  int imageHeight,
) {
  final summary = ann.formatCoordinateSummary(imageWidth, imageHeight);
  final note = ann.note.trim().isEmpty ? '（未填写文字描述）' : ann.note.trim();
  return '【批注 $number】[${ann.type.label}] "$note" · $summary';
}
