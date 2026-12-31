import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_undo_toast.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';

/// 画布内坐标归一化到 0.0 ~ 1.0
Offset normalizeBoardPoint(Offset local, Size canvasSize) {
  return Offset(
    (local.dx / canvasSize.width).clamp(0.0, 1.0),
    (local.dy / canvasSize.height).clamp(0.0, 1.0),
  );
}

/// 单个矩形选区批注覆层：独占作用域 `ValueNotifier<Rect?>`，拖拽/缩放不重建图片或兄弟批注
class BoardRectAnnotationOverlay extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final ImageAnnotation annotation;
  final int index;
  final Size canvasSize;
  final GlobalKey canvasStackKey;
  final bool isActive;
  final bool isPanMode;
  final ValueListenable<bool> isWireDragging;
  final BoardLiveApi live;

  const BoardRectAnnotationOverlay({
    super.key,
    required this.viewModel,
    required this.imageNode,
    required this.annotation,
    required this.index,
    required this.canvasSize,
    required this.canvasStackKey,
    required this.isActive,
    required this.isPanMode,
    required this.isWireDragging,
    required this.live,
  });

  @override
  State<BoardRectAnnotationOverlay> createState() =>
      _BoardRectAnnotationOverlayState();
}

class _BoardRectAnnotationOverlayState
    extends State<BoardRectAnnotationOverlay> {
  final ValueNotifier<Rect?> _liveRect = ValueNotifier<Rect?>(null);
  _RectCorner? _resizeCorner;

  @override
  void dispose() {
    _liveRect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ann = widget.annotation;
    final imgNode = widget.imageNode;
    final canvasSize = widget.canvasSize;
    final color = ann.color;
    final isActive = widget.isActive;

    return ValueListenableBuilder<Rect?>(
      valueListenable: _liveRect,
      builder: (context, liveRect, child) {
        final r = liveRect ?? ann.rect!;
        return Positioned(
          left: r.left * canvasSize.width,
          top: r.top * canvasSize.height,
          width: r.width * canvasSize.width,
          height: r.height * canvasSize.height,
          child: child!,
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 选框本体：点击选中 + 拖拽移动选区 + 右键发送到修复
          AppContextMenuRegion(
            onShow: (position) => showAppContextMenu(
              context,
              position: position,
              actions: [
                ContextMenuItem(
                  icon: Icons.auto_fix_high_outlined,
                  label: context.l10n.canvasActionSendToInpaint,
                  onTap: () => widget.viewModel.inpaint.sendAnnotation(
                    imgNode.image,
                    ann,
                  ),
                ),
              ],
            ),
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                onTap: () => widget.viewModel.board.selectAnnotationId(ann.id),
                onPanStart: (_) {
                  widget.viewModel.board.selectAnnotationId(ann.id);
                  _liveRect.value = widget.annotation.rect;
                },
                onPanUpdate: (details) {
                  final cur = _liveRect.value ?? widget.annotation.rect!;
                  final deltaX = details.delta.dx / widget.canvasSize.width;
                  final deltaY = details.delta.dy / widget.canvasSize.height;
                  final newL = (cur.left + deltaX).clamp(0.0, 1.0 - cur.width);
                  final newT = (cur.top + deltaY).clamp(0.0, 1.0 - cur.height);
                  final next = Rect.fromLTWH(newL, newT, cur.width, cur.height);
                  _liveRect.value = next;
                  widget.live.setAnnotationRect(ann.id, next);
                },
                onPanEnd: (_) => _finishDrag(),
                onPanCancel: _finishDrag,
                child: Container(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: isActive ? 0.25 : 0.12),
                    border: Border.all(
                      color: color,
                      width: isActive ? 2.5 : 1.8,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                ),
              ),
            ),
          ),

          // 左上角编号图钉 (仅点击选中，不提供拉线)
          Positioned(
            left: -11,
            top: -11,
            child: _PinPortBadge(
              number: widget.index + 1,
              color: color,
              isActive: isActive,
              onTap: () => widget.viewModel.board.selectAnnotationId(ann.id),
            ),
          ),

          // 选中态选区右上角删除按钮 (在选区命中盒内，保证可点)
          if (isActive)
            Positioned(
              right: 4,
              top: 4,
              child: _AnnotationDeleteChip(
                tooltip: context.l10n.boardAnnotationDeleteRect,
                onDelete: () {
                  final board = widget.viewModel.board;
                  final snapshot = board.softRemoveAnnotationFromImageNode(
                    imgNode.id,
                    ann.id,
                  );
                  if (snapshot == null) return;
                  showUndoToast(
                    context,
                    message: context.l10n.undoDeletedAnnotation,
                    onUndo: () => board.restoreAnnotationToImageNode(
                      imgNode.id,
                      annotation: snapshot.annotation,
                      index: snapshot.index,
                      previousNotes: snapshot.previousNotes,
                      previousLinks: snapshot.previousLinks,
                    ),
                    onCommit: () => board.commitAnnotationRemoval(imgNode.id),
                  );
                },
              ),
            ),

          // 选中态四角缩放手柄 (拖拽调节选区大小，命中盒压在选区角上)
          if (isActive && !widget.isPanMode)
            Positioned.fill(
              child: ValueListenableBuilder<bool>(
                valueListenable: widget.isWireDragging,
                builder: (context, isWireDragging, child) =>
                    isWireDragging ? const SizedBox.shrink() : child!,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final corner in _RectCorner.values)
                      _buildRectResizeHandle(ann, corner),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _finishDrag() {
    final finalRect = _liveRect.value;
    _resizeCorner = null;
    if (finalRect != null && finalRect != widget.annotation.rect) {
      unawaited(
        widget.viewModel.board.updateAnnotationInImageNode(
          widget.imageNode.id,
          widget.annotation.copyWith(rect: finalRect),
        ),
      );
    }
    _liveRect.value = null;
    widget.live.clearAnnotation(widget.annotation.id);
  }

  /// 构建选区某个角的缩放手柄 (16x16 命中盒压在选区角上，外侧悬出部分不可点)
  Widget _buildRectResizeHandle(ImageAnnotation ann, _RectCorner corner) {
    final color = ann.color;
    const handleSize = 16.0;
    final positioned = switch (corner) {
      _RectCorner.topLeft => (Widget child) => Positioned(
        left: -handleSize / 2,
        top: -handleSize / 2,
        child: child,
      ),
      _RectCorner.topRight => (Widget child) => Positioned(
        right: -handleSize / 2,
        top: -handleSize / 2,
        child: child,
      ),
      _RectCorner.bottomLeft => (Widget child) => Positioned(
        left: -handleSize / 2,
        bottom: -handleSize / 2,
        child: child,
      ),
      _RectCorner.bottomRight => (Widget child) => Positioned(
        right: -handleSize / 2,
        bottom: -handleSize / 2,
        child: child,
      ),
    };

    return positioned(
      GestureDetector(
        onPanStart: (_) {
          widget.viewModel.board.selectAnnotationId(ann.id);
          _resizeCorner = corner;
          _liveRect.value = widget.annotation.rect;
        },
        onPanUpdate: (details) =>
            _updateRectResize(ann, details.globalPosition),
        onPanEnd: (_) => _finishDrag(),
        onPanCancel: _finishDrag,
        child: AppTooltip(
          triggerMode: TooltipTriggerMode.longPress,
          message: context.l10n.boardAnnotationResizeRect,
          child: MouseRegion(
            cursor:
                corner == _RectCorner.topLeft ||
                    corner == _RectCorner.bottomRight
                ? SystemMouseCursors.resizeUpLeftDownRight
                : SystemMouseCursors.resizeUpRightDownLeft,
            child: Container(
              width: handleSize,
              height: handleSize,
              decoration: BoxDecoration(
                color: AppChromeColors.white,
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2.2),
                boxShadow: AppShadows.overlayPin,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 选区缩放中：把指针全局坐标换算成归一化坐标后重算选区
  void _updateRectResize(ImageAnnotation ann, Offset globalPos) {
    final ro = widget.canvasStackKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return;
    final cur = _liveRect.value ?? widget.annotation.rect;
    final corner = _resizeCorner;
    if (cur == null || corner == null) return;

    final pointerNorm = normalizeBoardPoint(
      ro.globalToLocal(globalPos),
      ro.size,
    );
    final next = _resizeRectFromCorner(cur, corner, pointerNorm, ro.size);
    _liveRect.value = next;
    widget.live.setAnnotationRect(ann.id, next);
  }

  /// 按拖拽的角重算归一化选区 (对角固定，最小尺寸 12px，夹在 0~1)
  Rect _resizeRectFromCorner(
    Rect cur,
    _RectCorner corner,
    Offset pointer,
    Size canvasSize,
  ) {
    final minW = (12.0 / canvasSize.width).clamp(0.004, 1.0);
    final minH = (12.0 / canvasSize.height).clamp(0.004, 1.0);

    double l = cur.left, t = cur.top, r = cur.right, b = cur.bottom;
    final dx = pointer.dx.clamp(0.0, 1.0);
    final dy = pointer.dy.clamp(0.0, 1.0);

    switch (corner) {
      case _RectCorner.topLeft:
        l = dx;
        t = dy;
      case _RectCorner.topRight:
        r = dx;
        t = dy;
      case _RectCorner.bottomLeft:
        l = dx;
        b = dy;
      case _RectCorner.bottomRight:
        r = dx;
        b = dy;
    }

    // 最小尺寸：往被拖拽的角方向收缩固定对角，避免翻转成负宽高
    if (r - l < minW) {
      if (corner == _RectCorner.topLeft || corner == _RectCorner.bottomLeft) {
        l = r - minW;
      } else {
        r = l + minW;
      }
    }
    if (b - t < minH) {
      if (corner == _RectCorner.topLeft || corner == _RectCorner.topRight) {
        t = b - minH;
      } else {
        b = t + minH;
      }
    }

    l = l.clamp(0.0, 1.0);
    t = t.clamp(0.0, 1.0);
    r = r.clamp(l, 1.0);
    b = b.clamp(t, 1.0);
    return Rect.fromLTRB(l, t, r, b);
  }
}

/// 单个图钉批注覆层：独占作用域 `ValueNotifier<Offset?>`，拖拽不重建图片或兄弟批注
class BoardPointAnnotationOverlay extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final ImageAnnotation annotation;
  final int index;
  final Size canvasSize;
  final bool isActive;
  final BoardLiveApi live;

  const BoardPointAnnotationOverlay({
    super.key,
    required this.viewModel,
    required this.imageNode,
    required this.annotation,
    required this.index,
    required this.canvasSize,
    required this.isActive,
    required this.live,
  });

  @override
  State<BoardPointAnnotationOverlay> createState() =>
      _BoardPointAnnotationOverlayState();
}

class _BoardPointAnnotationOverlayState
    extends State<BoardPointAnnotationOverlay> {
  final ValueNotifier<Offset?> _livePoint = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _livePoint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ann = widget.annotation;
    final canvasSize = widget.canvasSize;
    final color = ann.color;
    final isActive = widget.isActive;

    return ValueListenableBuilder<Offset?>(
      valueListenable: _livePoint,
      builder: (context, livePoint, child) {
        final p = livePoint ?? ann.point!;
        final cx = p.dx * canvasSize.width;
        final cy = p.dy * canvasSize.height;
        // 命中盒固定 60x26：图钉在左，选中时删除按钮在右侧 (悬出选区外
        // 的部分无法命中测试，必须包在同一 Positioned 盒内)
        return Positioned(
          left: cx - 12,
          top: cy - 13,
          width: 60,
          height: 26,
          child: child!,
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: GestureDetector(
              onPanStart: (_) {
                widget.viewModel.board.selectAnnotationId(ann.id);
                _livePoint.value = widget.annotation.point;
              },
              onPanUpdate: (details) {
                final cur = _livePoint.value ?? widget.annotation.point!;
                final newX =
                    (cur.dx + details.delta.dx / widget.canvasSize.width).clamp(
                      0.0,
                      1.0,
                    );
                final newY =
                    (cur.dy + details.delta.dy / widget.canvasSize.height)
                        .clamp(0.0, 1.0);
                final next = Offset(newX, newY);
                _livePoint.value = next;
                widget.live.setAnnotationPoint(ann.id, next);
              },
              onPanEnd: (_) => _finishDrag(),
              onPanCancel: _finishDrag,
              child: _PinPortBadge(
                number: widget.index + 1,
                color: color,
                isActive: isActive,
                onTap: () => widget.viewModel.board.selectAnnotationId(ann.id),
              ),
            ),
          ),

          // 选中态图钉右侧删除按钮
          if (isActive)
            Positioned(
              left: 30,
              top: 4,
              child: _AnnotationDeleteChip(
                tooltip: context.l10n.boardAnnotationDeletePoint,
                onDelete: () {
                  final board = widget.viewModel.board;
                  final snapshot = board.softRemoveAnnotationFromImageNode(
                    widget.imageNode.id,
                    ann.id,
                  );
                  if (snapshot == null) return;
                  showUndoToast(
                    context,
                    message: context.l10n.undoDeletedAnnotation,
                    onUndo: () => board.restoreAnnotationToImageNode(
                      widget.imageNode.id,
                      annotation: snapshot.annotation,
                      index: snapshot.index,
                      previousNotes: snapshot.previousNotes,
                      previousLinks: snapshot.previousLinks,
                    ),
                    onCommit: () =>
                        board.commitAnnotationRemoval(widget.imageNode.id),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _finishDrag() {
    final finalPoint = _livePoint.value;
    if (finalPoint != null && finalPoint != widget.annotation.point) {
      unawaited(
        widget.viewModel.board.updateAnnotationInImageNode(
          widget.imageNode.id,
          widget.annotation.copyWith(point: finalPoint),
        ),
      );
    }
    _livePoint.value = null;
    widget.live.clearAnnotation(widget.annotation.id);
  }
}

/// 选区缩放手柄所在的角
enum _RectCorner { topLeft, topRight, bottomLeft, bottomRight }

/// 编号图钉 (仅点击选中；连线只能从便利贴与参考图端口拉出，落点为选区/图钉)
class _PinPortBadge extends StatelessWidget {
  final int number;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;

  const _PinPortBadge({
    required this.number,
    required this.color,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: context.l10n.boardAnnotationSelectTooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.micro,
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.compactState,
          ),
          curve: AppMotion.resolveCurve(context, AppMotionCurves.out),
          width: isActive ? 26 : 22,
          height: isActive ? 26 : 22,
          decoration: BoxDecoration(
            color: isActive ? AppChromeColors.white : color,
            shape: BoxShape.circle,
            border: Border.all(
              color: isActive ? color : AppChromeColors.white,
              width: isActive ? 2.5 : 1.8,
            ),
            boxShadow: AppShadows.overlayHandle,
          ),
          alignment: Alignment.center,
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: isActive ? 12 : 11,
              fontWeight: FontWeight.w800,
              color: isActive ? color : AppChromeColors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// 选中态批注的删除按钮 (选区右上角 / 锚点右侧，也可按 Delete 键)
class _AnnotationDeleteChip extends StatelessWidget {
  final String tooltip;
  final VoidCallback onDelete;

  const _AnnotationDeleteChip({required this.tooltip, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return AppMinHitTarget(
      minWidth: 24.0,
      minHeight: 24.0,
      child: AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: tooltip,
        child: AppTactilePressable(
          tier: AppTactileTier.micro,
          focusBorderRadius: BorderRadius.circular(AppRadius.pill),
          semanticButton: true,
          onTap: onDelete,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: AppChromeColors.white,
              shape: BoxShape.circle,
              border: Border.all(color: context.colors.error, width: 1.5),
              boxShadow: AppShadows.overlayHandle,
            ),
            child: Icon(
              Icons.close_rounded,
              size: 12,
              color: context.colors.error,
            ),
          ),
        ),
      ),
    );
  }
}

/// ComfyUI 风格连线端口小圆点 (参考图卡片顶栏，按住拖出连线)
class BoardWireSourcePort extends StatelessWidget {
  final Color color;
  final Color fillColor;
  final VoidCallback onPanStart;
  final ValueChanged<Offset> onPanUpdate;
  final VoidCallback onPanEnd;

  const BoardWireSourcePort({
    super.key,
    required this.color,
    this.fillColor = AppChromeColors.white,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  @override
  Widget build(BuildContext context) {
    return AppMinHitTarget(
      minWidth: 24.0,
      minHeight: 24.0,
      child: AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: context.l10n.boardWireDragSourceTooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            onPanStart: (_) => onPanStart(),
            onPanUpdate: (details) => onPanUpdate(details.globalPosition),
            onPanEnd: (_) => onPanEnd(),
            onPanCancel: onPanEnd,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: fillColor,
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2.5),
                boxShadow: AppShadows.overlayPinLight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
