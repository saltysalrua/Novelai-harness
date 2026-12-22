import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/context_menu.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_wire_painter.dart';

/// 浅色模式下参考图顶栏与缩放手柄的深炭色标识铬
const Color _lightReferenceChromeColor = Color(0xFF37352F);

/// 自由大画布上的图片节点卡片：
/// 顶栏拖拽移动 + 连线端口 + 图片主体圈选批注 + 选区/图钉本地拖拽
///
/// 批注 (圈选/图钉) 仅主图支持；参考图是纯图片卡 (仅拖动/连线/删除)。
class BoardImageCard extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final AnnotationToolMode toolMode;
  final bool isPanMode;
  final ValueListenable<bool> isWireDragging;
  final BoardLiveApi live;
  final double decodeScale;

  /// 从顶栏端口拉出连线 (参数为端口在画布坐标系中的锚点)
  final ValueChanged<Offset> onStartWireFromImage;

  /// 拖拽连线过程中指针的全局坐标 (由大画布统一转换为画布坐标)
  final ValueChanged<Offset> onUpdateWire;

  /// 松手结束连线 (由大画布统一做落点命中测试)
  final VoidCallback onEndWire;

  const BoardImageCard({
    super.key,
    required this.viewModel,
    required this.imageNode,
    required this.toolMode,
    required this.isPanMode,
    required this.isWireDragging,
    required this.live,
    this.decodeScale = 1,
    required this.onStartWireFromImage,
    required this.onUpdateWire,
    required this.onEndWire,
  });

  @override
  State<BoardImageCard> createState() => _BoardImageCardState();
}

class _BoardImageCardState extends State<BoardImageCard> {
  // 圈选创建中的起止点 (归一化，作用域 ValueNotifier 仅重建预览层)
  final ValueNotifier<({Offset start, Offset current})?> _creatingSelection =
      ValueNotifier<({Offset start, Offset current})?>(null);

  // 卡片本地拖拽增量 (经 Transform.translate 合批渲染，零逐帧 setState)
  final ValueNotifier<Offset> _dragDelta = ValueNotifier<Offset>(Offset.zero);
  bool _isCardDragging = false;

  // 卡片本地缩放尺寸 (作用域 ValueNotifier 驱动，拖拽期间冻结 cacheWidth)
  final ValueNotifier<Size?> _liveCardSize = ValueNotifier<Size?>(null);
  Size? _resizeStartSize;
  Offset? _resizeAccumDelta;
  int? _frozenCacheWidth;

  // 图片主体 Stack 的全局键 (把指针全局坐标换算为归一化画布坐标)
  final GlobalKey _canvasStackKey = GlobalKey();

  @override
  void dispose() {
    _creatingSelection.dispose();
    _dragDelta.dispose();
    _liveCardSize.dispose();
    super.dispose();
  }

  int _computeCacheWidth(BuildContext context, double displayWidth) {
    final image = widget.imageNode.image;
    final target =
        (displayWidth *
                widget.decodeScale *
                MediaQuery.devicePixelRatioOf(context))
            .ceil();
    return (((target + 127) ~/ 128) * 128).clamp(1, image.params.width);
  }

  Widget _buildImage(BuildContext context, Size size) {
    final image = widget.imageNode.image;
    final cacheWidth =
        _frozenCacheWidth ?? _computeCacheWidth(context, size.width);
    Widget fallback() {
      final thumb = image.thumbnailBytes;
      return thumb != null && thumb.isNotEmpty
          ? Image.memory(thumb, fit: BoxFit.contain, gaplessPlayback: true)
          : const Center(child: Icon(Icons.broken_image_outlined));
    }

    final path = image.displayFilePath;
    if (path != null && path.isNotEmpty) {
      // FileImage 的 key 不持有整张 PNG；引擎按显示档位解码，原图仍供审查/修复懒加载。
      return Image.file(
        File(path),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => fallback(),
      );
    }
    return image.bytes.isNotEmpty
        ? Image.memory(
            image.bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            cacheWidth: cacheWidth,
            errorBuilder: (_, _, _) => fallback(),
          )
        : fallback();
  }

  @override
  Widget build(BuildContext context) {
    final imgNode = widget.imageNode;
    final viewModel = widget.viewModel;
    final annotations = imgNode.annotations;
    final activeId = viewModel.board.activeAnnotationId;
    final isMain = imgNode.isMain;
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final headerForeground = isMain
        ? colors.onPrimary
        : (isDark ? colors.textPrimary : Colors.white);

    return Positioned(
      left: imgNode.offset.dx,
      top: imgNode.offset.dy,
      child: RepaintBoundary(
        child: ValueListenableBuilder<Offset>(
          valueListenable: _dragDelta,
          builder: (context, delta, child) =>
              Transform.translate(offset: delta, child: child),
          child: ValueListenableBuilder<Size?>(
            valueListenable: _liveCardSize,
            builder: (context, liveSize, child) {
              final cardSize = liveSize ?? Size(imgNode.width, imgNode.height);
              return SizedBox(
                width: cardSize.width,
                height: cardSize.height + 32,
                child: child,
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 卡片顶部拖拽手柄条 + 连线端口 (仅参考图可拉线)
                GestureDetector(
                  onPanStart: (_) {
                    _isCardDragging = true;
                  },
                  onPanUpdate: (details) {
                    if (!_isCardDragging) return;
                    final nextDelta = _dragDelta.value + details.delta;
                    _dragDelta.value = nextDelta;
                    widget.live.setNodeOffset(
                      widget.imageNode.id,
                      widget.imageNode.offset + nextDelta,
                    );
                  },
                  onPanEnd: (_) => _commitCardDrag(),
                  onPanCancel: _commitCardDrag,
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: isMain
                          ? colors.primary
                          : (isDark
                                ? colors.elevatedBackground
                                : _lightReferenceChromeColor),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(AppRadius.md),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        // 连线端口：按住拖出连线到选区/图钉 (仅参考图)
                        if (!isMain) ...[
                          _WireSourcePort(
                            color: colors.primary,
                            onPanStart: () {
                              widget.onStartWireFromImage(
                                widget.imageNode.offset +
                                    _dragDelta.value +
                                    const Offset(14, 14),
                              );
                            },
                            onPanUpdate: widget.onUpdateWire,
                            onPanEnd: widget.onEndWire,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Icon(
                          isMain ? Icons.star_rounded : Icons.image_outlined,
                          size: 13,
                          color: headerForeground,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            isMain
                                ? context.l10n.boardImageCardMainTitle
                                : context.l10n.boardImageCardRefTitle(
                                    imgNode.image.params.width,
                                    imgNode.image.params.height,
                                  ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: headerForeground,
                            ),
                          ),
                        ),
                        if (!isMain)
                          AppIconButton(
                            icon: Icons.close_rounded,
                            tooltip: context.l10n.boardImageCardRemoveTooltip,
                            size: 24,
                            iconSize: 14,
                            variant: AppIconButtonVariant.ghost,
                            iconColor: isDark
                                ? colors.textSecondary
                                : Colors.white70,
                            onPressed: () =>
                                viewModel.board.removeImageNode(imgNode.id),
                          ),
                      ],
                    ),
                  ),
                ),

                // 2. 图片主体与圈选交互层 (批注仅主图支持，参考图为纯图片)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(AppRadius.md),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.26),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final canvasSize = constraints.biggest;

                        return Stack(
                          key: _canvasStackKey,
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            _buildImage(context, canvasSize),

                            // 绘制选区/锚点手势 (漫游模式与连线拖拽时让位)
                            if (isMain && !widget.isPanMode)
                              Positioned.fill(
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: widget.isWireDragging,
                                  builder: (context, isWireDragging, child) =>
                                      isWireDragging
                                      ? const SizedBox.shrink()
                                      : child!,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: (details) {
                                      if (widget.toolMode !=
                                          AnnotationToolMode.rect) {
                                        return;
                                      }
                                      final norm = _normalizePoint(
                                        details.localPosition,
                                        canvasSize,
                                      );
                                      _creatingSelection.value = (
                                        start: norm,
                                        current: norm,
                                      );
                                    },
                                    onPanUpdate: (details) {
                                      final creating = _creatingSelection.value;
                                      if (creating == null) return;
                                      _creatingSelection.value = (
                                        start: creating.start,
                                        current: _normalizePoint(
                                          details.localPosition,
                                          canvasSize,
                                        ),
                                      );
                                    },
                                    onPanEnd: (_) {
                                      final creating = _creatingSelection.value;
                                      if (creating != null) {
                                        final rect = Rect.fromPoints(
                                          creating.start,
                                          creating.current,
                                        );
                                        final pxW =
                                            rect.width * canvasSize.width;
                                        final pxH =
                                            rect.height * canvasSize.height;

                                        if (pxW >= 10.0 && pxH >= 10.0) {
                                          final nextIdx = widget
                                              .imageNode
                                              .annotations
                                              .length;
                                          final newAnn = ImageAnnotation.rect(
                                            normalizedRect: rect,
                                            colorIndex:
                                                nextIdx %
                                                kAnnotationPalette.length,
                                          );
                                          viewModel.board
                                              .addAnnotationToImageNode(
                                                imgNode.id,
                                                newAnn,
                                              );
                                        }
                                      }
                                      _creatingSelection.value = null;
                                    },
                                    onPanCancel: () {
                                      _creatingSelection.value = null;
                                    },
                                    onTapUp: (details) {
                                      if (widget.toolMode !=
                                          AnnotationToolMode.point) {
                                        return;
                                      }
                                      final norm = _normalizePoint(
                                        details.localPosition,
                                        canvasSize,
                                      );
                                      final nextIdx =
                                          widget.imageNode.annotations.length;
                                      final newAnn = ImageAnnotation.point(
                                        normalizedPoint: norm,
                                        colorIndex:
                                            nextIdx % kAnnotationPalette.length,
                                      );
                                      viewModel.board.addAnnotationToImageNode(
                                        imgNode.id,
                                        newAnn,
                                      );
                                    },
                                  ),
                                ),
                              ),

                            if (isMain)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child:
                                      ValueListenableBuilder<
                                        ({Offset start, Offset current})?
                                      >(
                                        valueListenable: _creatingSelection,
                                        builder: (context, creating, _) {
                                          if (creating == null) {
                                            return const SizedBox.shrink();
                                          }
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              _buildCreatingRectPreview(
                                                creating.start,
                                                creating.current,
                                                canvasSize,
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                ),
                              ),

                            // 已有批注图钉与选区 (仅主图，每条批注自带作用域 ValueNotifier 隔离重建)
                            if (isMain)
                              for (var i = 0; i < annotations.length; i++)
                                _buildAnnotationElement(
                                  annotations[i],
                                  i,
                                  canvasSize,
                                  isActive: annotations[i].id == activeId,
                                ),

                            // 右下角卡片缩放手柄 (漫游/连线拖拽时让位)
                            if (!widget.isPanMode)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: widget.isWireDragging,
                                  builder: (context, isWireDragging, child) =>
                                      isWireDragging
                                      ? const SizedBox.shrink()
                                      : child!,
                                  child: BoardCardResizeHandle(
                                    tooltip:
                                        context.l10n.boardImageResizeTooltip,
                                    color: isMain
                                        ? colors.primary
                                        : (isDark
                                              ? colors.borderHover
                                              : _lightReferenceChromeColor),
                                    onPanStart: () {
                                      final startSize =
                                          _liveCardSize.value ??
                                          Size(
                                            widget.imageNode.width,
                                            widget.imageNode.height,
                                          );
                                      _resizeStartSize = startSize;
                                      _resizeAccumDelta = Offset.zero;
                                      _frozenCacheWidth = _computeCacheWidth(
                                        context,
                                        startSize.width,
                                      );
                                    },
                                    onPanUpdate: _updateCardResize,
                                    onPanEnd: _commitCardResize,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 卡片拖拽结束：一次性提交到 ViewModel 并清空本地实时位置
  void _commitCardDrag() {
    if (!_isCardDragging && _dragDelta.value == Offset.zero) return;
    _isCardDragging = false;
    final delta = _dragDelta.value;
    if (delta != Offset.zero) {
      widget.viewModel.board.moveImageNode(
        widget.imageNode.id,
        widget.imageNode.offset + delta,
      );
    }
    _dragDelta.value = Offset.zero;
    widget.live.clearNodeOffset(widget.imageNode.id);
  }

  // ------------------------- 卡片缩放 -------------------------

  /// 卡片本地缩放：累积指针增量计算新尺寸 (Shift 锁定宽高比)
  void _updateCardResize(Offset delta) {
    final start =
        _resizeStartSize ??
        Size(widget.imageNode.width, widget.imageNode.height);
    final accum = (_resizeAccumDelta ?? Offset.zero) + delta;
    _resizeAccumDelta = accum;

    var newW = (start.width + accum.dx).clamp(
      kBoardImageCardMinWidth,
      kBoardCardMaxSize,
    );
    var newH = (start.height + accum.dy).clamp(
      kBoardImageCardMinHeight,
      kBoardCardMaxSize,
    );

    if (HardwareKeyboard.instance.isShiftPressed) {
      final aspect = start.width / start.height;
      newH = (newW / aspect).clamp(kBoardImageCardMinHeight, kBoardCardMaxSize);
    }

    final next = Size(newW, newH);
    _liveCardSize.value = next;
    widget.live.setNodeSize(widget.imageNode.id, next);
  }

  /// 卡片缩放结束：一次性提交到 ViewModel 并清空本地实时尺寸，解冻 cacheWidth
  void _commitCardResize() {
    if (_resizeStartSize == null &&
        _liveCardSize.value == null &&
        _frozenCacheWidth == null) {
      return;
    }
    final finalSize = _liveCardSize.value;
    _resizeStartSize = null;
    _resizeAccumDelta = null;
    _frozenCacheWidth = null;
    if (finalSize != null) {
      widget.viewModel.board.resizeImageNode(
        widget.imageNode.id,
        finalSize.width,
        finalSize.height,
      );
    }
    _liveCardSize.value = null;
    widget.live.clearNodeSize(widget.imageNode.id);
  }

  Widget _buildCreatingRectPreview(
    Offset start,
    Offset current,
    Size canvasSize,
  ) {
    final rect = Rect.fromPoints(start, current);
    return Positioned(
      left: rect.left * canvasSize.width,
      top: rect.top * canvasSize.height,
      width: rect.width * canvasSize.width,
      height: rect.height * canvasSize.height,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: context.colors.primary.withValues(alpha: 0.22),
            border: Border.all(color: context.colors.primary, width: 2.0),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationElement(
    ImageAnnotation ann,
    int index,
    Size canvasSize, {
    required bool isActive,
  }) {
    if (ann.type == AnnotationType.rect && ann.rect != null) {
      return _BoardRectAnnotationOverlay(
        key: ValueKey(ann.id),
        viewModel: widget.viewModel,
        imageNode: widget.imageNode,
        annotation: ann,
        index: index,
        canvasSize: canvasSize,
        canvasStackKey: _canvasStackKey,
        isActive: isActive,
        isPanMode: widget.isPanMode,
        isWireDragging: widget.isWireDragging,
        live: widget.live,
      );
    }

    if (ann.type == AnnotationType.point && ann.point != null) {
      return _BoardPointAnnotationOverlay(
        key: ValueKey(ann.id),
        viewModel: widget.viewModel,
        imageNode: widget.imageNode,
        annotation: ann,
        index: index,
        canvasSize: canvasSize,
        isActive: isActive,
        live: widget.live,
      );
    }

    return const SizedBox.shrink();
  }
}

/// 画布内坐标归一化到 0.0 ~ 1.0
Offset _normalizePoint(Offset local, Size canvasSize) {
  return Offset(
    (local.dx / canvasSize.width).clamp(0.0, 1.0),
    (local.dy / canvasSize.height).clamp(0.0, 1.0),
  );
}

/// 单个矩形选区批注覆层：独占作用域 `ValueNotifier<Rect?>`，拖拽/缩放不重建图片或兄弟批注
class _BoardRectAnnotationOverlay extends StatefulWidget {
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

  const _BoardRectAnnotationOverlay({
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
  State<_BoardRectAnnotationOverlay> createState() =>
      _BoardRectAnnotationOverlayState();
}

class _BoardRectAnnotationOverlayState
    extends State<_BoardRectAnnotationOverlay> {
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
          StudioContextMenuRegion(
            onShow: (position) => showStudioContextMenu(
              context,
              position: position,
              actions: [
                ContextMenuItem(
                  icon: Icons.auto_fix_high_outlined,
                  label: context.l10n.boardImageSendToInpaint,
                  onTap: () => widget.viewModel.inpaint.sendAnnotation(
                    imgNode.image,
                    ann,
                  ),
                ),
              ],
            ),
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
                  border: Border.all(color: color, width: isActive ? 2.5 : 1.8),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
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
                onDelete: () => widget.viewModel.board
                    .removeAnnotationFromImageNode(imgNode.id, ann.id),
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
      widget.viewModel.board.updateAnnotationInImageNode(
        widget.imageNode.id,
        widget.annotation.copyWith(rect: finalRect),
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
        child: Tooltip(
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
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2.2),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 3),
                ],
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

    final pointerNorm = _normalizePoint(ro.globalToLocal(globalPos), ro.size);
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
class _BoardPointAnnotationOverlay extends StatefulWidget {
  final StudioViewModel viewModel;
  final CanvasImageNode imageNode;
  final ImageAnnotation annotation;
  final int index;
  final Size canvasSize;
  final bool isActive;
  final BoardLiveApi live;

  const _BoardPointAnnotationOverlay({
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
  State<_BoardPointAnnotationOverlay> createState() =>
      _BoardPointAnnotationOverlayState();
}

class _BoardPointAnnotationOverlayState
    extends State<_BoardPointAnnotationOverlay> {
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
                onDelete: () => widget.viewModel.board
                    .removeAnnotationFromImageNode(widget.imageNode.id, ann.id),
              ),
            ),
        ],
      ),
    );
  }

  void _finishDrag() {
    final finalPoint = _livePoint.value;
    if (finalPoint != null && finalPoint != widget.annotation.point) {
      widget.viewModel.board.updateAnnotationInImageNode(
        widget.imageNode.id,
        widget.annotation.copyWith(point: finalPoint),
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
    return Tooltip(
      message: context.l10n.boardAnnotationSelectTooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.micro,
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
            color: isActive ? Colors.white : color,
            shape: BoxShape.circle,
            border: Border.all(
              color: isActive ? color : Colors.white,
              width: isActive ? 2.5 : 1.8,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: isActive ? 12 : 11,
              fontWeight: FontWeight.w800,
              color: isActive ? color : Colors.white,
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
    return Tooltip(
      message: tooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.micro,
        onTap: onDelete,
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.error, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.38),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Icon(
            Icons.close_rounded,
            size: 12,
            color: context.colors.error,
          ),
        ),
      ),
    );
  }
}

/// ComfyUI 风格连线端口小圆点 (参考图卡片顶栏，按住拖出连线)
class _WireSourcePort extends StatelessWidget {
  final Color color;
  final VoidCallback onPanStart;
  final ValueChanged<Offset> onPanUpdate;
  final VoidCallback onPanEnd;

  const _WireSourcePort({
    required this.color,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: context.l10n.boardWireDragSourceTooltip,
      child: GestureDetector(
        onPanStart: (_) => onPanStart(),
        onPanUpdate: (details) => onPanUpdate(details.globalPosition),
        onPanEnd: (_) => onPanEnd(),
        onPanCancel: onPanEnd,
        child: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2.5),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
          ),
        ),
      ),
    );
  }
}
