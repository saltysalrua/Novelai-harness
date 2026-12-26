part of '../novelai_inpaint_tool.dart';

/// 图钉锚点转修复选区时的半边长 (归一化，短边的 12% 边长)
const double kPointAnnotationHalfExtent = 0.06;

/// 在批注列表中解析 annotation_id 对应的修复选区 (批注 ↔ 修复联动)：
/// - 矩形批注：直接使用其选区
/// - 图钉锚点：转为以锚点为中心的小选区 (边长 12% 短边)
/// - 整图批注：返回错误 (无具体位置)
/// 返回 record：rect 为 null 且 error 非空时表示不可用。
({NormalizedRect? rect, String? error}) resolveAnnotationSelection(
  List<ImageAnnotation> annotations,
  String annotationId,
) {
  ImageAnnotation? found;
  for (final ann in annotations) {
    if (ann.id == annotationId) {
      found = ann;
      break;
    }
  }
  if (found == null) {
    return (
      rect: null,
      error:
          '未在目标图片上找到批注 $annotationId。可先调用 image_annotations(action: "view") 查看批注列表与其 ID。',
    );
  }
  switch (found.type) {
    case AnnotationType.rect:
      final r = found.rect;
      if (r == null) {
        return (rect: null, error: '批注 $annotationId 是矩形选区但缺少坐标数据。');
      }
      return (rect: r, error: null);
    case AnnotationType.point:
      final p = found.point;
      if (p == null) {
        return (rect: null, error: '批注 $annotationId 是图钉锚点但缺少坐标数据。');
      }
      return (
        rect: normalizeRectPoints(
          p.dx - kPointAnnotationHalfExtent,
          p.dy - kPointAnnotationHalfExtent,
          p.dx + kPointAnnotationHalfExtent,
          p.dy + kPointAnnotationHalfExtent,
        ),
        error: null,
      );
    case AnnotationType.global:
      return (
        rect: null,
        error:
            '批注 $annotationId 是整图修改意见，没有具体位置，无法直接作为修复选区。请改用 rect 参数，或先添加矩形/图钉批注。',
      );
  }
}
