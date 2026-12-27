part of '../novelai_inpaint_tool.dart';

/// rect 解析结果：rect 为 null 且 error 非空表示不可用；detectedFormat
/// 回显识别出的坐标系，供工具结果提示 Agent 下次直接使用正确格式
typedef ParsedToolRect = ({
  NormalizedRect? rect,
  String? error,
  String? detectedFormat,
});

typedef _ExtractedRectValues = ({
  double v1,
  double v2,
  double v3,
  double v4,
  bool isCornerForm,
});

/// 解析工具 rect 参数为归一化矩形，自动识别三种坐标系
/// (Agent 常把批注的百分比/像素坐标直接抄过来，必须容错)。
/// - 归一化：所有值 <= 1.0，直接使用
/// - 百分比：值在 (1.0, 100]，除以 100 (add_image_annotation 等批注工具的体系)
/// - 像素：存在 > 100 的值且提供了图片尺寸，按宽高换算
///   (view_image_annotations 输出的像素坐标体系)
///
/// 数组写法 [ymin, xmin, ymax, xmax]；对象写法 {left, top, width, height}、
/// {left, top, right, bottom}、{ymin, xmin, ymax, xmax} 或 {x1, y1, x2, y2}
/// (兼容 x/y/w/h 键名)；字符串写法 (JSON 序列化或逗号/空格分隔的四数)；
/// 嵌套两点写法 [[x1, y1], [x2, y2]]。
ParsedToolRect parseToolRectArg(
  Object? rawRect, {
  int? imageWidth,
  int? imageHeight,
}) {
  final decoded = _decodeRawRectInput(rawRect);
  if (!decoded.ok) return _buildUnparseableRectResult(rawRect);

  final extracted = _extractRectValues(decoded.value);
  if (extracted == null) return _buildUnparseableRectResult(rawRect);

  return _normalizeParsedRect(
    extracted,
    imageWidth: imageWidth,
    imageHeight: imageHeight,
  );
}

double? _parseRectNumber(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) {
    final s = v.trim();
    // 容错带 %/px 后缀与逗号分隔的字符串
    final cleaned = s
        .replaceAll('%', '')
        .replaceAll('px', '')
        .replaceAll(',', '');
    return double.tryParse(cleaned);
  }
  return null;
}

ParsedToolRect _buildUnparseableRectResult(Object? rawRect) {
  final repr = rawRect.toString();
  final truncated = repr.length > 80 ? '${repr.substring(0, 80)}...' : repr;
  return (
    rect: null,
    error:
        'rect 参数格式无法解析 (收到: $truncated)。'
        '支持 [ymin, xmin, ymax, xmax] 数组 (归一化 0~1 / 百分比 0~100 / 像素)、'
        '{left, top, width, height} / {left, top, right, bottom} / '
        '{ymin, xmin, ymax, xmax} / {x1, y1, x2, y2} 对象、'
        'JSON 字符串或逗号分隔的四数字符串。',
    detectedFormat: null,
  );
}

({bool ok, Object? value}) _decodeRawRectInput(Object? rawRect) {
  if (rawRect is! String) return (ok: true, value: rawRect);
  final s = rawRect.trim();
  if (s.isEmpty) return (ok: false, value: null);
  try {
    return (ok: true, value: jsonDecode(s));
  } catch (_) {
    final parts = s
        .split(RegExp(r'[,\s]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length != 4) return (ok: false, value: null);
    return (ok: true, value: parts);
  }
}

_ExtractedRectValues? _extractRectValues(Object? raw) {
  if (raw case final List<Object?> list) return _extractListRectValues(list);
  if (raw case final Map<Object?, Object?> map) {
    return _extractMapRectValues(map);
  }
  return null;
}

_ExtractedRectValues? _extractListRectValues(List<Object?> raw) {
  if (raw case [final List<Object?> p1, final List<Object?> p2]) {
    // 嵌套两点写法 [[x1, y1], [x2, y2]] → 角点
    if (p1.length < 2 || p2.length < 2) return null;
    final x1 = _parseRectNumber(p1[0]);
    final y1 = _parseRectNumber(p1[1]);
    final x2 = _parseRectNumber(p2[0]);
    final y2 = _parseRectNumber(p2[1]);
    if (x1 == null || y1 == null || x2 == null || y2 == null) return null;
    return (v1: y1, v2: x1, v3: y2, v4: x2, isCornerForm: true);
  }
  if (raw.length >= 4) {
    final v1 = _parseRectNumber(raw[0]); // ymin
    final v2 = _parseRectNumber(raw[1]); // xmin
    final v3 = _parseRectNumber(raw[2]); // ymax
    final v4 = _parseRectNumber(raw[3]); // xmax
    if (v1 == null || v2 == null || v3 == null || v4 == null) return null;
    return (v1: v1, v2: v2, v3: v3, v4: v4, isCornerForm: true);
  }
  return null;
}

_ExtractedRectValues? _extractMapRectValues(Map<Object?, Object?> raw) {
  final ymin = _parseRectNumber(raw['ymin']);
  final xmin = _parseRectNumber(raw['xmin']);
  final ymax = _parseRectNumber(raw['ymax']);
  final xmax = _parseRectNumber(raw['xmax']);
  if (ymin != null && xmin != null && ymax != null && xmax != null) {
    // {ymin, xmin, ymax, xmax} 对象写法 (与数组同位序)
    return (v1: ymin, v2: xmin, v3: ymax, v4: xmax, isCornerForm: true);
  }

  final l = _parseRectNumber(raw['left'] ?? raw['x'] ?? raw['x1']);
  final t = _parseRectNumber(raw['top'] ?? raw['y'] ?? raw['y1']);
  if (l == null || t == null) return null;

  final w = _parseRectNumber(raw['width'] ?? raw['w']);
  final h = _parseRectNumber(raw['height'] ?? raw['h']);
  if (w != null && h != null) {
    return (v1: l, v2: t, v3: w, v4: h, isCornerForm: false);
  }

  final r = _parseRectNumber(raw['right'] ?? raw['x2']);
  final b = _parseRectNumber(raw['bottom'] ?? raw['y2']);
  if (r != null && b != null) {
    // 角点写法统一为 (ymin, xmin, ymax, xmax)：top/left/bottom/right
    return (v1: t, v2: l, v3: b, v4: r, isCornerForm: true);
  }
  return null;
}

ParsedToolRect _normalizeParsedRect(
  _ExtractedRectValues values, {
  required int? imageWidth,
  required int? imageHeight,
}) {
  final v1 = values.v1;
  final v2 = values.v2;
  final v3 = values.v3;
  final v4 = values.v4;
  final isCornerForm = values.isCornerForm;

  // 坐标系识别：按四值中的最大值判断 (负值不影响 maxV，
  // 边缘钳制交给 normalizeRectPoints，保留 l+w 原始求和语义)
  final maxV = math.max(v1, math.max(v2, math.max(v3, v4)));
  final overOneCount = [v1, v2, v3, v4].where((v) => v > 1.0).length;
  final hasDims =
      imageWidth != null &&
      imageHeight != null &&
      imageWidth > 0 &&
      imageHeight > 0;

  if (maxV <= 1.0 || (maxV <= 100.0 && overOneCount < 2)) {
    // 归一化坐标 (单个值轻微超 1 视为归一化越界错误，宽容钳制；
    // 百分比坐标几乎不可能只有一个值大于 1)
    final rect = isCornerForm
        ? normalizeRectPoints(v2, v1, v4, v3)
        : normalizeRectPoints(v1, v2, v1 + v3, v2 + v4);
    return (rect: rect, error: null, detectedFormat: '归一化 0~1');
  }

  if (maxV <= 100.0) {
    // 百分比坐标 (批注工具体系)：全部除以 100
    final rect = isCornerForm
        ? normalizeRectPoints(v2 / 100, v1 / 100, v4 / 100, v3 / 100)
        : normalizeRectPoints(
            v1 / 100,
            v2 / 100,
            (v1 + v3) / 100,
            (v2 + v4) / 100,
          );
    return (rect: rect, error: null, detectedFormat: '百分比 0~100');
  }

  // 像素坐标 (view_image_annotations 的像素体系)：需要图片尺寸换算
  if (!hasDims) {
    return (
      rect: null,
      error:
          'rect 数值超过 100，看起来是像素坐标，但当前无法确定图片尺寸进行换算。'
          '请改用 0~1 归一化坐标 ([ymin, xmin, ymax, xmax])、0~100 百分比坐标，或直接用 annotation_id 复用画板批注。',
      detectedFormat: '像素 (缺图片尺寸)',
    );
  }

  double sx(double px) => (px / imageWidth).clamp(0.0, 1.0);
  double sy(double py) => (py / imageHeight).clamp(0.0, 1.0);
  final rect = isCornerForm
      ? normalizeRectPoints(sx(v2), sy(v1), sx(v4), sy(v3))
      : normalizeRectPoints(sx(v1), sy(v2), sx(v1 + v3), sy(v2 + v4));
  return (
    rect: rect,
    error: null,
    detectedFormat: '像素 ($imageWidth x $imageHeight)',
  );
}
