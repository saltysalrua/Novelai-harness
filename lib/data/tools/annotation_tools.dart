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
    final metaParts = <String>[
      '${width}x$height',
      if (!targetImage.isImportedReference) params.model.label else '导入图',
      if (!targetImage.isImportedReference && targetImage.seed >= 0)
        'seed ${targetImage.seed}',
      '批注 ${annotations.length} 条',
      if (hasAttachment)
        '${overlayApplied ? '叠层图' : '原图'}(${fullResolution ? '原尺寸' : '≤1024px'})',
    ];

    final lines = <String>[
      '画板批注 (索引: $index, ${isLatest ? '最新' : '第 ${index + 1} 张'}/共 $historyCount 张) | ${metaParts.join(' | ')}',
    ];

    if (annotations.isEmpty) {
      lines.add('(无批注)');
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
    final note = ann.note.trim().isEmpty ? '(无文字)' : ann.note.trim();

    lines.add('【批注 $number】[$typeLabel] id=${ann.id} | "$note"');

    if (ann.type == AnnotationType.rect && ann.rect != null) {
      final bbox = ann.toBBox();
      final pxR = ann.toPixelRect(width, height);
      lines.add(
        '  相对坐标: [${bbox?[0]}, ${bbox?[1]}, ${bbox?[2]}, ${bbox?[3]}]'
        '${pxR != null ? ' | 像素位置: (${pxR.left.round()},${pxR.top.round()}) ${pxR.width.round()}x${pxR.height.round()}px' : ''}',
      );
    } else if (ann.type == AnnotationType.point && ann.point != null) {
      final p = ann.point!;
      final pxP = ann.toPixelPoint(width, height);
      lines.add(
        '  相对坐标: (${p.dx.toStringAsFixed(4)}, ${p.dy.toStringAsFixed(4)})'
        '${pxP != null ? ' | 像素位置: (${pxP.dx.round()},${pxP.dy.round()})px' : ''}',
      );
    }
  }
}

// ==================== Agent 批注增删改查工具四件套 ====================

/// 批注写入口：全量替换某张历史图片的批注 (由 ViewModel 提供仓库持久化与画布同步)
typedef ImageAnnotationWriter = Future<bool> Function(
  String imageId,
  List<ImageAnnotation> annotations,
);

const String _kPreScaledPercentKey = '__pre_scaled_percent';

double? _parseOptionalCoordinate(Object? raw) {
  double? value;
  if (raw is num) {
    value = raw.toDouble();
  } else if (raw is String) {
    value = double.tryParse(raw.trim());
  }
  if (value == null || !value.isFinite) return null;
  return value;
}

/// 联合解析批注坐标参数 (x/y/w/h)，统一在规格级别判定 0~1 归一化与 0~100 百分比尺度，
/// 并跳过已由 `rect`/`point` 归一化写入的重复缩放。
({double? x, double? y, double? w, double? h}) _resolveSpecCoordinates(
  Map<String, dynamic> spec,
) {
  final rawX = _parseOptionalCoordinate(spec['x']);
  final rawY = _parseOptionalCoordinate(spec['y']);
  final rawW = _parseOptionalCoordinate(spec['w']);
  final rawH = _parseOptionalCoordinate(spec['h']);

  final provided = <double>[?rawX, ?rawY, ?rawW, ?rawH];
  if (provided.isEmpty) {
    return (x: null, y: null, w: null, h: null);
  }

  final preScaled = spec[_kPreScaledPercentKey] == true;
  final bool scaleNormalized;
  if (preScaled) {
    scaleNormalized = false;
  } else if (provided.length >= 2) {
    scaleNormalized = provided.every((v) => v >= 0.0 && v <= 1.0);
  } else {
    final single = provided.first;
    scaleNormalized = single > 0.0 && single < 1.0;
  }

  double? normalize(double? value) {
    if (value == null) return null;
    final scaled = scaleNormalized ? value * 100.0 : value;
    return scaled.clamp(0.0, 100.0);
  }

  return (
    x: normalize(rawX),
    y: normalize(rawY),
    w: normalize(rawW),
    h: normalize(rawH),
  );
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
  final type = AnnotationType.fromId(parseOptionalStringArg(spec['type']));
  final note = parseTextArg(spec['note']);
  final colorIndex = parseIntArg(spec['color_index'], fallbackColorIndex);
  final coords = _resolveSpecCoordinates(spec);
  final x = coords.x;
  final y = coords.y;
  final w = coords.w;
  final h = coords.h;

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
  final coords = _resolveSpecCoordinates(spec);
  final x = coords.x;
  final y = coords.y;
  final w = coords.w;
  final h = coords.h;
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
